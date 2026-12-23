import Foundation

struct PulseFailure:Error { let message:String }

// Read-only collection behind each pulse check. Nothing here writes system state.
enum MacPulse {
    // Bounded execution of a fixed executable; a shell is never involved.
    static func command(_ path:String,_ arguments:[String],timeout:TimeInterval=20)->String? {
        let process=Process(),pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:path);process.arguments=arguments
        process.standardOutput=pipe;process.standardError=FileHandle.nullDevice
        let done=DispatchSemaphore(value:0)
        var data=Data()
        DispatchQueue.global(qos:.utility).async {data=pipe.fileHandleForReading.readDataToEndOfFile();done.signal()}
        do {try process.run()} catch {return nil}
        if done.wait(timeout:.now()+timeout) == .timedOut {process.terminate();_=done.wait(timeout:.now()+2);return nil}
        process.waitUntilExit()
        return String(decoding:data,as:UTF8.self)
    }
    static func field(_ text:String,_ key:String)->String? {
        text.split(separator:"\n").first{$0.contains(key)}.map{$0.components(separatedBy:key).last?.trimmingCharacters(in:.whitespaces) ?? ""}
    }
    static func run(_ check:PulseCheck,reading:Reading,history:[Reading]) async -> CheckOutcome {
        let started=Date()
        do {
            try Task.checkCancellation()
            let result=try collect(check,reading:reading,history:history)
            return CheckOutcome(status:.done,summary:result.0,detail:result.1,time:started)
        } catch is CancellationError {
            return CheckOutcome(status:.cancelled,summary:"已取消",time:started)
        } catch let failure as PulseFailure {
            return CheckOutcome(status:.failed,summary:"未能读取",failure:failure.message,time:started)
        } catch {
            return CheckOutcome(status:.failed,summary:"未能读取",failure:error.localizedDescription,time:started)
        }
    }

    private static func collect(_ check:PulseCheck,reading:Reading,history:[Reading]) throws ->(String,String) {
        let rows:[MacHealth.ProcessRow]
        if check == .processes {
            let ps=command("/bin/ps",["-axo","pid=,pcpu=,rss=,comm="]) ?? ""
            rows=MacHealth.parseProcesses(ps)
            guard !rows.isEmpty else {throw PulseFailure(message:"进程列表未能读取")}
        } else {rows=[]}
        switch check {
        case .hardware:
            let h=Hardware.load()
            guard h.ready else {throw PulseFailure(message:"system_profiler 未返回硬件信息")}
            var lines=["机型 "+h.machine,"系统 "+h.os,"处理器 "+h.cpu+" · "+h.cores,"内存 "+memoryCapacity(h.memory)]
            lines+=h.gpu.map{"显卡 "+$0}
            lines.append("系统盘 "+h.drive)
            if let displays=h.displays,!displays.isEmpty {lines+=displays.map{"显示器 "+$0}}
            else {lines.append("显示器信息未能识别")}
            return ("\(h.machine)，\(h.cpu)，内存 \(memoryCapacity(h.memory))",lines.joined(separator:"\n"))
        case .system:
            let version=(command("/usr/bin/sw_vers",["-productVersion"]) ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            let build=(command("/usr/bin/sw_vers",["-buildVersion"]) ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            guard !version.isEmpty else {throw PulseFailure(message:"sw_vers 未返回系统版本")}
            let boot=command("/usr/sbin/sysctl",["-n","kern.boottime"]).flatMap{text->TimeInterval? in
                guard let range=text.range(of:#"sec = [0-9]+"#,options:.regularExpression) else{return nil}
                return Double(text[range].dropFirst(6))
            }
            var lines=["macOS "+version+"（构建 "+build+"）","内核 "+(command("/usr/bin/uname",["-r"]) ?? "").trimmingCharacters(in:.whitespacesAndNewlines)]
            if let boot {
                let up=Date().timeIntervalSince1970-boot
                let hours=Int(up/3600)
                lines.append("已连续运行 "+(hours>=24 ? "\(hours/24) 天 \(hours%24) 小时":"\(hours) 小时 \(Int(up)%3600/60) 分"))
            }
            var updates=0
            if let listing=command("/usr/sbin/softwareupdate",["-l"],timeout:25) {
                updates=listing.split(separator:"\n").filter{$0.hasPrefix("* Label")}.count
                lines.append(updates == 0 ? "没有检测到待安装的系统更新":"检测到 "+String(updates)+" 个待安装的更新")
            } else {lines.append("更新状态未能读取（检查超时或无网络）")}
            let updateSummary=lines.last ?? ""
            return ("macOS "+version+"，"+(updateSummary.contains("未能读取") ? "更新状态未能读取":(updates == 0 ? "无待安装更新":"有 \(updates) 个待安装更新")),lines.joined(separator:"\n"))
        case .cpu:
            guard reading.cpu != nil else {throw PulseFailure(message:"当前处理器读数不可用")}
            let peak=history.compactMap{$0.cpu}.max()
            let detail="当前占用 \(pct(reading.cpu))\n近期峰值 "+(peak.map{"\($0)%"} ?? "无采样")
            return ("当前占用 \(pct(reading.cpu))，近期峰值 "+(peak.map{"\($0)%"} ?? "—"),detail)
        case .memory:
            guard reading.ram != nil else {throw PulseFailure(message:"当前内存读数不可用")}
            let memory=MacHealth.memory()
            let swap=command("/usr/sbin/sysctl",["-n","vm.swapusage"]) ?? ""
            let used=swap.range(of:#"used = [^ ]+"#,options:.regularExpression).map{String(swap[$0]).dropFirst(7)}
            let total=swap.range(of:#"total = [^ ]+"#,options:.regularExpression).map{String(swap[$0]).dropFirst(8)}
            let swapLine=(used ?? "—")+(total.map{" / "+$0} ?? "")
            return ("当前占用 \(pct(reading.ram))，交换空间已用 "+swapLine,memory.summary)
        case .disk:
            let report=DiskReport.scan(budget:20)
            var lines=[report.summary]
            if let list=command("/usr/sbin/diskutil",["list"]) {
                let volumes=list.split(separator:"\n").filter{$0.contains("Volume") || $0.contains("Container")}
                if !volumes.isEmpty {lines.append("分区与容器\n"+volumes.map{$0.trimmingCharacters(in:.whitespaces)}.joined(separator:"\n"))}
            }
            let info=command("/usr/sbin/diskutil",["info","disk0"]) ?? ""
            lines.append("SMART 状态："+(field(info,"SMART Status:") ?? "系统未报告"))
            lines.append(MacHealth.diskIO().summary)
            return (report.summary.components(separatedBy:"\n").first ?? "磁盘信息已读取",lines.joined(separator:"\n"))
        case .apps:
            let fm=FileManager.default
            let locations=[("/Applications","应用程序"),("/System/Applications","系统应用"),(fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path,"个人应用目录")]
            var apps=[String](),counts=[String]()
            for (path,label) in locations {
                guard let files=try? fm.contentsOfDirectory(at:URL(fileURLWithPath:path),includingPropertiesForKeys:nil) else {counts.append(label+"未能读取");continue}
                let found=files.filter{$0.pathExtension == "app"}.sorted{$0.lastPathComponent<$1.lastPathComponent}
                counts.append(label+" "+String(found.count)+" 项")
                for app in found {
                    let version=Bundle(url:app)?.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "未知"
                    apps.append(app.lastPathComponent+"  "+version+"  ·  "+label)
                }
            }
            guard !apps.isEmpty else {throw PulseFailure(message:"应用目录未能读取")}
            return (counts.joined(separator:"，"),apps.prefix(80).joined(separator:"\n")+(apps.count>80 ? "\n其余 "+String(apps.count-80)+" 项已保存在软件清单快照中":""))
        case .startup:
            let report=StartupReport.read()
            return (report.summary.components(separatedBy:"\n").first ?? "启动项已读取",report.summary+"\n\n"+report.names)
        case .processes:
            let result=MacHealth.processes()
            return ("共读取 "+String(rows.count)+" 个进程",result.summary)
        case .network:
            let dns=command("/usr/sbin/scutil",["--dns"]) ?? ""
            let servers=Set(dns.split(separator:"\n").compactMap{line->String? in
                guard line.contains("nameserver[") else{return nil}
                return line.components(separatedBy:": ").last
            }).sorted()
            let proxy=command("/usr/sbin/scutil",["--proxy"]) ?? ""
            let proxyOn=["HTTPEnable: 1","HTTPSEnable: 1","SOCKSEnable: 1"].contains{proxy.contains($0)}
            var detail=MacHealth.network().summary
            if !servers.isEmpty {detail+="\nDNS 服务器 "+servers.joined(separator:"、")}
            detail+="\n系统代理："+(proxyOn ? "已启用":"未启用")
            return (MacHealth.network().summary.components(separatedBy:"。").first ?? "网络状态已读取",detail)
        case .battery:
            let result=MacHealth.battery()
            return (result.summary.components(separatedBy:"\n").first ?? "电池状态已读取",result.summary)
        case .thermal:
            let therm=command("/usr/bin/pmset",["-g","therm"]) ?? ""
            guard let limit=field(therm,"CPU_Speed_Limit") else {throw PulseFailure(message:"pmset 未返回散热限速状态")}
            let detail="处理器速度限制 "+limit+"%\n本项通过系统限速状态判断，未读取温度传感器和风扇转速。"
            return ("处理器速度限制 "+limit+"%"+(limit == "100" ? "，未检测到降频":""),detail)
        case .crashes:
            let result=MacHealth.crashes()
            return (result.summary.components(separatedBy:"\n").first ?? "崩溃记录已读取",result.summary)
        case .security:
            let report=SecurityReport.read()
            return (report.summary,report.detail)
        case .backup:
            var lines=[String]()
            if let destinations=command("/usr/bin/tmutil",["destinationinfo"]),!destinations.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                lines.append("备份目标\n"+destinations.trimmingCharacters(in:.whitespacesAndNewlines))
            } else {lines.append("未读取到 Time Machine 备份目标")}
            if let latest=command("/usr/bin/tmutil",["latestbackup"]),let range=latest.range(of:#"\d{4}-\d{2}-\d{2}-\d{6}"#,options:.regularExpression) {
                lines.append("最近备份 "+latest[range])
                return ("最近备份 "+latest[range],lines.joined(separator:"\n"))
            }
            lines.append("最近备份未能读取，可能需要完全磁盘访问权限或尚未完成首次备份")
            return ("未能读取最近备份时间",lines.joined(separator:"\n"))
        }
    }

    static func notices(_ checks:[PulseCheck:CheckOutcome],reading:Reading)->[PulseNotice] {
        var notices=[PulseNotice]()
        func add(_ check:PulseCheck,_ text:String) {
            notices.append(PulseNotice(check:check,text:text))
        }
        func done(_ check:PulseCheck)->CheckOutcome? {checks[check].flatMap{$0.isDone ? $0:nil}}
        if let cpu=reading.cpu,cpu>=90 {add(.cpu,"处理器当前占用 \(cpu)%")}
        if let ram=reading.ram,ram>=90 {add(.memory,"内存当前占用 \(ram)%")}
        if reading.total>0,reading.free>=0,Double(reading.free)/Double(reading.total)<0.1 {
            add(.disk,"系统盘可用空间仅 \(Int((100*Double(reading.free)/Double(reading.total)).rounded()))%（\(capacity(reading.free))）")
        }
        if let s=done(.system),s.summary.contains("有 "),s.summary.contains("个待安装更新") {add(.system,s.summary)}
        if let b=done(.battery),let health=b.detail?.components(separatedBy:"\n").first(where:{$0.hasPrefix("系统报告健康状态：")}),
           !health.contains("正常"),!health.lowercased().contains("normal") {
            add(.battery,"电池健康状态需要留意")
        }
        if let t=done(.thermal),let limit=Int(t.summary.components(separatedBy:CharacterSet.decimalDigits.inverted).joined()),limit<100 {
            add(.thermal,t.summary)
        }
        if let c=done(.crashes),let range=c.summary.range(of:#"找到 [0-9]+ 份"#,options:.regularExpression),
           let count=Int(c.summary[range].filter(\.isNumber)),count>0 {
            add(.crashes,"近 7 天发现 \(count) 份 IPS/Crash 报告，部分可能为非崩溃诊断")
        }
        if let s=done(.security) {
            if s.summary.contains("防火墙 关闭") {add(.security,"应用防火墙已关闭")}
            if s.summary.contains("FileVault 关闭") {add(.security,"FileVault 磁盘加密已关闭")}
            if s.summary.contains("系统完整性保护关闭") {add(.security,"系统完整性保护已关闭")}
            if s.summary.contains("未能确认") {add(.security,"部分系统安全状态未能确认")}
        }
        if let b=done(.backup) {
            let format=DateFormatter();format.dateFormat="yyyy-MM-dd-HHmmss";format.locale=Locale(identifier:"en_US_POSIX")
            if let stamp=b.summary.components(separatedBy:" ").last,let date=format.date(from:stamp) {
                if Date().timeIntervalSince(date)>7*86400 {add(.backup,"Time Machine 最近备份已是 "+String(Int(Date().timeIntervalSince(date)/86400))+" 天前")}
            } else {add(.backup,"未能读取到 Time Machine 最近备份")}
        }
        return notices
    }

    // Snapshot facts offered to consultations; no application, process or account names.
    static func archiveSummary(_ checks:[PulseCheck:CheckOutcome])->String {
        [PulseCheck.hardware,.system,.memory,.disk,.startup,.battery,.thermal,.security,.backup].compactMap{check in
            guard let outcome=checks[check],outcome.isDone else{return nil}
            return check.title+"（"+outcome.time.formatted(date:.abbreviated,time:.shortened)+"）："+outcome.summary
        }.joined(separator:"\n")
    }
}
