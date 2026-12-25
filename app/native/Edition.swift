import Foundation
import CryptoKit
import Darwin

struct ModelProfile: Codable, Identifiable, Equatable {
    var id:String
    var name:String
    var model:String
    var address:String
    var fullURL:Bool

    static let initial=ModelProfile(id:"default",name:"Qwen4-Max",model:"qwen4-max",
                                   address:"https://dashscope.aliyuncs.com/compatible-mode/v1",fullURL:false)
    var endpoint:URL? {
        let raw=address.trimmingCharacters(in:.whitespacesAndNewlines)
        guard var parts=URLComponents(string:raw),let host=parts.host?.lowercased(),!host.isEmpty,
              parts.user==nil,parts.password==nil,parts.fragment==nil,
              parts.scheme?.lowercased()=="https" ||
                (parts.scheme?.lowercased()=="http" && ["localhost","127.0.0.1","::1","[::1]"].contains(host))
        else{return nil}
        if !fullURL {
            guard parts.query==nil else{return nil}
            let path=parts.percentEncodedPath.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
            guard !path.hasSuffix("chat/completions") else{return nil}
            parts.percentEncodedPath=(path.isEmpty ? "" : "/"+path)+"/chat/completions"
        }
        return parts.url
    }
    var valid:Bool {
        !model.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && endpoint != nil &&
        name.count<=32 && !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    var contextID:String {
        if id=="default" && model==Self.initial.model && address==Self.initial.address && !fullURL {return "Qwen4-Max"}
        let digest=SHA256.hash(data:Data((model+"|"+(endpoint?.absoluteString ?? address)).utf8))
        return "custom:"+id+":"+digest.map{String(format:"%02x",$0)}.joined()
    }
}

enum Distribution {
    static var isStandard:Bool { Bundle.main.object(forInfoDictionaryKey:"TiDoctorEdition") as? String == "standard" }
    static var relay:URL? {
        guard let value=Bundle.main.object(forInfoDictionaryKey:"TiDoctorRelayURL") as? String,
              let url=URL(string:value),url.scheme=="https",url.host != nil,
              url.user == nil,url.password == nil else {return nil}
        return url
    }
}

enum ModelStore {
    static let profilesKey="TiDoctorModelProfiles"
    static let selectionKey="TiDoctorSelectedModel"
    static func decode(_ raw:String)->[ModelProfile] {
        if let data=raw.data(using:.utf8),let profiles=try? JSONDecoder().decode([ModelProfile].self,from:data) {
            return profiles
        }
        var initial=ModelProfile.initial
        initial.address=UserDefaults.standard.string(forKey:"TiDoctorCommunityBase") ?? initial.address
        return [initial]
    }
    static var profiles:[ModelProfile] {
        decode(UserDefaults.standard.string(forKey:profilesKey) ?? "")
    }
    static var selected:ModelProfile? {
        let id=UserDefaults.standard.string(forKey:selectionKey) ?? "default"
        return profiles.first(where:{$0.id==id}) ?? profiles.first
    }
    static func save(_ profiles:[ModelProfile]) {
        guard let data=try? JSONEncoder().encode(profiles),let raw=String(data:data,encoding:.utf8) else{return}
        UserDefaults.standard.set(raw,forKey:profilesKey)
    }
    static func select(_ id:String) {UserDefaults.standard.set(id,forKey:selectionKey)}
    static func check(_ profile:ModelProfile,key:String) async ->String {
        guard profile.valid,let url=profile.endpoint else{return "请填写有效的请求地址和模型 ID。"}
        var request=URLRequest(url:url,timeoutInterval:20)
        request.httpMethod="POST"
        if !key.isEmpty {request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")}
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        do {
            request.httpBody=try JSONSerialization.data(withJSONObject:[
                "model":profile.model,"messages":[["role":"user","content":"你好"]],"max_tokens":1,"stream":false
            ])
            let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
            defer{session.invalidateAndCancel()}
            let (data,response)=try await session.data(for:request)
            guard let http=response as? HTTPURLResponse else{return "服务返回格式异常。"}
            switch http.statusCode {
            case 200:
                guard let json=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                      let choices=json["choices"] as? [Any], !choices.isEmpty else{return "服务返回格式异常。"}
                return "连接成功，模型可以响应。"
            case 401,403:return "认证失败，请检查 API Key。"
            case 404:return "找不到模型或接口，请检查请求地址和模型 ID。"
            case 429:return "服务请求过于频繁或额度不足。"
            default:return "服务返回 HTTP \\(http.statusCode)。"
            }
        } catch {return "连接失败，请检查网络和服务地址。"}
    }
}

enum CommunityKey {
    // Shared by development builds for this macOS user. Never access Keychain.
    private static var folder:URL {
        URL.applicationSupportDirectory.appendingPathComponent("TiDoctor/ModelKeys",isDirectory:true)
    }
    private static func file(_ id:String)->URL? {
        guard id=="default" || UUID(uuidString:id) != nil else{return nil}
        return folder.appendingPathComponent(id+".key",isDirectory:false)
    }
    static func exists(_ id:String)->Bool {
        guard let url=file(id) else{return false}
        return FileManager.default.fileExists(atPath:url.path)
    }
    static func read(_ id:String)->String? {
        guard let url=file(id),let data=try? Data(contentsOf:url),
              let key=String(data:data,encoding:.utf8),!key.isEmpty else{return nil}
        return key
    }
    static func save(_ key:String,id:String)->Bool {
        guard let url=file(id),!key.isEmpty else{return false}
        let manager=FileManager.default
        do {
            try manager.createDirectory(at:folder,withIntermediateDirectories:true,
                                        attributes:[.posixPermissions:0o700])
            let temp=folder.appendingPathComponent(UUID().uuidString+".tmp")
            let fd=open(temp.path,O_WRONLY | O_CREAT | O_EXCL,mode_t(0o600))
            guard fd>=0 else{return false}
            defer {close(fd);try? manager.removeItem(at:temp)}
            let data=Data(key.utf8)
            let written=data.withUnsafeBytes {buffer -> Bool in
                guard let base=buffer.baseAddress else{return false}
                var offset=0
                while offset<buffer.count {
                    let n=Darwin.write(fd,base.advanced(by:offset),buffer.count-offset)
                    if n<=0 {return false}
                    offset+=n
                }
                return true
            }
            guard written,fsync(fd)==0 else{return false}
            return rename(temp.path,url.path)==0
        } catch {return false}
    }
    static func clear(_ id:String)->Bool {
        guard let url=file(id) else{return false}
        do {try FileManager.default.removeItem(at:url);return true}
        catch let error as CocoaError where error.code == .fileNoSuchFile {return true}
        catch {return false}
    }
}
