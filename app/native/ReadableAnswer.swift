import SwiftUI

struct ReadableAnswer: View {
    let text: String
    private enum Block {
        case line(String)
        case table([String], [[String]], [TextAlignment])
    }
    private func cells(_ line:String)->[String] {
        var values=[String](), current="", escaped=false
        for character in line {
            if escaped {
                if character != "|" && character != "\\" {current.append("\\")}
                current.append(character);escaped=false
            } else if character == "\\" {escaped=true}
            else if character == "|" {values.append(current);current=""}
            else {current.append(character)}
        }
        if escaped {current.append("\\")}
        values.append(current)
        if line.hasPrefix("|") && !values.isEmpty {values.removeFirst()}
        if line.hasSuffix("|") && !values.isEmpty {values.removeLast()}
        return values.map{$0.trimmingCharacters(in:.whitespaces)}
    }
    private func blocks()->[Block] {
        let lines=text.components(separatedBy:"\n").map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}
        var result=[Block](), index=0
        while index<lines.count {
            let line=lines[index]
            if line.contains("|"),index+1<lines.count {
                let header=cells(line), separators=cells(lines[index+1])
                let valid=header.count>=2 && separators.count==header.count && separators.allSatisfy {
                    $0.range(of:#"^:?-{3,}:?$"#,options:.regularExpression) != nil
                }
                if valid {
                    let align:[TextAlignment]=separators.map {
                        $0.hasSuffix(":") ? ($0.hasPrefix(":") ? .center:.trailing):.leading
                    }
                    index+=2
                    var rows=[[String]]()
                    while index<lines.count && lines[index].contains("|") {
                        let row=cells(lines[index])
                        if row.count != header.count {break}
                        rows.append(row);index+=1
                    }
                    result.append(.table(header,rows,align))
                    continue
                }
            }
            result.append(.line(line));index+=1
        }
        return result
    }
    private func table(_ header:[String],_ rows:[[String]],_ alignment:[TextAlignment])->some View {
        let all=[header]+rows
        let widths=header.indices.map { column -> CGFloat in
            let length=all.map { row in
                row[column].reduce(0.0) { total, character in
                    total+(character.unicodeScalars.contains(where:{$0.value>255}) ? 14:8)
                }
            }.max() ?? 80
            return min(420,max(76,length+20))
        }
        return ScrollView(.horizontal) {
            VStack(alignment:.leading,spacing:0) {
                ForEach(all.indices,id:\.self) { row in
                    HStack(alignment:.top,spacing:0) {
                        ForEach(header.indices,id:\.self) { column in
                            inline(all[row][column])
                                .fontWeight(row==0 ? .semibold:.regular)
                                .multilineTextAlignment(alignment[column])
                                .frame(width:widths[column]-20,alignment:
                                    alignment[column] == .center ? .center : alignment[column] == .trailing ? .trailing : .leading)
                                .padding(.horizontal,10).padding(.vertical,8)
                        }
                    }
                    .background(row==0 ? Color.secondary.opacity(0.09):Color.clear)
                    Divider()
                }
            }.font(.callout)
        }
    }
    private func inline(_ value: String) -> Text {
        if let attributed = try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attributed)
        }
        return Text(value)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            let content=blocks()
            ForEach(content.indices, id: \.self) { index in
                switch content[index] {
                case let .table(header,rows,alignment):
                    table(header,rows,alignment)
                case let .line(line):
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
