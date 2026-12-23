import Foundation
import CoreServices

struct StartupTarget: Identifiable, Hashable {
    let id: UInt32
    let name: String
}

struct StartupExecutionResult {
    let message: String
}

/// Only current-user session login items exposed by the same API used for diagnostics.
/// The target is selected locally and revalidated after the user confirms.
enum StartupExecution {
    private static func snapshot() -> (LSSharedFileList, [LSSharedFileListItem])? {
        guard let list = LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?.takeRetainedValue(),
              let items = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() as? [LSSharedFileListItem] else { return nil }
        return (list, items)
    }

    private static func target(_ item: LSSharedFileListItem) -> StartupTarget {
        StartupTarget(id: LSSharedFileListItemGetID(item), name: LSSharedFileListItemCopyDisplayName(item).takeRetainedValue() as String)
    }

    static func targets() -> [StartupTarget]? {
        guard let (_, items) = snapshot() else { return nil }
        return items.map { target($0) }
    }

    static func suggestedTarget(_ candidates: [StartupTarget], questions: [String]) -> StartupTarget? {
        var index = questions.count
        while index > 0 {
            index -= 1
            let question = questions[index].lowercased()
            var match: StartupTarget?
            for candidate in candidates {
                if candidate.name.isEmpty { continue }
                if question.contains(candidate.name.lowercased()) {
                    if match != nil { return nil }
                    match = candidate
                }
            }
            if let match { return match }
        }
        return nil
    }

    static func disable(_ approved: StartupTarget) -> StartupExecutionResult {
        guard let (list, items) = snapshot() else {
            return StartupExecutionResult(message: "无法读取当前登录项，未执行修改。您可以在系统设置中处理。")
        }
        let matchingName = items.filter { target($0).name == approved.name }
        guard matchingName.count == 1, let item = matchingName.first, target(item) == approved else {
            return StartupExecutionResult(message: "登录项已变化或存在同名项目，未执行修改。请重新查询后再确认。")
        }
        let status = LSSharedFileListItemRemove(list, item)
        guard status == noErr else {
            return StartupExecutionResult(message: "未能关闭「\(approved.name)」的登录启动（系统错误 \(status)）。请在系统设置中核对。")
        }
        guard let remaining = targets() else {
            return StartupExecutionResult(message: "系统已受理移除「\(approved.name)」登录项的请求，但暂时无法复查结果，请在系统设置中核对。")
        }
        guard !remaining.contains(where: { $0.name == approved.name }) else {
            return StartupExecutionResult(message: "已请求移除「\(approved.name)」的登录项，但复查发现同名项目仍存在，暂时无法确认关闭成功。")
        }
        return StartupExecutionResult(message: "已关闭「\(approved.name)」的登录启动，并复查确认该登录项已移除。应用仍保留，您可以正常打开它。如需恢复，可在系统设置的登录项中重新添加。")
    }
}
