import Foundation

struct InstalledSkill: Identifiable {
    let id: String
    let plan: SkillPlan
    let official: Bool
    let documentation: String?
}

enum SkillLibrary {
    static let userDirectory = URL.applicationSupportDirectory.appendingPathComponent("TiDoctor/userskills", isDirectory: true)
    static var officialDirectory: URL? { Bundle.main.resourceURL?.appendingPathComponent("skills", isDirectory: true) }

    static func load(_ directory: URL?, official: Bool) -> [InstalledSkill] {
        guard let directory,
              let folders = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return [] }
        return folders.compactMap { folder in
            guard !folder.lastPathComponent.hasPrefix("."),
                  let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true,
                  let data = try? Data(contentsOf: folder.appendingPathComponent("skill.json")),
                  let plan = try? JSONDecoder().decode(SkillPlan.self, from: data), plan.isValid else { return nil }
            let documentation = try? String(contentsOf: folder.appendingPathComponent("SKILL.md"), encoding: .utf8)
            return InstalledSkill(id: (official ? "official/" : "user/") + folder.lastPathComponent, plan: plan, official: official, documentation: documentation)
        }.sorted { $0.plan.name < $1.plan.name }
    }

    static func officialCapabilities() -> [Diagnostic:String] {
        var result = [Diagnostic:String]()
        for skill in load(officialDirectory, official: true) {
            // Model tool calls are limited to safe-mode skills. Execution-mode
            // skills need an explicit client authorization path and are never
            // exposed as ordinary diagnostic tools.
            guard skill.plan.mode == .safe else { continue }
            let documentation = skill.documentation.map { String($0.prefix(4000)) } ?? ""
            for tool in skill.plan.tools {
                result[tool] = skill.plan.description + (documentation.isEmpty ? "" : "\n\n" + documentation)
            }
        }
        return result
    }

    static func hasOfficialAction(_ action: SkillAction) -> Bool {
        load(officialDirectory, official: true).contains {
            $0.plan.mode == .execution && ($0.plan.actions ?? []).contains(action)
        }
    }

    static func save(_ plan: SkillPlan, directory: URL = userDirectory) throws {
        guard plan.isValid else { throw CocoaError(.fileWriteInvalidFileName) }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let id = UUID().uuidString.lowercased()
        let staging = directory.appendingPathComponent(".pending-" + id)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(plan).write(to: staging.appendingPathComponent("skill.json"), options: .atomic)
        let markdown = "---\nname: \(id)\n---\n\n# \(plan.name)\n\n## 模式\n\n\(plan.mode.rawValue)\n\n\(plan.description)\n\n" + plan.tools.map { "- " + $0.title }.joined(separator: "\n") + ((plan.actions ?? []).isEmpty ? "" : "\n\n本地执行动作：" + (plan.actions ?? []).map(\.rawValue).joined(separator: "、"))
        try markdown.write(to: staging.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        try manager.moveItem(at: staging, to: directory.appendingPathComponent(id))
    }
}
