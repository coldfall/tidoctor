import Foundation

private final class DirectorySource: DiagnosticSource {
    let platform="macOS"
    let guidance=""
    let capabilities:[Diagnostic:String]=[.disk:"全机",.directory:"指定目录"]
    var paths=[String]()
    var globalReads=0
    func resolveDirectory(in question:String)->String? {question.contains("Products") ? "/Users/test/Desktop/Products" : nil}
    func read(_ tool:Diagnostic) async throws -> DiagnosticResult {
        globalReads += 1
        return DiagnosticResult(summary:"全机")
    }
    func readDirectory(_ path:String) async throws -> DiagnosticResult {
        paths.append(path)
        return DiagnosticResult(summary:"目录统计")
    }
}
private final class DirectoryModel: ConsultationModel {
    let modelID="test"
    let displayName="Test"
    var round=0
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String]) async throws -> ModelResponse {
        round += 1
        if round==1 {return ModelResponse(text:"",calls:[ToolCall(id:"disk",name:"disk_summary",arguments:"{}")])}
        return ModelResponse(text:"已统计")
    }
}
@main struct DirectoryRoutingChecks {
    static func main() async throws {
        let source=DirectorySource()
        let reply=try await ConsultationEngine.consult("帮我看一下 Products 目录的空间占用",model:DirectoryModel(),source:source)
        precondition(source.globalReads==0 && source.paths==["/Users/test/Desktop/Products"])
        precondition(reply.tools==[.directory])
        let global=DirectorySource()
        _=try await ConsultationEngine.consult("磁盘空间怎么样",model:DirectoryModel(),source:global)
        precondition(global.globalReads==1 && global.paths.isEmpty)
        print("Verified targeted directory and global disk routing")
    }
}
