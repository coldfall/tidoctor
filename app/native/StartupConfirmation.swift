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

struct AppUninstallConfirmationView: View {
    let proposal: AppUninstallProposal
    let executionMode: Bool
    let enterExecutionMode: () -> Void
    let confirm: (AppUninstallTarget, [AppUninstallData]) -> Void
    let cancel: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPath: String?
    @State private var selectedData = Set<String>()
    @State private var confirmedRemoval = false
    @State private var enteredModeHere = false

    init(proposal: AppUninstallProposal, executionMode: Bool,
         enterExecutionMode: @escaping () -> Void,
         confirm: @escaping (AppUninstallTarget, [AppUninstallData]) -> Void,
         cancel: @escaping (Bool) -> Void) {
        self.proposal = proposal
        self.executionMode = executionMode
        self.enterExecutionMode = enterExecutionMode
        self.confirm = confirm
        self.cancel = cancel
        _selectedPath = State(initialValue: proposal.targets.count == 1 ? proposal.targets.first?.id : nil)
    }

    private var target: AppUninstallTarget? { proposal.targets.first { $0.id == selectedPath } }
    private var data: [AppUninstallData] { target.map(AppUninstallSkill.dataCandidates(for:)) ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("高风险操作：卸载应用").font(.title2.bold())
            Text("先核对应用身份。应用和所选数据只会移入废纸篓；清空废纸篓前可恢复。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("应用", selection: $selectedPath) {
                Text("请选择应用").tag(nil as String?)
                ForEach(proposal.targets) { item in
                    Text("\(item.name) — \(item.url.path)").tag(Optional(item.id))
                }
            }
            if let target {
                Text("Bundle ID：\(target.bundleIdentifier)").font(.caption).textSelection(.enabled)
                if target.isRunning {
                    Label("应用正在运行。请先退出应用，再重新发起卸载。", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
                Text("关联数据候选（默认不选择）").font(.headline)
                if data.isEmpty {
                    Text("未发现可安全识别的关联数据路径。") .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(data) { item in
                                Toggle(isOn: Binding(
                                    get: { selectedData.contains(item.id) },
                                    set: { enabled in
                                        if enabled { selectedData.insert(item.id) }
                                        else { selectedData.remove(item.id) }
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.category).font(.callout.weight(.medium))
                                        Text(item.url.path).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 180)
                }
                Toggle("我确认删除「\(target.name)」应用（移入废纸篓）", isOn: $confirmedRemoval)
                if !executionMode {
                    Button("进入执行模式") {
                        enterExecutionMode()
                        enteredModeHere = true
                    }.buttonStyle(.borderedProminent).tint(.red)
                }
            }
            HStack {
                Spacer()
                Button("取消", role: .cancel) {
                    cancel(enteredModeHere)
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                Button("移入废纸篓并处理所选数据") {
                    if let target {
                        confirm(target, data.filter { selectedData.contains($0.id) })
                        dismiss()
                    }
                }.buttonStyle(.borderedProminent).tint(.red)
                    .disabled(!executionMode || target == nil || target?.isRunning == true || !confirmedRemoval)
            }
        }.padding(24).frame(width: 580)
            .onChange(of: selectedPath) { _, _ in
                selectedData.removeAll()
                confirmedRemoval=false
            }
            .interactiveDismissDisabled()
    }
}
