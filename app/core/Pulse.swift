import Foundation

// Platform-neutral catalog of a full local pulse. Each check is stored and aged independently.
enum PulseCheck:String,CaseIterable,Codable {
    case hardware, system, cpu, memory, disk, apps, startup, processes, network, battery, thermal, crashes, security, backup
    static var routine:[PulseCheck] {allCases.filter{$0 != .processes}}

    var title:String {
        switch self {
        case .hardware:return "硬件配置"
        case .system:return "操作系统"
        case .cpu:return "处理器负载"
        case .memory:return "内存使用"
        case .disk:return "磁盘状态"
        case .apps:return "已安装软件"
        case .startup:return "启动项与后台服务"
        case .processes:return "运行进程"
        case .network:return "网络状态"
        case .battery:return "电池状态"
        case .thermal:return "温度与散热"
        case .crashes:return "系统异常"
        case .security:return "系统安全"
        case .backup:return "备份状态"
        }
    }
}

enum CheckStatus:String,Codable {
    case done, failed, unsupported, cancelled
}

struct CheckOutcome:Codable,Equatable {
    let status:CheckStatus
    var summary:String
    var detail:String?
    var failure:String?
    var previous:Date?
    let time:Date

    static func failed(_ failure:String,previous:CheckOutcome?,now:Date=Date())->CheckOutcome {
        CheckOutcome(status:.failed,summary:"未能读取",failure:failure,previous:previous?.time,time:now)
    }
    static func unsupported(_ reason:String,now:Date=Date())->CheckOutcome {
        CheckOutcome(status:.unsupported,summary:"不支持",failure:reason,time:now)
    }
    var isDone:Bool {status == .done}
}

enum PulseEvent {
    case outcome(PulseCheck,CheckOutcome)
    case finished(cancelled:Bool)
}

struct PulseNotice:Codable,Equatable {
    let check:PulseCheck
    let text:String
}

struct PulseReport:Codable,Equatable {
    let time:Date
    let trigger:String
    var finished:Date?
    var cancelled=false
    var checks:[String:CheckOutcome]
    var notices:[PulseNotice]
    var reading:Reading?
    var summary:String
    var details:String

    init(time:Date=Date(),trigger:String,reading:Reading?=nil) {
        self.time=time;self.trigger=trigger;self.reading=reading
        checks=[:];notices=[];summary="";details=""
    }
    var completed:Int {PulseCheck.routine.filter{checks[$0.rawValue]?.isDone == true}.count}
    var unreadable:Int {checks.values.filter{$0.status == .failed}.count}
    var current:PulseCheck? {PulseCheck.routine.first{checks[$0.rawValue] == nil}}

    static func progress(_ report:PulseReport,current:PulseCheck?,now:Date=Date())->String {
        var head="老夫正在为您的电脑进行一次全面把脉，请稍候……（已完成 \(report.completed)/\(PulseCheck.routine.count) 项"
        if let current {head+="，正在检查"+current.title}
        head+="，已用时 "+elapsed(now.timeIntervalSince(report.time))+"）"
        var lines=[head]
        for check in PulseCheck.routine {
            if let outcome=report.checks[check.rawValue] {
                switch outcome.status {
                case .done:lines.append("✓ "+check.title+"检查完成，"+outcome.summary)
                case .failed:lines.append("✕ "+check.title+"检查未能完成，"+(outcome.failure ?? "原因未知"))
                case .unsupported:lines.append("－ "+check.title+"："+(outcome.failure ?? "此平台不支持"))
                case .cancelled:lines.append("－ "+check.title+"检查已取消")
                }
            } else if check == current {
                lines.append("⟳ 正在检查"+check.title+"……")
            }
        }
        let order=PulseCheck.routine
        let upcoming=current.flatMap{order.firstIndex(of:$0)}.map{order[order.index(after:$0)...]} ?? order[...]
        let remaining=upcoming.filter{report.checks[$0.rawValue] == nil}
        if let next=remaining.first {lines.append("○ 等待检查"+next.title+(remaining.count>1 ? "等 \(remaining.count) 项":""))}
        return lines.joined(separator:"\n")
    }

    static func compose(_ report:PulseReport,now:Date=Date())->PulseReport {
        var r=report
        r.finished=now
        let duration=elapsed(now.timeIntervalSince(report.time))
        var head=r.cancelled
            ? "本次把脉已取消，已完成 \(r.completed) 项检查，结果已保存。"
            : "老夫已完成本次把脉，用时 "+duration+"。"
        if r.unreadable>0 {head+=r.checks.values.contains{$0.status == .failed && $0.previous != nil} ? "有 \(r.unreadable) 项未能读取，已沿用上次成功的数据并标注时间。":"有 \(r.unreadable) 项未能读取。"}
        head+="\n整体状态："+(r.notices.isEmpty ? "目前未见需要特别留意的事项。" : "发现 \(r.notices.count) 项需要留意")
        if let reading=r.reading {head+="\n当前读数：CPU "+pct(reading.cpu)+"，内存 "+pct(reading.ram)+"，系统盘可用 "+capacity(reading.free)}
        r.summary=([head]+r.notices.map{"• "+$0.text}).joined(separator:"\n")
        var lines=[String]()
        for check in PulseCheck.routine {
            guard let outcome=r.checks[check.rawValue] else {
                lines.append(check.title+" · 未检查")
                continue
            }
            var line=check.title+" · "+outcome.time.formatted(date:.abbreviated,time:.standard)
            switch outcome.status {
            case .done:break
            case .failed,.cancelled:line+=" · 本次未能读取（"+(outcome.failure ?? "已取消")+"）"
            case .unsupported:line+=" · 不支持（"+(outcome.failure ?? "")+"）"
            }
            if let previous=outcome.previous {line+="，沿用 "+previous.formatted(date:.abbreviated,time:.standard)+" 的数据"}
            if let detail=outcome.detail,!detail.isEmpty {line+="\n"+detail}
            lines.append(line)
        }
        r.details=lines.joined(separator:"\n\n")
        return r
    }

    static func elapsed(_ interval:TimeInterval)->String {
        let seconds=Int(interval.rounded())
        return seconds<60 ? "\(seconds) 秒" : "\(seconds/60) 分 \(seconds%60) 秒"
    }
}
