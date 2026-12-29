import Foundation

/// RFC 4180 兼容的 CSV 编解码（UTF-8）。
public enum CSVCodec {
    public static let vocabularyHeader = [
        "word", "lemma", "phonetic", "tags", "custom_note", "lookup_count",
        "created_at", "archived", "context_sentence", "context_translation",
        "context_source_app", "context_created_at"
    ]

    public static func escape(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    public static func line(_ fields: [String]) -> String {
        fields.map(escape).joined(separator: ",")
    }

    public static func serialize(header: [String] = vocabularyHeader, rows: [[String]]) -> String {
        var lines = [line(header)]
        lines.append(contentsOf: rows.map(line))
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    /// 解析 CSV 文本，支持引号字段、转义双引号、字段内换行与 CRLF/LF。
    public static func parse(_ text: String) -> [[String]] {
        let text = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.makeIterator()
        var pending: Character?

        func nextChar() -> Character? {
            if let p = pending {
                pending = nil
                return p
            }
            return iterator.next()
        }

        while let ch = nextChar() {
            if inQuotes {
                if ch == "\"" {
                    if let lookahead = nextChar() {
                        if lookahead == "\"" {
                            field.append("\"")
                        } else {
                            inQuotes = false
                            pending = lookahead
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else {
                switch ch {
                case "\"":
                    if field.isEmpty {
                        inQuotes = true
                    } else {
                        field.append(ch)
                    }
                case ",":
                    row.append(field)
                    field = ""
                case "\r":
                    // 忽略 CR；下一字符 LF 会结束行
                    continue
                case "\n":
                    row.append(field)
                    field = ""
                    if !(row.count == 1 && row[0].isEmpty) {
                        rows.append(row)
                    }
                    row = []
                default:
                    field.append(ch)
                }
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            if !(row.count == 1 && row[0].isEmpty) {
                rows.append(row)
            }
        }
        // 去掉 UTF-8 BOM（若在首字段首位）
        if let first = rows.first?.first, first.hasPrefix("\u{FEFF}") {
            rows[0][0] = String(first.dropFirst())
        }
        return rows
    }

    public static func dictionaryRows(from data: String) -> [[String: String]] {
        let rows = parse(data)
        guard let header = rows.first else { return [] }
        return rows.dropFirst().map { cols in
            var dict: [String: String] = [:]
            for (i, key) in header.enumerated() {
                dict[key] = i < cols.count ? cols[i] : ""
            }
            return dict
        }
    }
}
