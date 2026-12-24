import SwiftUI

struct ReadableAnswer: View {
    let text: String
    private func inline(_ value: String) -> Text {
        if let attributed = try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attributed)
        }
        return Text(value)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, raw in
                let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.hasPrefix("#") {
                    let title = String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)
                    inline(title).font(.system(size: 17, weight: .semibold)).padding(.top, 5)
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.secondary)
                        inline(String(line.dropFirst(2))).lineSpacing(5)
                    }
                } else if !line.isEmpty {
                    inline(line).lineSpacing(6)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }
}

struct DirectoryUsageView: View {
    private struct Row: Identifiable {
        let path: String
        let size: Double
        var id: String { path }
        var label: String { String(format: "%.1f GB", size) }
    }
    let details: String
    @State private var showAll = false
    private var rows: [Row] {
        details.components(separatedBy: "\n").compactMap { line in
            let parts = line.components(separatedBy: "  ")
            guard parts.count >= 2, let amount = parts[1].split(separator: " ").first,
                  let size = Double(amount), size > 0 else { return nil }
            return Row(path: parts[0], size: size)
        }
    }
    private var roots: [Row] {
        rows.filter { row in
            (row.path.hasPrefix("~/") && row.path.dropFirst(2).split(separator: "/").count == 1)
                || row.path == "/Applications"
        }.prefix(8).map { $0 }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("主要目录占用").font(.headline)
            if let maximum = roots.map(\.size).max(), maximum > 0 {
                ForEach(roots) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(row.path).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(row.label).monospacedDigit()
                        }.font(.callout)
                        GeometryReader { geo in
                            Capsule().fill(Color.accentColor.opacity(0.75))
                                .frame(width: max(2, geo.size.width * row.size / maximum))
                        }.frame(height: 7)
                    }
                }
                Text("按已统计空间比较，父子目录不重复展示。").font(.caption).foregroundStyle(.secondary)
            }
            DisclosureGroup("目录明细", isExpanded: $showAll) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("父目录包含子目录，不能重复相加。").foregroundStyle(.secondary)
                    ForEach(rows) { row in
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.path).textSelection(.enabled)
                            Spacer(minLength: 12)
                            Text(row.label).monospacedDigit()
                        }
                    }
                }.font(.callout).padding(.top, 6)
            }
        }.padding(.vertical, 6)
    }
}
