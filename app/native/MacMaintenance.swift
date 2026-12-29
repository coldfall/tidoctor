import Foundation

// Fixed, read-only system queries. Do not return account names, job owners or backup paths.
enum MacMaintenance {
    static func updateTroubleshooting()->String {
        let free=(try? URL(fileURLWithPath:"/").resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        let network=MacPulse.command("/usr/sbin/scutil",["--nwi"],timeout:5) ?? ""
        let logs=MacPulse.command("/usr/bin/log",["show","--last","10m","--style","compact","--predicate","process == \"softwareupdated\" AND messageType == error"],timeout:15)
        var lines=["系统盘可用空间："+(free.map{ByteCountFormatter.string(fromByteCount:$0,countStyle:.file)} ?? "未能读取"),
                   "系统网络路由："+(network.contains("Reachable") ? "可用" : "未确认")]
        if let logs {
            if logs.contains("NSURLErrorDomain") {lines.append("近期更新日志含网络错误线索，请检查网络和代理。")}
            else if logs.contains("SUErrorDomain") {lines.append("近期更新日志含更新错误线索，请在系统更新设置中查看详情。")}
            else {lines.append("未识别到可分类的近期更新错误。")}
        } else {lines.append("近期更新日志未能读取。")}
        lines.append("日志线索不能确认根因。安装或重启操作请在系统设置中确认。")
        return lines.joined(separator:"\n")
    }
    static func wifi()->DiagnosticResult {
        guard let ports=MacPulse.command("/usr/sbin/networksetup",["-listallhardwareports"],timeout:10) else {
            return DiagnosticResult(summary:"未能读取网络硬件端口。")
        }
        let lines=ports.components(separatedBy:"\n")
        var devices=[String]()
        for (index,line) in lines.enumerated() where line == "Hardware Port: Wi-Fi" {
            if index+1 < lines.count,lines[index+1].hasPrefix("Device: ") {
                let device=String(lines[index+1].dropFirst("Device: ".count))
                if device.range(of:#"^en[0-9]+$"#,options:.regularExpression) != nil {devices.append(device)}
            }
        }
        guard !devices.isEmpty else{return DiagnosticResult(summary:"未发现可识别的 Wi-Fi 硬件端口。")}
        let states=devices.map { device -> String in
            let raw=MacPulse.command("/usr/sbin/networksetup",["-getairportpower",device],timeout:10) ?? ""
            let state=raw.contains(": On") ? "开启" : raw.contains(": Off") ? "关闭" : "未能确认"
            return device+" · "+state
        }
        return DiagnosticResult(summary:"Wi-Fi 电源状态\n"+states.joined(separator:"\n")+"\n此检查未扫描附近网络或读取网络密码。")
    }

    static func vpn()->DiagnosticResult {
        guard let raw=MacPulse.command("/usr/sbin/scutil",["--nc","list"],timeout:10),!raw.isEmpty else {
            return DiagnosticResult(summary:"未能读取系统 VPN 连接列表。第三方应用的连接可能不在此列表中。")
        }
        let rows=raw.split(separator:"\n")
        let connected=rows.filter{$0.contains("(Connected)")}.count
        let connecting=rows.filter{$0.contains("(Connecting)")}.count
        let disconnected=rows.filter{$0.contains("(Disconnected)")}.count
        return DiagnosticResult(summary:"系统 VPN 连接 · 已连接 \(connected)，连接中 \(connecting)，已断开 \(disconnected)。\n未验证隧道实际连通性，部分第三方 VPN 不会出现在系统列表中。")
    }
    static func printers()->DiagnosticResult {
        guard let raw=MacPulse.command("/usr/bin/lpstat",["-l","-p"],timeout:10), !raw.isEmpty else {
            return DiagnosticResult(summary:"未读取到打印机状态。可能未配置打印机或打印服务不可用。")
        }
        let printers=PrinterStatusParser.parse(raw).map { printer in
            let reasons=printer.reasons.isEmpty ? "" : "（"+printer.reasons.joined(separator:", ")+"）"
            return printer.name+" · "+printer.state.description+reasons
        }
        let jobs=MacPulse.command("/usr/bin/lpstat",["-o"],timeout:10)
        let count=jobs.map{$0.split(separator:"\n").filter{!$0.trimmingCharacters(in:.whitespaces).isEmpty}.count}
        let status=printers.isEmpty ? "打印机状态未能解析" : printers.joined(separator:"\n")
        return DiagnosticResult(summary:status+"\n排队任务："+(count.map(String.init) ?? "未能读取")+"。系统队列状态不能证明设备物理在线。未取消任务或重启服务。")
    }

    static func backup()->DiagnosticResult {
        let destinations=MacPulse.command("/usr/bin/tmutil",["destinationinfo"],timeout:15) ?? ""
        let latest=MacPulse.command("/usr/bin/tmutil",["latestbackup"],timeout:20) ?? ""
        let status=MacPulse.command("/usr/bin/tmutil",["status"],timeout:15) ?? ""
        let count=destinations.split(separator:"\n").filter{$0.trimmingCharacters(in:.whitespaces).hasPrefix("ID")}.count
        let date=latest.range(of:#"\d{4}-\d{2}-\d{2}-\d{6}"#,options:.regularExpression).map{String(latest[$0])}
        let running=status.range(of:#"Running\s*=\s*1"#,options:.regularExpression) != nil
        let idle=status.range(of:#"Running\s*=\s*0"#,options:.regularExpression) != nil
        return DiagnosticResult(summary:"Time Machine 目标："+(count>0 ? String(count) : "未能确认")+"\n最近备份："+(date ?? "未能读取")+"\n备份运行状态："+(running ? "运行中" : idle ? "未运行" : "未能确认")+"\n未读取到备份不代表数据已丢失，可能需要磁盘访问权限。此检查未验证备份完整性。")
    }

    static func updates()->DiagnosticResult {
        guard let raw=MacPulse.command("/usr/sbin/softwareupdate",["-l"],timeout:90) else {
            return DiagnosticResult(summary:"系统更新查询超时或无法执行。未安装更新。")
        }
        let labels=raw.split(separator:"\n").filter{$0.contains("Label:") || $0.hasPrefix("* ")}.prefix(15).map{String($0)}
        if !labels.isEmpty {return DiagnosticResult(summary:"系统报告的可用更新\n"+labels.joined(separator:"\n")+"\n未安装更新。")}
        if raw.lowercased().contains("no new software available") {
            return DiagnosticResult(summary:"系统报告没有新的软件更新。")
        }
        return DiagnosticResult(summary:"未能确认更新列表。请在系统设置中核对网络与更新状态。")
    }
}
