import Foundation

// Executable plans consist only of registered read-only diagnostic identifiers.
// Markdown is documentation; it is never evaluated as instructions or code.
struct SkillPlan: Codable, Equatable {
    let name: String
    let description: String
    let tools: [Diagnostic]

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 60 &&
        !name.contains(where: \.isNewline) && !description.isEmpty && description.count <= 800 &&
        !tools.isEmpty && Set(tools).count == tools.count
    }
}
