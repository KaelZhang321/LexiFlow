import Foundation
import Combine
import CryptoKit
import FluidAudio

public struct ModelInstallationManifest: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var verifiedAt: Date
    public var fileCount: Int
    public var byteCount: Int64
    public var integrity: String

    public init(formatVersion: Int = 1, verifiedAt: Date = Date(), fileCount: Int, byteCount: Int64, integrity: String = "Hugging Face LFS SHA-256 per file") {
        self.formatVersion = formatVersion; self.verifiedAt = verifiedAt; self.fileCount = fileCount
        self.byteCount = byteCount; self.integrity = integrity
    }
}

public enum ModelAssetPhase: Equatable, Sendable {
    case notInstalled
    case downloading(received: Int64, total: Int64?)
    case verifying
    case ready(ModelInstallationManifest)
    case failed(String)

    public var isBusy: Bool {
        switch self { case .downloading, .verifying: return true; default: return false }
    }
}

/// Coordinates CoreML model installation in Application Support. FluidAudio's downloader resumes
/// `.partial` files with byte ranges and checks Hugging Face LFS SHA-256 before committing each file.
@MainActor
public final class ModelAssetManager: ObservableObject {
    @Published public private(set) var phase: ModelAssetPhase = .notInstalled
    @Published public private(set) var statusDetail: String = "尚未下载"

    public let directory: URL
    private var downloadTask: Task<Void, Never>?
    private let fileManager: FileManager

    public init(directory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.directory = directory ?? Self.defaultDirectory(fileManager: fileManager)
        refresh()
    }

    nonisolated public static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let preferred = support.appendingPathComponent("LexiFlow/Models/Kokoro-v1.0", isDirectory: true)
        let legacy = support.appendingPathComponent("Nexus/Assets/Kokoro-v1.0", isDirectory: true)
        let preferredManifest = preferred.appendingPathComponent("nexus-installation.json")
        let legacyManifest = legacy.appendingPathComponent("nexus-installation.json")
        if !fileManager.fileExists(atPath: preferredManifest.path),
           fileManager.fileExists(atPath: legacyManifest.path) {
            return legacy
        }
        return preferred
    }

    public var isInstalled: Bool {
        if case .ready = phase { return true }
        return false
    }

    public func refresh() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? decoder.decode(ModelInstallationManifest.self, from: data),
              manifest.formatVersion == 1,
              manifest.byteCount >= 0,
              (try? diskUsage()) == manifest.byteCount,
              (try? fileCount()) == manifest.fileCount else {
            phase = .notInstalled
            statusDetail = "尚未下载；需要时自动使用 macOS 系统声音"
            return
        }
        phase = .ready(manifest)
        statusDetail = "已安装 · 逐文件 SHA-256 校验 · \(Self.formatBytes(manifest.byteCount))"
    }

    public func startDownload() {
        guard downloadTask == nil, !isInstalled else { return }
        phase = .downloading(received: 0, total: nil)
        statusDetail = "正在准备语音资源…"
        downloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                try self.fileManager.createDirectory(at: self.directory, withIntermediateDirectories: true)
                try await KokoroAneResourceDownloader.ensureModels(directory: self.directory) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let percent = min(100, max(0, Int(progress.fractionCompleted * 100)))
                        self.phase = .downloading(received: Int64(percent), total: 100)
                        self.statusDetail = "正在下载语音引擎… \(percent)%"
                    }
                }
                try Task.checkCancellation()
                self.phase = .verifying
                self.statusDetail = "正在加载资源并校验 Heart / Michael…"
                let engine = NativeKokoroEngine(directory: self.directory)
                try await engine.prepare(preloadVoices: Set(NeuralSpeechVoice.allCases.map(\.rawValue)))
                await engine.unload()
                try Task.checkCancellation()
                let manifest = ModelInstallationManifest(fileCount: try self.fileCount(), byteCount: try self.diskUsage())
                let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys]
                try encoder.encode(manifest).write(to: self.manifestURL, options: .atomic)
                self.phase = .ready(manifest)
                self.statusDetail = "已安装 · 逐文件 SHA-256 校验 · \(Self.formatBytes(manifest.byteCount))"
            } catch is CancellationError {
                self.phase = .notInstalled
                self.statusDetail = "已取消；已下载的分片已保留，可继续下载"
            } catch {
                self.phase = .failed(error.localizedDescription)
                self.statusDetail = "下载中断，已保留断点进度：\(error.localizedDescription)"
            }
            self.downloadTask = nil
        }
    }

    public func cancelDownload() {
        downloadTask?.cancel()
        // State remains busy until the streaming downloader acknowledges cancellation.
        statusDetail = "正在取消；已保留可续传的分片…"
    }

    public func uninstall() throws {
        downloadTask?.cancel()
        downloadTask = nil
        if fileManager.fileExists(atPath: directory.path) { try fileManager.removeItem(at: directory) }
        phase = .notInstalled
        statusDetail = "语音包已卸载，学习记录未改变"
    }

    public static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private var manifestURL: URL { directory.appendingPathComponent("nexus-installation.json") }

    private func fileCount() throws -> Int {
        guard let enumerator = fileManager.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else { return 0 }
        var count = 0
        for case let url as URL in enumerator where url.lastPathComponent != "nexus-installation.json" && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { count += 1 }
        return count
    }

    private func diskUsage() throws -> Int64 {
        guard let enumerator = fileManager.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values.isRegularFile == true && url.lastPathComponent != "nexus-installation.json" { total += Int64(values.fileSize ?? 0) }
        }
        return total
    }

    public static func formatBytes(_ count: Int64) -> String {
        String(format: "%.1f MB", Double(count) / 1_000_000)
    }
}
