import Foundation
import SQLite3

private struct SlowConsultationModel:ConsultationModel {
    let modelID="slow-test"
    let displayName="Test"
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String]) async throws ->ModelResponse {
        try? await Task.sleep(nanoseconds:2_000_000_000)
        return ModelResponse(text:"迟到的回答")
    }
}

@MainActor func verifyCloudTimeout() async {
    let state=StateModel()
    state.check("今天晚天气怎样")
    precondition(state.scanning==nil && state.thread.isEmpty && !state.notice.isEmpty)
    state.startCloud("电脑为什么卡？",route:.performance,testModel:SlowConsultationModel(),deadlineSeconds:0.1)
    for _ in 0..<30 {
        if state.scanning==nil {break}
        try? await Task.sleep(nanoseconds:50_000_000)
    }
    precondition(state.scanning==nil && state.thread.last?.result.contains("已自动结束")==true)
    try? await Task.sleep(nanoseconds:200_000_000)
    precondition(state.thread.last?.result.contains("已自动结束")==true)
    print("Verified local scope rejection and cloud deadline recovery")
}

@MainActor func verifyLocalHistory() {
    let fm=FileManager.default
    let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? fm.removeItem(at:dir)}
    let store=HistoryStore(url:dir.appendingPathComponent("Private/tidoctor.sqlite"))
    let first=StateModel()
    first.restore(store)
    first.check("我的电脑有哪些地方可以清理空间？")
    let again=StateModel()
    again.restore(store)
    precondition(again.records.count==1 && again.records[0].title=="磁盘空间清理建议")
    again.resume(again.records[0])
    again.check("内存够用吗？")
    let saved=try! store.load()
    precondition(saved.count==1 && saved[0].turns.count==2 && saved[0].id==first.records[0].id)
    again.clearRecords()
    let empty=try! store.load()
    precondition(empty.isEmpty && again.thread.isEmpty)
    let broken=Data("broken".utf8)
    let damaged=HistoryStore(url:dir.appendingPathComponent("damaged.sqlite"))
    try! broken.write(to:damaged.url)
    let degraded=StateModel()
    degraded.restore(damaged)
    degraded.check("电脑为什么卡？")
    let unchanged=try! Data(contentsOf:damaged.url)
    precondition(!degraded.historyError.isEmpty && unchanged==broken)

    let downloads=dir.appendingPathComponent("Downloads")
    try! fm.createDirectory(at:downloads,withIntermediateDirectories:true)
    let sample=downloads.appendingPathComponent("sample")
    try! Data(repeating:23,count:32768).write(to:sample)
    try! fm.linkItem(at:sample,to:downloads.appendingPathComponent("duplicate"))
    try! fm.createSymbolicLink(at:downloads.appendingPathComponent("outside"),withDestinationURL:dir)
    var info=stat()
    precondition(lstat(sample.path,&info)==0)
    let report=DiskReport.scan(home:dir)
    precondition(report.categories.first?.bytes==info.st_blocks*512 && !report.categories[0].incomplete)
    precondition(DiskReport.scan(home:dir,budget:0).summary.contains("结果不完整"))
    precondition(report.summary.contains("未归类") && !report.summary.contains(dir.path))
    print("Verified history, corrupted data, disk accounting, links and timeout")
}

@MainActor func verifyLiveScan() async {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:dir)}
    let store=HistoryStore(url:dir.appendingPathComponent("tidoctor.sqlite"))
    let state=StateModel()
    state.restore(store)
    state.check("哪些文件能清理？")
    precondition(state.scanning != nil)
    state.stopScan()
    precondition(state.thread.last!.result.contains("取消"))
    state.check("我的电脑有哪些地方可以清理空间？")
    state.fresh()
    state.check("内存够用吗？")
    for _ in 0..<450 {
        if state.scanning==nil {break}
        try? await Task.sleep(nanoseconds:100_000_000)
    }
    precondition(state.scanning==nil && state.thread.count==1 && state.thread[0].tool == .slow)
    let records=try! store.load()
    precondition(records.count==2 && records[1].turns.last!.result.contains("未归类"))
    print("Verified cancellation, live scan across conversations and archived result")
}

@MainActor func verifyPulse() async throws {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:dir)}
    let store=HistoryStore(url:dir.appendingPathComponent("tidoctor.sqlite"))
    let empty=try store.latestChecks().isEmpty
    precondition(empty)
    var probe=Probe()
    let reading=probe.sample()
    let security=await MacPulse.run(.security,reading:reading,history:[])
    precondition(security.status == .done && !security.summary.isEmpty && security.detail?.contains("FileVault") == true)
    try store.saveCheck(.security,security)
    let saved=try store.latestChecks()[.security]
    precondition(saved?.summary == security.summary && saved?.time == security.time)
    try store.saveCheck(.security,CheckOutcome.failed("命令超时",previous:saved))
    let kept=try store.latestChecks()[.security]
    precondition(kept?.summary == security.summary)
    let failed=CheckOutcome.failed("命令超时",previous:saved)
    precondition(failed.status == .failed && failed.previous == security.time && !failed.isDone)
    let notices=MacPulse.notices([.security:security],reading:Reading(time:Date(),cpu:95,ram:50,free:100_000_000_000,total:500_000_000_000))
    precondition(notices.contains{$0.check == .cpu && $0.text == "处理器当前占用 95%"} && !notices.contains{$0.check == .disk})
    let crash=CheckOutcome(status:.done,summary:"近 7 天用户诊断目录找到 11 份 IPS/Crash 报告",time:Date())
    let noCrash=CheckOutcome(status:.done,summary:"近 7 天用户诊断目录找到 0 份 IPS/Crash 报告",time:Date())
    let low=Reading(time:Date(),cpu:10,ram:20,free:100,total:500)
    precondition(MacPulse.notices([.crashes:crash],reading:low).contains{$0.text.contains("11 份")})
    precondition(MacPulse.notices([.crashes:noCrash],reading:low).isEmpty)
    let archive=MacPulse.archiveSummary([.security:security])
    precondition(archive.hasPrefix("系统安全（") && archive.components(separatedBy:"\n").count == 1)
    var draft=PulseReport(trigger:"手动",reading:reading)
    draft.checks[PulseCheck.security.rawValue]=security
    draft.notices=notices
    let report=PulseReport.compose(draft)
    try store.pulse(report)
    let count=try store.pulseCount()
    precondition(count == 1)
    for i in 0..<205 {try store.pulse(PulseReport(trigger:"旧记录 \(i)"))}
    let keptPulses=try store.pulseCount()
    precondition(keptPulses == 200)
    var legacy:OpaquePointer?
    let old=dir.appendingPathComponent("old.sqlite")
    precondition(sqlite3_open(old.path,&legacy)==SQLITE_OK)
    precondition(sqlite3_exec(legacy,"PRAGMA user_version=1; CREATE TABLE snapshots(kind TEXT, time REAL, payload TEXT, PRIMARY KEY(kind,time));",nil,nil,nil)==SQLITE_OK)
    sqlite3_close(legacy)
    let upgraded=HistoryStore(url:old)
    try upgraded.pulse(PulseReport(trigger:"手动"))
    try upgraded.saveCheck(.security,security)
    let migrated=try upgraded.pulseCount()
    let legacySections=try upgraded.latestChecks().count
    precondition(migrated==1 && legacySections==1)
    print("Verified real security check, archive fallback, notices, retention and schema upgrade")
}

@MainActor func verifyPulseLive() async {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:dir)}
    let store=HistoryStore(url:dir.appendingPathComponent("tidoctor.sqlite"))
    let state=StateModel()
    state.restore(store)
    var probe=Probe()
    _=probe.sample()
    try? await Task.sleep(nanoseconds:500_000_000)
    state.reading=probe.sample()
    state.pulse()
    precondition(state.pulseReport != nil && state.scanning != nil)
    for _ in 0..<120 {
        if (state.pulseReport?.checks.count ?? 0)>=1 {break}
        try? await Task.sleep(nanoseconds:500_000_000)
    }
    state.stopScan()
    for _ in 0..<120 {
        if state.pulseReport==nil {break}
        try? await Task.sleep(nanoseconds:500_000_000)
    }
    let partial=state.thread.last!
    precondition(state.pulseReport==nil && partial.result.contains("本次把脉已取消") && partial.diagnosis?.isEmpty == false)
    print("Cancel verified: "+partial.result.components(separatedBy:"\n")[0])
    state.pulse()
    for _ in 0..<400 {
        if state.pulseReport==nil {break}
        try? await Task.sleep(nanoseconds:1_000_000_000)
    }
    precondition(state.pulseReport==nil && state.scanning==nil)
    let last=state.thread.last!
    precondition(!last.result.contains("已取消") && last.diagnosis?.isEmpty == false)
    let checks=try! store.latestChecks()
    for check in PulseCheck.routine {
        let saved=checks[check]
        print(check.rawValue+": "+(saved.map{"saved · "+$0.summary} ?? "no saved snapshot")+(last.diagnosis?.contains(check.title+" · ") == true ? "" : " · MISSING IN REPORT"))
    }
    print(last.result)
    print(last.diagnosis ?? "")
    precondition(try! store.pulseCount()>=2)
    print("Verified live pulse with cancellation and archived checks")
}

private struct SampleDiagnostics:DiagnosticSource {
    let sample:String
    var platform:String {"macOS"}
    var guidance:String {MacDiagnostics(status:"",trend:nil).guidance}
    var capabilities:[Diagnostic:String] {MacDiagnostics(status:"",trend:nil).capabilities}
    func read(_ tool:Diagnostic) async throws -> DiagnosticResult {DiagnosticResult(summary:sample)}
}

func verifyQwen() async {
    let test=ConsultationEngine.redact("token=abc sk-example user@example.org 10.0.0.1 /Users/example/folder")
    precondition(!test.contains("example") && !test.contains("abc") && !test.contains("10.0"))
    let start=Date()
    do {
        let reply=try await ConsultationEngine.consult("我的电脑有哪些地方可以清理空间？",model:try Qwen(),
            source:SampleDiagnostics(sample:"系统盘 200 GB，已用 170 GB，可用 30 GB。下载 12 GB，用户缓存 3 GB，用户日志 0 GB，Xcode 构建缓存 0 GB，其他及未归类 155 GB。"))
        print(reply.tool ?? "no tool",reply.input,reply.output,Date().timeIntervalSince(start),reply.text)
        if reply.tool != "disk_summary" {exit(1)}
    } catch Qwen.Failure.http(let code) {print("HTTP",code);exit(1)}
    catch {print("Qwen test failed",type(of:error),(error as NSError).code);exit(1)}
}

@MainActor func verifyArchive() throws {
    let request=ToolCall(id:"x",name:"system_status",arguments:"{}")
    let message=Qwen.encode(.requests([request]))
    let bytes=try JSONSerialization.data(withJSONObject:["choices":[["message":message]]])
    let decoded=try Qwen.decode(bytes)
    precondition(decoded.calls.first?.name==request.name)
    let fm=FileManager.default
    let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? fm.removeItem(at:dir)}
    let old=dir.appendingPathComponent("old")
    let monitor=old.appendingPathComponent("Monitor")
    let history=old.appendingPathComponent("Consultations/history.json")
    try fm.createDirectory(at:monitor,withIntermediateDirectories:true)
    try fm.createDirectory(at:history.deletingLastPathComponent(),withIntermediateDirectories:true)
    let session=Record(tool:.disk,title:"查微信缓存",result:"只读检测成功",files:[])
    try JSONEncoder().encode([[session]]).write(to:history)
    let past=Reading(time:Date().addingTimeInterval(-40*86400),cpu:77,ram:67,free:300,total:500)
    let now=Reading(time:Date(),cpu:12,ram:nil,free:100,total:500)
    let lines=try [past,now].map{try HistoryStore.json($0)}.joined(separator:"\n")
    try Data(lines.utf8).write(to:monitor.appendingPathComponent("1.jsonl"))
    let event=MonitorEvent(time:Date(),text:"验证",warning:true)
    let events=monitor.appendingPathComponent("events.json")
    try Data("bad".utf8).write(to:events)
    let url=dir.appendingPathComponent("new/tidoctor.sqlite")
    let db=HistoryStore(url:url,legacy:old)
    do {_=try db.load();preconditionFailure()} catch {}
    try JSONEncoder().encode([event]).write(to:events)
    let loaded=try db.load()
    precondition(loaded.count==1 && loaded[0].id==session.id)
    let small=try db.matching("微信"),large=try db.matching("只读检测")
    precondition(small.count==1 && large==small)
    let current=try db.recent()
    precondition(current.0.count==1 && current.0[0].ram==nil && current.1.first?.id==event.id)
    try db.maintain()
    try db.maintain()
    let trend=try db.trend()
    precondition(trend.contains("77"))
    try db.snapshot("software","{}");try db.snapshot("software","{}")
    try db.note("保留工作资料")
    let before=try db.stats()
    precondition(before.contains("采样 1 条") && before.contains("快照 1 份"))
    let backup=dir.appendingPathComponent("backup.sqlite")
    try db.export(to:backup)
    try db.clearHistory()
    let reopened=HistoryStore(url:url,legacy:old)
    let after=try reopened.load()
    precondition(after.isEmpty && fm.fileExists(atPath:history.path))
    try db.erase()
    try db.importArchive(backup)
    let restored=try db.stats(),note=try db.note(),hits=try db.matching("微信缓存")
    precondition(before==restored && note=="保留工作资料" && hits==small)
    do {try db.importArchive(events);preconditionFailure()}catch {}
    let state=StateModel()
    state.restore(db)
    state.check("昨天CPU占用高吗？")
    precondition(state.thread.last?.result.contains("77")==true)
    try db.importArchive(backup)
    let intact=try db.stats()
    precondition(intact==before)
    print("Verified SQLite rollback, restart, Chinese FTS, retention, snapshots, export, erase and import")
}

import AppKit
import CoreServices

extension Delegate {
    func verifyForeground() {
        precondition(win.isVisible && NSApp.activationPolicy() == .regular && item.isVisible)
        precondition(Self.shouldOpenMain(arguments: [], event: nil))
        let loginEvent = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
                                                targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        precondition(Self.shouldOpenMain(arguments: [], event: loginEvent))
        loginEvent.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: AEKeyword(keyAEPropData))
        precondition(!Self.shouldOpenMain(arguments: [], event: loginEvent))
        let markedEvent = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
                                                 targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        markedEvent.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: AEKeyword(keyAELaunchedAsLogInItem))
        precondition(!Self.shouldOpenMain(arguments: [], event: markedEvent))
        precondition(!Self.shouldOpenMain(arguments: ["--background"], event: nil))
        precondition(Self.shouldOpenMain(arguments: ["--settings"], event: loginEvent))
        background()
        precondition(!win.isVisible && NSApp.activationPolicy() == .accessory)
        precondition(applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
        precondition(win.isVisible && NSApp.activationPolicy() == .regular)
        print("Verified foreground startup, login event classification and reopening")
        fflush(stdout)
        quitFromStatus()
    }

    func verifyBackground() {
        precondition(!win.isVisible && NSApp.activationPolicy() == .accessory && item.isVisible)
        let menuHeading = item.menu?.items.first?.view?.subviews.first as? NSTextField
        precondition(menuHeading?.stringValue == "\(L10n.text("钛医院")) · \(L10n.text("本机监控")) · \(AppVersion.display)")
        if let menuHeading { precondition(menuHeading.intrinsicContentSize.width <= menuHeading.frame.width) }
        openMain()
        precondition(win.isVisible && NSApp.activationPolicy() == .regular)
        let event=NSAppleEventDescriptor(eventClass:AEEventClass(kCoreEventClass),eventID:AEEventID(kAEQuitApplication),
                                         targetDescriptor:nil,returnID:AEReturnID(kAutoGenerateReturnID),transactionID:AETransactionID(kAnyTransactionID))
        precondition(!Self.systemQuit(event))
        for reason in [kAEReallyLogOut,kAERestart,kAEShutDown,kAEQuitAll] {
            event.setParam(NSAppleEventDescriptor(typeCode:OSType(reason)),forKeyword:AEKeyword(kAEQuitReason))
            precondition(Self.systemQuit(event))
        }
        s.question="保留这份草稿"
        NSApp.terminate(nil)
        precondition(!win.isVisible && NSApp.activationPolicy() == .accessory)
        DispatchQueue.main.asyncAfter(deadline:.now()+3.6) { [self] in
            precondition(item.isVisible && timer?.isValid==true && s.monitor.history.count>=2)
            let menu=item.menu!
            menu.performActionForItem(at:menu.indexOfItem(withTitle:L10n.text("打开钛医院")))
            precondition(win.isVisible && NSApp.activationPolicy() == .regular && s.question=="保留这份草稿")
            background()
            menu.performActionForItem(at:menu.indexOfItem(withTitle:L10n.text("设置")))
            precondition(win.isVisible && s.page==3)
            print("Verified background monitoring, draft, reopen, settings and system quit reasons")
            fflush(stdout)
            menu.performActionForItem(at:menu.indexOfItem(withTitle:L10n.text("退出钛医院")))
            preconditionFailure("Status menu did not terminate")
        }
    }
}

func verifyStartup() async {
    do {
        let actual=StartupReport.read()
        print(actual.summary)
        let invalid=ToolCall(id:"invalid",name:"startup_items",arguments:#"{"path":"/"}"#)
        do {_=try ConsultationEngine.validate([invalid],allowed:[.startup]);preconditionFailure()} catch {}
        let q="开机启动了什么？"
        let sample="传统登录项接口返回 3 项。个人代理配置 4 项，其中有 2 项已加载。传统接口不覆盖全部现代后台项目。不能证明本次开机实际运行过。"
        let first=try await ConsultationEngine.consult(q,model:try Qwen(),source:SampleDiagnostics(sample:sample))
        guard first.tool?.contains("startup_items")==true else {print("Missing startup tool",first.text);exit(1)}
        let saved=Record(tool:.boot,title:q,result:first.text,provider:Qwen.label,localDetails:"private-fixture-name",evidence:first.evidence)
        let turns=try JSONDecoder().decode([Record].self,from:JSONEncoder().encode([saved]))
        let context=try JSONSerialization.data(withJSONObject:ConsultationEngine.context(turns,provider:Qwen.label).map(Qwen.encode))
        precondition(!String(decoding:context,as:UTF8.self).contains("private-fixture-name"))
        let follow="为啥不能读取登录项？"
        let second=try await ConsultationEngine.consult(follow,turns:turns,model:try Qwen(),source:SampleDiagnostics(sample:sample))
        print(first.tool ?? "none",first.input+first.output,first.text)
        print(second.tool ?? "none",second.input+second.output,second.text)
        precondition(first.text != second.text && !second.text.contains("当时只读检查摘要"))
    } catch Qwen.Failure.http(let code) {print("HTTP",code);exit(1)}
    catch {print("Startup check failed",type(of:error),(error as NSError).code);exit(1)}
}

func verifyHealth() async throws {
    let parsed=MacHealth.parseProcesses(" 123 120.0 10240 /Applications/Test App.app/Contents/MacOS/Test App\n456 3.2 20480 /Users/private/bin/worker\ninvalid")
    precondition(parsed.count==2 && parsed[0].name=="Test App" && parsed[1].name=="worker")
    let source=MacDiagnostics(status:"CPU 85%，内存 82%",trend:nil)
    for tool in [Diagnostic.processes,.memory,.io,.network,.battery,.crashes] {
        let result=try await source.read(tool)
        precondition(!result.summary.isEmpty)
        print(tool.rawValue, ":",result.summary.split(separator:"\n").first ?? "")
    }
    print("Verified six read-only tool entry points")
}

struct FlowTestModel:ConsultationModel {
    let modelID="test"
    let displayName="test"
    func respond(to messages:[ChatMessage],tools:[Diagnostic:String]) async throws -> ModelResponse {
        if !tools.isEmpty {
            precondition(tools[.startup]?.contains("## 何时调用") == true)
            return ModelResponse(text:"", calls:[ToolCall(id:"startup", name:Diagnostic.startup.rawValue, arguments:"{}")])
        }
        guard case .result("startup", _) = messages.last else { preconditionFailure("Missing startup skill result") }
        return ModelResponse(text:"测试完成。\n【详细诊断】\n模拟结果。")
    }
}

func verifyUninstallIntent() {
    let previous=[Record(tool:.monitor,title:"我刚安装了一个应用，帮我找到它",result:"最可能是 Noah for Tinkerers")]
    for query in ["对，帮我把 Noah 卸载掉", "帮我卸载 QoderCN", "卸载刚才那个", "Please uninstall ExampleApp"] {
        precondition(IntentPlan.resolve(query, previous:previous) == .uninstallRequest, query)
    }
    for query in ["Noah 可以卸载吗", "帮我看看卸载 Noah 有什么风险", "先不要卸载 Noah"] {
        precondition(IntentPlan.resolve(query, previous:previous) == .uninstallRiskQuestion, query)
    }
    let names=["Noah for Tinkerers","QoderCN","ExampleApp"]
    precondition(AppUninstallSkill.matchingNames("帮我把 Noah 卸载掉",previous:previous,names:names) == ["Noah for Tinkerers"])
    precondition(AppUninstallSkill.matchingNames("帮我卸载 QoderCN",previous:previous,names:names) == ["QoderCN"])
    precondition(AppUninstallSkill.matchingNames("卸载刚才那个",previous:previous,names:names) == ["Noah for Tinkerers"])
    precondition(AppUninstallSkill.matchingNames("帮我卸载未知应用",previous:previous,names:names).isEmpty)
}

func verifySkills() throws {
    verifyUninstallIntent()
    let dnsFailure=NetworkAssessment(localRoute:true,dns:[.failed,.failed],https:[.failed,.failed])
    precondition(RepairWorkflow.eligible(.refreshDNS,assessment:dnsFailure))
    precondition(!RepairWorkflow.eligible(.refreshDNS,assessment:NetworkAssessment(localRoute:false,dns:[.failed,.failed],https:[])))
    precondition(!RepairWorkflow.eligible(.refreshDNS,assessment:NetworkAssessment(localRoute:true,dns:[.failed,.unknown],https:[])))
    precondition(!RepairWorkflow.eligible(.refreshDNS,assessment:NetworkAssessment(localRoute:true,dns:[.failed,.failed],https:[.passed])))
    let recipe=DiagnosticRecipe(id:"performance",version:1,name:"电脑卡顿",englishName:"Computer slow",
        summary:"检查性能",englishSummary:"Check performance",keywords:["电脑卡","卡顿"],
        tools:[.system,.processes,.memory],guidance:"检查指标并说明限制")
    precondition(recipe.valid)
    let battery=DiagnosticRecipe(id:"battery",version:1,name:"电池健康",englishName:"Battery health",
        summary:"检查电池",englishSummary:"Check battery",keywords:["电池"],tools:[.battery],guidance:"检查电池状态")
    let available=Set(Diagnostic.allCases)
    precondition(DiagnosticRecipe.scope(available,recipe:battery,hasNamedDirectory:true) == [.battery])
    precondition(DiagnosticRecipe.scope(available,recipe:nil) == available)
    let diskCall=ToolCall(id:"wrong",name:Diagnostic.disk.rawValue,arguments:"{}")
    do {
        _=try ConsultationEngine.validate([diskCall],allowed:DiagnosticRecipe.scope(available,recipe:battery))
        preconditionFailure("Out-of-scope tool accepted")
    } catch {}

    precondition(DiagnosticRecipe.match("电脑卡顿了",in:[recipe])?.id == recipe.id)
    precondition(DiagnosticRecipe.command("/performance 电脑很卡",in:[recipe])?.recipe?.id == recipe.id)
    precondition(DiagnosticRecipe.command("/performance 电脑很卡",in:[recipe])?.question == "电脑很卡")
    precondition(DiagnosticRecipe.command("/missing",in:[recipe])?.recipe == nil)
    precondition(DiagnosticRecipe.command("普通问题",in:[recipe]) == nil)
    let encoded=try JSONEncoder().encode(recipe)
    let decoded=try RecipeStore.decode(encoded)
    precondition(decoded == recipe)
    let reference=RecipeReference(recipe)
    let record=Record(tool:.slow,title:"检查一下",result:"完成",recipe:reference,recipeExecuted:true)
    let restored=try JSONDecoder().decode(Record.self,from:JSONEncoder().encode(record))
    precondition(restored.recipe == reference && restored.recipeExecuted == true)
    let legacy=Data(#"{"id":"00000000-0000-0000-0000-000000000001","date":0,"tool":"卡顿排查","title":"检查一下","result":"完成","files":[]}"#.utf8)
    let old=try JSONDecoder().decode(Record.self,from:legacy)
    precondition(old.recipe == nil && old.recipeExecuted == nil)

    let invalidRecipe=DiagnosticRecipe(id:"../bad",version:1,name:"测试",englishName:"Test",
        summary:"测试",englishSummary:"Test",keywords:["测试"],tools:[.directory],guidance:"测试")
    precondition(!invalidRecipe.valid)
    let capabilities = SkillLibrary.officialCapabilities()
    precondition(Set(capabilities.keys) == Set(Diagnostic.allCases))
    precondition(capabilities[.startup]?.contains("## 何时调用") == true)
    precondition(capabilities[.security]?.contains("## 权限") == true)
    let security=SecurityReport.parse(firewall:"Firewall is enabled. (State = 1)",fileVault:"FileVault is Off.",
        integrity:"System Integrity Protection status: enabled.",gatekeeper:"assessments enabled")
    precondition(security.firewall == .enabled && security.fileVault == .disabled &&
                 security.integrity == .enabled && security.gatekeeper == .enabled)
    let unknown=SecurityReport.parse(firewall:"",fileVault:"Encryption in progress",
        integrity:"System Integrity Protection status: enabled (Custom Configuration)",gatekeeper:"unavailable")
    precondition(unknown.firewall == .unknown && unknown.fileVault == .partial &&
                 unknown.integrity == .partial && unknown.gatekeeper == .unknown)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let plan = SkillPlan(name: "性能检查", description: "查看系统性能", mode: .safe, tools: [.system, .processes], actions: nil)
    try SkillLibrary.save(plan, directory: directory)
    let saved = SkillLibrary.load(directory, official: false)
    precondition(saved.count == 1 && saved[0].plan == plan && !saved[0].official)
    let invalid = SkillPlan(name: "重复工具", description: "测试", mode: .safe, tools: [.system, .system], actions: nil)
    do {
        try SkillLibrary.save(invalid, directory: directory)
        preconditionFailure("Invalid skill accepted")
    } catch {}
    precondition(SkillLibrary.load(directory, official: false).count == 1)
    let arbitrary = Data(#"{"name":"脚本","description":"运行","tools":["shell"]}"#.utf8)
    precondition((try? JSONDecoder().decode(SkillPlan.self, from: arbitrary)) == nil)
    print("Skills OK: official tools, security status parsing, local save and load, invalid and arbitrary tools rejected")
}

@MainActor func verifyStartupExecution() async {
    precondition(ComputerScope.requestsOwnLoginRegistration("帮我把 钛医院 设置为启动自动运行"))
    precondition(ComputerScope.requestsOwnLoginRegistration("开启钛医院登录时自动启动"))
    precondition(!ComputerScope.requestsOwnLoginRegistration("钛医院怎么设置开机启动"))
    precondition(!ComputerScope.requestsOwnLoginRegistration("帮我关闭钛医院开机启动"))
    precondition(!ComputerScope.requestsOwnLoginRegistration("帮我开启微信开机启动"))
    let registrationState=StateModel()
    registrationState.registerOwnLogin(for:UUID()) // Must reject an unapproved request.
    precondition(!registrationState.execute && !registrationState.executionInProgress)
    print("Testing startup execution proposal"); fflush(stdout)
    let state = StateModel()
    print("State ready"); fflush(stdout)
    let target = StartupTarget(id: 17, name: "ApifoxAppAgent")
    let other = StartupTarget(id: 19, name: "AnotherApp")
    state.executeStartup(target, for: UUID()) { _ in
        preconditionFailure("Execution without a proposal")
    }
    precondition(!state.execute && !state.executionInProgress)
    print("Unauthorized operation rejected"); fflush(stdout)
    state.tool = .boot
    state.record("开机启动了什么？", "发现登录项。")
    state.record("ApifoxAppAgent 是什么？", "用于应用联动。")
    print("Prior conversation ready"); fflush(stdout)
    state.check("不太用，可以帮我关掉吗")
    print("Proposal generated"); fflush(stdout)
    guard let offer = state.thread.last, offer.startupExecutionOffered == true else {
        print("Missing startup execution proposal"); exit(1)
    }
    print("Offer confirmed locally"); fflush(stdout)
    precondition(!state.execute && !state.executionInProgress && state.scanning == nil)
    var questions = [String]()
    for record in state.thread { questions.append(record.title) }
    print("Questions ready"); fflush(stdout)
    let suggested = StartupExecution.suggestedTarget([target, other], questions: questions)
    print("Suggested item ready"); fflush(stdout)
    precondition(suggested?.id == target.id && suggested?.name == target.name)
    let ambiguous = StartupExecution.suggestedTarget([target, other], questions: ["帮我关闭启动项"])
    precondition(ambiguous == nil)
    print("Target selection verified"); fflush(stdout)
    state.executeStartup(target, for: offer.id) { approved in
        precondition(approved == target)
        return StartupExecutionResult(message: "已关闭「ApifoxAppAgent」的登录启动，并复查确认。")
    }
    precondition(state.execute && state.executionInProgress && state.scanning != nil)
    print("Testing confirmed execution and automatic mode restoration"); fflush(stdout)
    for _ in 0..<100 {
        if !state.executionInProgress { break }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    precondition(!state.execute && !state.executionInProgress && state.scanning == nil)
    precondition(state.thread.last?.result.contains("已恢复安全模式") == true)
    state.check("帮我关闭开机启动项")
    guard let failedOffer = state.thread.last, failedOffer.startupExecutionOffered == true else { preconditionFailure() }
    state.executeStartup(other, for: failedOffer.id) { _ in
        StartupExecutionResult(message: "未能关闭登录启动。")
    }
    for _ in 0..<100 {
        if !state.executionInProgress { break }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    precondition(!state.execute && !state.executionInProgress && state.scanning == nil)
    precondition(state.thread.last?.result.contains("未能关闭") == true)
    print("Testing actual read-only login-item list"); fflush(stdout)
    let actual = StartupExecution.targets()
    print("Verified confirmation gate, target selection, success, failure, automatic safe mode, and read-only login list (\(actual?.count ?? 0) items)")
}

func verifyQwenStreaming() throws {
    var text = QwenStream()
    let first = try text.consume(#"data: {"choices":[{"index":0,"delta":{"content":"您好"},"finish_reason":null}]}"#)
    precondition(first && text.text == "您好")
    let second = try text.consume(#"data: {"choices":[{"index":0,"delta":{"content":"，已完成检查。"},"finish_reason":null}]}"#)
    precondition(second && text.text == "您好，已完成检查。")
    _ = try text.consume(#"data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}"#)
    _ = try text.consume(#"data: {"choices":[],"usage":{"prompt_tokens":18,"completion_tokens":7}}"#)
    _ = try text.consume("data: [DONE]")
    let answer = try text.response()
    precondition(answer.text == "您好，已完成检查。" && answer.input == 18 && answer.output == 7)

    var tools = QwenStream()
    _ = try tools.consume(#"data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_a","type":"function","function":{"name":"startup_items","arguments":"{"}}]},"finish_reason":null}]}"#)
    _ = try tools.consume(#"data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"}"}},{"index":1,"id":"call_b","type":"function","function":{"name":"system_status","arguments":"{}"}}]},"finish_reason":null}]}"#)
    _ = try tools.consume(#"data: {"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}"#)
    precondition((try? tools.response()) == nil)
    _ = try tools.consume("data: [DONE]")
    let toolAnswer = try tools.response()
    let validated = try ConsultationEngine.validate(toolAnswer.calls, allowed: [.startup, .system])
    precondition(validated.count == 2 && validated[0].1 == .startup && validated[1].1 == .system)
    precondition(ConsultationEngine.streamingBrief("已检查\n【详细诊") == "已检查")
    precondition(ConsultationEngine.streamingBrief("已检查\n【详细诊断】后台数据") == "已检查")
    precondition(ConsultationEngine.streamingBrief("已检查当时只读") == "已检查")
    print("Verified streamed text, fragmented tool calls, usage, incomplete stream rejection, and live-detail separation")
}
