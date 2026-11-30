import Foundation

/// Conservative parental-control classifier.
///
/// "Adult Swim" is allow-listed because it is a television brand, not an adult
/// category. A category whose name is just "Adult" is still hidden.
public enum AdultCategoryDetector {
    public static func isAdult(name: String, group: String? = nil) -> Bool {
        var haystack = [name, group ?? ""].joined(separator: " ").foldedKey()
        haystack = haystack.replacingOccurrences(of: "adult swim", with: " ")
        let phrases = [
            "xxx",
            "porn",
            "erotic",
            "18+",
            "nsfw",
            "hentai",
            "adult only",
            "adults only",
            "for adults",
            "| adult",
            "adult |",
            "| adults",
            "adults |",
        ]
        if phrases.contains(where: { haystack.contains($0) }) {
            return true
        }
        return haystack.range(of: #"\badults?\b"#, options: .regularExpression) != nil
    }
}
