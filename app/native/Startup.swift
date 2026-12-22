import Foundation
import CoreServices

struct StartupReport {
    let summary:String
    let names:String

    // The legacy session list covers only the login items it exposes.
    private static func loginItems() -> [String]? {
        guard let ref=LSSharedFileListCreate(nil,kLSSharedFileListSessionLoginItems.takeUnretainedValue(),nil)?.takeRetainedValue(),
              let items=LSSharedFileListCopySnapshot(ref,nil)?.takeRetainedValue() as? [LSSharedFileListItem] else{return nil}
        return items.map { LSSharedFileListItemCopyDisplayName($0).takeRetainedValue() as String }
    }

    static func read()->StartupReport {
        let fm=FileManager.default
        let login=loginItems()
        let listing=String(decoding:Hardware.run("/bin/launchctl",["list"]),as:UTF8.self)
        var jobs=[String:Bool]()
        for line in listing.split(separator:"\n").dropFirst() {
            let fields=line.split(maxSplits:2,whereSeparator:{$0.isWhitespace})
            if fields.count==3 {jobs[String(fields[2])]=Int(fields[0]) != nil}
        }
        var facts=[login.map{"传统登录项接口返回 \($0.count) 项"} ?? "传统登录项接口未返回清单，原因未知"]
        var groups=[String]()
        if let login,!login.isEmpty {groups.append("登录时打开 · "+login.joined(separator:"、"))}
        let dirs=[("个人代理",fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")),
                  ("全局代理",URL(fileURLWithPath:"/Library/LaunchAgents")),
                  ("系统级后台服务",URL(fileURLWithPath:"/Library/LaunchDaemons"))]
        for (index,pair) in dirs.enumerated() {
            let (title,dir)=pair
            var lines=[String](),auto=0,loaded=0,running=0,skipped=0
            do {
                for url in try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil) where url.pathExtension=="plist" {
                    guard !Task.isCancelled else{return StartupReport(summary:"已取消",names:"")}
                    guard let attr=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
                          attr.isRegularFile==true,attr.isSymbolicLink != true,(attr.fileSize ?? Int.max)<2_000_000,
                          let raw=try? Data(contentsOf:url),
                          let plist=try? PropertyListSerialization.propertyList(from:raw,format:nil) as? [String:Any],
                          let label=plist["Label"] as? String,!label.isEmpty else {skipped+=1;continue}
                    let immediate=plist["RunAtLoad"] as? Bool==true || plist["KeepAlive"] as? Bool==true
                    if immediate {auto+=1}
                    var suffix=immediate ? "配置为加载时启动或常驻":"其他触发配置"
                    if index<2,let active=jobs[label] {
                        loaded+=1
                        if active {running+=1}
                        suffix += active ? " · 当前有进程":" · 已加载"
                    }
                    lines.append(String(label.prefix(150))+"  "+suffix)
                }
                var detail="\(title)配置 \(lines.count) 项，其中加载时启动或常驻 \(auto) 项"
                if index<2 && !jobs.isEmpty {detail+="，匹配当前用户已加载 \(loaded) 项、其中有进程 \(running) 项"}
                if skipped>0 {detail+="，跳过 \(skipped) 项"}
                facts.append(detail)
                if !lines.isEmpty {groups.append(title+"\n"+lines.sorted().joined(separator:"\n"))}
            } catch CocoaError.fileReadNoSuchFile {facts.append(title+"目录不存在")}
            catch {facts.append(title+"目录读取失败（错误码 \((error as NSError).code)）")}
        }
        if jobs.isEmpty {facts.append("未能核对当前用户已加载服务")}
        facts.append("传统接口不覆盖全部现代后台项目。配置、登录项和已加载服务可能重叠，不能相加，也不能证明本次开机实际运行过。")
        return StartupReport(summary:facts.joined(separator:"。\n"),names:groups.joined(separator:"\n\n"))
    }
}
