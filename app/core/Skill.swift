import Foundation

// Each shortcut maps to one shipped diagnostic. Availability is supplied by the platform.
enum SkillPrompts {
    static let examples:[(Diagnostic,String)] = [
        (.system,"电脑现在运行正常吗？"),
        (.disk,"哪些目录占用空间最多？"),
        (.startup,"开机启动了什么？"),
        (.processes,"哪些进程占用 CPU 最多？"),
        (.memory,"内存够用吗？"),
        (.io,"磁盘读写忙吗？"),
        (.network,"网络连接状态正常吗？"),
        (.battery,"电池健康怎么样？"),
        (.crashes,"最近有哪些崩溃记录？"),
        (.history,"昨天的 CPU 占用高吗？"),
        (.security,"我的电脑安全设置怎么样？"),
        (.apps,"已安装哪些应用？"),
        (.printers,"打印机队列正常吗？"),
        (.backup,"Time Machine 最近备份了吗？"),
        (.updates,"有哪些系统更新？"),
        (.wifi,"Wi-Fi 状态正常吗？"),
        (.vpn,"VPN 状态正常吗？")
    ]
    static func batches(available:Set<Diagnostic>)->[[String]] {
        let questions=examples.filter{available.contains($0.0)}.map{$0.1}
        guard !questions.isEmpty else{return []}
        return stride(from:0,to:questions.count,by:3).map { start in
            (0..<min(3,questions.count)).map{questions[(start+$0)%questions.count]}
        }
    }
    static func diagnostic(for question:String)->Diagnostic? {
        examples.first{$0.1==question}?.0
    }
}

enum SkillMode: String, Codable {
    case safe = "安全模式"
    case execution = "执行模式"
}

enum SkillAction: String, Codable {
    case uninstallApplication = "uninstall_application"
}

// Plans declare their required mode. Markdown is documentation; it is never
// evaluated as instructions or code. Execution plans need a client-side grant.
struct SkillPlan: Codable, Equatable {
    let name: String
    let description: String
    let mode: SkillMode
    let tools: [Diagnostic]
    let actions: [SkillAction]?

    var isValid: Bool {
        let actions = actions ?? []
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 60 &&
        !name.contains(where: \.isNewline) && !description.isEmpty && description.count <= 800 &&
        Set(tools).count == tools.count && Set(actions).count == actions.count &&
        (!tools.isEmpty || !actions.isEmpty) && (actions.isEmpty || mode == .execution)
    }
}
