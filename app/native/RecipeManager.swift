import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension RecipeStore {
    static func usesEnglish(_ language:AppLanguage) -> Bool {
        switch language {
        case .english:return true
        case .chinese:return false
        case .system:return !(Locale.preferredLanguages.first ?? "zh").lowercased().hasPrefix("zh")
        }
    }
    static func title(_ recipe:DiagnosticRecipe,language:AppLanguage) -> String {
        usesEnglish(language) ? recipe.englishName : recipe.name
    }
    static func summary(_ recipe:DiagnosticRecipe,language:AppLanguage) -> String {
        title(recipe,language:language)==recipe.englishName ? recipe.englishSummary : recipe.summary
    }
}

struct RecipeManager:View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppLanguage.preferenceKey) private var languageCode=AppLanguage.system.rawValue
    @State private var recipes=RecipeStore.all()
    @State private var disabled=RecipeStore.disabled
    @State private var message=""
    private var language:AppLanguage {AppLanguage(rawValue:languageCode) ?? .system}
    private func label(_ key:String)->String {L10n.text(key,language:language)}
    private func importRecipe() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.json]
        panel.canChooseDirectories=false
        panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {
            let values=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
            guard values.isRegularFile == true,(values.fileSize ?? 65537)<=65536 else {throw CocoaError(.fileReadTooLarge)}
            let recipe=try RecipeStore.install(Data(contentsOf:url))
            recipes=RecipeStore.all()
            message=label("已导入验方")+" · "+RecipeStore.title(recipe,language:language)
        } catch {
            message=label("导入失败，请检查 JSON 格式、工具名称和版本号。")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Label(label("验方管理"),systemImage:"list.bullet.rectangle").font(.title2.bold())
                Spacer()
                Button(label("完成")){dismiss()}.keyboardShortcut(.defaultAction)
            }
            Text(label("验方使用已注册的只读诊断工具。可导入更高版本的 JSON 文件独立更新。"))
                .font(.callout).foregroundStyle(.secondary)
            List(recipes) { recipe in
                HStack(alignment:.top,spacing:12) {
                    VStack(alignment:.leading,spacing:5) {
                        Text(RecipeStore.title(recipe,language:language)).font(.headline)
                        Text(RecipeStore.summary(recipe,language:language)).font(.callout).foregroundStyle(.secondary)
                        Text("/"+recipe.id+" · v"+String(recipe.version)).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(label("启用"),isOn:Binding(get:{!disabled.contains(recipe.id)},set:{ enabled in
                        RecipeStore.setEnabled(recipe.id,enabled)
                        disabled=RecipeStore.disabled
                    })).labelsHidden().toggleStyle(.switch)
                }.padding(.vertical,5)
            }.frame(minHeight:260)
            HStack {
                Button(label("导入或更新验方…"),action:importRecipe)
                Spacer()
                if !message.isEmpty {Text(message).font(.caption).foregroundStyle(.secondary)}
            }
        }.padding(24).frame(width:560,height:460)
    }
}

struct RecipeLibraryView:View {
    let language:AppLanguage
    let onUse:(DiagnosticRecipe)->Void
    @State private var query=""
    @State private var recipes=RecipeStore.all()
    @State private var disabled=RecipeStore.disabled
    @State private var detail:DiagnosticRecipe?
    @State private var managing=false
    private func label(_ key:String)->String {L10n.text(key,language:language)}
    private var filtered:[DiagnosticRecipe] {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else{return recipes}
        return recipes.filter {
            ([$0.name,$0.englishName,$0.summary,$0.englishSummary,$0.id]+$0.keywords)
                .contains{$0.localizedCaseInsensitiveContains(q)}
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(alignment:.center) {
                VStack(alignment:.leading,spacing:5) {
                    Text(label("验方")).font(.system(size:27,weight:.semibold))
                    Text(label("选择验方，带入问诊输入框进行检查。")).foregroundStyle(.secondary)
                }
                Spacer()
                Button {managing=true} label:{Label {Text(label("管理验方…"))} icon:{Image(systemName:"slider.horizontal.3")}}
            }
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(label("搜索验方"),text:$query).textFieldStyle(.plain)
                if !query.isEmpty {Button {query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).foregroundStyle(.secondary)}
            }.padding(11).background(.white,in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).stroke(jade.opacity(0.25)))
            Text(label("验方列表")+" · "+String(filtered.count)).font(.headline)
            if filtered.isEmpty {
                Text(label("没有匹配的验方。")).foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(filtered) {recipe in
                            HStack(spacing:14) {
                                Button {detail=recipe} label:{
                                    HStack(spacing:14) {
                                        Image(systemName:"list.bullet.rectangle")
                                            .font(.system(size:19)).foregroundStyle(jade)
                                            .frame(width:42,height:42)
                                            .background(jade.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
                                        VStack(alignment:.leading,spacing:5) {
                                            Text(RecipeStore.title(recipe,language:language)).font(.system(size:16,weight:.semibold))
                                            Text(RecipeStore.summary(recipe,language:language)).font(.callout).foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                        Spacer(minLength:0)
                                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if disabled.contains(recipe.id) {
                                    Text(label("已停用")).font(.caption).foregroundStyle(.secondary)
                                }
                                Button(label("使用")){onUse(recipe)}.buttonStyle(.bordered)
                                    .disabled(disabled.contains(recipe.id))
                            }.padding(.vertical,13).padding(.horizontal,16)
                            Divider().padding(.leading,72)
                        }
                    }.background(.white,in:RoundedRectangle(cornerRadius:12))
                }
            }
        }.padding(26).frame(maxWidth:850,maxHeight:.infinity,alignment:.topLeading)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .sheet(item:$detail) {recipe in
                RecipeDetailView(recipe:recipe,language:language,enabled:!disabled.contains(recipe.id)) {
                    detail=nil
                    onUse(recipe)
                }
            }
            .sheet(isPresented:$managing,onDismiss:{
                recipes=RecipeStore.all();disabled=RecipeStore.disabled
            }){RecipeManager()}
    }
}

private struct RecipeDetailView:View {
    let recipe:DiagnosticRecipe
    let language:AppLanguage
    let enabled:Bool
    let onUse:()->Void
    @Environment(\.dismiss) private var dismiss
    private func label(_ key:String)->String {L10n.text(key,language:language)}
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Image(systemName:"list.bullet.rectangle").font(.title2).foregroundStyle(jade)
                Text(RecipeStore.title(recipe,language:language)).font(.title2.bold())
                Spacer()
                Button {dismiss()} label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}
                    .buttonStyle(.plain).accessibilityLabel(label("关闭"))
            }
            Text("/"+recipe.id+" · v"+String(recipe.version)).font(.caption.monospaced()).foregroundStyle(.secondary)
            Divider()
            Text(RecipeStore.summary(recipe,language:language)).font(.body)
            Text(label("检查工具")).font(.headline)
            ForEach(recipe.tools,id:\.self) {tool in
                Label {Text(label(tool.title))} icon:{Image(systemName:"checkmark.shield")}
                    .font(.callout).foregroundStyle(.secondary)
            }
            Text(label("验方仅执行只读检查。使用后可在问诊框补充问题再发送。"))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(label("取消")){dismiss()}
                Button(label("使用")){onUse()}.buttonStyle(.borderedProminent)
                    .disabled(!enabled).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:450)
    }
}

struct RecipeSlashMenu:View {
    @ObservedObject var s:StateModel
    let language:AppLanguage
    @State private var expanded=false
    @State private var hovered:String?
    private func label(_ key:String)->String {L10n.text(key,language:language)}
    var body:some View {
        let matches=s.slashMatches
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                Text(label("选择验方")).font(.caption.weight(.semibold))
                Spacer()
                Capsule().fill(ink.opacity(0.27)).frame(width:32,height:4)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration:0.18)){expanded.toggle()}
                } label: {
                    Image(systemName:expanded ? "chevron.down":"chevron.up")
                        .font(.system(size:11,weight:.semibold)).frame(width:28,height:24)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help(label("展开或收起验方列表"))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal,14).padding(.vertical,5)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:8).onEnded { value in
                if abs(value.translation.height)>12 {
                    withAnimation(.easeInOut(duration:0.18)){expanded=value.translation.height<0}
                }
            })
            Divider()
            if matches.isEmpty {
                Text(label("未找到该验方。")).foregroundStyle(.secondary).padding(14)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:2) {
                            ForEach(matches.indices,id:\.self) {index in
                                let recipe=matches[index]
                                Button {s.selectSlash(recipe)} label:{
                                    HStack(spacing:10) {
                                        Image(systemName:"list.bullet.rectangle").foregroundStyle(jade).frame(width:20)
                                        Text(RecipeStore.title(recipe,language:language)).font(.system(size:14,weight:.medium))
                                        Text(RecipeStore.summary(recipe,language:language))
                                            .font(.system(size:13)).foregroundStyle(.secondary).lineLimit(1)
                                        Spacer(minLength:0)
                                    }.padding(.horizontal,10).frame(height:36)
                                        .frame(maxWidth:.infinity,alignment:.leading)
                                        .background(hovered==recipe.id ? jade.opacity(0.20) :
                                            hovered==nil && index==s.slashSelection ? jade.opacity(0.11) : .clear,
                                            in:RoundedRectangle(cornerRadius:7))
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).id(recipe.id)
                                .onHover { inside in
                                    if inside {hovered=recipe.id;NSCursor.pointingHand.set()}
                                    else {if hovered==recipe.id {hovered=nil};NSCursor.arrow.set()}
                                }
                            }
                        }.padding(6)
                    }
                    .frame(height:min(CGFloat(matches.count)*38+12,expanded ? 416:164))
                    .onChange(of:s.slashSelection) {_,index in
                        if matches.indices.contains(index) {proxy.scrollTo(matches[index].id,anchor:.center)}
                    }
                }
            }
        }
        .background(Color(nsColor:.windowBackgroundColor),in:RoundedRectangle(cornerRadius:13))
        .overlay(RoundedRectangle(cornerRadius:13).stroke(ink.opacity(0.16)))
        .shadow(color:.black.opacity(0.10),radius:9,y:3)
        .onDisappear {hovered=nil;NSCursor.arrow.set()}
    }
}
