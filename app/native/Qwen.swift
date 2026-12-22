import Foundation

private final class NoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
}

enum Qwen {
    static let label="Qwen4-Max"
    typealias JSON=[String:Any]
    enum Failure:Error {case config, http(Int), invalid}
    struct Answer {
        let text:String
        let input:Int
        let output:Int
        let tool:String?
    }

    // Local developer build only. Never accept an arbitrary API destination from a file.
    static func credentials() throws -> (URL,String) {
        let source=Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("source")
        guard let files=try? FileManager.default.contentsOfDirectory(at:source,includingPropertiesForKeys:nil)
            .filter({$0.lastPathComponent.hasPrefix("钛医院-apiKey-") && $0.pathExtension=="csv"}),
            files.count==1,let csv=try? String(contentsOf:files[0],encoding:.utf8) else {throw Failure.config}
        var fields=[String:String]()
        for row in csv.split(whereSeparator:{$0.isNewline}) {
            let pair=row.split(separator:",",maxSplits:1).map{String($0).trimmingCharacters(in:CharacterSet(charactersIn:"\" "))}
            if pair.count==2 {fields[pair[0]]=pair[1]}
        }
        guard let key=fields["apiKey"],key.hasPrefix("sk-"),!key.contains(where:{$0.isWhitespace}),
              let base=fields["openAiCompatible"],
              base.range(of:#"^https://ws-[a-z0-9]+\.cn-beijing\.maas\.aliyuncs\.com/compatible-mode/v1$"#,options:.regularExpression) != nil,
              let url=URL(string:base+"/chat/completions") else {throw Failure.config}
        return (url,key)
    }

    static func redact(_ question:String)->String {
        var result=question
        for pattern in [#"(?i)(sk-[\w.-]+|bearer\s+\S+|[\w.+-]+@[\w.-]+|(?:api[_-]?key|password|token|密钥|密码)\s*[:=：]\s*\S+)"#,
                        #"(?:/Users/|~/|/Volumes/)[^\n]+"#,#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#] {
            result=result.replacingOccurrences(of:pattern,with:"[已隐藏]",options:.regularExpression)
        }
        return result
    }

    static func consult(_ question:String,route:ComputerScope,status:String,trend:String?=nil,fixture:String?=nil) async throws -> Answer {
        let (url,key)=try credentials()
        let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        let disk=route == .disk
        let name=trend != nil ? "daily_metrics":disk ? "disk_summary":"system_status"
        let function:JSON=["name":name,"description":trend != nil ? "获取最近七个有采样的往日 CPU、内存和磁盘每日汇总，仅覆盖实际采样时段":disk ? "获取本机系统盘总量、可用、未归类及四类目录占用摘要":"获取本机 CPU、内存占用和磁盘可用空间",
                           "parameters":["type":"object","properties":JSON(),"additionalProperties":false] as JSON]
        let rules="""
        你是钛医院的钛医，自称老夫，称用户您。只回答 Mac 电脑管理、故障排查和硬件问题。其他请求只回答：\(ComputerScope.message)
        涉及本机现状必须先调用提供的只读工具。只根据返回数据判断，不编造软件、进程、登录项、可释放量或工具结果。
        不提供命令、脚本、外部链接，不要求用户提交隐私信息。不能修改、删除或执行。分清已知与推断，优先给出安全的图形界面检查步骤，必要时追问用途。不要笼统宣称缓存可以安全清理，提醒先确认离线内容。每次仅接收本轮信息，不承诺能自动查看其他目录。用简短中文纯文本，禁止 Markdown，250字以内。
        """
        var messages:[JSON]=[["role":"system","content":rules],["role":"user","content":redact(question)]]
        var input=0,output=0
        for round in 0...1 {
            try Task.checkCancellation()
            var body:JSON=["model":"qwen4-max","messages":messages,"enable_thinking":false,"max_tokens":650]
            if round==0 {body["tools"]=[["type":"function","function":function] as JSON]}
            var req=URLRequest(url:url,timeoutInterval:40)
            req.httpMethod="POST"
            req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody=try JSONSerialization.data(withJSONObject:body)
            let (data,response)=try await session.data(for:req)
            guard let http=response as? HTTPURLResponse else {throw Failure.invalid}
            guard http.statusCode==200 else {throw Failure.http(http.statusCode)}
            guard let raw=try JSONSerialization.jsonObject(with:data) as? JSON,
                  let choice=(raw["choices"] as? [JSON])?.first,
                  let message=choice["message"] as? JSON else {throw Failure.invalid}
            let usage=raw["usage"] as? JSON
            input += usage?["prompt_tokens"] as? Int ?? 0
            output += usage?["completion_tokens"] as? Int ?? 0
            guard let calls=message["tool_calls"] as? [JSON],!calls.isEmpty else {
                guard let text=message["content"] as? String,!text.isEmpty else {throw Failure.invalid}
                return Answer(text:text,input:input,output:output,tool:round==1 ? name:nil)
            }
            guard round==0,calls.count==1,let id=calls[0]["id"] as? String,
                  let f=calls[0]["function"] as? JSON,f["name"] as? String==name,
                  let args=f["arguments"] as? String,
                  let params=try JSONSerialization.jsonObject(with:Data(args.utf8)) as? JSON,params.isEmpty else {throw Failure.invalid}
            try Task.checkCancellation()
            let evidence:String
            if let fixture {evidence=fixture}
            else if let trend {evidence=trend.isEmpty ? "没有历史采样汇总":trend}
            else if disk {
                let report=DiskReport.scan()
                evidence=report.summary.components(separatedBy:"\n\n").first!+"\nAPFS 共享块可能重复，不能估算释放量。"
            } else {evidence=status}
            messages.append(["role":"assistant","content":"","tool_calls":calls])
            messages.append(["role":"tool","tool_call_id":id,"content":evidence])
        }
        throw Failure.invalid
    }
}
