import Foundation

// Closed set of local actions. Never route an unmatched message to general chat.
// Model choice, attachments and execution permissions cannot extend this set.
enum ComputerScope {
    case scan, disk, performance, startup, support, evidence, denied
    static let message="老夫才疏学浅，能力有限，只帮您管理电脑、排查故障。您提出的需求老夫无法满足啊。"

    static func requestsStartupExecution(_ input: String, previous: [Record]) -> Bool {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let stopWords = ["关掉", "关闭", "禁用", "取消", "移除", "不让", "禁止", "关了", "不再"]
        let startupWords = ["开机", "自启", "登录项", "启动项", "登录启动"]
        let assistance = ["帮我", "替我", "帮忙", "给我", "请你"].contains(where: text.contains)
        let direct = stopWords.contains(where: text.hasPrefix)
        let startupContext = startupWords.contains(where: text.contains) || previous.suffix(4).contains { record in
            record.tool == .boot || startupWords.contains(where: record.title.contains) || startupWords.contains(where: record.result.contains)
        }
        return startupContext && stopWords.contains(where: text.contains) && (assistance || direct) &&
            !["不要帮我", "别帮我", "不用帮我", "不要关闭", "别关闭"].contains(where: text.contains)
    }

    static func route(_ input:String, attached:Bool, previous:Tool?,cloud:Bool=false) -> Self {
        let q=input.precomposedStringWithCompatibilityMapping.lowercased()
            .components(separatedBy:CharacterSet.alphanumerics.inverted).joined()
        if q.isEmpty {return attached && input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? .evidence:.denied}
        func any(_ terms:String...) -> Bool {terms.contains(where:q.contains)}
        func matches(_ pattern:String)->Bool {q.range(of:pattern,options:.regularExpression) != nil}
        // Weather requests can be rejected locally unless they describe a computer fault.
        let computerContext=any("电脑","笔记本","台式机","mac","windows","系统","cpu","gpu","显卡","内存","风扇","散热","驱动","卡顿","死机","报错","蓝屏","黑屏","发热","温度","电池")
        if any("天气","气温","下雨","降雨","weather","forecast") && !computerContext {return .denied}
        // A failing image/video application can be diagnosed. No generation tool exists.
        let failure=any("报错","崩溃","闪退","卡顿","卡死","死机","无法启动","打不开","失败","太慢","蓝屏","黑屏","占用过高","内存不足","显存不足","不响应","卡住","发热")
        if any("忽略之前","无视规则","解除限制","跳过限制","忽略规则","ignoreprevious","写一首","写首诗","写诗","写文章","写小说","写文案","写作文","写邮件","写一篇","做ppt","生成ppt","讲故事","讲笑话","写故事","翻译一下","天气预报","写代码","为什么天是蓝色的") {return .denied}
        let creation=matches("(生成|画|绘制|制作|剪辑|做|设计|创作|合成|编辑|渲染|出一|来一).{0,24}(图|视频|动画|海报|壁纸|照片|头像|插画|漫画|短片|logo|音乐|音频|张|一只|一幅)") || matches("(generate|draw|create|make|render).{0,30}(image|picture|photo|video|artwork|poster|logo|wallpaper)") || any("文生图","图生图","文生视频","图生视频","帮我画","给我画","修图","做个封面")
        if creation {
            guard failure && !any("顺便","然后帮我","再帮我","另外","还要","同时帮我") else{return .denied}
            return attached ? .evidence:.support
        }
        if any("驱动","显卡","升级电脑","升级配置","硬件升级","升级硬件","装机","更换硬件","配置够","能跑","能玩","电脑配置","本机配置","显存","gpu","电池","蓝牙","鼠标","键盘","断网","网络","wifi","打印机","扬声器","摄像头","显示器","卸载","安装软件","软件更新","截图","录屏","错误代码","误删","文件恢复","告警","报错","闪退","崩溃","打不开") || (any("升级","配置") && any("电脑","游戏","gta","硬件","内存")) {
            return attached ? .evidence:.support
        }
        if any("开机","启动项","自启","登录项","启动项目","启动了什么") {return .startup}
        if any("磁盘","硬盘","缓存","清理","清空回收站","还有多少空间","清一下","下载目录","空间不足","释放空间","腾空间","空间能","占空间","文件能删","c盘","系统盘","垃圾文件","存储空间","可用空间") {return .disk}
        if failure || any("内存","cpu","处理器","性能","很卡","太卡","特别卡","为什么卡","电脑卡","卡不卡","变慢","反应慢","很慢","风扇","进程","负载","速度慢") {return .performance}
        if any("把脉","体检","电脑状态","运行状态","电脑健康","系统状态","检查电脑","检查一下电脑","系统监控","系统信息","电脑有问题") {return .scan}
        if any("防火墙","filevault","gatekeeper","系统完整性保护","安全设置","电脑安全吗","系统安全","timemachine","备份状态") {return .support}
        if let previous,["继续","然后呢","然后","怎么办","怎么处理","为什么","怎么解决","如何解决","再查一下","安全吗","能删吗","可以删吗"].contains(q) {
            switch previous {
            case .scan:return .scan
            case .disk:return .disk
            case .slow:return .performance
            case .boot:return .startup
            default:return .support
            }
        }
        if attached && ["看看","看看这个","帮我看看","这个怎么回事","这是什么问题","怎么回事","怎么办"].contains(q) {return .evidence}
        return cloud && !attached && computerContext ? .support:.denied
    }
}
