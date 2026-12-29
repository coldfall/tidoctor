import Foundation

enum PrinterConnectionState:String {
    case offline, connecting, paused, attention, idle, printing, unknown

    var description:String {
        switch self {
        case .offline:return "脱机，系统报告无法连接打印机"
        case .connecting:return "正在连接或查找打印机，尚未确认在线"
        case .paused:return "队列已暂停"
        case .attention:return "打印机报告需要处理的故障"
        case .idle:return "队列空闲，设备在线状态未确认"
        case .printing:return "队列正在处理任务，设备在线状态未确认"
        case .unknown:return "设备连接状态未确认"
        }
    }
}

struct PrinterStatus {
    let name:String
    let state:PrinterConnectionState
    let reasons:[String]
}

enum PrinterStatusParser {
    // CUPS localizes lpstat headings, but IPP reason keywords remain stable.
    static func parse(_ output:String)->[PrinterStatus] {
        var blocks=[[String]]()
        for line in output.components(separatedBy:.newlines) {
            if line.hasPrefix("printer ") || line.hasPrefix("打印机") {
                blocks.append([line])
            } else if !blocks.isEmpty {
                blocks[blocks.count-1].append(line)
            }
        }
        return blocks.compactMap { lines in
            guard let header=lines.first else{return nil}
            let description=lines.compactMap { line -> String? in
                let value=line.trimmingCharacters(in:.whitespaces)
                for prefix in ["Description:","描述：","描述:"] where value.hasPrefix(prefix) {
                    return String(value.dropFirst(prefix.count)).trimmingCharacters(in:.whitespaces)
                }
                return nil
            }.first
            let fallback:String
            if header.hasPrefix("printer ") {
                fallback=header.split(whereSeparator:{$0.isWhitespace}).dropFirst().first.map(String.init) ?? "打印机"
            } else {
                let rest=String(header.dropFirst("打印机".count))
                fallback=String(rest.prefix{ $0.isASCII && ($0.isLetter || $0.isNumber || "_-.".contains($0)) })
            }
            let alerts=lines.filter {
                let line=$0.trimmingCharacters(in:.whitespaces)
                return line.hasPrefix("Alerts:") || line.hasPrefix("警报：") || line.hasPrefix("警报:") ||
                    line.hasPrefix("State Reasons:") || line.hasPrefix("Printer State Reasons:")
            }.joined(separator:" ").lowercased()
            let known=["offline-report","printer-offline","offline","connecting-to-device",
                       "paused","media-empty","media-jam","door-open","cover-open",
                       "marker-supply-empty","toner-empty","other-error","connecting-to-server"]
            let tokens=alerts.split(whereSeparator:{ !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init)
            let reasons=Array(Set(tokens.filter { token in
                known.contains(token) || (token.contains("-") && token.count<=64 &&
                    token.range(of:#"^[a-z]+(?:-[a-z0-9]+)+$"#,options:.regularExpression) != nil)
            })).sorted().prefix(12)
            let state:PrinterConnectionState
            if reasons.contains(where:{["offline-report","printer-offline","offline"].contains($0)}) {state = .offline}
            else if reasons.contains("paused") || header.contains("已停用") || header.contains(" disabled") {state = .paused}
            else if reasons.contains(where:{$0.contains("connecting")}) {state = .connecting}
            else if !reasons.isEmpty {state = .attention}
            else if header.contains(" idle") || header.contains("空闲") {state = .idle}
            else if header.contains(" printing") || header.contains("正在打印") {state = .printing}
            else {state = .unknown}
            return PrinterStatus(name:description.flatMap{$0.isEmpty ? nil:$0} ?? (fallback.isEmpty ? "打印机":fallback),
                                 state:state,reasons:Array(reasons))
        }
    }
}
