import Foundation

private final class ImageSource:DiagnosticSource {
    let platform="macOS"
    let guidance=""
    let capabilities:[Diagnostic:String]=[.apps:"应用信息",.disk:"全盘",.directory:"目录"]
    var reads=[Diagnostic]()
    func read(_ tool:Diagnostic) async throws -> DiagnosticResult {
        reads.append(tool)
        return DiagnosticResult(summary:"应用信息")
    }
    func readDirectory(_ path:String) async throws -> DiagnosticResult {
        reads.append(.directory)
        return DiagnosticResult(summary:"目录")
    }
}
private final class ImageModel:ConsultationModel {
    let modelID="test"
    let displayName="Test"
    var round=0
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String]) async throws -> ModelResponse {
        round += 1
        if round==1 {
            precondition(Set(tools.keys)==[.apps])
            return ModelResponse(text:"",calls:[ToolCall(id:"a",name:"app_inventory",arguments:"{}")])
        }
        if round==2 {
            return ModelResponse(text:"",calls:[ToolCall(id:"b",name:"directory_inspect",arguments:#"{"path":"/Users/test/Library"}"#)])
        }
        guard case .result("b",let message)=messages.last else {preconditionFailure()}
        precondition(message.contains("未授权"))
        return ModelResponse(text:"截图中是应用图标，来源尚未确认。")
    }
}
@main struct ImageToolPolicyChecks {
    static func main() async throws {
        let available:Set<Diagnostic>=[.apps,.disk,.directory,.system]
        precondition(DiagnosticToolPolicy.allowed(question:"像这种东西是啥？能删除吗",hasImages:true,available:available)==[.apps])
        precondition(DiagnosticToolPolicy.allowed(question:"帮我看这个文件夹占用空间",hasImages:true,available:available).contains(.directory))
        precondition(DiagnosticToolPolicy.allowed(question:"磁盘空间怎么样",hasImages:false,available:available)==available)
        let source=ImageSource()
        let answer=try await ConsultationEngine.consult("像这种东西是啥？能删除吗",images:[Data([1])],model:ImageModel(),source:source)
        precondition(source.reads==[.apps] && answer.tools==[.apps])
        print("Verified image identification blocks recursive scans")
    }
}
