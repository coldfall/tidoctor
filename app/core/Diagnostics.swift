import Foundation

// Stable identifiers shared with the model and the SQLite usage log.
enum Diagnostic:String,CaseIterable,Codable {
    case system="system_status", disk="disk_summary", history="daily_metrics", startup="startup_items"

    case processes="process_list", memory="memory_pressure", io="disk_io", apps="app_inventory"
    case network="network_status", battery="battery_status", crashes="crash_logs"
    case security="security_status", directory="directory_inspect"
    case printers="printer_status", backup="backup_status", updates="update_status"
    case wifi="wifi_status", vpn="vpn_status"

    var title:String {
        switch self {
        case .system:return "实时系统指标"
        case .disk:return "磁盘目录统计"
        case .history:return "历史指标"
        case .startup:return "登录项与后台服务"
        case .processes:return "进程资源排行"
        case .memory:return "内存压力与交换空间"
        case .io:return "磁盘读写活动"
        case .network:return "网络连接状态"
        case .battery:return "电池状态"
        case .crashes:return "近期崩溃记录"
        case .security:return "系统安全状态"
        case .apps:return "已安装应用与时间线索"
        case .directory:return "指定目录只读检查"
        case .printers:return "打印机与队列"
        case .backup:return "Time Machine 备份状态"
        case .updates:return "系统更新状态"
        case .wifi:return "Wi-Fi 状态"
        case .vpn:return "VPN 状态"
        }
    }
}

struct DiagnosticResult {
    let summary:String
    var localDetails:String?
}

// Image identification needs metadata at most. A screenshot cannot authorize
// recursive filesystem inspection on its own.
enum DiagnosticToolPolicy {
    static func allowed(question:String, hasImages:Bool, available:Set<Diagnostic>) -> Set<Diagnostic> {
        guard hasImages else {return available}
        let q=question.precomposedStringWithCompatibilityMapping.lowercased()
        let identity=["是什么","是啥","什么东西","什么程序","什么应用","能删除","可以删除","能删","可以删","能卸载","可以卸载","删除吗","卸载吗"]
        let storage=["占用空间","空间占用","占多少空间","占了多少","目录大小","目录有多大","文件夹多大","文件夹有多大","磁盘空间","清理空间","残留数据","占了多大"]
        if identity.contains(where:q.contains) && !storage.contains(where:q.contains) {
            return available.intersection([.apps])
        }
        return storage.contains(where:q.contains) ? available : available.subtracting([.disk,.directory])
    }
}

protocol DiagnosticSource {
    var platform:String {get}
    var guidance:String {get}
    var capabilities:[Diagnostic:String] {get}
    func read(_ tool:Diagnostic) async throws -> DiagnosticResult
    func readDirectory(_ path:String) async throws -> DiagnosticResult
    func resolveDirectory(in question:String) -> String?
    func readDirectory(_ path:String, progress:@escaping @Sendable (ConsultationProgress) -> Void) async throws -> DiagnosticResult
    func read(_ tool:Diagnostic, progress:@escaping @Sendable (ConsultationProgress) -> Void) async throws -> DiagnosticResult
}

extension DiagnosticSource {
    func resolveDirectory(in question:String) -> String? { nil }
    func readDirectory(_ path:String, progress:@escaping @Sendable (ConsultationProgress) -> Void) async throws -> DiagnosticResult {
        try await readDirectory(path)
    }
    func read(_ tool:Diagnostic, progress:@escaping @Sendable (ConsultationProgress) -> Void) async throws -> DiagnosticResult {
        try await read(tool)
    }
    func readDirectory(_ path:String) async throws -> DiagnosticResult {
        DiagnosticResult(summary:"当前平台不支持指定目录检查。")
    }
}

// No arbitrary path or shell command can be represented by a validated tool.
struct ToolCall:Codable {
    let id:String
    let name:String
    let arguments:String
}

enum ChatMessage {
    case system(String)
    case user(String)
    case userImages(String,[Data])
    case assistant(String)
    case requests([ToolCall])
    case result(id:String,summary:String)
}

struct ModelResponse {
    let text:String
    var calls:[ToolCall]=[]
    var input=0
    var output=0
}

enum ConsultationProgress: Equatable {
    case checking(Diagnostic)
    case diskProgress(files:Int, bytes:Int64, seconds:Int)
    case composing
    case answer(String)
}

protocol ConsultationModel {
    var modelID:String {get}
    var displayName:String {get}
    var contextIdentifier:String {get}
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String]) async throws -> ModelResponse
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String], onText: @escaping @Sendable (String) async -> Void) async throws -> ModelResponse
}

extension ConsultationModel {
    var contextIdentifier:String {displayName}
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String], onText: @escaping @Sendable (String) async -> Void) async throws -> ModelResponse {
        let response = try await respond(to: messages, tools: tools)
        if response.calls.isEmpty, !response.text.isEmpty { await onText(response.text) }
        return response
    }
}

struct ConsultationAnswer {
    let modelID:String
    let text:String
    let input:Int
    let output:Int
    let tools:[Diagnostic]
    var localDetails:String?
    var evidence:String?
    var diagnosis:String?
    var tool:String? {tools.isEmpty ? nil:tools.map(\.rawValue).joined(separator:",")}
}
