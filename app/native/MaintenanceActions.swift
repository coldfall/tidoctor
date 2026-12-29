import AppKit
import SwiftUI

enum MaintenanceArea:String,Identifiable {
    case printers, updates, processes
    var id:String {rawValue}
    var title:String {
        switch self {
        case .printers:return "打印维护"
        case .updates:return "系统更新排查"
        case .processes:return "进程处理"
        }
    }
    static func forRecipe(_ id:String?)->Self? {
        switch id {
        case "printers":return .printers
        case "updates":return .updates
        case "processes","performance","memory":return .processes
        default:return nil
        }
    }
}

struct RunningTarget:Identifiable,Equatable {
    let id:Int32
    let name:String
    let bundlePath:String
    let launched:Date
    let cpu:Double
}

enum MaintenanceAction {
    case cancelJob(PrintJob)
    case restartPrinting
    case quitApp(RunningTarget)
    var title:String {
        switch self {
        case .cancelJob(let job):return "取消打印任务 "+job.id
        case .restartPrinting:return "重启打印服务"
        case .quitApp(let app):return "退出 "+app.name
        }
    }
    var warning:String {
        switch self {
        case .cancelJob:return "此任务将从打印队列取消。需要打印时请重新提交文档。"
        case .restartPrinting:return "此操作会重启系统打印服务，可能影响所有打印机，并可能需要管理员授权。仅在队列为空时执行。"
        case .quitApp:return "将请求应用正常退出。应用可能提示保存未保存的内容。不会强制终止。"
        }
    }
}

enum MaintenanceActions {
    // Require a successful query before interpreting an empty queue.
    private static func query(_ path:String,_ args:[String])->String? {
        let process=Process(),pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:path);process.arguments=args
        process.standardOutput=pipe;process.standardError=FileHandle.nullDevice
        do {try process.run()} catch {return nil}
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+10) {
            if process.isRunning {process.terminate()}
        }
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus==0 else{return nil}
        return String(decoding:data,as:UTF8.self)
    }
    static func parseJobs(_ output:String,owner:String)->[PrintJob] {
        PrintQueueParser.jobs(output,owner:owner)
    }
    static func jobs()->[PrintJob]? {
        guard let output=query("/usr/bin/lpstat",["-o"]) else{return nil}
        return parseJobs(output,owner:NSUserName())
    }
    static func queueEmpty()->Bool {
        guard let output=query("/usr/bin/lpstat",["-o"]) else{return false}
        return output.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    private static func uid(_ pid:Int32)->UInt32? {
        guard let value=MacPulse.command("/bin/ps",["-p",String(pid),"-o","uid="],timeout:3) else{return nil}
        return UInt32(value.trimmingCharacters(in:.whitespacesAndNewlines))
    }
    @MainActor static func apps()->[RunningTarget] {
        let ps=MacPulse.command("/bin/ps",["-axo","pid=,uid=,pcpu="],timeout:5) ?? ""
        var cpu=[Int32:Double]()
        for row in ps.split(separator:"\n") {
            let fields=row.split(whereSeparator:{$0.isWhitespace})
            if fields.count==3,let pid=Int32(fields[0]),UInt32(fields[1])==getuid(),let value=Double(fields[2]),value.isFinite {cpu[pid]=value}
        }
        return NSWorkspace.shared.runningApplications.compactMap { app in
            let pid=app.processIdentifier
            guard app.activationPolicy == .regular,!app.isTerminated,pid != ProcessInfo.processInfo.processIdentifier,
                  let name=app.localizedName,let url=app.bundleURL,let launched=app.launchDate,
                  !url.path.hasPrefix("/System/"),!url.path.hasPrefix("/usr/"),
                  cpu[pid] != nil else{return nil}
            return RunningTarget(id:pid,name:name,bundlePath:url.standardizedFileURL.path,launched:launched,cpu:cpu[pid] ?? 0)
        }.sorted{$0.cpu>$1.cpu}
    }
    private static func run(_ path:String,_ args:[String])->Bool {
        let process=Process()
        process.executableURL=URL(fileURLWithPath:path);process.arguments=args
        process.standardOutput=FileHandle.nullDevice;process.standardError=FileHandle.nullDevice
        do {try process.run();process.waitUntilExit();return process.terminationStatus==0}
        catch {return false}
    }
    @MainActor static func perform(_ action:MaintenanceAction) async ->String {
        switch action {
        case .cancelJob(let job):
            let valid=await Task.detached {jobs()?.contains(job)==true}.value
            guard valid else{return "任务已变化或无法核对，未取消。请重新检查队列。"}
            let success=await Task.detached {run("/usr/bin/cancel",[job.id])}.value
            let remains=await Task.detached {jobs()?.contains(job)}.value
            guard success else{return "取消请求失败。请检查系统打印队列。"}
            return remains == false ? "已提交取消请求，复查时原任务已不在当前用户队列。" : "已提交取消请求，尚未确认任务是否移除。"
        case .restartPrinting:
            guard await Task.detached(operation:{queueEmpty()}).value else{return "队列非空或无法确认，未重启打印服务。"}
            let success=await Task.detached {
                run("/usr/bin/osascript",["-e","do shell script \"jobs=$(/usr/bin/lpstat -o) && [ -z \\\"$jobs\\\" ] && /bin/launchctl kickstart -k system/org.cups.cupsd\" with administrator privileges"])
            }.value
            guard success else{return "打印服务未能重启，可能取消了授权或系统不允许此操作。"}
            let report=await Task.detached {MacMaintenance.printers().summary}.value
            return "已请求重启打印服务。复查结果\n"+report
        case .quitApp(let target):
            guard let current=NSRunningApplication(processIdentifier:target.id),!current.isTerminated,
                  current.bundleURL?.standardizedFileURL.path==target.bundlePath,current.launchDate==target.launched,
                  uid(target.id)==getuid(),current.activationPolicy == .regular else {
                return "应用身份或状态已变化，未发送退出请求。"
            }
            guard current.terminate() else{return "应用未接受退出请求。未强制终止。"}
            try? await Task.sleep(nanoseconds:3_000_000_000)
            return current.isTerminated ? "已确认应用退出。" : "已请求正常退出，应用仍在运行，可能正在等待保存或确认。"
        }
    }
}

struct MaintenanceView:View {
    let area:MaintenanceArea
    let execute:(MaintenanceAction)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var jobs:[PrintJob]=[]
    @State private var apps:[RunningTarget]=[]
    @State private var action:MaintenanceAction?
    @State private var loaded=false
    @State private var updateReport=""
    @State private var checking=false
    private func displayTitle(_ action:MaintenanceAction)->String {
        switch action {
        case .cancelJob(let job):return L10n.text("取消打印任务")+" "+job.id
        case .restartPrinting:return L10n.text("重启打印服务")
        case .quitApp(let app):return L10n.text("退出")+" "+app.name
        }
    }

    private var confirmation:some View {
        VStack(alignment:.leading,spacing:12) {
            if let action {
                Text(displayTitle(action)).font(.headline)
                Text(LocalizedStringKey(action.warning)).foregroundStyle(.secondary)
                HStack {
                    Button("返回"){self.action=nil}
                    Spacer()
                    Button("同意并执行"){dismiss();execute(action)}
                        .buttonStyle(.borderedProminent).tint(.red)
                }
            }
        }
    }
    private var printerContent:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("仅可取消当前用户的任务。").foregroundStyle(.secondary)
            if loaded && jobs.isEmpty {Text("没有可确认的当前用户打印任务。")}
            ScrollView {
                VStack(alignment:.leading) {
                    ForEach(jobs) { job in
                        Button {action = .cancelJob(job)} label:{
                            Text(L10n.text("取消打印任务")+" "+job.id)
                        }
                    }
                }
            }.frame(maxHeight:160)
            Button("重启打印服务"){action = .restartPrinting}
        }
    }
    private var processContent:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("按 CPU 使用率排列可正常退出的用户应用。请先保存工作。").foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment:.leading) {
                    ForEach(apps) { app in appRow(app) }
                }
            }.frame(maxHeight:240)
            if loaded && apps.isEmpty {Text("没有可处理的应用。")}
        }
    }
    private func appRow(_ app:RunningTarget)->some View {
        let cpu=String(format:"%.1f%%",app.cpu)
        let title="\(app.name) · \(cpu) · PID \(app.id)"
        return Button {
            action = .quitApp(app)
        } label: {
            Text(verbatim:title)
        }
    }
    private func checkUpdates() {
        checking=true
        Task {
            let report=await Task.detached {
                MacMaintenance.updateTroubleshooting()+"\n"+MacMaintenance.updates().summary
            }.value
            updateReport=report
            checking=false
        }
    }
    private var updateContent:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("检查更新列表、磁盘空间、网络和近期更新错误线索。安装中的更新请在系统设置中处理。")
                .foregroundStyle(.secondary)
            Text(updateReport.isEmpty ? "尚未检查" : updateReport).textSelection(.enabled)
            Button("重新检查更新",action:checkUpdates).disabled(checking)
            Button("打开系统更新设置") {
                if let url=URL(string:"x-apple.systempreferences:com.apple.Software-Update-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
    @ViewBuilder private var areaContent:some View {
        switch area {
        case .printers:printerContent
        case .processes:processContent
        case .updates:updateContent
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(LocalizedStringKey(area.title)).font(.title2.bold())
            if action != nil {confirmation}
            else {
                areaContent
                HStack {Spacer();Button("关闭"){dismiss()}}
            }
        }.padding(24).frame(width:480)
        .task {await loadTargets()}
    }
    @MainActor private func loadTargets() async {
        if area == .printers {
            jobs=await Task.detached{MaintenanceActions.jobs() ?? []}.value
            loaded=true
        }
        if area == .processes {apps=MaintenanceActions.apps();loaded=true}
    }
}
