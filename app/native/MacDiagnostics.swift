import Foundation
import CoreServices

struct MacDiagnostics:DiagnosticSource {
    let status:String
    let trend:String?
    var archive:String?=nil
    let platform="macOS"
    let networkClinic=NetworkClinic()
    var guidance:String {
        var text="传统登录项不等于全部后台项目，不要凭空断言权限不足。具体登录应用名称由客户端在回答下方显示。避免声称系统设置能列出所有启动项。"
        if let archive,!archive.isEmpty {text+="以下是本机最近一次本地把脉的摘要，数据带采集时间，可作为背景参考；涉及当前实时状态仍须调用工具。\n"+archive}
        return text
    }
    var capabilities:[Diagnostic:String] {SkillLibrary.officialCapabilities()}

    func read(_ tool:Diagnostic) async throws -> DiagnosticResult {
        try Task.checkCancellation()
        let started=Date()
        RuntimeLog.write("diagnostic started tool=\(tool.rawValue)")
        defer { RuntimeLog.write("diagnostic finished tool=\(tool.rawValue) elapsed=\(Int(Date().timeIntervalSince(started)))") }
        switch tool {
        case .startup:
            let report=StartupReport.read()
            return DiagnosticResult(summary:report.summary,localDetails:report.names)
        case .processes:return MacHealth.processes()
        case .memory:return MacHealth.memory()
        case .io:return MacHealth.diskIO()
        case .network:
            let report=await networkClinic.inspect()
            return DiagnosticResult(summary:MacHealth.network().summary+"\n"+report.summary)
        case .battery:return MacHealth.battery()
        case .crashes:return MacHealth.crashes()
        case .security:return DiagnosticResult(summary:SecurityReport.read().summary)
        case .printers:return MacMaintenance.printers()
        case .backup:return MacMaintenance.backup()
        case .updates:return MacMaintenance.updates()
        case .wifi:return MacMaintenance.wifi()
        case .vpn:return MacMaintenance.vpn()
        case .apps:return installedApplicationInventory()
        case .directory:return DiagnosticResult(summary:"指定目录检查需要路径。")
        case .system:return DiagnosticResult(summary:status)
        case .history:return DiagnosticResult(summary:trend.flatMap{$0.isEmpty ? nil:$0} ?? "没有可用的历史采样汇总")
        case .disk:
            return await diskReport(progress:{_ in})
        }
    }

    func resolveDirectory(in question:String) -> String? {
        guard ["空间","占用","大小","多大","容量"].contains(where:question.contains) else {return nil}
        // Resolve only an explicitly named, existing directory in known locations.
        let pattern = #"([A-Za-z0-9_.-]+)\s*目录"#
        guard let range=question.range(of:pattern,options:.regularExpression) else {return nil}
        let fragment=String(question[range])
        let name=String(fragment.dropLast(2)).trimmingCharacters(in:.whitespaces)
        guard !name.isEmpty, name != ".", name != ".." else {return nil}
        let home=FileManager.default.homeDirectoryForCurrentUser
        let candidates=[home.appendingPathComponent(name),home.appendingPathComponent("Desktop").appendingPathComponent(name),
                        home.appendingPathComponent("Desktop/Products").appendingPathComponent(name)]
        let matches=candidates.filter { url in
            var info=stat()
            return lstat(url.path,&info)==0 && info.st_mode & S_IFMT == S_IFDIR &&
                url.resolvingSymlinksInPath().path==url.standardizedFileURL.path
        }
        return matches.count==1 ? matches[0].path : nil
    }

    func read(_ tool:Diagnostic, progress:@escaping @Sendable (ConsultationProgress)->Void) async throws -> DiagnosticResult {
        if tool == .disk {return await diskReport(progress:progress)}
        return try await read(tool)
    }

    private func diskReport(progress:@escaping @Sendable (ConsultationProgress)->Void) async -> DiagnosticResult {
        let worker=Task.detached(priority:.utility) {DiskReport.scan(deep:true,progress:progress)}
        let report=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
        return DiagnosticResult(summary:report.summary.components(separatedBy:"\n\n")[0]+"\nAPFS 共享块可能重复，不能估算释放量。",
                                localDetails:report.directoryDetails)
    }

    func readDirectory(_ path:String) async throws -> DiagnosticResult {
        try await readDirectory(path,progress:{_ in})
    }

    func readDirectory(_ path:String, progress:@escaping @Sendable (ConsultationProgress)->Void) async throws -> DiagnosticResult {
        let started=Date()
        RuntimeLog.write("directory scan started")
        let worker=Task.detached(priority:.utility){DiskReport.inspectDirectory(path,progress:progress)}
        let result=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
        RuntimeLog.write("directory scan finished elapsed=\(Int(Date().timeIntervalSince(started))) cancelled=\(Task.isCancelled)")
        return result
    }

    private func installedApplicationInventory() -> DiagnosticResult {
        let fm = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                     fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)]
        var lines = [String]()
        for root in roots {
            guard let urls = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles]) else { continue }
            for url in urls where url.pathExtension.lowercased() == "app" {
                let bundle = Bundle(url: url)
                let name = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                    ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
                    ?? url.deletingPathExtension().lastPathComponent
                let id = bundle?.bundleIdentifier ?? "未知 Bundle ID"
                let version = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知版本"
                var dateAdded = "Spotlight 未提供加入日期"
                if let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
                   let value = MDItemCopyAttribute(item, "kMDItemDateAdded" as CFString) as? Date {
                    let formatter = DateFormatter()
                    formatter.locale = Locale(identifier: "zh_CN")
                    formatter.dateStyle = .medium
                    formatter.timeStyle = .short
                    dateAdded = "Spotlight 加入日期：" + formatter.string(from: value)
                }
                let path = url.path
                lines.append("应用：\(name)；Bundle ID：\(id)；版本：\(version)；路径：\(path)；\(dateAdded)")
            }
        }
        guard !lines.isEmpty else { return DiagnosticResult(summary: "未能读取 /Applications 和 ~/Applications 下的应用。") }
        return DiagnosticResult(summary: "只读读取到 \(lines.count) 个应用。Spotlight 加入日期是系统索引线索，不等同于可证明的安装时间；未提供日期时表示当前 Spotlight 无该字段。\n" + lines.prefix(250).joined(separator: "\n") + (lines.count > 250 ? "\n其余 \(lines.count - 250) 个应用未列出。" : ""))
    }
}
