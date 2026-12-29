import Foundation
import SwiftUI

enum RepairAction: String {
    case refreshDNS
    var title:String {
        switch self {case .refreshDNS:return "刷新 DNS 缓存"}
    }
}

// Unknown results never qualify a repair for automatic proposal.
enum ProbeState:String {
    case passed, failed, unknown
    var title:String {
        switch self {case .passed:return "通过";case .failed:return "失败";case .unknown:return "未确认"}
    }
}

struct NetworkAssessment {
    let localRoute:Bool
    let dns:[ProbeState]
    let https:[ProbeState]
    var canProposeDNS:Bool {localRoute && dns.count==2 && dns.allSatisfy{$0 == .failed} && !https.contains(.passed)}
    var summary:String {
        [
            "系统报告网络路由："+(localRoute ? "可用":"未确认")+"。",
            "系统 DNS 解析（example.com、apple.com）："+dns.map(\.title).joined(separator:"、")+"。",
            "HTTPS 连接（example.com、www.apple.com）："+https.map(\.title).joined(separator:"、")+"。",
            "探测仅覆盖这些固定站点，无法证明所有网站均可访问。"
        ].joined(separator:"\n")
    }
}

enum NetworkProbe {
    // Only fixed host names are passed to the system resolver. A timeout is inconclusive.
    private static func dns(_ host:String)->ProbeState {
        let process=Process(),pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:"/usr/bin/dscacheutil")
        process.arguments=["-q","host","-a","name",host]
        process.standardOutput=pipe
        process.standardError=FileHandle.nullDevice
        do {try process.run()} catch {return .unknown}
        let deadline=Date().addingTimeInterval(5)
        while process.isRunning && Date()<deadline {Thread.sleep(forTimeInterval:0.05)}
        if process.isRunning {process.terminate();return .unknown}
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus==0 else{return .unknown}
        let output=String(decoding:data,as:UTF8.self)
        if output.contains("ip_address:") || output.contains("ipv6_address:") {return .passed}
        return .failed
    }
    private static func https(_ url:URL) async -> ProbeState {
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=6
        config.timeoutIntervalForResource=8
        config.httpCookieStorage=nil
        config.urlCache=nil
        let session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData)
        request.httpMethod="HEAD"
        do {
            let (_,response)=try await session.data(for:request)
            guard let http=response as? HTTPURLResponse else{return .unknown}
            return (200..<300).contains(http.statusCode) ? .passed : .unknown
        } catch {return .failed}
    }
    static func inspect() async -> NetworkAssessment {
        let local=Task.detached(priority:.utility) {
            let nwi=String(decoding:Hardware.run("/usr/sbin/scutil",["--nwi"]),as:UTF8.self)
            let reachable=nwi.contains("Reachable")
            return (reachable,["example.com","apple.com"].map(dns))
        }
        async let first=https(URL(string:"https://example.com/")!)
        async let second=https(URL(string:"https://www.apple.com/library/test/success.html")!)
        let (route,addresses)=await local.value
        return await NetworkAssessment(localRoute:route,dns:addresses,https:[first,second])
    }
}

actor NetworkClinic {
    private var cached:NetworkAssessment?
    func inspect() async -> NetworkAssessment {
        if let cached{return cached}
        let result=await NetworkProbe.inspect()
        cached=result
        return result
    }
    func latest()->NetworkAssessment? {cached}
}

struct RepairProposal:Identifiable {
    let id:UUID
    let action:RepairAction
    let assessment:NetworkAssessment
}

// The caller must obtain explicit confirmation for this exact action first.
enum RepairWorkflow {
    static func eligible(_ action:RepairAction, assessment:NetworkAssessment)->Bool {
        switch action {case .refreshDNS:return assessment.canProposeDNS}
    }
    private static func flushDNS()->Bool {
        let process=Process()
        process.executableURL=URL(fileURLWithPath:"/usr/bin/osascript")
        process.arguments=["-e","do shell script \"/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder\" with administrator privileges"]
        process.standardOutput=FileHandle.nullDevice
        process.standardError=FileHandle.nullDevice
        do {try process.run();process.waitUntilExit();return process.terminationStatus==0}
        catch {return false}
    }
    static func perform(_ proposal:RepairProposal) async -> String {
        guard eligible(proposal.action,assessment:proposal.assessment) else{return "当前证据不足，未执行修复。"}
        let before=await NetworkProbe.inspect()
        guard eligible(proposal.action,assessment:before) else {
            return "网络状态已变化，未刷新 DNS。请重新检查。\n"+before.summary
        }
        let success=await Task.detached(priority:.userInitiated) {flushDNS()}.value
        guard success else{return "系统未完成 DNS 刷新，可能取消了管理员授权或操作失败。请重新检查后再试。"}
        let after=await NetworkProbe.inspect()
        let outcome=after.dns.allSatisfy{$0 == .passed} ? "两个域名均已恢复解析。" : "解析尚未全部恢复，请继续检查网络或 DNS 服务。"
        return "已刷新 DNS 缓存并完成复查。"+outcome+"\n修复前\n"+before.summary+"\n修复后\n"+after.summary
    }
}

struct RepairConfirmationView:View {
    let proposal:RepairProposal
    let executionMode:Bool
    let enterMode:()->Void
    let confirm:()->Void
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Label("确认修复方案",systemImage:"wrench.and.screwdriver").font(.title2.bold())
            Text(proposal.action.title).font(.headline)
            Text("两个固定域名的系统 DNS 解析均未成功。刷新缓存可能解决过期解析，无法保证修复网络。")
            Text("此操作会清除系统 DNS 缓存并通知解析服务重新加载，可能需要管理员授权。不会修改 DNS 服务器配置。")
                .foregroundStyle(.secondary)
            Text("完成后将重新检查相同的 DNS 和 HTTPS 目标，并恢复安全模式。")
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消",role:.cancel){dismiss()}
                if executionMode {
                    Button("同意并执行",action:confirm).buttonStyle(.borderedProminent).tint(.red)
                } else {
                    Button("进入执行模式",action:enterMode).buttonStyle(.borderedProminent)
                }
            }
        }.padding(24).frame(width:460)
    }
}
