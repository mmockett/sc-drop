import Foundation

/// Generates short human-friendly track names by combining a random adjective,
/// a random noun, and a 4-digit number from a bundled word list. Falls back to
/// a tiny built-in list if the JSON cannot be loaded for any reason.
enum RandomNamer {
    private struct WordList: Decodable {
        let adjectives: [String]
        let nouns: [String]
    }

    private static let words: WordList = {
        guard
            let url = Bundle.main.url(forResource: "words", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode(WordList.self, from: data)
        else {
            return WordList(
                adjectives: ["swift", "calm", "bold", "merry", "quiet"],
                nouns: ["otter", "river", "ember", "willow", "sparrow"]
            )
        }
        return decoded
    }()

    /// Returns a name like `swift-otter-4821`.
    static func generate() -> String {
        let adj = words.adjectives.randomElement() ?? "swift"
        let noun = words.nouns.randomElement() ?? "otter"
        let suffix = String(format: "%04d", Int.random(in: 0...9999))
        return "\(adj)-\(noun)-\(suffix)"
    }
}
