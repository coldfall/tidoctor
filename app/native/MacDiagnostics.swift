import Foundation

struct MacDiagnostics:DiagnosticSource {
    let status:String
    let trend:String?
    var archive:String?=nil
    let platform="macOS"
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
        case .network:return MacHealth.network()
        case .battery:return MacHealth.battery()
        case .crashes:return MacHealth.crashes()
        case .security:return DiagnosticResult(summary:SecurityReport.read().summary)
        case .system:return DiagnosticResult(summary:status)
        case .history:return DiagnosticResult(summary:trend.flatMap{$0.isEmpty ? nil:$0} ?? "没有可用的历史采样汇总")
        case .disk:
            let report=DiskReport.scan()
            return DiagnosticResult(summary:report.summary.components(separatedBy:"\n\n")[0]+"\nAPFS 共享块可能重复，不能估算释放量。")
        }
    }
}
