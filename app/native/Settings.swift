import SwiftUI
import ServiceManagement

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
    @State private var status=SMAppService.mainApp.status
    @State private var problem=""
    @State private var checking=false
    @State private var result=""
    @State private var notes=false
    let version=Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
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
                    Text("macOS 试用版  ·  版本 \(version)（\(build)）").foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(24)
            Divider()
                VStack(alignment:.leading,spacing:18){
                    HStack{
                        Label("登录时自动启动",systemImage:"power").font(.headline)
                        Spacer()
                        Toggle("登录时自动启动",isOn:Binding(get:{status == .enabled || status == .requiresApproval},set:change))
                            .labelsHidden().toggleStyle(.switch)
                    }
                    Text(status == .notFound ? "尚未识别到登录项。打开开关可向系统申请注册。" : status == .requiresApproval ? "已登记，等待系统允许。当前不会自动启动。" : status == .enabled ? "下次登录 Mac 时将自动打开钛医院。" : "关闭后，登录 Mac 时需手动打开钛医院。").foregroundStyle(.secondary).padding(.top,-10)
                    if status == .notFound && !problem.isEmpty {Text("请将钛医院移至「应用程序」后重新打开，或在系统登录项中手动添加。").foregroundStyle(.orange)}
                    if !problem.isEmpty {Text(problem).foregroundStyle(.orange)}
                    Button("在系统设置中查看登录项 ↗"){SMAppService.openSystemSettingsLoginItems()}.buttonStyle(.plain).foregroundStyle(jade)
                    Divider()
                    HStack{
                        Label("软件更新",systemImage:"arrow.triangle.2.circlepath").font(.headline)
                        Spacer()
                        Button(checking ? "检查中…" : "检查更新"){Task{await check()}}.disabled(checking)
                    }
                    if !result.isEmpty {Text(result).foregroundStyle(.secondary)}
                    DisclosureGroup("本版更新记录",isExpanded:$notes){
                        Text("• 可选 Qwen4-Max 云端问诊和只读工具。\n• 支持查看本机配置、资源曲线和事件告警。\n• 问诊支持图片、视频与剪贴板附件。").lineSpacing(5).frame(maxWidth:.infinity,alignment:.leading).padding(.top,6)
                    }
                    Divider()
                    Label("关于我们",systemImage:"info.circle").font(.headline)
                    Text("钛医院是一款中文电脑管家，帮助您了解电脑状态，通过问答排查使用中遇到的问题。").lineSpacing(4)
                    Text("本机监控数据保存在这台 Mac 上。文字问诊在本机保存，可在问诊记录中清空。选择 Qwen4-Max 后，本次问题和必要的统计摘要会发送至百炼北京。附件只供预览，不执行清理。").foregroundStyle(.secondary).lineSpacing(4)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(24)
          }.frame(maxWidth:720).background(.white,in:RoundedRectangle(cornerRadius:16))
           .overlay(RoundedRectangle(cornerRadius:16).stroke(jade.opacity(0.15)))
           .padding(28).frame(maxWidth:.infinity)
        }
         .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in status=SMAppService.mainApp.status}
         .onReceive(NotificationCenter.default.publisher(for:NSWindow.didBecomeKeyNotification)){_ in status=SMAppService.mainApp.status}
    }
}
