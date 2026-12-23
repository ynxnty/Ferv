/// Replaces `{{name}}` placeholders in a single pass.
/// Inserted values are never scanned again, so text that contains a placeholder
/// (for example an issue description mentioning `{{branch}}`) stays untouched.
public enum TemplateRenderer {
    public static func render(_ template: String, values: [String: String]) -> String {
        var result = ""
        var index = template.startIndex
        while index < template.endIndex {
            if template[index...].hasPrefix("{{"),
               let close = template[index...].range(of: "}}") {
                let keyStart = template.index(index, offsetBy: 2)
                let key = String(template[keyStart..<close.lowerBound])
                if let value = values[key] {
                    result += value
                    index = close.upperBound
                    continue
                }
            }
            result.append(template[index])
            index = template.index(after: index)
        }
        return result
    }
}
