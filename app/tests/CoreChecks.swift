import Foundation

private final class FakeSource:DiagnosticSource {
    let platform="Windows"
    let guidance="仅模拟测试"
    let capabilities:[Diagnostic:String]=[.startup:"登录启动统计",.system:"实时指标"]
    var reads=[Diagnostic]()
    func read(_ tool:Diagnostic) async throws -> DiagnosticResult {
        reads.append(tool)
        return DiagnosticResult(summary:"2 项",localDetails:"PRIVATE")
    }
}

private final class FakeModel:ConsultationModel {
    let modelID="test"
    let displayName="Test"
    let requests:[ToolCall]
    var rounds=0
    init(_ requests:[ToolCall]) {self.requests=requests}
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String]) async throws -> ModelResponse {
        guard case .system(let prompt)=messages.first else {preconditionFailure()}
        precondition(prompt.contains("Windows") && !prompt.contains("macOS"))
        for msg in messages {
            switch msg {
            case .user(let text),.assistant(let text),.result(_,let text):
                precondition(!text.contains("PRIVATE"))
            default:break
            }
        }
        rounds+=1
        if rounds==1 {
            precondition(Set(tools.keys)==[.startup,.system])
            return ModelResponse(text:"",calls:requests,input:4,output:1)
        }
        precondition(rounds==2 && tools.isEmpty)
        guard case .result("two","2 项")=messages.last else {preconditionFailure()}
        return ModelResponse(text:"发现两个启动项。您认识它们吗？\n【详细诊断】\n具体检查结果为2项。",input:6,output:2)
    }
}

@main struct CoreChecks {
    static func main() async throws {
        let plainStartup = Record(tool: .boot, title: "开机启动了什么？", result: "登录时会自动打开7个应用。")
        precondition(!plainStartup.suggestsLoginSettings)
        precondition(ComputerScope.requestsStartupExecution("不太用，可以帮我关掉吗", previous: [plainStartup]))
        precondition(!ComputerScope.requestsStartupExecution("我可以不让它开机启动吗", previous: [plainStartup]))
        precondition(!ComputerScope.requestsStartupExecution("别帮我关闭启动项", previous: [plainStartup]))
        precondition(!ComputerScope.requestsStartupExecution("帮我关掉吗", previous: []))
        let startupAdvice = Record(tool: .boot, title: "我可以不让它开机启动吗", result: "可以。请到系统设置 > 通用 > 登录项与扩展里查看相关开关。")
        precondition(startupAdvice.suggestsLoginSettings)
        let historicAdvice = Record(tool: .monitor, title: "怎么处理？", result: "可以关闭自启。", diagnosis: "打开系统设置，找到登录项。")
        precondition(historicAdvice.suggestsLoginSettings)
        let startup=ToolCall(id:"one",name:"startup_items",arguments:"{}")
        let system=ToolCall(id:"two",name:"system_status",arguments:"{}")
        let source=FakeSource()
        for calls in [[startup,ToolCall(id:"two",name:"disk_summary",arguments:"{}")],
                      [startup,ToolCall(id:"one",name:"system_status",arguments:"{}")],
                      [startup,ToolCall(id:"two",name:"startup_items",arguments:"{}")],
                      [ToolCall(id:"two",name:"system_status",arguments:#"{"path":"/"}"#)],
                      [ToolCall(id:"two",name:"unknown",arguments:"{}")]] {
            do {
                _=try await ConsultationEngine.consult("登录项",model:FakeModel(calls),source:source)
                preconditionFailure("invalid tool accepted")
            } catch ConsultationEngine.Failure.invalid {}
            precondition(source.reads.isEmpty)
        }
        let old=Record(tool:.boot,title:"开机启动了什么？",result:"已检查",provider:"Test",localDetails:"PRIVATE",evidence:"2 项")
        let local=Record(tool:.scan,title:"PRIVATE",result:"PRIVATE")
        let media=Record(tool:.scan,title:"PRIVATE",result:"PRIVATE",files:[.movie],provider:"Test")
        let turns=[local,media,old]
        precondition(ConsultationEngine.context(turns,provider:"Test").count==2)
        let model=FakeModel([startup,system])
        let answer=try await ConsultationEngine.consult(#"检查 C:\Users\PRIVATE\foo"#,turns:turns,model:model,source:source)
        precondition(source.reads==[.startup,.system] && answer.input==10 && answer.output==3)
        precondition(answer.localDetails=="PRIVATE" && answer.evidence?.contains("PRIVATE")==false)
        precondition(answer.tool=="startup_items,system_status")
        precondition(answer.text=="发现两个启动项。您认识它们吗？" && answer.diagnosis=="具体检查结果为2项。")
        let legacy=Data(#"{"id":"01234567-89AB-CDEF-0123-456789ABCDEF","date":0,"tool":"启动项目","title":"开机","result":"旧记录"}"#.utf8)
        let decoded=try JSONDecoder().decode(Record.self,from:legacy)
        precondition(decoded.files.isEmpty && decoded.tool == .boot && decoded.provider==nil && decoded.diagnosis==nil)
        print("Core OK: capability allowlist, batch validation, context, privacy, usage, legacy records")
    }
}
