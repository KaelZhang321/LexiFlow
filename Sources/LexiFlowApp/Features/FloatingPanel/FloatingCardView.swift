import SwiftUI
import AppKit
import LexiFlowCore

struct FloatingCardView: View {
    @EnvironmentObject var vm: PanelViewModel
    @FocusState private var manualFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.separator)
            content
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
        }
        .frame(width: Theme.panelWidth)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
        )
        .onExitCommand {
            NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
        }
        .onChange(of: vm.manualFocusToken) { _, _ in
            if vm.isManual { manualFocused = true }
        }
        .onAppear {
            if vm.isManual { manualFocused = true }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "character.book.closed.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text("LexiFlow")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            if let source = vm.sourceLabel, !source.isEmpty {
                Text("· \(source)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                vm.isPinned.toggle()
            } label: {
                Image(systemName: vm.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(vm.isPinned ? Theme.accent : Theme.textSecondary)
            .accessibilityLabel(vm.isPinned ? "取消固定浮窗" : "固定浮窗")

            Button {
                NotificationCenter.default.post(name: .lexiflowResetPanelPosition, object: nil)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityLabel("复位浮窗位置")

            Button {
                NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityLabel("关闭浮窗")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if vm.isManual {
            manualView
        } else if vm.isLoading && !vm.canShowWordSection && vm.translation == nil {
            loadingView
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if vm.canShowWordSection {
                    wordSection
                }
                if vm.isSentenceMode {
                    if vm.canShowWordSection { Divider() }
                    sentenceSection
                }
                if let error = vm.errorMessage {
                    ErrorBanner(message: error, actionTitle: "手动输入", action: {
                        vm.showManual(initialText: vm.query)
                    })
                }
                if !vm.isManual && !vm.isLoading && !vm.canShowWordSection && vm.translation == nil && vm.errorMessage == nil {
                    ErrorBanner(message: "未找到结果", actionTitle: "手动输入", action: {
                        vm.showManual(initialText: vm.query)
                    })
                }
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text("正在查询…")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private var manualView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("手动查询")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField("粘贴或输入要查的单词或句子…", text: $vm.query, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...4)
                .padding(10)
                .background(Theme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .focused($manualFocused)
                .onSubmit { vm.submitManual() }
                .accessibilityLabel("查询内容")
            HStack(spacing: 8) {
                Button("翻译") { vm.submitManual() }
                    .buttonStyle(PrimaryButtonStyle())
                Button("粘贴剪贴板") {
                    if let string = NSPasteboard.general.string(forType: .string) {
                        vm.query = string
                    }
                }
                .buttonStyle(GhostButtonStyle())
                Spacer()
            }
            if let error = vm.errorMessage {
                ErrorBanner(message: error)
            }
            if let status = vm.lookupStatusText {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var wordSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(vm.displayWord)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Button {
                    vm.speakWord(accent: "us")
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 12))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("朗读单词")
            }

            if let resolution = vm.resolution, resolution.matchedBy != .exact,
               let lemma = resolution.lemma, lemma != vm.query.trimmed {
                Label("原形：\(lemma)", systemImage: "arrow.turn.down.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }

            if let entry = vm.wordEntry {
                HStack(spacing: 8) {
                    if let phonetic = entry.phoneticUS, !phonetic.isEmpty {
                        Text(phonetic)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                    } else if let phonetic = entry.phoneticUK, !phonetic.isEmpty {
                        Text(phonetic)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    ForEach(entry.examTags.prefix(3), id: \.self) { tag in
                        MetaChip(text: tag.uppercased())
                    }
                }
            }

            if let context = vm.contextSentence, !context.isEmpty {
                contextQuote(context)
            }

            if let entry = vm.wordEntry {
                let zhGroups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH)
                if !zhGroups.isEmpty {
                    DefinitionListView(groups: Array(zhGroups.prefix(5)), compact: true, maxSensesPerGroup: 5)
                }
                if let en = entry.definitionEN, !en.isEmpty {
                    let enGroups = DictionaryDefinitionFormatter.parseEnglish(en)
                    if !enGroups.isEmpty {
                        Divider()
                        Text("英文释义")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        DefinitionListView(groups: Array(enGroups.prefix(3)), compact: true, maxSensesPerGroup: 3)
                    }
                }
            } else if !vm.systemGroups.isEmpty {
                HStack(spacing: 6) {
                    Text("系统词典")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                }
                DefinitionListView(groups: Array(vm.systemGroups.prefix(5)), compact: true, maxSensesPerGroup: 5)
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    vm.collectCurrent()
                } label: {
                    Label(vm.isCollected ? "再存一个语境" : "收藏到生词本", systemImage: vm.isCollected ? "star.fill" : "star")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(vm.isCollecting)

                Button {
                    vm.openInMainWindow()
                } label: {
                    Label("查看详情", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("在翻译软件中查看详情")

                Button {
                    vm.copyCurrent()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .frame(width: 18)
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("复制释义")

                Spacer(minLength: 0)
            }

            if let status = vm.lookupStatusText {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(2)
            }
            if vm.isCollected {
                HStack(spacing: 6) {
                    Button {
                        vm.openReview()
                    } label: {
                        Label("去复习", systemImage: "graduationcap")
                    }
                    .buttonStyle(GhostButtonStyle())
                    Button {
                        vm.openVocabulary()
                    } label: {
                        Label("查看生词本", systemImage: "book")
                    }
                    .buttonStyle(GhostButtonStyle())
                    if vm.lastCollectedIsNew {
                        Button("撤销收藏") {
                            vm.undoCollect()
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func contextQuote(_ context: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Theme.accent)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(context)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let source = vm.sourceLabel, !source.isEmpty {
                    Text("来自 \(source)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var sentenceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let cleaned = vm.cleaned, cleaned.wasCleaned {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.accent)
                    Text(cleaned.summary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button("撤销清洗") { vm.undoCleaning() }
                        .buttonStyle(GhostButtonStyle())
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(Theme.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Text("原文")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            Text(vm.cleaned?.text ?? vm.query)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            Divider()

            HStack(spacing: 6) {
                Text("译文")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                if vm.isTranslating {
                    ProgressView().controlSize(.small)
                }
                Spacer()
            }

            if let translation = vm.translation, !translation.isEmpty {
                Text(translation)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(10)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button {
                        vm.copyCurrent()
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button {
                        vm.speakSentence()
                    } label: {
                        Label("朗读", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Spacer()
                }
            } else if vm.isTranslating {
                Text("正在翻译…")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }

            if let status = vm.lookupStatusText, vm.translation != nil {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}
