import SwiftUI
import Darwin

// Stored hardware and event values can contain Chinese text from older records.
private func monitorValue(_ value:String)->String {
    guard L10n.text("内存") != "内存" else{return value}
    let substitutions:[(String,String)]=[
        (" 核"," cores"),(" 线程"," threads"),("共享上限 ","Shared limit "),
        ("系统共享或未报告","System shared or not reported"),
        ("未读取到系统盘信息","System disk information unavailable"),
        ("读取中…","Loading…"),("未读取到","Unavailable"),("未知显卡","Unknown GPU"),
        ("开始监测本机资源","Local resource monitoring started"),
        ("监测恢复，期间缺少采样记录","Monitoring resumed after a sampling gap"),
        ("占用连续 3 次达到或超过 "," usage reached or exceeded "),
        ("（当前 "," (current "),("）",")"),("占用已降至 "," usage fell to "),
        ("内存","Memory"),("系统盘","System disk")
    ]
    return substitutions.reduce(value){$0.replacingOccurrences(of:$1.0,with:$1.1)}
}
private func monitorText(_ key:String)->Text {Text(verbatim:L10n.text(key))}

struct Probe {
    var previous:[UInt32]?
    mutating func sample()->Reading {
        var n=mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size/4)
        var load=host_cpu_load_info()
        let count=Int(n)
        let ok=withUnsafeMutablePointer(to:&load){p in p.withMemoryRebound(to:integer_t.self,capacity:count){
            host_statistics(mach_host_self(),HOST_CPU_LOAD_INFO,$0,&n)
        }}
        var cpu:Int?
        if ok==KERN_SUCCESS {
            let t=load.cpu_ticks
            let ticks=[t.0,t.1,t.2,t.3]
            if let old=previous {
                let delta=zip(ticks,old).map{Int($0 &- $1)}
                let sum=delta.reduce(0,+)
                if sum>0 {cpu=Int((100*Double(sum-delta[2])/Double(sum)).rounded())}
            }
            previous=ticks
        }
        let len=MemoryLayout<vm_statistics64_data_t>.size/4
        n=mach_msg_type_number_t(len)
        var vm=vm_statistics64_data_t()
        var ram:Int?
        let result=withUnsafeMutablePointer(to:&vm){p in p.withMemoryRebound(to:integer_t.self,capacity:len){
            host_statistics64(mach_host_self(),HOST_VM_INFO64,$0,&n)
        }}
        if result==KERN_SUCCESS {
            let pages=Int64(vm.internal_page_count)-Int64(vm.purgeable_count)+Int64(vm.wire_count)+Int64(vm.compressor_page_count)
            ram=max(0,min(100,Int((Double(pages)*Double(vm_kernel_page_size)*100/Double(ProcessInfo.processInfo.physicalMemory)).rounded())))
        }
        var fs=statfs()
        let disk=statfs("/",&fs)==0
        return Reading(time:Date(),cpu:cpu,ram:ram,free:disk ? Int64(fs.f_bavail)*Int64(fs.f_bsize) : -1,total:disk ? Int64(fs.f_blocks)*Int64(fs.f_bsize):0)
    }
}

struct Driver:Codable,Identifiable {
    let group:String,name:String,version:String
    var id:String {name}
}
struct Hardware:Codable {
    var memory=ProcessInfo.processInfo.physicalMemory
    var cpu="读取中…",machine="读取中…",drive="读取中…",os="",cores=""
    var gpu=[String](),drivers=[Driver]()
    var displays:[String]?
    var ready=false
    static func run(_ path:String,_ args:[String])->Data {
        let p=Process(),pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:path);p.arguments=args
        p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
        do {try p.run()}catch{return Data()}
        let data=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
        return p.terminationStatus==0 ? data:Data()
    }
    static func system(_ key:String)->String {
        let v=String(decoding:run("/usr/sbin/sysctl",["-n",key]),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        return v.isEmpty ? "未读取到":v
    }
    static func load()->Hardware {
        var h=Hardware()
        h.cpu=system("machdep.cpu.brand_string")
        h.machine=system("hw.model")
        h.cores=system("hw.physicalcpu")+" 核  ·  "+system("hw.logicalcpu")+" 线程"
        let v=ProcessInfo.processInfo.operatingSystemVersion
        h.os="macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        let data=run("/usr/sbin/system_profiler",["SPDisplaysDataType","SPStorageDataType","-json","-timeout","12"])
        let info=(try? JSONSerialization.jsonObject(with:data)) as? [String:[[String:Any]]] ?? [:]
        for g in info["SPDisplaysDataType"] ?? [] {
            if let screens=g["spdisplays_ndrvs"] as? [[String:Any]] {
                for screen in screens {
                    guard let name=screen["_name"] as? String else{continue}
                    let resolution=screen["_spdisplays_resolution"] as? String ?? screen["spdisplays_resolution"] as? String
                    h.displays=(h.displays ?? [])+[name+(resolution.map{"  ·  "+$0} ?? "")]
                }
            }
            let resolution=(g["_spdisplays_resolution"] as? String) ?? (g["spdisplays_resolution"] as? String)
            if g["sppci_model"] == nil,let name=g["_name"] as? String {
                h.displays=(h.displays ?? [])+[name+(resolution.map{"  ·  "+$0} ?? "")]
                continue
            }
            let model=g["sppci_model"] as? String ?? g["_name"] as? String ?? "未知显卡"
            let memory=(g["spdisplays_vram"] as? String) ?? (g["spdisplays_vram_shared"] as? String).map{"共享上限 "+$0} ?? "系统共享或未报告"
            h.gpu.append(model+"  ·  "+memory)
        }
        h.drive="未读取到系统盘信息"
        if let d=info["SPStorageDataType"]?.first(where:{$0["mount_point"] as? String == "/"}) {
            let hardware=d["physical_drive"] as? [String:Any]
            let fields=[hardware?["device_name"],(hardware?["medium_type"] as? String)?.uppercased(),hardware?["protocol"],d["file_system"]]
            h.drive=fields.compactMap{$0 as? String}.joined(separator:"  ·  ")
        }
        let groups=[("显卡",["graphics","radeon","amd","framebuffer","agx","accelerator"]),("声音",["audio","hda"]),("网络",["wifi","airport","80211","ethernet","networking"]),("蓝牙",["bluetooth"]),("存储",["nvme","storage","ahci","scsi"]),("外设",["usb","thunderbolt","trackpad","keyboard"])]
        let listing=String(decoding:run("/usr/bin/kmutil",["showloaded","--list-only"]),as:UTF8.self)
        for line in listing.split(separator:"\n") {
            let cols=line.split(whereSeparator:{$0.isWhitespace})
            guard cols.count>=7,cols[6].hasPrefix("(") else{continue}
            let name=String(cols[5])
            if let item=groups.first(where:{group in group.1.contains(where:name.lowercased().contains)}) {
                h.drivers.append(Driver(group:item.0,name:name,version:String(cols[6].dropFirst().dropLast())))
            }
        }
        h.drivers.sort{($0.group,$0.name)<($1.group,$1.name)}
        h.ready=true
        return h
    }
}

@MainActor final class Monitor:ObservableObject {
    @Published var hardware=Hardware()
    @Published var latest=Reading.empty
    @Published var events=[MonitorEvent]()
    @Published var storageError=false
    var history=[Reading]()
    private var probe=Probe(),rules=Rules()
    var store:HistoryStore?
    private var day:Date?
    private var generation=UUID()
    init(directory:URL?=nil){
        if let directory {store=HistoryStore(url:directory.appendingPathComponent("tidoctor.sqlite"))}
    }
    func reload()throws {
        generation=UUID()
        rules=Rules()
        if let store {(history,events)=try store.recent()}
        day=nil
    }
    func start(){
        do {try reload()} catch {storageError=true}
        add([MonitorEvent(time:Date(),text:"开始监测本机资源",warning:false)])
        refresh()
        tick()
    }
    func refresh(){
        let stamp=generation
        Task {
            let result=await Task.detached(priority:.utility){Hardware.load()}.value
            guard stamp==generation else{return}
            hardware=result
            do {try store?.snapshot("hardware",HistoryStore.json(result))}
            catch {storageError=true}
        }
    }
    private func daily() {
        let stamp=generation
        guard let store else{return}
        do {
            try store.maintain()
            guard store.legacy != nil else{return}
            let scan=try store.needsDisk()
            Task {
                let (apps,disk)=await Task.detached(priority:.background){
                    let apps=installedApps()
                    let disk=scan ? DiskReport.scan():nil
                    return (apps,disk)
                }.value
                guard stamp==generation else{return}
                do {
                    if !apps.isEmpty {try store.snapshot("software",HistoryStore.json(apps))}
                    if let disk,try store.needsDisk() {try store.snapshot("disk",HistoryStore.json(disk),changedOnly:false)}
                } catch {storageError=true}
            }
        }catch{storageError=true}
    }
    func add(_ list:[MonitorEvent]){
        guard !list.isEmpty else{return}
        events=Array((list+events).prefix(200))
        do {for e in list {try store?.event(e)}}
        catch{storageError=true}
    }
    func tick(){
        let r=probe.sample()
        if let last=history.last,r.time.timeIntervalSince(last.time)>12{
            rules=Rules()
            add([MonitorEvent(time:r.time,text:"监测恢复，期间缺少采样记录",warning:false)])
        }
        history.append(r);latest=r
        add(rules.evaluate(r))
        do {try store?.sample(r)}catch{storageError=true}
        let today=Calendar.current.startOfDay(for:r.time)
        if day != today {
            if day != nil {refresh()}
            day=today
            daily()
        }
        if let oldest=history.first,r.time.timeIntervalSince(oldest.time)>86500 {
            history.removeAll{r.time.timeIntervalSince($0.time)>86400}
        }
    }
}

private func installedApps()->[String:String] {
    let fm=FileManager.default
    var result=[String:String]()
    for dir in [URL(fileURLWithPath:"/Applications"),URL(fileURLWithPath:"/System/Applications"),fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")] {
        guard let files=try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil) else{continue}
        for app in files where app.pathExtension=="app" {
            guard let bundle=Bundle(url:app) else{continue}
            let version=bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "未知"
            result[app.lastPathComponent]=version
        }
    }
    return result
}

private extension View {
    func panel()->some View {
        padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(.white,in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(jade.opacity(0.13)))
    }
}
struct Trend:View {
    let data:[Reading],cpu:Bool
    @State private var position:CGFloat?
    var color:Color {cpu ? jade:.blue}
    func get(_ r:Reading)->Int? {cpu ? r.cpu:r.ram}
    var body:some View {
        let start=data.first?.time ?? Date()
        let end=data.last?.time ?? start
        let length=max(1,end.timeIntervalSince(start))
        let values=data.compactMap(get)
        let point=position.flatMap{x in data.min{abs($0.time.timeIntervalSince(start)-x*length)<abs($1.time.timeIntervalSince(start)-x*length)}}
        VStack(spacing:10){
            HStack{
                Image(systemName:cpu ? "cpu":"memorychip").foregroundColor(color)
                monitorText(cpu ? "CPU":"内存").bold()
                Text(pct(data.last.flatMap(get))).font(.system(size:20,weight:.semibold)).monospacedDigit()
                Spacer()
                if let p=point {
                    Text(p.time,style:.time);Text(pct(get(p))).bold()
                }else{
                    Text(L10n.text("峰值")+" "+pct(values.max())).foregroundStyle(.secondary)
                }
            }
            GeometryReader {geo in
                Canvas {ctx,size in
                    var grid=Path()
                    for k in 0...2 {
                        let y=size.height*CGFloat(k)/2
                        grid.move(to:CGPoint(x:0,y:y));grid.addLine(to:CGPoint(x:size.width,y:y))
                    }
                    ctx.stroke(grid,with:.color(ink.opacity(0.13)),style:StrokeStyle(lineWidth:1,dash:[3,4]))
                    var path=Path(),last:Date?
                    for r in data {
                        guard let v=get(r) else{last=nil;continue}
                        let x=r.time.timeIntervalSince(start)/length*size.width
                        let p=CGPoint(x:x,y:(1-Double(v)/100)*size.height)
                        if let l=last,r.time.timeIntervalSince(l)<12 {path.addLine(to:p)}else{path.move(to:p)}
                        last=r.time
                        if r.time==point?.time || r.time==end {
                            ctx.fill(Path(ellipseIn:CGRect(x:p.x-3,y:p.y-3,width:6,height:6)),with:.color(color))
                        }
                    }
                    ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:2,lineJoin:.round))
                }.contentShape(Rectangle()).onContinuousHover{phase in
                    if case let .active(p)=phase{position=p.x/max(1,geo.size.width)}else{position=nil}
                }
            }.frame(height:80)
            HStack{
                Text(start.formatted(.dateTime.hour().minute().second()))
                Spacer()
                monitorText(values.count<2 ? "采集中…":"0 – 100%")
                Spacer()
                Text(end.formatted(.dateTime.hour().minute().second()))
            }.font(.caption).foregroundStyle(.secondary)
        }.panel()
    }
}
struct CopyInfo:View {
    let name:String
    let text:String
    var label=""
    @State private var feedback:String?
    @State private var reset:Task<Void,Never>?
    static func write(_ text:String,to board:NSPasteboard)->Bool {
        guard !text.isEmpty else{return false}
        board.clearContents()
        return board.setString(text,forType:.string)
    }
    var body:some View {
        Button {
            reset?.cancel()
            feedback=Self.write(text,to:.general) ? "已复制":"复制失败"
            reset=Task { @MainActor in
                try? await Task.sleep(for:.seconds(1.5))
                if !Task.isCancelled {feedback=nil}
            }
        } label:{
            HStack(spacing:5){
                Image(systemName:feedback == nil ? "doc.on.doc":feedback=="已复制" ? "checkmark":"exclamationmark.triangle")
                    .font(.system(size:12)).frame(width:18,height:18)
                if !label.isEmpty {monitorText(feedback ?? label)}
            }.foregroundColor(feedback=="复制失败" ? .red:jade).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(text.isEmpty).help(L10n.text(feedback ?? "复制")+((feedback == nil) ? " "+L10n.text(name):""))
         .accessibilityLabel(L10n.text(feedback ?? "复制")+" "+L10n.text(name))
    }
}

struct MonitorView:View {
    let insert:(String)->Void
    @ObservedObject var m:Monitor
    @State var minutes=15
    @State var tab=0
    @State var search=""
    @State var onlyWarnings=false
    var h:Hardware {m.hardware}
    var r:Reading {m.latest}
    var specs:[(String,String)] {[
        ("系统",h.os+"  ·  "+h.machine),("处理器",h.cpu),("核心",h.cores),
        ("物理内存",memoryCapacity(ProcessInfo.processInfo.physicalMemory))
    ]}
    var diskInfo:[(String,String)] {[
        ("设备",h.drive),("已占用",pct(r.used)+"  ·  "+L10n.text("共")+" "+capacity(r.total)),("可用空间",capacity(r.free))
    ]}
    var cards:[(String,[(String,String)])] {[
        ("本机配置",specs),("系统盘",diskInfo),
        ("显卡与显存",h.gpu.enumerated().map{("GPU \($0.offset+1)",$0.element)})
    ]}
    var rows:[Driver] {h.drivers.filter{search.isEmpty || ($0.name+$0.group).localizedCaseInsensitiveContains(search)}}
    var filtered:[MonitorEvent] {m.events.filter{!onlyWarnings || $0.warning}}
    func line(_ d:Driver)->String {"\(L10n.text(d.group))　\(d.name)　v\(d.version)"}
    func line(_ e:MonitorEvent)->String {
        e.time.formatted(date:.abbreviated,time:.standard)+(e.warning ? "  ["+L10n.text("告警")+"] ":"  ["+L10n.text("事件")+"] ")+monitorValue(e.text)
    }
    func block(_ i:Int)->String {
        let (heading,fields)=cards[i]
        guard !fields.isEmpty else{return ""}
        return "【"+L10n.text(heading)+"】\n"+fields.map{L10n.text($0.0)+"："+monitorValue($0.1)}.joined(separator:"\n")
    }
    var pageText:String {
        if tab==0 {return cards.indices.map(block).filter{!$0.isEmpty}.joined(separator:"\n\n")}
        let entries=tab==1 ? rows.map(line):filtered.map(line)
        guard !entries.isEmpty else{return ""}
        return (tab==1 ? "【常用驱动】":onlyWarnings ? "【告警】":"【事件告警】")+"\n"+entries.joined(separator:"\n")
    }
    func row(_ key:String,_ value:String)->some View {
        HStack(alignment:.firstTextBaseline){
            monitorText(key).foregroundStyle(.secondary).frame(width:90,alignment:.leading)
            Text(verbatim:monitorValue(value)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:2)
            CopyInfo(name:key,text:key+"："+value)
        }
    }
    func cardTitle(_ i:Int,_ icon:String)->some View {
        HStack {
            title(icon,cards[i].0)
            Spacer()
            CopyInfo(name:cards[i].0,text:block(i),label:"复制").font(.caption)
        }
    }
    func fields(_ i:Int)->some View {
        ForEach(cards[i].1,id:\.0){pair in row(pair.0,pair.1)}
    }
    func title(_ icon:String,_ label:String)->some View {
        Label {monitorText(label)} icon:{Image(systemName:icon)}.font(.headline).foregroundColor(jade)
    }
    var overview:some View {
        VStack(spacing:13) {
            HStack(alignment:.top,spacing:14) {
                VStack(alignment:.leading,spacing:11){
                    cardTitle(0,"desktopcomputer")
                    fields(0)
                }.panel()
                VStack(alignment:.leading,spacing:11){
                    cardTitle(1,"internaldrive")
                    row(diskInfo[0].0,diskInfo[0].1)
                    GeometryReader {g in
                        Capsule().fill(.orange.opacity(0.14)).overlay(alignment:.leading){
                            Capsule().fill(.orange).frame(width:g.size.width*CGFloat(r.used ?? 0)/100)
                        }
                    }.frame(height:7)
                    row(diskInfo[1].0,diskInfo[1].1)
                    row(diskInfo[2].0,diskInfo[2].1)
                }.panel()
            }
            VStack(alignment:.leading,spacing:10){
                cardTitle(2,"display")
                if h.gpu.isEmpty {monitorText(h.ready ? "系统未返回显卡信息":"正在读取显卡…")}
                fields(2)
            }.panel()
            monitorText("内存按应用、内核常驻和压缩内存估算。磁盘显示系统卷可用空间，不含可清除缓存。").font(.caption).foregroundStyle(.secondary)
        }
    }
    var drivers:some View {
        VStack(alignment:.leading,spacing:10){
            HStack{
                title("puzzlepiece.extension","已加载的常用驱动与内核扩展")
                Spacer()
                TextField("",text:$search,prompt:Text(verbatim:L10n.text("筛选类别或名称"))).frame(width:200)
            }
            monitorText("按内核扩展名称归类，未涵盖所有用户态驱动。未列出不代表缺失。").font(.caption).foregroundStyle(.secondary)
            if rows.isEmpty {monitorText(!h.ready ? "读取中…":h.drivers.isEmpty ? "系统没有返回可识别的已加载驱动":"没有匹配项")}
            ForEach(rows){d in
                Divider()
                HStack{
                    monitorText(d.group).foregroundColor(jade).frame(width:75,alignment:.leading)
                    Text(d.name).textSelection(.enabled);Spacer()
                    Text("v"+d.version).foregroundStyle(.secondary)
                    CopyInfo(name:d.name,text:line(d))
                }
            }
        }.panel()
    }
    var log:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                title("bell","最近事件")
                Spacer()
                Toggle(isOn:$onlyWarnings) {monitorText("只看告警")}
            }
            monitorText("连续 3 次采样达到阈值时记录告警。CPU、内存 90%，系统盘 95%。保留最近 200 条。").foregroundStyle(.secondary)
            if filtered.isEmpty {monitorText("暂无符合条件的事件")}
            ForEach(filtered){event in
                Divider()
                HStack{
                    Image(systemName:event.warning ? "exclamationmark.triangle.fill":"info.circle").foregroundColor(event.warning ? .orange:jade)
                    Text(verbatim:monitorValue(event.text))
                    Spacer()
                    Text(event.time.formatted(date:.abbreviated,time:.standard)).foregroundStyle(.secondary)
                    CopyInfo(name:"事件",text:line(event))
                }
            }
        }.panel()
    }
    var body:some View {
        let samples=Array(m.history.filter({r.time.timeIntervalSince($0.time)<=Double(minutes*60)}))
        VStack(spacing:14){
            HStack{
                monitorText("性能历史").font(.title3.bold())
                monitorText(m.storageError ? "本地记录读写异常":"每 3 秒采样 · 最近 24 小时").foregroundStyle(.secondary).font(.caption)
                Spacer()
                Picker("",selection:$minutes){
                    monitorText("15 分钟").tag(15);monitorText("1 小时").tag(60);monitorText("24 小时").tag(1440)
                }.labelsHidden().pickerStyle(.segmented).frame(width:232)
            }
            HStack(spacing:14){Trend(data:samples,cpu:true);Trend(data:samples,cpu:false)}
            HStack(spacing:24){
                ForEach(0..<3,id:\.self){i in
                    Button {tab=i} label:{
                        monitorText(["设备概况","常用驱动","事件告警"][i]).font(.system(size:14,weight:.semibold)).foregroundColor(tab==i ? jade:ink.opacity(0.65)).padding(.vertical,8)
                            .overlay(alignment:.bottom){if tab==i{Capsule().fill(jade).frame(height:3)}}
                    }
                }
                let warnings=m.events.filter{$0.warning}.count
                if warnings>0 {Text("\(warnings)").foregroundColor(.orange)}
                Spacer()
                CopyInfo(name:"当前页",text:pageText,label:"复制本页").id(tab)
                Button {insert(pageText)} label:{Label {monitorText("带入问诊")} icon:{Image(systemName:"text.bubble")}.foregroundColor(jade)}
                    .disabled(pageText.isEmpty).help(L10n.text("将当前页追加到问诊草稿，不自动发送"))
                if tab != 2 {Button {m.refresh()} label:{Label {monitorText("刷新配置")} icon:{Image(systemName:"arrow.clockwise")}.foregroundColor(jade)}}
            }.buttonStyle(.plain)
            ScrollView {
                Group {
                    if tab==0 {overview}
                    else if tab==1 {drivers}
                    else {log}
                }.padding(1)
            }.id(tab)
        }.padding(.horizontal,26).padding(.vertical,16)
    }
}
