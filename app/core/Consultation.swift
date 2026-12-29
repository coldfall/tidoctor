import Foundation

enum Tool: String, Codable, CaseIterable {
    case scan = "电脑把脉", disk = "磁盘空间", slow = "卡顿排查", boot = "启动项目", monitor = "系统监控", log = "诊断记录"
}

struct Record: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    let tool: Tool
    let title: String
    var result: String
    enum MediaKind {case image, movie}
    var files:[MediaKind] = []
    var provider:String?
    var localDetails:String?
    var evidence:String?
    var diagnosis:String?
    var pulseReport:PulseReport?
    var diskScanCompleted:Bool?
    var recipe:RecipeReference?
    var recipeExecuted:Bool?
    var displayDiagnosis:String? {
        let clean=(diagnosis ?? "").replacingOccurrences(of:#" · 用量 [0-9]+ Token(?=\s|$)"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"(?m)^用量 [0-9]+ Token\s*$"#,with:"",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
        if clean.isEmpty,provider != nil,let evidence,!evidence.isEmpty {return "本轮已完成本机检查。"}
        return clean.isEmpty ? nil:clean
    }
    var startupExecutionOffered: Bool?
    var enableSelfLoginOffered: Bool?
    var suggestsLoginSettings: Bool {
        let answer = (result + " " + (diagnosis ?? "")).lowercased()
        let settings = ["系统设置", "system settings", "system preferences"]
        let startup = ["登录项", "登陆项", "启动项", "自启", "开机启动", "登录启动", "login items"]
        return settings.contains(where:answer.contains) && startup.contains(where:answer.contains)
    }
    enum CodingKeys:String,CodingKey {case id,date,tool,title,result,provider,localDetails,evidence,diagnosis,pulseReport,diskScanCompleted,startupExecutionOffered,enableSelfLoginOffered,recipe,recipeExecuted}
}

struct Consultation:Identifiable {
    let id:UUID
    let turns:[Record]
    let title:String
    let tool:Tool
    let date:Date
    init(first:Record,turns:[Record]) {
        self.turns=turns
        id=first.id
        date=turns.last?.date ?? first.date
        let summary=Summary(turns)
        title=summary.title
        tool=summary.tool
    }
}

// Derive the topic only from user questions.
private struct Summary {
    var title:String
    var tool:Tool
    init(_ turns:[Record]) {
        let inputs=turns.map{$0.title.lowercased()}
        let text=inputs.joined(separator:"\n")
        func has(_ words:String...)->Bool {words.contains(where:text.contains)}
        let names=["微信","飞书","钉钉","企业微信","网盘","Photoshop","Blender","Anaconda","Chrome","Safari","浏览器","Excel","Word","Steam","Xcode","Docker","Python","QQ","剪映","腾讯会议","打印机","蓝牙","耳机","显卡","键盘","鼠标","摄像头","麦克风","外接显示器"]
        var subject=""
        for input in inputs {
            if let name=names.filter({input.contains($0.lowercased())}).max(by:{$0.count<$1.count}){
                subject=name
                if name != "浏览器" {break}
            }
        }
        let storage=has("磁盘","空间","硬盘","清理","缓存","占地方","腾出","c盘","文件能删","垃圾文件")
        let slow=has("卡顿","很卡","太卡","卡死","变慢","为什么卡","反应慢","特别卡","卡住")
        let memory=has("内存","ram")
        let boot=has("开机","启动项","自启","登录项")
        let cpu=has("cpu","处理器")
        let cleanup=has("清理","能删","清除","腾出","释放")
        var topic:String
        tool = .scan
        if has("闪退","崩溃","意外退出") {
            tool = .slow;topic="闪退原因排查"
        } else if has("打不开","无法打开","无法启动","启动失败") {
            topic="启动失败排查"
        } else if has("蓝屏","黑屏","花屏") {
            topic=has("蓝屏") ? "蓝屏原因排查" : "显示异常排查"
        } else if has("断网","网络","wifi","wi-fi","上不了网","连不上","掉线") {
            topic=subject.isEmpty ? "网络连接异常排查":"连接异常排查"
        } else if has("误删","找回","恢复文件") {
            tool = .disk;topic="误删文件恢复评估"
        } else if has("驱动") {
            topic="驱动版本与兼容性检查"
        } else if boot && (slow || has("开机慢","启动慢","开机很慢")) {
            tool = .boot;topic="开机缓慢与启动项排查"
        } else if storage {
            tool = .disk
            if has("缓存") {topic=cleanup ? "缓存清理评估":"缓存占用分析"}
            else if cleanup {topic=subject.isEmpty ? "磁盘空间清理建议":"存储空间清理建议"}
            else {topic=subject.isEmpty ? "磁盘容量与空间占用":"存储空间占用分析"}
        } else if boot {
            tool = .boot;topic="开机启动项检查"
        } else if memory || cpu || slow {
            tool = .slow
            let resource=memory && cpu ? "CPU 与内存":memory ? "内存":cpu ? "CPU":""
            topic=resource.isEmpty ? "卡顿原因排查":resource+(slow ? "占用与卡顿排查":"占用分析")
        } else if has("发热","风扇","温度","过热") {topic="发热与散热排查"}
        else if has("电池","耗电","续航") {topic="电池与续航检查"}
        else if has("卸载") {topic="卸载与残留文件检查"}
        else if has("报错","错误","异常") {topic="报错排查"}
        else if has("把脉","体检","电脑状态","本机配置","电脑配置") {topic="电脑运行状态检查"}
        else if !subject.isEmpty {topic="使用问题排查"}
        else if turns.contains(where:{!$0.files.isEmpty}) {
            topic=turns.contains(where:{$0.files.contains(.movie)}) ? "视频问诊":"图片问诊"
        } else {topic="待补充问题的问诊"}
        if subject.isEmpty && topic=="卡顿原因排查" {subject="电脑"}
        title=subject+topic
    }
}
