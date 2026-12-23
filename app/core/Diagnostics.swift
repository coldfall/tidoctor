import Foundation

// Stable identifiers shared with the model and the SQLite usage log.
enum Diagnostic:String,CaseIterable,Codable {
    case system="system_status", disk="disk_summary", history="daily_metrics", startup="startup_items"

    case processes="process_list", memory="memory_pressure", io="disk_io"
    case network="network_status", battery="battery_status", crashes="crash_logs"
    case security="security_status"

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
        }
    }
}

struct DiagnosticResult {
    let summary:String
    var localDetails:String?
}

protocol DiagnosticSource {
    var platform:String {get}
    var guidance:String {get}
    var capabilities:[Diagnostic:String] {get}
    func read(_ tool:Diagnostic) async throws -> DiagnosticResult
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
    case composing
    case answer(String)
}

protocol ConsultationModel {
    var modelID:String {get}
    var displayName:String {get}
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String]) async throws -> ModelResponse
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String], onText: @escaping @Sendable (String) async -> Void) async throws -> ModelResponse
}

extension ConsultationModel {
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
