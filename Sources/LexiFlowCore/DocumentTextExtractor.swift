#if os(macOS)
import Foundation
import PDFKit

public enum DocumentExtractorError: LocalizedError, Sendable, Equatable {
    case unsupportedType(String)
    case tooLarge
    case unreadable(String)
    case emptyDocument

    public var errorDescription: String? {
        switch self {
        case .unsupportedType(let ext):
            return "暂不支持该文档类型（.\(ext)）；支持 PDF、TXT、Markdown、DOCX。"
        case .tooLarge:
            return "文档过大（超过 20 MB），请拆分后再导入。"
        case .unreadable(let reason):
            return "无法读取文档：\(reason)"
        case .emptyDocument:
            return "文档中未提取到文字（可能是扫描版 PDF），可尝试截图翻译或复制文本。"
        }
    }
}

public struct ExtractedDocument: Sendable, Equatable {
    public let fileName: String
    public let text: String
    public let pageCount: Int?

    public init(fileName: String, text: String, pageCount: Int? = nil) {
        self.fileName = fileName
        self.text = text
        self.pageCount = pageCount
    }
}

/// 本地文档文本抽取：PDF（PDFKit）、TXT、Markdown、DOCX（系统 textutil，本地进程，不联网）。
public enum DocumentTextExtractor {
    public static let maxFileBytes = 20 * 1024 * 1024

    public static func extract(from url: URL) throws -> ExtractedDocument {
        let ext = url.pathExtension.lowercased()
        let supported: Set<String> = ["pdf", "txt", "md", "markdown", "docx"]
        guard supported.contains(ext) else {
            throw DocumentExtractorError.unsupportedType(ext)
        }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        if let size = values?.fileSize, size > maxFileBytes {
            throw DocumentExtractorError.tooLarge
        }
        let name = url.lastPathComponent

        switch ext {
        case "pdf":
            return try extractPDF(url: url, name: name)
        case "docx":
            return try extractDOCX(url: url, name: name)
        default:
            return try extractPlain(url: url, name: name)
        }
    }

    private static func extractPDF(url: URL, name: String) throws -> ExtractedDocument {
        guard let document = PDFDocument(url: url) else {
            throw DocumentExtractorError.unreadable("PDF 无法打开")
        }
        var pages: [String] = []
        for index in 0..<document.pageCount {
            if let page = document.page(at: index), let text = page.string, !text.trimmed.isEmpty {
                pages.append(text)
            }
        }
        let joined = pages.joined(separator: "\n\n")
        guard !joined.trimmed.isEmpty else {
            throw DocumentExtractorError.emptyDocument
        }
        return ExtractedDocument(fileName: name, text: joined, pageCount: document.pageCount)
    }

    private static func extractPlain(url: URL, name: String) throws -> ExtractedDocument {
        let data = try Data(contentsOf: url)
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(decoding: data, as: UTF8.self)
        guard !text.trimmed.isEmpty else { throw DocumentExtractorError.emptyDocument }
        return ExtractedDocument(fileName: name, text: text)
    }

    private static func extractDOCX(url: URL, name: String) throws -> ExtractedDocument {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
        process.arguments = ["-convert", "txt", "-stdout", url.path]
        let output = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = output
        process.standardError = errorPipe
        do {
            try process.run()
        } catch {
            throw DocumentExtractorError.unreadable(error.localizedDescription)
        }
        process.waitUntilExit()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0 else {
            let message = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "textutil 失败"
            throw DocumentExtractorError.unreadable(message.trimmed)
        }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        guard !text.trimmed.isEmpty else { throw DocumentExtractorError.emptyDocument }
        return ExtractedDocument(fileName: name, text: text)
    }
}
#endif
