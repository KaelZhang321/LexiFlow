import Foundation
import CryptoKit

/// 视觉记忆卡片的呈现模式。
public enum WordVisualMode: String, Sendable, CaseIterable, Identifiable {
    case autoDiagram = "auto_diagram"
    case icon = "icon"
    case photo = "photo"
    case customLocal = "custom_local"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .autoDiagram: return "自动图解"
        case .icon: return "矢量图标"
        case .photo: return "实拍图（按需联网）"
        case .customLocal: return "本地自定义图"
        }
    }
}

/// 抽象词程序化视觉图解类型。
public enum WordDiagramKind: String, Sendable, Equatable {
    case spectrum      // 反义光谱尺
    case rootBlocks    // 词根拆解积木
    case collocStar    // 搭配关系星图
    case concreteIcon  // 具象词矢量图标
}

/// 具象/抽象自动分流与默认图解路由结果。
public struct WordVisualRoute: Sendable, Equatable {
    public var isConcrete: Bool
    public var defaultMode: WordVisualMode
    public var diagramKind: WordDiagramKind
    public var leftAntonym: String?
    public var emojiGlyph: String?
    public var commonsQuery: String

    public init(isConcrete: Bool,
                defaultMode: WordVisualMode,
                diagramKind: WordDiagramKind,
                leftAntonym: String? = nil,
                emojiGlyph: String? = nil,
                commonsQuery: String) {
        self.isConcrete = isConcrete
        self.defaultMode = defaultMode
        self.diagramKind = diagramKind
        self.leftAntonym = leftAntonym
        self.emojiGlyph = emojiGlyph
        self.commonsQuery = commonsQuery
    }
}

/// Wikimedia Commons 实拍图及其合法署名元数据。
public struct WordPhotoAttribution: Sendable, Equatable, Codable {
    public var word: String
    public var imageURL: String
    public var pageURL: String
    public var author: String
    public var license: String
    public var sourceName: String
    public var cachedFileName: String

    public init(word: String,
                imageURL: String,
                pageURL: String,
                author: String,
                license: String,
                sourceName: String = "Wikimedia Commons",
                cachedFileName: String) {
        self.word = word
        self.imageURL = imageURL
        self.pageURL = pageURL
        self.author = author
        self.license = license
        self.sourceName = sourceName
        self.cachedFileName = cachedFileName
    }
}

/// 单词视觉资产服务：
/// 1. 基于 WordNet 语义关系 / 词性 / 本地映射执行「具象词用图标/实拍，抽象词用程序化图解」自动分流；
/// 2. 管理 Wikimedia Commons 按需实拍图请求（绝不静默联网）、署名缓存与 200 MB LRU 清理；
/// 3. 支持用户上传本地自定义图片覆盖当前词配图。
public actor WordVisualService {
    public static let shared = WordVisualService()

    private let cacheDirectory: URL
    private let customDirectory: URL
    private let maxCacheBytes: Int64 = 200 * 1024 * 1024 // 200 MB LRU 上限
    private let session: URLSession

    public init(baseDirectory: URL? = nil, session: URLSession = .shared) {
        let fm = FileManager.default
        let support = baseDirectory ?? (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory)
            .appendingPathComponent("LexiFlow", isDirectory: true)
        self.cacheDirectory = support.appendingPathComponent("ImageCache", isDirectory: true)
        self.customDirectory = support.appendingPathComponent("CustomWordImages", isDirectory: true)
        self.session = session
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: customDirectory, withIntermediateDirectories: true)
    }

    // MARK: - 具象 / 抽象自动分流

    private static let concreteHypernyms: Set<String> = [
        "animal", "plant", "food", "fruit", "vegetable", "artifact", "object", "device",
        "instrument", "tool", "vehicle", "building", "structure", "clothing", "garment",
        "furniture", "container", "body", "organ", "bird", "fish", "insect", "mammal",
        "tree", "flower", "mineral", "metal", "weapon", "machine", "implement", "vessel",
        "natural_object", "physical_entity", "person", "worker", "scientist", "musician"
    ]

    public nonisolated static func route(for entry: WordEntry,
                                         emojiGlyph: String? = nil,
                                         hasRoots: Bool = false) -> WordVisualRoute {
        let hypernyms = Set(entry.relations.filter { $0.type == .hypernym }.map { $0.word.lowercased() })
        let antonyms = entry.relations.filter { $0.type == .antonym }.map(\.word)
        let isNoun = (entry.definitionZH ?? "").contains("n.") || (entry.definitionEN ?? "").lowercased().contains("noun")
        let hasConcreteHypernym = !hypernyms.isDisjoint(with: concreteHypernyms)
        let isConcrete = (emojiGlyph != nil && isNoun) || hasConcreteHypernym

        let diagramKind: WordDiagramKind
        if isConcrete && emojiGlyph != nil {
            diagramKind = .concreteIcon
        } else if !antonyms.isEmpty {
            diagramKind = .spectrum
        } else if hasRoots {
            diagramKind = .rootBlocks
        } else if !entry.collocationItems.isEmpty || !entry.collocations.isEmpty {
            diagramKind = .collocStar
        } else if emojiGlyph != nil {
            diagramKind = .concreteIcon
        } else {
            diagramKind = .collocStar
        }

        let defaultMode: WordVisualMode = isConcrete ? .icon : .autoDiagram
        return WordVisualRoute(
            isConcrete: isConcrete,
            defaultMode: defaultMode,
            diagramKind: diagramKind,
            leftAntonym: antonyms.first,
            emojiGlyph: emojiGlyph,
            commonsQuery: entry.word
        )
    }

    // MARK: - 本地自定义图片覆盖

    public func customImageURL(for normalizedWord: String) -> URL? {
        let safe = Self.safeKey(normalizedWord)
        let fm = FileManager.default
        for ext in ["png", "jpg", "jpeg", "webp", "heic"] {
            let candidate = customDirectory.appendingPathComponent("\(safe).\(ext)")
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public func saveCustomImage(from sourceURL: URL, for normalizedWord: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: customDirectory, withIntermediateDirectories: true)
        removeCustomImage(for: normalizedWord)
        let ext = sourceURL.pathExtension.isEmpty ? "png" : sourceURL.pathExtension.lowercased()
        let dest = customDirectory.appendingPathComponent("\(Self.safeKey(normalizedWord)).\(ext)")
        try fm.copyItem(at: sourceURL, to: dest)
        return dest
    }

    public func removeCustomImage(for normalizedWord: String) {
        let fm = FileManager.default
        let safe = Self.safeKey(normalizedWord)
        for ext in ["png", "jpg", "jpeg", "webp", "heic"] {
            let candidate = customDirectory.appendingPathComponent("\(safe).\(ext)")
            if fm.fileExists(atPath: candidate.path) {
                try? fm.removeItem(at: candidate)
            }
        }
    }

    // MARK: - Wikimedia Commons 按需实拍图 + LRU 缓存

    public func cachedPhoto(for normalizedWord: String) -> (imageURL: URL, attribution: WordPhotoAttribution)? {
        let safe = Self.safeKey(normalizedWord)
        let metaURL = cacheDirectory.appendingPathComponent("\(safe).json")
        guard let data = try? Data(contentsOf: metaURL),
              let meta = try? JSONDecoder().decode(WordPhotoAttribution.self, from: data) else {
            return nil
        }
        let imgURL = cacheDirectory.appendingPathComponent(meta.cachedFileName)
        guard FileManager.default.fileExists(atPath: imgURL.path) else { return nil }
        // 更新访问时间用于 LRU
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: imgURL.path)
        return (imgURL, meta)
    }

    /// 仅在用户显式点击「加载实拍图」或开启在线配图开关时调用。
    public func fetchWikimediaPhoto(for word: String, normalizedWord: String) async throws -> (imageURL: URL, attribution: WordPhotoAttribution) {
        if let cached = cachedPhoto(for: normalizedWord) {
            return cached
        }

        let query = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word
        let apiString = "https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrsearch=filetype:bitmap+\(query)&gsrnamespace=6&gsrlimit=3&prop=imageinfo&iiprop=url|extmetadata&iiurlwidth=480&format=json"
        guard let apiURL = URL(string: apiString) else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: apiURL)
        request.timeoutInterval = 12
        request.setValue("LexiFlow/1.0 (macOS Dictionary; offline-first)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        guard let parsed = Self.parseWikimediaResponse(data: data, word: word) else {
            throw LexiError.entryNotFound("未找到与「\(word)」匹配的 Wikimedia Commons 实拍图")
        }

        guard let thumbURL = URL(string: parsed.imageURL) else {
            throw URLError(.badURL)
        }
        var imgRequest = URLRequest(url: thumbURL)
        imgRequest.timeoutInterval = 15
        imgRequest.setValue("LexiFlow/1.0 (macOS Dictionary)", forHTTPHeaderField: "User-Agent")
        let (imgData, imgResp) = try await session.data(for: imgRequest)
        guard let imgHTTP = imgResp as? HTTPURLResponse, (200..<300).contains(imgHTTP.statusCode), !imgData.isEmpty else {
            throw URLError(.cannotDecodeContentData)
        }

        let safe = Self.safeKey(normalizedWord)
        let imgFileName = "\(safe).jpg"
        let imgFileURL = cacheDirectory.appendingPathComponent(imgFileName)
        let metaFileURL = cacheDirectory.appendingPathComponent("\(safe).json")
        try imgData.write(to: imgFileURL, options: .atomic)

        var attribution = parsed
        attribution.cachedFileName = imgFileName
        let metaData = try JSONEncoder().encode(attribution)
        try metaData.write(to: metaFileURL, options: .atomic)

        enforceLRUCacheLimit()
        return (imgFileURL, attribution)
    }

    private static func parseWikimediaResponse(data: Data, word: String) -> WordPhotoAttribution? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = root["query"] as? [String: Any],
              let pages = query["pages"] as? [String: Any] else {
            return nil
        }
        for (_, rawPage) in pages {
            guard let page = rawPage as? [String: Any],
                  let infos = page["imageinfo"] as? [[String: Any]],
                  let info = infos.first,
                  let thumbURL = (info["thumburl"] as? String) ?? (info["url"] as? String) else {
                continue
            }
            let pageURL = (info["descriptionurl"] as? String) ?? "https://commons.wikimedia.org"
            let ext = info["extmetadata"] as? [String: Any]
            let rawAuthor = ((ext?["Artist"] as? [String: Any])?["value"] as? String) ?? "Wikimedia Commons Contributor"
            let rawLicense = ((ext?["LicenseShortName"] as? [String: Any])?["value"] as? String) ?? "CC BY-SA"
            let cleanAuthor = stripHTML(rawAuthor).trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanLicense = stripHTML(rawLicense).trimmingCharacters(in: .whitespacesAndNewlines)

            return WordPhotoAttribution(
                word: word,
                imageURL: thumbURL,
                pageURL: pageURL,
                author: cleanAuthor.isEmpty ? "Wikimedia Commons Contributor" : String(cleanAuthor.prefix(80)),
                license: cleanLicense.isEmpty ? "CC BY-SA" : cleanLicense,
                sourceName: "Wikimedia Commons",
                cachedFileName: ""
            )
        }
        return nil
    }

    private static func stripHTML(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }

    private static func safeKey(_ normalizedWord: String) -> String {
        let digest = SHA256.hash(data: Data(normalizedWord.lowercased().utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private func enforceLRUCacheLimit() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var total: Int64 = 0
        var entries: [(url: URL, size: Int64, date: Date)] = []
        for url in urls {
            let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(vals?.fileSize ?? 0)
            let date = vals?.contentModificationDate ?? .distantPast
            total += size
            entries.append((url, size, date))
        }
        guard total > maxCacheBytes else { return }
        entries.sort { $0.date < $1.date }
        for item in entries where total > maxCacheBytes {
            try? fm.removeItem(at: item.url)
            total -= item.size
        }
    }
}
