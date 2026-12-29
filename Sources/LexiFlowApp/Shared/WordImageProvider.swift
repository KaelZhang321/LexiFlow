import Foundation

final class WordImageProvider {
    static let shared = WordImageProvider()
    private let mapping: [String: String]

    private init() {
        if let url = Bundle.main.url(forResource: "word_images", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            mapping = decoded
        } else {
            mapping = [:]
        }
    }

    func emoji(for word: String) -> String? {
        mapping[word.lowercased()]
    }
}
