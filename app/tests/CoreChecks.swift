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
        precondition(rounds==2 && Set(tools.keys)==[.startup,.system])
        guard case .result("two","2 项")=messages.last else {preconditionFailure()}
        return ModelResponse(text:"发现两个启动项。您认识它们吗？\n【详细诊断】\n具体检查结果为2项。",input:6,output:2)
    }
}

@main struct CoreChecks {
    static func main() async throws {
        let printerReport=PrinterStatusParser.parse("""
        打印机HP_Test现在正在打印HP_Test-55，启用时间始于Tue Dec 29
            正在查找打印机。
            描述：HP Laser
            警报：offline-report connecting-to-device
        打印机Fax已停用，时间始于Tue Dec 29
            描述：Fax
            警报：paused
        """)
        precondition(printerReport.count==2)
        precondition(printerReport[0].state == .offline && printerReport[0].reasons.contains("connecting-to-device"))
        precondition(printerReport[1].state == .paused)
        let idlePrinter=PrinterStatusParser.parse("printer Office is idle. enabled since today\n    Alerts: none")
        precondition(idlePrinter.first?.state == .idle)
        let jobs=PrintQueueParser.jobs("Office-12 alice 1024 Tue\nOffice-13 bob 512 Tue\n--bad-14 alice 1 Tue",owner:"alice")
        precondition(jobs.count==1 && jobs[0].id=="Office-12" && jobs[0].owner=="alice")
        precondition(ComputerScope.route("今天晚天气怎样",attached:false,previous:nil,cloud:true) == .denied)
        precondition(ComputerScope.route("明天会下雨吗",attached:false,previous:.scan,cloud:true) == .denied)
        precondition(ComputerScope.route("介绍一下足球比赛",attached:false,previous:nil,cloud:true) == .denied)
        precondition(ComputerScope.route("电脑为什么卡？",attached:false,previous:nil,cloud:true) == .performance)
        precondition(ComputerScope.route("天气热时电脑发热严重",attached:false,previous:nil,cloud:true) == .performance)
        precondition(ComputerScope.route("我的防火墙开了吗？",attached:false,previous:nil,cloud:true) == .support)
        precondition(ComputerScope.route("怎么办",attached:false,previous:.slow,cloud:true) == .performance)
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
        let oldUsage=Record(tool:.slow,title:"进程排行",result:"已完成",diagnosis:"分析结果。\n\n进程资源排行 · 用量 4740 Token")
        precondition(oldUsage.displayDiagnosis=="分析结果。\n\n进程资源排行")
        precondition(oldUsage.diagnosis?.contains("4740 Token")==true)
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
        let epoch=Date(timeIntervalSince1970:0)
        var pulse=PulseReport(trigger:"首次启动",reading:Reading(time:epoch,cpu:12,ram:50,free:100,total:500))
        let clean=PulseReport.compose(pulse,now:epoch)
        precondition(clean.notices.isEmpty && clean.summary.contains("CPU 12%") && clean.summary.contains("未见需要特别留意") && clean.details.contains("硬件配置 · 未检查"))
        pulse=PulseReport.compose(pulse,now:epoch)
        pulse.checks[PulseCheck.cpu.rawValue]=CheckOutcome(status:.done,summary:"当前占用 5%",detail:"细节",time:epoch)
        pulse.notices=[PulseNotice(check:.cpu,text:"处理器当前占用 95%")]
        let progress=PulseReport.progress(pulse,current:.memory,now:pulse.time.addingTimeInterval(5))
        precondition(progress.contains("已完成 1/13 项") && progress.contains("已用时 5 秒") && progress.contains("✓ 处理器负载检查完成，当前占用 5%"))
        precondition(progress.contains("⟳ 正在检查内存使用……") && progress.contains("○ 等待检查磁盘状态"))
        pulse.checks[PulseCheck.memory.rawValue]=CheckOutcome(status:.failed,summary:"未能读取",detail:"上次成功结果：\n旧细节",failure:"命令超时",previous:epoch,time:epoch)
        pulse.cancelled=true
        let cancelled=PulseReport.compose(pulse,now:epoch.addingTimeInterval(72))
        precondition(cancelled.summary.contains("本次把脉已取消，已完成 1 项检查") && cancelled.summary.contains("有 1 项未能读取") && cancelled.summary.contains("发现 1 项需要留意") && cancelled.summary.contains("• 处理器当前占用 95%"))
        precondition(cancelled.details.contains("内存使用 · ") && cancelled.details.contains("本次未能读取（命令超时）") && cancelled.details.contains("沿用") && cancelled.details.contains("旧细节"))
        let roundTrip=try JSONDecoder().decode(PulseReport.self,from:JSONEncoder().encode(cancelled))==cancelled
        precondition(roundTrip)
        precondition(memoryCapacity(34_359_738_368)=="32 GB")
        precondition(memoryCapacity(17_179_869_184)=="16 GB")
        precondition(capacity(1_000_000_000)=="1.0 GB")
        precondition(SkillPrompts.batches(available:[]).isEmpty)
        let allowedPrompts:Set<Diagnostic>=[.security,.battery]
        let limited=SkillPrompts.batches(available:allowedPrompts)
        precondition(limited.count==1)
        precondition(Set(limited[0]).count==2)
        for question in limited[0] {
            let diagnostic=SkillPrompts.diagnostic(for:question)!
            precondition(allowedPrompts.contains(diagnostic))
        }
        let allDiagnostics=Set(Diagnostic.allCases)
        let allPrompts=SkillPrompts.batches(available:allDiagnostics)
        var covered=Set<Diagnostic>()
        for batch in allPrompts {
            precondition(Set(batch).count==batch.count)
            for question in batch {
                if let diagnostic=SkillPrompts.diagnostic(for:question) {covered.insert(diagnostic)}
            }
        }
        precondition(covered==allDiagnostics.subtracting([.directory]))
        print("Core OK: capability allowlist, batch validation, context, privacy, usage, legacy records, pulse report")
    }
}
