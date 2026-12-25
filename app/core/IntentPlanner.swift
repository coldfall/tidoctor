import Foundation

/// Resolves a user's goal before selecting a diagnostic or an execution flow.
/// This layer may propose registered capabilities, but it cannot authorize actions.
enum IntentPlan: Equatable {
    case uninstallRequest
    case uninstallRiskQuestion
    case appInstallHistory
    case ordinary

    static func discardsAttachment(_ input:String)->Bool {
        let text=normalize(input)
        return contains(text,["贴错了","粘错了","发错图了","发错图片了","图片贴错","截图贴错","附件发错","上传错了","忽略这张图","忽略刚才的图片"]) &&
            !contains(text,["没有贴错","没贴错","不要忽略"])
    }

    static func resolve(_ input: String, previous: [Record]) -> Self {
        let text = normalize(input)
        let recent = previous.suffix(8).map { normalize($0.title + " " + $0.result + " " + ($0.diagnosis ?? "")) }
        let uninstallVerb = contains(text, ["卸载", "uninstall"])
        let riskQuestion = contains(text, ["风险", "安全吗", "可以删除吗", "能删除吗", "能删吗", "可以卸载吗", "能卸载吗", "先看看", "先帮我看看", "告诉我", "能不能", "可不可以", "是否", "会怎样", "shouldi", "cani", "issafe"])
        let deferred = contains(text, ["不要卸载", "别卸载", "先不卸载", "暂不卸载", "不想卸载", "不需要卸载", "donotuninstall", "dontuninstall"])
        let priorUninstall=recent.contains { contains($0,["卸载","移除应用","删除应用","uninstall"]) }
        if deferred { return .uninstallRiskQuestion }
        if ((riskQuestion || text.hasSuffix("吗") || text.hasSuffix("么")) && contains(text,["卸载","删除","移除","uninstall"])) || (priorUninstall && ["有风险吗","安全吗","有什么风险","会有什么风险"].contains(text)) {
            return .uninstallRiskQuestion
        }
        // Accept the target between the request and the verb, as in
        // “帮我把 Noah 卸载掉”, as well as “卸载 Noah”.
        let directed = contains(text, ["帮我", "替我", "请", "现在", "确认", "执行", "我要", "给我", "pleaseuninstall"])
        let imperative = text.hasPrefix("卸载") || text.hasPrefix("uninstall")
        if uninstallVerb && (directed || imperative) { return .uninstallRequest }

        let installHistory = contains(text, ["安装时间", "安装日期", "什么时候安装", "什么时候装", "哪天安装", "安装记录", "何时安装"])
        let correction = contains(text, ["不是", "我说的是", "我是说", "指的是", "说的是", "更正"])
        let priorInstallHistory = recent.contains { contains($0, ["安装时间", "安装日期", "什么时候安装", "什么时候装", "安装记录"]) }
        let appMention = contains(text, ["应用", "软件", "程序", "浏览器", "豆包", "qoder", "app"])
        if installHistory || (correction && priorInstallHistory && appMention) { return .appInstallHistory }
        return .ordinary
    }

    private static func contains(_ text: String, _ phrases: [String]) -> Bool {
        phrases.contains(where: text.contains)
    }

    private static func normalize(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }
}
