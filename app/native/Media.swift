import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AVKit

struct Attachment: Identifiable {
    let id = UUID()
    let title: String
    let image: NSImage?
    let movie: URL?
    init(image:NSImage) { self.image=image; title="剪贴板图片"; movie=nil }
    init?(_ url:URL) {
        guard url.isFileURL, let type=UTType(filenameExtension:url.pathExtension) else{return nil}
        title=url.lastPathComponent
        if type.conforms(to:.movie) || type.conforms(to:.video) {
            movie=url; image=nil
        } else if type.conforms(to:.image), let pic=NSImage(contentsOf:url),pic.isValid {
            image=pic; movie=nil
        } else {return nil}
    }
}
extension StateModel {
    func pick(_ video:Bool) {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=video ? [.movie,.video]:[.image]
        panel.allowsMultipleSelection=true
        panel.prompt="添加"
        if panel.runModal() == .OK { add(panel.urls) }
    }
    func add(_ urls:[URL]){
        let items=urls.compactMap(Attachment.init)
        draft += items
        notice=items.count==urls.count ? "":"部分文件无法读取，请选择本地图片或视频。"
    }
    func pasteBoard(_ pb:NSPasteboard){
        notice=""
        if let urls=pb.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL], !urls.isEmpty {
            add(urls)
        } else if let img=NSImage(pasteboard:pb) {
            draft.append(Attachment(image:img))
        } else if let str=pb.string(forType:.string),!str.isEmpty {
            if let editor {editor.insertText(str,replacementRange:editor.selectedRange())}
            else {question+=str}
        } else {notice="剪贴板中没有可用的文字、图片或视频文件。"}
    }
    func submit(){
        guard !draft.isEmpty || !question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        check(question)
    }
}
final class ChatText:NSTextView {
    weak var state:StateModel?
    override func paste(_ sender:Any?) {state?.pasteBoard(.general)}
    override func didChangeText(){super.didChangeText();state?.question=string}
    override func keyDown(with e:NSEvent){
        if [36,76].contains(e.keyCode), !hasMarkedText() {
            if e.modifierFlags.contains(.shift){insertNewline(nil)}else{state?.submit()}
        }else{super.keyDown(with:e)}
    }
}
struct Editor:NSViewRepresentable {
    @ObservedObject var s:StateModel
    func makeNSView(context:Context)->NSScrollView {
        let scroll=NSScrollView()
        scroll.hasVerticalScroller=true;scroll.drawsBackground=false
        let v=ChatText(frame:NSRect(origin:.zero,size:scroll.contentSize))
        v.isRichText=false;v.allowsUndo=true;v.drawsBackground=false
        v.isVerticallyResizable=true;v.isHorizontallyResizable=false;v.autoresizingMask=[.width]
        v.textContainer?.widthTracksTextView=true;v.textContainer?.lineFragmentPadding=0
        v.font = .systemFont(ofSize:16);v.textColor = .labelColor
        v.state=s;s.editor=v;scroll.documentView=v
        DispatchQueue.main.async{
            v.window?.makeFirstResponder(v)
            let end=NSRange(location:v.string.utf16.count,length:0)
            v.setSelectedRange(end);v.scrollRangeToVisible(end)
        }
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context){
        if let v=scroll.documentView as? ChatText,v.string != s.question,!v.hasMarkedText(){
            v.string=s.question;v.undoManager?.removeAllActions(withTarget:v)
        }
    }
}
struct PreviewPane:View {
    let item:Attachment
    @Environment(\.dismiss) var dismiss
    @State private var player:AVPlayer?
    var body:some View {
        VStack {
            HStack{Text(item.title).lineLimit(1);Spacer();Button("关闭"){dismiss()}.keyboardShortcut(.cancelAction)}
            if let pic=item.image {Image(nsImage:pic).resizable().scaledToFit()}
            else if let url=item.movie {
                VideoPlayer(player:player).onAppear{player=AVPlayer(url:url)}.onDisappear{player?.pause()}
            }
        }.padding().frame(width:640,height:430)
    }
}
struct Attachments:View {
    @ObservedObject var s:StateModel
    let files:[Attachment]
    var editable=false
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false){
            HStack{
                ForEach(files){file in
                    HStack {
                        Button {s.preview=file} label:{
                            HStack{
                                if let pic=file.image {Image(nsImage:pic).resizable().scaledToFill().frame(width:40,height:35).clipped().cornerRadius(5)}
                                else {Image(systemName:"play.rectangle.fill").font(.title2).foregroundColor(jade)}
                                Text(file.title).lineLimit(1).truncationMode(.middle).frame(maxWidth:120)
                            }
                        }.help("预览附件")
                        if editable {Button {s.draft.removeAll{$0.id==file.id}} label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}.help("移除附件")}
                    }.buttonStyle(.plain).padding(7).background(mist,in:RoundedRectangle(cornerRadius:8))
                }
            }
        }.frame(height:50)
    }
}
