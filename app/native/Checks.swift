import Foundation

@MainActor func verifyLocalHistory() {
    let fm=FileManager.default
    let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? fm.removeItem(at:dir)}
    let store=HistoryStore(url:dir.appendingPathComponent("Private/history.json"))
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
    try! broken.write(to:store.url)
    let degraded=StateModel()
    degraded.restore(store)
    degraded.check("电脑为什么卡？")
    let unchanged=try! Data(contentsOf:store.url)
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
    let store=HistoryStore(url:dir.appendingPathComponent("history.json"))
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
