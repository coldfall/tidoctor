import Foundation

enum SecurityState:String {
    case enabled, disabled, partial, unknown
    var title:String {
        switch self {
        case .enabled:return "开启"
        case .disabled:return "关闭"
        case .partial:return "部分启用或状态变化中"
        case .unknown:return "未能确认"
        }
    }
}

struct SecurityReport {
    let firewall:SecurityState
    let fileVault:SecurityState
    let integrity:SecurityState
    let gatekeeper:SecurityState

    static func parse(firewall:String,fileVault:String,integrity:String,gatekeeper:String)->SecurityReport {
        func status(_ text:String,on:String,off:String)->SecurityState {
            let value=text.lowercased()
            if value.contains(off) {return .disabled}
            if value.contains(on) {return .enabled}
            return .unknown
        }
        let fw:SecurityState
        if firewall.contains("State = 0") {fw = .disabled}
        else if firewall.contains("State = 1") || firewall.contains("State = 2") {fw = .enabled}
        else {fw=status(firewall,on:"firewall is enabled",off:"firewall is disabled")}
        let vault:SecurityState
        if fileVault.lowercased().contains("progress") || fileVault.contains("正在") {vault = .partial}
        else {vault=status(fileVault,on:"filevault is on",off:"filevault is off")}
        let sip:SecurityState
        if integrity.lowercased().contains("custom configuration") || integrity.contains("自定义配置") {sip = .partial}
        else {sip=status(integrity,on:"status: enabled",off:"status: disabled")}
        return SecurityReport(firewall:fw,fileVault:vault,integrity:sip,
            gatekeeper:status(gatekeeper,on:"assessments enabled",off:"assessments disabled"))
    }

    static func read()->SecurityReport {
        parse(firewall:MacPulse.command("/usr/libexec/ApplicationFirewall/socketfilterfw",["--getglobalstate"],timeout:5) ?? "",
              fileVault:MacPulse.command("/usr/bin/fdesetup",["status"],timeout:5) ?? "",
              integrity:MacPulse.command("/usr/bin/csrutil",["status"],timeout:5) ?? "",
              gatekeeper:MacPulse.command("/usr/sbin/spctl",["--status"],timeout:5) ?? "")
    }

    var summary:String {
        "防火墙 \(firewall.title)，FileVault \(fileVault.title)，系统完整性保护\(integrity.title)，Gatekeeper \(gatekeeper.title)"
    }
    var detail:String {
        "应用防火墙 \(firewall.title)\nFileVault 磁盘加密 \(fileVault.title)\n系统完整性保护 \(integrity.title)\nGatekeeper 应用来源检查 \(gatekeeper.title)"
    }
}
