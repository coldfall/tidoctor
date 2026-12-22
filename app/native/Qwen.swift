import Foundation

private final class NoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
}

final class Qwen:ConsultationModel {
    static let label="Qwen4-Max"
    typealias JSON=[String:Any]
    enum Failure:Error {case config, http(Int), invalid}
    // Local developer build only. Never accept an arbitrary API destination from a file.
    static func credentials() throws -> (URL,String) {
        let config=URL.applicationSupportDirectory.appendingPathComponent("TiDoctor/qwen.csv")
        let source=Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("source")
        let file:URL
        if FileManager.default.fileExists(atPath:config.path) {
            file=config
        } else {
            guard Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent=="app",
                  let files=try? FileManager.default.contentsOfDirectory(at:source,includingPropertiesForKeys:nil)
            .filter({$0.lastPathComponent.hasPrefix("钛医院-apiKey-") && $0.pathExtension=="csv"}),
                  files.count==1 else {throw Failure.config}
            file=files[0]
        }
        guard let csv=try? String(contentsOf:file,encoding:.utf8) else {throw Failure.config}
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

    let modelID="qwen4-max"
    var displayName:String {Self.label}
    private let url:URL
    private let key:String
    private let session:URLSession

    init() throws {
        (url,key)=try Self.credentials()
        session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
    }
    deinit {session.invalidateAndCancel()}

    static func encode(_ message:ChatMessage)->JSON {
        switch message {
        case .user(let text):return ["role":"user","content":text]
        case .system(let text):return ["role":"system","content":text]
        case .assistant(let text):return ["role":"assistant","content":text]
        case .result(let id,let summary):return ["role":"tool","tool_call_id":id,"content":summary]
        case .requests(let calls):
            let items:[JSON]=calls.map{["id":$0.id,"type":"function","function":["name":$0.name,"arguments":$0.arguments]]}
            return ["role":"assistant","content":"","tool_calls":items]
        }
    }

    static func decode(_ data:Data)throws ->ModelResponse {
        guard let raw=try JSONSerialization.jsonObject(with:data) as? JSON,
              let choice=(raw["choices"] as? [JSON])?.first,
              let message=choice["message"] as? JSON else {throw Failure.invalid}
        let usage=raw["usage"] as? JSON
        let calls=try (message["tool_calls"] as? [JSON] ?? []).map { call -> ToolCall in
            guard call["type"] as? String=="function",let id=call["id"] as? String,
                  let f=call["function"] as? JSON,let name=f["name"] as? String,
                  let args=f["arguments"] as? String else {throw Failure.invalid}
            return ToolCall(id:id,name:name,arguments:args)
        }
        return ModelResponse(text:message["content"] as? String ?? "",calls:calls,
                             input:usage?["prompt_tokens"] as? Int ?? 0,output:usage?["completion_tokens"] as? Int ?? 0)
    }

    func respond(to messages:[ChatMessage],tools:[Diagnostic:String]) async throws ->ModelResponse {
        var body:JSON=["model":modelID,"messages":messages.map(Self.encode),"enable_thinking":false,"max_tokens":650]
        if !tools.isEmpty {
            var definitions=[JSON]()
            for kind in Diagnostic.allCases {
                guard let description=tools[kind] else{continue}
                let parameters:JSON=["type":"object","properties":JSON(),"additionalProperties":false]
                let function:JSON=["name":kind.rawValue,"description":description,"parameters":parameters]
                definitions.append(["type":"function","function":function])
            }
            body["tools"]=definitions
        }
        var req=URLRequest(url:url,timeoutInterval:40)
        req.httpMethod="POST"
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.httpBody=try JSONSerialization.data(withJSONObject:body)
        let (data,response)=try await session.data(for:req)
        guard let http=response as? HTTPURLResponse else {throw Failure.invalid}
        guard http.statusCode==200 else {throw Failure.http(http.statusCode)}
        return try Self.decode(data)
    }
}
