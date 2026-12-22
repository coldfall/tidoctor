import Foundation
import Darwin

struct DiskReport:Codable {
    struct Category:Codable {
        let name:String
        let advice:String
        var bytes:Int64 = 0
        var incomplete=false
    }
    let reading:Reading
    let categories:[Category]

    static func scan(home:URL = FileManager.default.homeDirectoryForCurrentUser,
                     budget:TimeInterval = 8) -> DiskReport {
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
        return DiskReport(reading:probe.sample(),categories:groups.sorted{$0.bytes>$1.bytes})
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
        if let first=categories.first,first.bytes>0 {
            lines.append("\n老夫建议先看「"+first.name+"」。"+first.advice)
        }
        lines.append("只统计普通文件的已分配空间。APFS 共享数据可能重复计入，占用量不代表能释放的空间。未删除文件。")
        return lines.joined(separator:"\n")
    }
}
