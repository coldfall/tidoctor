import Foundation
import Darwin

struct DiskReport:Codable {
    struct Folder:Codable {
        let path:String
        var bytes:Int64 = 0
        var incomplete=false
    }
    struct Category:Codable {
        let name:String
        let advice:String
        var bytes:Int64 = 0
        var incomplete=false
    }
    let reading:Reading
    let categories:[Category]
    var folders:[Folder]? = nil

    // Collect allocated blocks in one traversal. Each directory total includes
    // its descendants, so parent and child totals must never be added together.
    private static func rankDirectories(_ roots:[URL], device:dev_t, budget:TimeInterval,
                                        progress:@Sendable (ConsultationProgress)->Void) -> [Folder] {
        let deadline=ProcessInfo.processInfo.systemUptime+budget
        let started=ProcessInfo.processInfo.systemUptime
        var lastUpdate=started, count=0, total:Int64=0
        var groups=[String:Folder]()
        var links=Set<ino_t>()
        var partial=false
        for root in roots {
            guard let entries=FileManager.default.enumerator(at:root,includingPropertiesForKeys:nil,
                errorHandler:{_,_ in partial=true;return true}) else {partial=true;continue}
            let prefix=root.standardizedFileURL.path+"/"
            let display=root.standardizedFileURL==FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL ? "~" : root.path
            for case let url as URL in entries {
                if Task.isCancelled || ProcessInfo.processInfo.systemUptime >= deadline {partial=true;break}
                let path=url.path
                guard path.hasPrefix(prefix) else {entries.skipDescendants();continue}
                var info=stat()
                guard lstat(path,&info)==0,info.st_dev==device else {
                    entries.skipDescendants();partial=true;continue
                }
                let kind=info.st_mode & S_IFMT
                guard kind==S_IFREG else {continue}
                if info.st_nlink>1 && !links.insert(info.st_ino).inserted {continue}
                count += 1
                total += info.st_blocks*512
                let now=ProcessInfo.processInfo.systemUptime
                if now-lastUpdate >= 1 {
                    progress(.diskProgress(files:count,bytes:total,seconds:Int(now-started)))
                    lastUpdate=now
                }
                let parts=path.dropFirst(prefix.count).split(separator:"/")
                let depth=min(6,max(1,parts.count-1))
                guard depth>0 else {continue}
                var key=display
                let bytes=info.st_blocks*512
                for part in parts.prefix(depth) {
                    key += "/"+String(part)
                    if groups[key]==nil {groups[key]=Folder(path:key)}
                    groups[key]!.bytes += bytes
                }
            }
            if Task.isCancelled || ProcessInfo.processInfo.systemUptime >= deadline {break}
        }
        return groups.values.filter{$0.bytes>=100_000_000}.map { item in
            var result=item
            result.incomplete=partial
            return result
        }.sorted{$0.bytes>$1.bytes}.prefix(100).map{$0}
    }

    static func scan(home:URL = FileManager.default.homeDirectoryForCurrentUser,
                     budget:TimeInterval = 8, deep:Bool = false,
                     progress:@escaping @Sendable (ConsultationProgress)->Void = {_ in}) -> DiskReport {
        let targets=[
            ("Downloads","下载","请先核对安装包和压缩包是否还有用，工作资料请保留。"),
            ("Library/Caches","用户缓存","建议在对应应用内管理缓存，离线内容可能需要重新下载。"),
            ("Library/Developer/Xcode/DerivedData","Xcode 构建缓存","确认没有正在构建的项目，重建缓存会延长下次编译时间。"),
            ("Library/Logs","用户日志","正在排查故障时，请保留相关日志。")
        ]
        var links=Set<ino_t>()
        var device=stat()
        let valid=stat("/System/Volumes/Data",&device)==0
        let groups=targets.map { path,name,advice -> Category in
            var group=Category(name:name,advice:advice)
            let deadline=ProcessInfo.processInfo.systemUptime+budget
            var root=home
            for part in path.split(separator:"/") {
                root.appendPathComponent(String(part))
                var info=stat()
                guard lstat(root.path,&info)==0 else {
                    group.incomplete=errno != ENOENT
                    return group
                }
                guard valid,info.st_dev==device.st_dev,info.st_mode & S_IFMT == S_IFDIR else {
                    group.incomplete=true
                    return group
                }
            }
            guard let entries=FileManager.default.enumerator(at:root,includingPropertiesForKeys:[],
                errorHandler:{_,_ in group.incomplete=true;return true}) else {
                group.incomplete=true
                return group
            }
            for case let url as URL in entries {
                if Task.isCancelled || ProcessInfo.processInfo.systemUptime >= deadline {
                    group.incomplete=true
                    break
                }
                var info=stat()
                guard lstat(url.path,&info)==0,info.st_dev==device.st_dev else {
                    entries.skipDescendants()
                    group.incomplete=true
                    continue
                }
                guard info.st_mode & S_IFMT == S_IFREG else {continue}
                if info.st_nlink>1 && !links.insert(info.st_ino).inserted {continue}
                group.bytes += info.st_blocks*512
            }
            return group
        }
        var probe=Probe()
        let folders=deep && valid && home.standardizedFileURL == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
            ? rankDirectories([home,URL(fileURLWithPath:"/Applications",isDirectory:true)],device:device.st_dev,budget:300,progress:progress) : nil
        return DiskReport(reading:probe.sample(),categories:groups.sorted{$0.bytes>$1.bytes},folders:folders)
    }

    var directoryDetails:String? {
        guard let folders,!folders.isEmpty else {return nil}
        return "目录占用明细 · 只读扫描\n父目录包含子目录，不能重复相加。\n" +
            folders.map{$0.path+"  "+capacity($0.bytes)+($0.incomplete ? "（部分）":"")}.joined(separator:"\n")
    }

    static func inspectDirectory(_ requested:String,
                                 progress:@escaping @Sendable (ConsultationProgress)->Void = {_ in}) -> DiagnosticResult {
        let home=FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let expanded=(requested as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/"),!expanded.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else {
            return DiagnosticResult(summary:"目录路径无效。")
        }
        let root=URL(fileURLWithPath:expanded).standardizedFileURL
        let path=root.path
        guard path==home.path || path.hasPrefix(home.path+"/") || path=="/Applications" || path.hasPrefix("/Applications/"),
              root.resolvingSymlinksInPath().path==path else {
            return DiagnosticResult(summary:"目录检查仅支持个人目录和应用程序目录中的非符号链接路径。")
        }
        var rootInfo=stat()
        guard lstat(path,&rootInfo)==0,rootInfo.st_mode & S_IFMT == S_IFDIR else {
            return DiagnosticResult(summary:"目标目录不存在或没有读取权限。")
        }
        var partial=false
        guard let entries=FileManager.default.enumerator(at:root,includingPropertiesForKeys:nil,
            errorHandler:{_,_ in partial=true;return true}) else {
            return DiagnosticResult(summary:"无法读取目标目录。")
        }
        let prefix=path+"/"
        let deadline=ProcessInfo.processInfo.systemUptime+90
        let started=ProcessInfo.processInfo.systemUptime
        var lastUpdate=started, count=0, total:Int64=0
        var sizes=[String:Int64](),links=Set<ino_t>()
        for case let url as URL in entries {
            if Task.isCancelled || ProcessInfo.processInfo.systemUptime>=deadline {partial=true;break}
            let item=url.path
            guard item.hasPrefix(prefix),let name=item.dropFirst(prefix.count).split(separator:"/").first else {
                entries.skipDescendants();continue
            }
            var info=stat()
            guard lstat(item,&info)==0,info.st_dev==rootInfo.st_dev else {
                entries.skipDescendants();partial=true;continue
            }
            guard info.st_mode & S_IFMT == S_IFREG else {continue}
            if info.st_nlink>1 && !links.insert(info.st_ino).inserted {continue}
            count += 1
            total += info.st_blocks*512
            let now=ProcessInfo.processInfo.systemUptime
            if now-lastUpdate >= 1 {
                progress(.diskProgress(files:count,bytes:total,seconds:Int(now-started)))
                lastUpdate=now
            }
            sizes[String(name),default:0] += info.st_blocks*512
        }
        let ranked=sizes.sorted{$0.value>$1.value}
        let lines=ranked.prefix(30).map{path+"/"+$0.key+"  "+capacity($0.value)}
        let summary = "目录 " + path + " 的直接子项占用排行（含各自子目录）\n" +
            lines.joined(separator:"\n") + (partial ? "\n扫描受限或超时，结果为部分统计。":"") +
            "\n按已分配块统计，APFS 共享块可能重复。未修改文件。"
        return DiagnosticResult(summary:summary)
    }

    var summary:String {
        var lines=[String]()
        let used=reading.total-reading.free
        let measured=categories.reduce(Int64(0)){$0+$1.bytes}
        if reading.total>0 && reading.free>=0 {
            lines.append("系统盘 "+capacity(reading.total)+" · 已用 "+capacity(used)+" · 可用 "+capacity(reading.free))
            lines.append("以下目录约占 "+capacity(measured)+"，其他及未归类 "+(used>=measured ? "约 "+capacity(used-measured):"无法估算"))
        } else {lines.append("系统盘容量暂时无法读取。")}
        for group in categories {
            let size=group.bytes>0 && group.bytes<50_000_000 ? "不足 0.05 GB":capacity(group.bytes)
            lines.append(group.name+"  "+(group.incomplete && group.bytes==0 ? "未能统计":size+(group.incomplete ? "（部分）":"")))
        }
        if categories.contains(where:{$0.incomplete}) {lines.append("部分路径受限、已变化或扫描超时，结果不完整。")}
        if let folders,!folders.isEmpty {
            lines.append("目录占用排行（含子目录，父子目录不可相加，与上述分类可能重叠）：")
            for folder in folders {
                lines.append(folder.path+"  "+capacity(folder.bytes)+(folder.incomplete ? "（至少已统计，扫描可能不完整）":""))
            }
        }
        if let first=categories.first,first.bytes>0 {
            lines.append("\n老夫建议先看「"+first.name+"」。"+first.advice)
        }
        lines.append("只统计普通文件的已分配空间。APFS 共享数据可能重复计入，占用量不代表能释放的空间。未删除文件。")
        return lines.joined(separator:"\n")
    }
}
