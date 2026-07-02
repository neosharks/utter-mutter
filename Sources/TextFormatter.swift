import Foundation

/// Light post-processing on raw transcripts before they're inserted:
/// trims, collapses stray whitespace, optionally capitalizes the first
/// letter, and applies user-defined word replacements. All local, no network.
enum TextFormatter {
    static func format(
        _ raw: String,
        capitalizeFirst: Bool,
        replacements: [WordReplacement]
    ) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return text }

        // Collapse runs of spaces/tabs the model sometimes emits.
        text = text.replacingOccurrences(
            of: "[ \\t]{2,}", with: " ", options: .regularExpression)

        text = applyReplacements(text, replacements)

        if capitalizeFirst, let first = text.first {
            text.replaceSubrange(text.startIndex...text.startIndex,
                                 with: String(first).uppercased())
        }
        return text
    }

    /// Whole-word, case-insensitive replacement (`from` matched on word
    /// boundaries so "cat" doesn't rewrite "category").
    private static func applyReplacements(_ text: String, _ rules: [WordReplacement]) -> String {
        var out = text
        for rule in rules {
            let from = rule.from.trimmingCharacters(in: .whitespaces)
            guard !from.isEmpty else { continue }
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: from) + "\\b"
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(out.startIndex..., in: out)
            let template = NSRegularExpression.escapedTemplate(for: rule.to)
            out = re.stringByReplacingMatches(in: out, range: range, withTemplate: template)
        }
        return out
    }
}
