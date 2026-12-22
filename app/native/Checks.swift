import Foundation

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

func verifyQwen() async {
    let test=Qwen.redact("token=abc sk-example user@example.org 10.0.0.1 /Users/example/folder")
    precondition(!test.contains("example") && !test.contains("abc") && !test.contains("10.0"))
    let start=Date()
    do {
        let reply=try await Qwen.consult("我的电脑有哪些地方可以清理空间？",route:.disk,status:"",
            fixture:"系统盘 200 GB，已用 170 GB，可用 30 GB。下载 12 GB，用户缓存 3 GB，用户日志 0 GB，Xcode 构建缓存 0 GB，其他及未归类 155 GB。")
        print(reply.tool ?? "no tool",reply.input,reply.output,Date().timeIntervalSince(start),reply.text)
        if reply.tool != "disk_summary" {exit(1)}
    } catch Qwen.Failure.http(let code) {print("HTTP",code);exit(1)}
    catch {print("Qwen test failed",type(of:error),(error as NSError).code);exit(1)}
}

@MainActor func verifyArchive() throws {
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
