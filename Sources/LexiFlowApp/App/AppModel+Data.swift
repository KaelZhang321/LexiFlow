import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import LexiFlowCore

extension AppModel {
    func exportCSV() async {
        guard let userStore else { return }
        guard let url = await presentSavePanel(name: "LexiFlow-生词本.csv", allowedType: "csv") else { return }
        do {
            let count = try await userStore.exportCSV(to: url, now: Date())
            showToast("已导出 \(count) 行到 \(url.lastPathComponent)")
        } catch {
            showToast("导出失败：\(error.localizedDescription)")
        }
    }

    func exportBackup() async {
        guard let userStore else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd"
        let name = "LexiFlow-Backup-\(formatter.string(from: Date())).sqlite"
        guard let url = await presentSavePanel(name: name, allowedType: "sqlite") else { return }
        do {
            try await userStore.backup(to: url)
            updatePrefs { $0.hasCompletedFirstBackup = true }
            showToast("已导出本地备份")
        } catch {
            showToast("备份失败：\(error.localizedDescription)")
        }
    }

    func importCSV() async {
        guard let userStore else { return }
        guard let url = await presentOpenPanel(allowedType: "csv") else { return }
        do {
            let summary = try await userStore.importCSV(from: url, now: Date())
            await refreshVocab()
            await refreshStats()
            showToast("导入完成：新增 \(summary.added)，合并 \(summary.merged)，语境 +\(summary.contextsAdded)")
        } catch {
            showToast("导入失败：\(error.localizedDescription)")
        }
    }

    private func presentSavePanel(name: String, allowedType: String) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.init(filenameExtension: allowedType) ?? .data]
        panel.canCreateDirectories = true
        return await withCheckedContinuation { continuation in
            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                panel.beginSheetModal(for: window) { response in
                    continuation.resume(returning: response == .OK ? panel.url : nil)
                }
            } else {
                let response = panel.runModal()
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }

    private func presentOpenPanel(allowedType: String) async -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: allowedType) ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        return await withCheckedContinuation { continuation in
            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                panel.beginSheetModal(for: window) { response in
                    continuation.resume(returning: response == .OK ? panel.url : nil)
                }
            } else {
                let response = panel.runModal()
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }
}
