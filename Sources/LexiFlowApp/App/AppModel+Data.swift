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

    func restoreBackup() async {
        guard let userStore else { return }
        guard let url = await presentOpenPanel(allowedType: "sqlite") else { return }

        let alert = NSAlert()
        alert.messageText = "确认恢复本地备份？"
        alert.informativeText = "将用「\(url.lastPathComponent)」替换当前生词本与复习记录。恢复前会自动在本地保存一份当前数据的安全快照。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "恢复备份")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            let result = try await userStore.restoreBackup(from: url)
            await refreshVocab()
            await refreshStats()
            showToast("备份已恢复（\(result.vocabCount) 个生词），已自动保留恢复前快照")
        } catch {
            showToast("恢复失败：\(error.localizedDescription)")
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

    func collectCollocation(word: String, phrase: String, translation: String) async {
        guard let userStore else { return }
        do {
            _ = try await userStore.collect(CollectRequest(
                word: word,
                lemma: word.lowercased(),
                context: phrase,
                contextTranslation: translation.isEmpty ? nil : translation,
                sourceApp: "LexiFlow 搭配"
            ))
            await refreshVocab()
            await refreshStats()
            showToast("已收藏搭配「\(phrase)」")
        } catch {
            showToast("收藏搭配失败：\(error.localizedDescription)")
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
