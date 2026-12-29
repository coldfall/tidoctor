import SwiftUI
import ServiceManagement

enum AppVersion {
    static var display: String {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return "—" }
        return "v" + version
    }
}

struct Release:Decodable {
    let version:String
    let build:Int
    let notes:String
    func description(installed:Int)->String {
        if build>installed {return "发现新版本 \(version)\n"+notes}
        return "当前已是最新版本。"
    }
}

struct Preferences:View {
    @AppStorage(AppLanguage.preferenceKey) private var languageCode=AppLanguage.system.rawValue
    @ObservedObject var s:StateModel
    @State private var status=SMAppService.mainApp.status
    @State private var problem=""
    @State private var checking=false
    @State private var result=""
    @State private var notes=false
    @State private var feedback=false
    let build=Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    var feed:URL? {
        guard let text=Bundle.main.infoDictionary?["TaiUpdateFeed"] as? String,
              let url=URL(string:text),url.scheme=="https",url.host != nil else{return nil}
        return url
    }
    func change(_ enabled:Bool) {
        problem=""
        do {
            if enabled {try SMAppService.mainApp.register()}
            else {try SMAppService.mainApp.unregister()}
        } catch {problem="未能修改登录项。"+error.localizedDescription}
        status=SMAppService.mainApp.status
    }
    @MainActor func check() async {
        guard let url=feed,let installed=Int(build) else {
            result="试用版尚未配置更新服务，暂时无法在线检查。"
            return
        }
        checking=true;result=""
        defer{checking=false}
        do {
            let request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:10)
            let (data,response)=try await URLSession.shared.data(for:request)
            guard let http=response as? HTTPURLResponse,http.statusCode==200,http.url?.scheme=="https",
                  data.count<65536 else{throw URLError(.badServerResponse)}
            let release=try JSONDecoder().decode(Release.self,from:data)
            guard release.build>0,!release.version.isEmpty else{throw URLError(.cannotParseResponse)}
            result=release.description(installed:installed)
        } catch {result="未能检查更新，请稍后重试。"}
    }
    var body:some View {
        ScrollView {
          VStack(spacing:0){
            HStack(spacing:17){
                art("gourd").frame(width:58,height:58).background(jade,in:RoundedRectangle(cornerRadius:13))
                VStack(alignment:.leading,spacing:6){
                    Text("钛医院").font(.system(size:23,weight:.semibold))
                    Text(verbatim: "\(L10n.text(Distribution.isStandard ? "标准版" : "社区版"))  ·  \(AppVersion.display)").foregroundStyle(.secondary)
                }
                Spacer()
                Button {feedback=true} label: {
                    Label {Text(verbatim:L10n.text("钛医院反馈"))} icon: {Image(systemName:"bubble.left.and.bubble.right")}
                }
                .sheet(isPresented:$feedback) {
                    VStack(spacing:16) {
                        Text(verbatim:L10n.text("钛医院反馈")).font(.title2.bold())
                        if let url=Bundle.main.url(forResource:"feedback-wechat",withExtension:"png"),
                           let image=NSImage(contentsOf:url) {
                            Image(nsImage:image).resizable().interpolation(.none).scaledToFit()
                                .frame(width:260,height:260).padding(12).background(.white)
                                .accessibilityLabel(L10n.text("个人微信二维码"))
                        }
                        Text(verbatim:L10n.text("扫描二维码添加我的微信，我会邀请您加入反馈群。"))
                            .multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button {feedback=false} label: {Text(verbatim:L10n.text("完成"))}
                            .keyboardShortcut(.defaultAction)
                    }.padding(24).frame(width:350)
                }
            }.padding(24)
            Divider()
                VStack(alignment:.leading,spacing:18){
                    if Distribution.isStandard {
                        Label("官方模型服务",systemImage:"cloud").font(.headline)
                        Text(Distribution.relay == nil ? "官方服务地址尚未配置。" : "使用官方提供的 Qwen4 服务，无需填写 API Key。").foregroundStyle(.secondary)
                    } else {
                        ModelSettings()
                    }
                    Divider()
                    HStack {
                        Label("界面语言",systemImage:"globe").font(.headline)
                        Spacer()
                        Picker("语言",selection:$languageCode) {
                            Text("跟随系统").tag(AppLanguage.system.rawValue)
                            Text(verbatim:"简体中文").tag(AppLanguage.chinese.rawValue)
                            Text(verbatim:"English").tag(AppLanguage.english.rawValue)
                        }.labelsHidden().fixedSize()
                    }
                    Text("问诊语言优先跟随您的提问。").font(.caption).foregroundStyle(.secondary)
                    Divider()
                    HStack{
                        Label("登录时自动启动",systemImage:"power").font(.headline)
                        Spacer()
                        Toggle("登录时自动启动",isOn:Binding(get:{status == .enabled || status == .requiresApproval},set:change))
                            .labelsHidden().toggleStyle(.switch)
                    }
                    Text(verbatim: L10n.text(status == .notFound ? "尚未识别到登录项。打开开关可向系统申请注册。" : status == .requiresApproval ? "已登记，等待系统允许。当前不会自动启动。" : status == .enabled ? "下次登录 Mac 时将自动打开钛医院。" : "关闭后，登录 Mac 时需手动打开钛医院。")).foregroundStyle(.secondary).padding(.top,-10)
                    if status == .notFound && !problem.isEmpty {Text("请将钛医院移至「应用程序」后重新打开，或在系统登录项中手动添加。").foregroundStyle(.orange)}
                    if !problem.isEmpty {Text(problem).foregroundStyle(.orange)}
                    Button("在系统设置中查看登录项 ↗"){SMAppService.openSystemSettingsLoginItems()}.buttonStyle(.plain).foregroundStyle(jade)
                    Divider()
                    HStack {
                        Label("验方",systemImage:"list.bullet.rectangle").font(.headline)
                        Spacer()
                        RecipeUpdateButton(language:AppLanguage(rawValue:languageCode) ?? .system)
                    }
                    Divider()
                    HStack{
                        Label("软件更新",systemImage:"arrow.triangle.2.circlepath").font(.headline)
                        Spacer()
                        Button(checking ? "检查中…" : "检查更新"){Task{await check()}}.disabled(checking)
                    }
                    if !result.isEmpty {Text(result).foregroundStyle(.secondary)}
                    DisclosureGroup("本版更新记录",isExpanded:$notes){
                        Text("• 支持自定义模型、连续追问和启动项检查。\n• 支持查看本机配置、资源曲线和事件告警。\n• 问诊支持图片、视频与剪贴板附件。").lineSpacing(5).frame(maxWidth:.infinity,alignment:.leading).padding(.top,6)
                    }
                    Divider()
                    Label("关于我们",systemImage:"info.circle").font(.headline)
                    Text("钛医院是一款电脑管家，帮助您了解电脑状态，通过问答排查使用中遇到的问题。").lineSpacing(4)
                    Text("本机监控数据保存在这台 Mac 上。文字问诊在本机保存，可在问诊记录中清空。使用所选模型，将本次问题、同次问诊最近 4 轮中的云端对话及按需统计发送至模型服务。启动项详细名单仅保存在本机。按需发送进程名称与占用、崩溃报告应用名和类型等摘要，附件只供预览，不执行清理。网络诊断会对 example.com 和 apple.com 进行 DNS 解析，并向 example.com 和 www.apple.com 发起 HTTPS 探测。").foregroundStyle(.secondary).lineSpacing(4)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(24)
          }.frame(maxWidth:720).background(.white,in:RoundedRectangle(cornerRadius:16))
           .overlay(RoundedRectangle(cornerRadius:16).stroke(jade.opacity(0.15)))
           .padding(28).frame(maxWidth:.infinity)
        }
         .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in status=SMAppService.mainApp.status}
         .onReceive(NotificationCenter.default.publisher(for:NSWindow.didBecomeKeyNotification)){_ in status=SMAppService.mainApp.status}
    }
}

struct ModelSettings:View {
    @AppStorage(ModelStore.selectionKey) private var selected="default"
    @State private var profiles=ModelStore.profiles
    @State private var editing:ModelProfile?
    @State private var removing:ModelProfile?

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Label("自定义模型",systemImage:"slider.horizontal.3").font(.headline)
            Text("支持 OpenAI Chat Completions 格式。完整问诊需要模型支持流式输出和工具调用。密钥保存在当前用户的应用数据目录。")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(profiles) {profile in
                HStack {
                    Button {selected=profile.id;ModelStore.select(profile.id)} label: {
                        Image(systemName:selected==profile.id ? "largecircle.fill.circle":"circle")
                    }.buttonStyle(.plain).foregroundStyle(jade)
                    VStack(alignment:.leading) {
                        Text(profile.name).font(.headline)
                        Text(profile.model).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("编辑") {editing=profile}
                    Button("删除") {removing=profile}
                }
            }
            Button("添加模型") {
                editing=ModelProfile(id:UUID().uuidString,name:"",model:"",address:"",fullURL:false)
            }
        }
        .sheet(item:$editing) {profile in
            ModelEditor(profile:profile) {updated in
                if let index=profiles.firstIndex(where:{$0.id==updated.id}) {profiles[index]=updated}
                else {profiles.append(updated);selected=updated.id;ModelStore.select(updated.id)}
                ModelStore.save(profiles)
                if !profiles.contains(where:{$0.id==selected}) {selected=updated.id;ModelStore.select(updated.id)}
            }
        }
        .confirmationDialog("删除这个模型配置？",isPresented:Binding(get:{removing != nil},set:{if !$0 {removing=nil}})) {
            Button("删除模型",role:.destructive) {
                guard let profile=removing else{return}
                guard CommunityKey.clear(profile.id) else{return}
                profiles.removeAll{$0.id==profile.id}
                ModelStore.save(profiles)
                if selected==profile.id {selected=profiles.first?.id ?? "";ModelStore.select(selected)}
                removing=nil
            }
            Button("取消",role:.cancel){removing=nil}
        }
    }
}

struct ModelEditor:View {
    @Environment(\.dismiss) private var dismiss
    @State var profile:ModelProfile
    let onSave:(ModelProfile)->Void
    @State private var key=""
    @State private var original:ModelProfile?
    @State private var removeKey=false
    @State private var savedKey=false
    @State private var status=""
    @State private var checking=false

    init(profile:ModelProfile,onSave:@escaping (ModelProfile)->Void) {
        _profile=State(initialValue:profile)
        self.onSave=onSave
    }

    private func prepared()->ModelProfile {
        var p=profile
        p.address=p.address.trimmingCharacters(in:.whitespacesAndNewlines)
        p.model=p.model.trimmingCharacters(in:.whitespacesAndNewlines)
        p.name=p.name.trimmingCharacters(in:.whitespacesAndNewlines)
        if p.name.isEmpty {p.name=String(p.model.prefix(32))}
        return p
    }
    private func usableKey(_ p:ModelProfile,readStored:Bool)->String? {
        let entered=key.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !entered.contains(where:{$0.isWhitespace}) else{return nil}
        if !entered.isEmpty {return entered}
        if removeKey {return ""}
        if savedKey && original?.endpoint != p.endpoint {return nil}
        return readStored ? (CommunityKey.read(p.id) ?? "") : ""
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("自定义模型").font(.title2.bold())
            Text("API 格式").font(.headline)
            Text("OpenAI Chat Completions").foregroundStyle(.secondary)
            Toggle("完整 URL",isOn:$profile.fullURL)
            VStack(alignment:.leading,spacing:5) {
                Text(profile.fullURL ? "完整请求 URL" : "请求基础地址").font(.headline)
                TextField("",text:$profile.address).accessibilityLabel(profile.fullURL ? "完整请求 URL" : "请求基础地址")
                Text(profile.fullURL ? "填写完整的 Chat Completions 请求地址。" : "例如 https://api.openai.com/v1，系统会补充 /chat/completions。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment:.leading,spacing:5) {
                Text("模型 ID").font(.headline)
                TextField("",text:$profile.model).accessibilityLabel("模型 ID")
            }
            VStack(alignment:.leading,spacing:5) {
                Text("模型显示名称（可选）").font(.headline)
                TextField("",text:$profile.name).accessibilityLabel("模型显示名称（可选）")
            }
            VStack(alignment:.leading,spacing:5) {
                Text("API 密钥").font(.headline)
                SecureField("",text:$key).accessibilityLabel("API 密钥")
                Text(savedKey ? "已保存密钥，留空保留" : "无鉴权服务可留空")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if savedKey {Toggle("移除已保存的密钥",isOn:$removeKey)}
            if savedKey {Text("更换请求地址时，请重新输入密钥或选择移除密钥。").font(.caption).foregroundStyle(.secondary)}
            HStack {
                Button(checking ? "连接中…" : "检查连接") {
                    let p=prepared()
                    guard p.valid,let secret=usableKey(p,readStored:true) else {status="请检查配置，修改地址后需重新输入密钥。";return}
                    checking=true;status=""
                    Task { @MainActor in
                        status=await ModelStore.check(p,key:secret)
                        checking=false
                    }
                }.disabled(checking)
                Spacer()
                Button("取消"){dismiss()}
                Button("保存") {
                    let p=prepared()
                    guard p.valid,let secret=usableKey(p,readStored:false) else {status="请检查地址、模型 ID 和密钥。";return}
                    if !key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                        guard CommunityKey.save(secret,id:p.id) else {status="无法写入用户应用数据目录，请检查写入权限。";return}
                    } else if removeKey && !CommunityKey.clear(p.id) {status="无法清除密钥。";return}
                    onSave(p);dismiss()
                }.keyboardShortcut(.defaultAction).disabled(checking)
            }
            Text("检查连接会发送一条简短请求，可能消耗少量 Token。").font(.caption).foregroundStyle(.secondary)
            if !status.isEmpty {Text(status).font(.callout)}
        }
        .textFieldStyle(.roundedBorder).padding(22).frame(width:480)
        .onAppear {
            original=ModelStore.profiles.first(where:{$0.id==profile.id})
            savedKey=CommunityKey.exists(profile.id)
        }
    }
}

struct ArchiveSettings:View {
    @ObservedObject var s:StateModel
    @State private var stats=""
    @State private var details=""
    @State private var note=""
    @State private var status=""
    @State private var showDetails=false
    @State private var remove=false
    @State private var replace=false
    @State private var file:URL?
    func reload() {
        guard let db=s.archive else{return}
        do {
            stats=try db.stats()
            details=try db.overview()
            note=try db.note()
        } catch {status="无法读取电脑档案。"}
    }
    func exportFile() {
        guard let db=s.archive else{return}
        let panel=NSSavePanel()
        panel.nameFieldStringValue="钛医院电脑档案-"+String(Int(Date().timeIntervalSince1970))+".sqlite"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {try db.export(to:url);status="已导出明文档案，请妥善保管。"}
        catch {status="导出失败，请另选位置。"}
    }
    func chooseFile() {
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK,let url=panel.url else{return}
        file=url;replace=true
    }
    func apply(erase:Bool) {
        guard let db=s.archive,s.scanning==nil else{return}
        do {
            if erase {try db.erase()}
            else if let file {try db.importArchive(file)}
            else {return}
            s.restore(db)
            s.fresh()
            s.page=3
            try s.monitor.reload()
            s.monitor.storageError=false
            reload()
            if erase {
                do {try db.clearLegacy();status="档案已清空。监控会继续记录新数据。"}
                catch {status="档案已清空，但部分旧版文件未能删除。"}
            } else {status="已恢复档案。"}
        } catch {status=erase ? "清空失败，请检查存储权限。":"导入失败，请选择有效的钛医院档案。"}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label("电脑档案",systemImage:"externaldrive").font(.headline)
                Spacer()
                Button("在访达中显示"){
                    if let db=s.archive {NSWorkspace.shared.activateFileViewerSelecting([db.url])}
                }
            }
            Text(stats).font(.callout)
            Text("SQLite 明文保存在本机，移除应用后仍会保留。原始采样保留 30 天，每日汇总与问诊长期保留。").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            DisclosureGroup("最近快照与每日汇总",isExpanded:$showDetails){
                Text(details).font(.callout).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).padding(.top,6)
            }.onChange(of:showDetails){_,open in
                if open,let db=s.archive {details=(try? db.overview()) ?? "读取失败"}
            }
            HStack {
                TextField("个人备注（仅本机保存）",text:$note).textFieldStyle(.roundedBorder)
                Button("保存备注"){
                    do {try s.archive?.note(note);status="备注已保存。"}catch {status="保存失败。"}
                }
            }
            HStack {
                Button("导出档案…",action:exportFile)
                Button("导入档案…",action:chooseFile)
                Spacer()
                Button("删除本地档案…",role:.destructive){remove=true}
            }.disabled(s.scanning != nil)
            if !status.isEmpty {Text(status).font(.callout).foregroundStyle(.secondary)}
        }
        .disabled(s.archive==nil).onAppear{reload()}
        .alert("用导入的档案替换本机数据？",isPresented:$replace) {
            Button("取消",role:.cancel){}
            Button("替换",role:.destructive){apply(erase:false)}
        } message:{Text("将覆盖现有问诊、快照、备注与监控记录，并清空当前草稿。建议先导出备份。")}
        .alert("永久删除本地电脑档案？",isPresented:$remove) {
            Button("取消",role:.cancel){}
            Button("永久删除",role:.destructive){apply(erase:true)}
        } message:{Text("将清除问诊、草稿、备注、快照、监控、调用统计及旧版问诊和监控文件。已导出的备份不受影响。此操作无法撤销。")}
    }
}
