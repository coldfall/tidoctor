import Foundation

enum MacHealth {
    private static func run(_ executable:String,_ arguments:[String])->String {
        String(decoding:Hardware.run(executable,arguments),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    }

    // Do not include full executable paths, arguments, environment or account names.
    static func safeName(_ raw:String)->String {
        let name=(raw as NSString).lastPathComponent
        return String(ConsultationEngine.redact(name).unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0)}.prefix(100))
    }

    struct ProcessRow {
        let name:String
        let cpu:Double
        let rss:Int64
    }
    static func parseProcesses(_ text:String)->[ProcessRow] {
        text.split(separator:"\n").compactMap { line in
            let columns=line.split(maxSplits:3,whereSeparator:{$0.isWhitespace})
            guard columns.count==4,Int(columns[0]) != nil,let cpu=Double(columns[1]),cpu.isFinite,cpu>=0,
                  let rss=Int64(columns[2]),rss>=0 else{return nil}
            let name=safeName(String(columns[3]))
            guard !name.isEmpty else{return nil}
            return ProcessRow(name:name,cpu:cpu,rss:rss)
        }
    }
    static func processes()->DiagnosticResult {
        let rows=parseProcesses(run("/bin/ps",["-axo","pid=,pcpu=,rss=,comm="]))
        guard !rows.isEmpty else{return DiagnosticResult(summary:"当前进程列表未能读取。原因未知。")}
        func format(_ rows:[ProcessRow])->String {
            rows.prefix(8).map{String(format:"%@ · CPU %.1f%% · 常驻内存 %.0f MiB",$0.name,$0.cpu,Double($0.rss)/1024)}.joined(separator:"\n")
        }
        let cpu=format(rows.sorted{$0.cpu>$1.cpu})
        let memory=format(rows.sorted{$0.rss>$1.rss})
        return DiagnosticResult(summary:"本次读取 \(rows.count) 个进程。CPU 排行（每核为 100%，可超过 100%）\n"+cpu+"\n常驻内存排行\n"+memory+"\nps 为近期占用估计，常驻内存包含共享页，不能直接相加或据此判定内存压力。")
    }

    static func memory()->DiagnosticResult {
        let pressure=run("/usr/bin/memory_pressure",["-Q"])
        let free=pressure.split(separator:"\n").first{ $0.contains("System-wide memory free percentage:") }
        let swap=run("/usr/sbin/sysctl",["-n","vm.swapusage"])
        let vm=run("/usr/bin/vm_stat",[])
        let keys=["Mach Virtual Memory Statistics:","Pages occupied by compressor:","Pages stored in compressor:","Swapins:","Swapouts:"]
        let stats=vm.split(separator:"\n").filter{line in keys.contains(where:line.hasPrefix)}
        var lines=[free.map(String.init) ?? "内存压力参考值未读取到"]
        lines.append(swap.isEmpty ? "交换空间未读取到": "交换空间："+swap)
        lines+=stats.map(String.init)
        lines.append("free percentage 是系统内存压力参考值，非普通空闲内存百分比；Swapins/Swapouts 为开机累计计数。")
        return DiagnosticResult(summary:lines.joined(separator:"\n"))
    }

    static func diskIO()->DiagnosticResult {
        let output=run("/usr/sbin/iostat",["-d","-c","2","-w","1"])
        let rows=output.split(separator:"\n")
        guard rows.count>=4 else{return DiagnosticResult(summary:"磁盘短时 I/O 统计未能读取。")}
        let devices=rows[0].split(whereSeparator:{$0.isWhitespace})
        let values=rows.last!.split(whereSeparator:{$0.isWhitespace})
        guard !devices.isEmpty,values.count==devices.count*3 else{return DiagnosticResult(summary:"I/O 采样格式无法识别。")}
        var lines=[String]()
        for (i,device) in devices.enumerated() {
            guard device.range(of:#"^disk[0-9]+$"#,options:.regularExpression) != nil,
                  let kb=Double(values[i*3]),let tps=Double(values[i*3+1]),let mb=Double(values[i*3+2]),
                  kb.isFinite,tps.isFinite,mb.isFinite else{continue}
            lines.append(String(format:"%@ · %.2f KB/次 · %.1f 次/秒 · %.2f MB/秒",String(device),kb,tps,mb))
        }
        return DiagnosticResult(summary:lines.isEmpty ? "没有可解析的磁盘 I/O 指标。":"最近约 1 秒磁盘 I/O（读写合计）\n"+lines.joined(separator:"\n")+"\n没有测量延迟、饱和度或单进程 I/O。")
    }

    static func network()->DiagnosticResult {
        let output=run("/usr/sbin/scutil",["--nwi"])
        guard !output.isEmpty else{return DiagnosticResult(summary:"系统网络状态未能读取。")}
        let lines=output.split(separator:"\n")
        let interfaces=lines.first{$0.contains("Network interfaces:")}?
            .components(separatedBy:":").last?.split(whereSeparator:{$0.isWhitespace})
            .filter{$0.range(of:#"^[a-zA-Z][a-zA-Z0-9]{0,15}$"#,options:.regularExpression) != nil}
            .joined(separator:", ") ?? ""
        let reachable=lines.contains{$0.contains("Reachable")}
        return DiagnosticResult(summary:"活动网络接口："+(interfaces.isEmpty ? "未报告":interfaces)+"。系统网络状态："+(reachable ? "报告 Reachable":"未报告 Reachable")+"。未主动连接外网，无法确认互联网、DNS 或目标站点实际可达。")
    }

    static func battery()->DiagnosticResult {
        let output=run("/usr/bin/pmset",["-g","batt"])
        let lines=output.split(separator:"\n")
        let power=lines.first.map{String($0)} ?? "电源状态未读取到"
        let battery=lines.dropFirst().compactMap{line -> String? in
            guard let range=line.range(of:#"[0-9]{1,3}%[^\n]*"#,options:.regularExpression) else{return nil}
            return String(line[range])
        }
        let raw=Hardware.run("/usr/sbin/system_profiler",["SPPowerDataType","-json","-timeout","8"])
        var health=[String]()
        if let root=try? JSONSerialization.jsonObject(with:raw) as? [String:Any],
           let reports=root["SPPowerDataType"] as? [[String:Any]] {
            for report in reports {
                for (key,label) in [("sppower_battery_cycle_count","循环次数"),("sppower_battery_health","系统报告健康状态"),("sppower_battery_max_capacity","最大容量")] {
                    for group in ["sppower_battery_health_info","sppower_battery_charge_info"] {
                        if let dict=report[group] as? [String:Any],let value=dict[key] {
                            health.append(label+"："+String(describing:value))
                        }
                    }
                }
            }
        }
        return DiagnosticResult(summary:([power]+(battery.isEmpty ? ["未报告内置电池"]:battery)+health).joined(separator:"\n"))
    }

    static func crashes()->DiagnosticResult {
        let fm=FileManager.default
        let dir=fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports",isDirectory:true)
        guard let files=try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]) else{return DiagnosticResult(summary:"用户崩溃报告目录未能读取。")}
        let since=Date().addingTimeInterval(-7*86400)
        let recent=files.compactMap{file -> (URL,Date)? in
            guard ["ips","crash"].contains(file.pathExtension.lowercased()),
                  let info=try? file.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]),
                  info.isRegularFile==true,info.isSymbolicLink != true,let date=info.contentModificationDate,date>=since else{return nil}
            return (file,date)
        }.sorted{$0.1>$1.1}
        var details=[String]()
        for (file,date) in recent.prefix(10) {
            guard let handle=try? FileHandle(forReadingFrom:file) else{continue}
            defer {try? handle.close()}
            guard let bytes=try? handle.read(upToCount:16384) else{continue}
            let text=String(decoding:bytes,as:UTF8.self)
            var name:String?,kind:String?
            if file.pathExtension.lowercased()=="ips",let header=text.split(separator:"\n").first,
               let obj=try? JSONSerialization.jsonObject(with:Data(header.utf8)) as? [String:Any] {
                name=obj["app_name"] as? String ?? obj["name"] as? String
                kind=obj["bug_type"] as? String
            } else {
                let lines=text.split(separator:"\n")
                if let line=lines.first(where:{$0.hasPrefix("Process:")}) {
                    name=String(line.dropFirst("Process:".count)).components(separatedBy:" [").first?.trimmingCharacters(in:.whitespaces)
                }
                if let line=lines.first(where:{$0.hasPrefix("Exception Type:")}) {
                    kind=String(line.dropFirst("Exception Type:".count)).trimmingCharacters(in:.whitespaces)
                }
            }
            guard let name,!name.isEmpty else{continue}
            let code=kind?.range(of:#"^[A-Za-z0-9_ ()-]{1,60}$"#,options:.regularExpression) != nil ? kind!:"未报告"
            details.append(date.formatted(date:.numeric,time:.shortened)+" · "+safeName(name)+" · "+code)
        }
        let summary="近 7 天用户诊断目录找到 \(recent.count) 份 IPS/Crash 报告，成功提取最近 \(details.count) 份摘要（IPS 也可能包含非崩溃诊断）。\n"+details.joined(separator:"\n")+"\n仅根据应用名称、报告日期和类型判断；未读取或上传调用栈。"
        return DiagnosticResult(summary:summary)
    }
}
