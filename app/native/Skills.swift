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

enum RecipeStore {
    static let disabledKey="TiDoctor.disabledRecipes"
    static var directory:URL {
        URL.applicationSupportDirectory.appendingPathComponent("TiDoctor/recipes",isDirectory:true)
    }
    static func decode(_ data:Data) throws -> DiagnosticRecipe {
        guard data.count<=65536 else {throw CocoaError(.fileReadTooLarge)}
        let recipe=try JSONDecoder().decode(DiagnosticRecipe.self,from:data)
        guard recipe.valid else {throw CocoaError(.fileReadCorruptFile)}
        return recipe
    }
    static func read(_ url:URL) -> DiagnosticRecipe? {
        guard let size=try? url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]),
              size.isRegularFile == true,size.isSymbolicLink != true,(size.fileSize ?? 65537)<=65536,
              let data=try? Data(contentsOf:url) else{return nil}
        return try? decode(data)
    }
    static func all() -> [DiagnosticRecipe] {
        let bundle=Bundle.main.resourceURL?.appendingPathComponent("recipes",isDirectory:true)
        var recipes=[String:DiagnosticRecipe]()
        for folder in [bundle,directory].compactMap({$0}) {
            for url in (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? [] where url.pathExtension=="json" {
                guard let recipe=read(url),url.deletingPathExtension().lastPathComponent==recipe.id else{continue}
                if let old=recipes[recipe.id],old.version>=recipe.version {continue}
                recipes[recipe.id]=recipe
            }
        }
        return recipes.values.sorted{$0.id<$1.id}
    }
    static var disabled:Set<String> {
        Set(UserDefaults.standard.stringArray(forKey:disabledKey) ?? [])
    }
    static func setEnabled(_ id:String,_ enabled:Bool) {
        var ids=disabled
        if enabled {ids.remove(id)} else {ids.insert(id)}
        UserDefaults.standard.set(ids.sorted(),forKey:disabledKey)
    }
    static func active() -> [DiagnosticRecipe] {all().filter{!disabled.contains($0.id)}}
    static func install(_ data:Data) throws -> DiagnosticRecipe {
        let recipe=try decode(data)
        if let old=all().first(where:{$0.id==recipe.id}),recipe.version<=old.version {
            throw NSError(domain:"TiDoctorRecipe",code:1,userInfo:[NSLocalizedDescriptionKey:"验方版本必须高于已安装版本。"])
        }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        try encoder.encode(recipe).write(to:directory.appendingPathComponent(recipe.id+".json"),options:.atomic)
        return recipe
    }
}
