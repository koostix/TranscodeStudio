import Foundation

public enum TagExporter {
    public static func exportCSV(rows: [TagFileRow], fields: [TagField] = TagField.allCases, delimiter: String = ",") -> String {
        var lines: [String] = []
        let header = (["File"] + fields.map(\.displayName)).map { escapeCSV($0, delimiter: delimiter) }.joined(separator: delimiter)
        lines.append(header)

        for row in rows {
            let values = [row.url.path] + fields.map { row.currentTags.value(for: $0) }
            lines.append(values.map { escapeCSV($0, delimiter: delimiter) }.joined(separator: delimiter))
        }
        return lines.joined(separator: "\n")
    }

    public static func exportM3U8(urls: [URL]) -> String {
        var lines = ["#EXTM3U"]
        for url in urls {
            lines.append(url.path)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func escapeCSV(_ value: String, delimiter: String) -> String {
        if value.contains(delimiter) || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
