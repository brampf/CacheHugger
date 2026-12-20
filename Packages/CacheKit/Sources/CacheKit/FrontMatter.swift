import Foundation

/// Reads the small part of YAML that model cards use: top-level scalars and flat lists.
struct FrontMatter {
    private var values: [String: [String]] = [:]

    init(text: String) {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingSuffix("\r") }[...]
        guard lines.popFirst() == "---" else { return }
        var key: String?
        for line in lines {
            if line == "---" { break }
            let content = line.trimmingCharacters(in: .whitespaces)
            if content.isEmpty || content.hasPrefix("#") { continue }
            if content.hasPrefix("- ") {
                // Nested lists hang off keys this reader ignores, so indentation beyond two is skipped.
                if let key, line.prefix(while: { $0 == " " }).count <= 2 {
                    values[key, default: []].append(Self.scalar(content.dropFirst(2)))
                }
            } else if line.first?.isWhitespace == false, let colon = content.firstIndex(of: ":") {
                let name = String(content[..<colon])
                let value = content[content.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                key = name
                if value.hasPrefix("["), value.hasSuffix("]") {
                    values[name] = value.dropFirst().dropLast().split(separator: ",").map(Self.scalar)
                } else if !value.isEmpty, !value.hasPrefix(">"), !value.hasPrefix("|") {
                    values[name] = [Self.scalar(value[...])]
                }
            } else if line.first?.isWhitespace == true, let current = key, values[current] == nil {
                key = nil
            }
        }
    }

    subscript(key: String) -> [String] { values[key] ?? [] }

    private static func scalar(_ text: Substring) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'"))
    }
}

private extension Substring {
    func trimmingSuffix(_ suffix: Character) -> String { String(last == suffix ? dropLast() : self) }
}
