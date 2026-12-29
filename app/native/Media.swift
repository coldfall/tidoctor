import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AVKit
import Vision

struct Attachment: Identifiable {
    let id = UUID()
    let title: String
    let image: NSImage?
    let thumbnail: NSImage?
    let movie: URL?
    private static func preview(_ image:NSImage)->NSImage? {
        guard let source=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else {return nil}
        let scale=min(1,100.0/Double(max(source.width,source.height)))
        let width=max(1,Int(Double(source.width)*scale)),height=max(1,Int(Double(source.height)*scale))
        guard let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        context.draw(source,in:CGRect(x:0,y:0,width:width,height:height))
        guard let result=context.makeImage() else {return nil}
        return NSImage(cgImage:result,size:NSSize(width:width,height:height))
    }
    init(image:NSImage) { self.image=image; thumbnail=Self.preview(image); title="剪贴板图片"; movie=nil }
    init?(_ url:URL) {
        guard url.isFileURL, let type=UTType(filenameExtension:url.pathExtension) else{return nil}
        title=url.lastPathComponent
        if type.conforms(to:.movie) || type.conforms(to:.video) {
            movie=url; image=nil; thumbnail=nil
        } else if type.conforms(to:.image), let pic=NSImage(contentsOf:url),pic.isValid {
            image=pic; thumbnail=Self.preview(pic); movie=nil
        } else {return nil}
    }
}

enum ScreenshotText {
    // Recognition stays on the device. Only the resulting text can be sent to a cloud model.
    static func recognize(_ files:[Attachment]) -> String {
        var sections=[String]()
        for (index,file) in files.prefix(3).enumerated() {
            guard let image=file.image, let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else {continue}
            let request=VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages=["zh-Hans","zh-Hant","en-US"]
            request.usesLanguageCorrection=false
            do {
                try VNImageRequestHandler(cgImage:cg,options:[:]).perform([request])
                let text=(request.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n")
                sections.append("图片 \(index+1)：\n" + (text.isEmpty ? "未识别到文字。" : String(text.prefix(6000))))
            } catch {sections.append("图片 \(index+1)：文字识别失败。")}
        }
        return sections.joined(separator:"\n\n")
    }
}

enum ScreenshotImages {
    static func jpeg(_ files:[Attachment]) -> [Data] {
        files.prefix(3).compactMap { file in
            guard let source=file.image?.cgImage(forProposedRect:nil,context:nil,hints:nil) else {return nil}
            let scale=min(1,2048.0/Double(max(source.width,source.height)))
            let width=max(1,Int(Double(source.width)*scale)),height=max(1,Int(Double(source.height)*scale))
            guard let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {return nil}
            context.setFillColor(CGColor(gray:1,alpha:1))
            context.fill(CGRect(x:0,y:0,width:width,height:height))
            context.draw(source,in:CGRect(x:0,y:0,width:width,height:height))
            guard let image=context.makeImage() else {return nil}
            return NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.85])
        }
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
        } else if let img=NSImage(pasteboard:pb) ?? pb.data(forType:NSPasteboard.PasteboardType("public.png")).flatMap({NSImage(data:$0)}) {
            draft.append(Attachment(image:img))
        } else if let str=pb.string(forType:.string),!str.isEmpty {
            if let editor {editor.insertText(str,replacementRange:editor.selectedRange())}
            else {question+=str}
        } else {notice="剪贴板中没有可用的文字、图片或视频文件。"}
    }
    func submit(){
        if draft.isEmpty,question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
           let recipe=retainedRecipe {
            startCloud(recipe.name,route:.support,recipe:recipe)
            return
        }
        guard !draft.isEmpty || !question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        check(question)
    }
}
final class ChatText:NSTextView {
    weak var state:StateModel?
    override func paste(_ sender:Any?) {state?.pasteBoard(.general)}
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command), event.charactersIgnoringModifiers?.lowercased()=="v" {
            paste(nil);return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func didChangeText(){super.didChangeText();state?.editorDidChange(string)}
    override func keyDown(with e:NSEvent){
        if let state, state.slashVisible, !hasMarkedText(),
           e.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty {
            switch e.keyCode {
            case 125:state.moveSlash(1);return
            case 126:state.moveSlash(-1);return
            case 53:state.slashDismissed=true;return
            case 36,76,48:
                if state.selectSlash(){return}
                if e.keyCode==48{return}
            default:break
            }
        }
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
        Group {
            if editable {
                ScrollView(.horizontal,showsIndicators:false){ items }
            } else {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:0){ Spacer(minLength:0); items }
                    ScrollView(.horizontal,showsIndicators:false){ items }
                }
                .frame(maxWidth:.infinity,alignment:.trailing)
            }
        }.frame(height:50)
    }
    private var items:some View {
            HStack{
                ForEach(files){file in
                    HStack {
                        Button {s.preview=file} label:{
                            HStack{
                                if let pic=file.thumbnail {Image(nsImage:pic).resizable().scaledToFill().frame(width:40,height:35).clipped().cornerRadius(5)}
                                else {Image(systemName:"play.rectangle.fill").font(.title2).foregroundColor(jade)}
                                Text(file.title).lineLimit(1).truncationMode(.middle).frame(maxWidth:120)
                            }
                        }.help("预览附件")
                        if editable {Button {s.draft.removeAll{$0.id==file.id}} label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}.help("移除附件")}
                    }.buttonStyle(.plain).padding(7).background(mist,in:RoundedRectangle(cornerRadius:8))
                }
            }
    }
}
