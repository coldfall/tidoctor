import AppKit
import Foundation

struct AppUninstallTarget: Identifiable, Hashable {
    let name: String
    let bundleIdentifier: String
    let url: URL
    var id: String { url.standardizedFileURL.path }

    var isRunning: Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleURL?.standardizedFileURL.path == id && !$0.isTerminated
        }
    }
}

struct AppUninstallData: Identifiable, Hashable {
    let category: String
    let url: URL
    var id: String { url.standardizedFileURL.path }
}

struct AppUninstallProposal: Identifiable {
    let offerID: UUID
    let query: String
    let targets: [AppUninstallTarget]
    var id: UUID { offerID }
}

struct AppUninstallResult {
    let message: String
}

/// Local uninstall flow. Discovery is read-only; confirmed items are moved to
/// the user's Trash and are revalidated immediately before each operation.
enum AppUninstallSkill {
    private static let fm = FileManager.default

    static func isRequest(_ text: String, previous: [Record] = []) -> Bool {
        let action = ["卸载", "移除", "删除", "删掉", "清除"].contains(where: text.contains)
        let normalized = normalize(text)
        let appContext = ["应用", "软件", "程序", "临时数据", "相关数据", "残留", "缓存", "qoder", "qodercn"].contains {
            normalized.contains(normalize($0))
        }
        let recentContext = previous.suffix(6).flatMap { [$0.title, $0.result, $0.diagnosis ?? ""] }.joined(separator: " ")
        let inheritedAppContext = ["应用", "软件", "程序", "浏览器", "app", "豆包", "qoder", "qodercn"].contains {
            normalize(recentContext).contains(normalize($0))
        }
        return action && (appContext || inheritedAppContext)
    }

    static func inspect(_ query: String, previous: [Record] = []) -> [AppUninstallTarget] {
        let recentContext = previous.suffix(6).flatMap { [$0.title, $0.result, $0.diagnosis ?? ""] }.joined(separator: " ")
        let key = normalize(recentContext + " " + query)
        guard !key.isEmpty else { return [] }
        return installedApplications().filter { target in
            let name = normalize(target.name)
            return name.count >= 4 && (key.contains(name) || name.contains(key))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func dataCandidates(for target: AppUninstallTarget) -> [AppUninstallData] {
        let bundle = target.bundleIdentifier
        guard !bundle.isEmpty, !bundle.hasPrefix("com.apple.") else { return [] }
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)
        let roots: [(String, URL, String)] = [
            ("应用支持数据（可能包含用户文件）", library.appendingPathComponent("Application Support", isDirectory: true), bundle),
            ("缓存", library.appendingPathComponent("Caches", isDirectory: true), bundle),
            ("偏好设置", library.appendingPathComponent("Preferences", isDirectory: true), bundle + ".plist"),
            ("已保存状态", library.appendingPathComponent("Saved Application State", isDirectory: true), bundle + ".savedState"),
            ("HTTP 缓存", library.appendingPathComponent("HTTPStorages", isDirectory: true), bundle),
            ("WebKit 数据", library.appendingPathComponent("WebKit", isDirectory: true), bundle),
            ("沙盒容器（可能包含用户文件）", library.appendingPathComponent("Containers", isDirectory: true), bundle)
        ]
        return roots.compactMap { category, root, leaf in
            let url = root.appendingPathComponent(leaf, isDirectory: !leaf.hasSuffix(".plist") && !leaf.hasSuffix(".savedState"))
            guard fm.fileExists(atPath: url.path), url.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL,
                  let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == false else { return nil }
            return AppUninstallData(category: category, url: url)
        }
    }

    static func perform(_ target: AppUninstallTarget, selectedData: [AppUninstallData]) -> AppUninstallResult {
        guard isSupportedApplication(target.url), !isSymlink(target.url),
              bundleIdentifier(at: target.url) == target.bundleIdentifier else {
            return AppUninstallResult(message: "应用位置或身份与确认时不同，未执行卸载。请重新扫描后确认。")
        }

        let allowedData = dataCandidates(for: target)
        let selected = selectedData.filter { candidate in
            allowedData.contains(candidate) && isSafeDataPath(candidate.url, for: target)
        }
        do {
            var trashed: NSURL?
            try fm.trashItem(at: target.url, resultingItemURL: &trashed)
        } catch {
            return AppUninstallResult(message: "未能将「\(target.name)」移入废纸篓，数据未处理。系统提示：\(error.localizedDescription)")
        }

        var moved = [String](), failed = [String]()
        for candidate in selected {
            guard isSafeDataPath(candidate.url, for: target), !isSymlink(candidate.url) else {
                failed.append(candidate.url.path)
                continue
            }
            do {
                var trashed: NSURL?
                try fm.trashItem(at: candidate.url, resultingItemURL: &trashed)
                moved.append(candidate.url.path)
            } catch {
                failed.append(candidate.url.path)
            }
        }
        if failed.isEmpty {
            let dataText = moved.isEmpty ? "未选择删除关联数据" : "另有 \(moved.count) 项所选数据已移入废纸篓"
            return AppUninstallResult(message: "已将「\(target.name)」移入废纸篓；\(dataText)。废纸篓清空前可恢复。")
        }
        return AppUninstallResult(message: "应用已移入废纸篓；所选数据中 \(moved.count) 项已移入废纸篓、\(failed.count) 项未能处理。未处理路径：\(failed.joined(separator: "、"))。请核对后再决定是否手动处理。")
    }

    private static func installedApplications() -> [AppUninstallTarget] {
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let roots = [URL(fileURLWithPath: "/Applications", isDirectory: true), homeApps]
        var results = [AppUninstallTarget]()
        for root in roots {
            guard let urls = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { continue }
            for url in urls where url.pathExtension.lowercased() == "app" {
                guard !isSymlink(url), let id = bundleIdentifier(at: url), !id.isEmpty else { continue }
                let info = Bundle(url: url)?.infoDictionary ?? [:]
                let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? url.deletingPathExtension().lastPathComponent
                results.append(AppUninstallTarget(name: name, bundleIdentifier: id, url: url))
            }
        }
        return results
    }

    private static func bundleIdentifier(at url: URL) -> String? {
        Bundle(url: url)?.bundleIdentifier
    }

    private static func normalize(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func isSupportedApplication(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let roots = ["/Applications", fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").standardizedFileURL.path]
        return url.pathExtension.lowercased() == "app" && roots.contains { path.hasPrefix($0 + "/") && URL(fileURLWithPath: path).deletingLastPathComponent().path == $0 }
    }

    private static func isSafeDataPath(_ url: URL, for target: AppUninstallTarget) -> Bool {
        dataCandidates(for: target).contains { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }
}
