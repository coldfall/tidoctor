import SwiftUI

struct StartupConfirmation: Identifiable {
    let offerID: UUID
    let targets: [StartupTarget]
    let suggested: StartupTarget?
    var id: UUID { offerID }
}

struct StartupConfirmationView: View {
    let proposal: StartupConfirmation
    let confirm: (StartupTarget) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: StartupTarget?

    init(proposal: StartupConfirmation, confirm: @escaping (StartupTarget) -> Void) {
        self.proposal = proposal
        self.confirm = confirm
        _selected = State(initialValue: proposal.suggested)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("确认执行").font(.title2.bold())
            Text("关闭应用的登录启动")
            Picker("应用", selection: $selected) {
                Text("请选择应用").tag(nil as StartupTarget?)
                ForEach(proposal.targets) { target in
                    Text(target.name).tag(Optional(target))
                }
            }
            Text("此操作会从当前用户的登录项中移除选中的应用。应用仍可正常打开，正在运行的进程会保留。您可以在系统设置中重新添加登录项。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("确认后将临时进入执行模式，完成复查后自动恢复安全模式。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("同意并执行") {
                    if let selected { confirm(selected) }
                }.buttonStyle(.borderedProminent).tint(.red).disabled(selected == nil)
            }
        }.padding(24).frame(width: 450)
    }
}
