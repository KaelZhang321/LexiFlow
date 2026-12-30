import SwiftUI
import AppKit
import LexiFlowCore

struct FloatingCardView: View {
    @EnvironmentObject var vm: PanelViewModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var manualFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(LFColor.borderSubtle)

            ScrollView {
                content
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: LFSpacing.panelMaxHeight - 82)

            if !vm.isManual && (vm.canShowWordSection || vm.translation != nil) {
                if vm.isCollected && vm.canShowWordSection {
                    postCollectStrip
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                Divider().overlay(LFColor.borderSubtle)
                bottomActionBar
            }
        }
        .frame(width: LFSpacing.panelWidth)
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous).fill(LFColor.surfaceRaised)
            } else {
                RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous).fill(.regularMaterial)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous)
                .stroke(LFColor.borderSubtle, lineWidth: 1)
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

    // MARK: - Fixed Header (36pt)

    private var header: some View {
        HStack(spacing: LFSpacing.sm) {
            Image(systemName: "character.book.closed.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LFColor.accent)
            Text(vm.sourceLabel.map { $0.isEmpty ? "LexiFlow" : $0 } ?? "LexiFlow")
                .font(LFFont.footnote(scale: scale, weight: .medium))
                .foregroundStyle(vm.isPinned ? LFColor.accentSoftText : LFColor.textSecondary)
                .lineLimit(1)

            if vm.isPinned {
                Text("已固定")
                    .font(LFFont.caption(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.accent)
            }

            Spacer(minLength: 4)

            LFIconButton(
                systemImage: vm.isPinned ? "pin.fill" : "pin",
                tooltip: vm.isPinned ? "取消固定 ⌘P" : "固定浮窗 ⌘P",
                tint: LFColor.textSecondary,
                active: vm.isPinned,
                size: 26,
                iconSize: 11
            ) {
                vm.isPinned.toggle()
            }
            .keyboardShortcut("p", modifiers: .command)

            LFIconButton(
                systemImage: "arrow.counterclockwise",
                tooltip: "复位浮窗位置",
                size: 26,
                iconSize: 11
            ) {
                NotificationCenter.default.post(name: .lexiflowResetPanelPosition, object: nil)
            }

            if !vm.query.trimmed.isEmpty {
                LFIconButton(
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    tooltip: "在主窗口展开详情 ⌘↩",
                    size: 26,
                    iconSize: 11
                ) {
                    vm.openInMainWindow()
                }
            }

            LFIconButton(
                systemImage: "xmark",
                tooltip: "关闭浮窗 Esc",
                size: 26,
                iconSize: 11
            ) {
                NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(vm.isPinned ? LFColor.accentSoft : .clear)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if vm.isManual {
            manualView
        } else if vm.isLoading && !vm.canShowWordSection && vm.translation == nil {
            loadingSkeleton
        } else {
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                if vm.canShowWordSection {
                    wordSection
                }
                if vm.isAddingContext {
                    contextEditorCard
                }
                if vm.isSentenceMode {
                    if vm.canShowWordSection { Divider().overlay(LFColor.borderSubtle) }
                    sentenceSection
                }
                if let error = vm.errorMessage {
                    if error.contains("安全输入") || error.contains("密码管理器") {
                        blockedPrivacyView(message: error)
                    } else {
                        LFInlineError(message: error, isWarning: true, actionTitle: "手动输入") {
                            vm.showManual(initialText: vm.query)
                        }
                    }
                }
                if !vm.isManual && !vm.isLoading && !vm.canShowWordSection && vm.translation == nil && vm.errorMessage == nil {
                    LFInlineError(message: "未找到结果", isWarning: true, actionTitle: "手动输入") {
                        vm.showManual(initialText: vm.query)
                    }
                }
            }
        }
    }

    private var loadingSkeleton: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSkeletonBlock(width: 120, height: 22)
            LFSkeletonBlock(width: 280, height: 14)
            LFSkeletonBlock(width: 210, height: 14)
        }
        .padding(.vertical, LFSpacing.sm)
    }

    private func blockedPrivacyView(message: String) -> some View {
        VStack(spacing: LFSpacing.sm) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 26))
                .foregroundStyle(LFColor.warning)
            Text(message)
                .font(LFFont.callout(scale: scale))
                .foregroundStyle(LFColor.textSecondary)
                .multilineTextAlignment(.center)
            Button("手动输入") {
                vm.showManual(initialText: "")
            }
            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LFSpacing.md)
    }

    private var manualView: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFOverline(title: "手动查询")
            TextField("粘贴或输入单词或句子…", text: $vm.query, axis: .vertical)
                .textFieldStyle(.plain)
                .font(LFFont.body(scale: scale))
                .lineLimit(1...4)
                .padding(10)
                .background(LFColor.surfaceSunken)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .stroke(LFColor.borderDefault, lineWidth: 1)
                )
                .focused($manualFocused)
                .onSubmit { vm.submitManual() }
            HStack(spacing: LFSpacing.sm) {
                Button("翻译") { vm.submitManual() }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                Button("粘贴剪贴板") {
                    if let string = NSPasteboard.general.string(forType: .string) {
                        vm.query = string
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                Spacer()
            }
            if let error = vm.errorMessage {
                LFInlineError(message: error, isWarning: true)
            }
        }
    }

    // MARK: - Word Section

    private var wordSection: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                Text(vm.displayWord)
                    .font(LFFont.wordCompact(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                pronunciationMiniChip("US", accent: "us")
                pronunciationMiniChip("UK", accent: "uk")
            }

            if let entry = vm.wordEntry {
                HStack(spacing: 6) {
                    if let phonetic = entry.phoneticUS ?? entry.phoneticUK, !phonetic.isEmpty {
                        Text("/\(phonetic)/")
                            .font(LFFont.callout(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                    ForEach(entry.examTags.prefix(3), id: \.self) { tag in
                        MetaChip(text: tag.uppercased(), tint: LFColor.info, softBackground: LFColor.infoSoft)
                    }
                }
            }

            if let resolution = vm.resolution, resolution.matchedBy != .exact,
               let lemma = resolution.lemma, lemma != vm.query.trimmed {
                Label("原形：\(lemma)", systemImage: "arrow.turn.down.right")
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.accent)
            }

            if let entry = vm.wordEntry {
                let zhGroups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH)
                if !zhGroups.isEmpty {
                    DefinitionListView(groups: Array(zhGroups.prefix(3)), compact: true, maxSensesPerGroup: 3)
                        .padding(.top, 2)
                }
                if zhGroups.count > 3 {
                    Button("更多释义 ›") { vm.openInMainWindow() }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            } else if !vm.systemGroups.isEmpty {
                LFOverline(title: "系统词典")
                DefinitionListView(groups: Array(vm.systemGroups.prefix(3)), compact: true, maxSensesPerGroup: 3)
            }

            if let context = vm.contextSentence, !context.isEmpty {
                HStack(alignment: .top, spacing: LFSpacing.sm) {
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(LFColor.accent)
                        .frame(width: 2)
                    Text(context)
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }

            if let status = vm.lookupStatusText, !vm.isCollected {
                Text(status)
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }
        }
    }

    private var contextEditorCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            LFOverline(title: "再存一句语境")
            TextField("输入或粘贴包含该词的句子…", text: $vm.contextDraft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(LFFont.callout(scale: scale))
                .lineLimit(2...4)
                .padding(8)
                .background(LFColor.surfaceSunken)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .stroke(LFColor.borderDefault, lineWidth: 1)
                )
            HStack(spacing: LFSpacing.sm) {
                Button("取消") {
                    vm.isAddingContext = false
                    vm.contextDraft = ""
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                Spacer()
                Button("保存语境") {
                    vm.saveContextDraft()
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                .disabled(vm.contextDraft.trimmed.isEmpty || vm.isCollecting)
            }
        }
        .padding(LFSpacing.sm)
        .background(LFColor.fill)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
    }

    private func pronunciationMiniChip(_ label: String, accent: String) -> some View {
        Button {
            vm.speakWord(accent: accent)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(LFColor.accent)
                Text(label)
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textSecondary)
            }
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("朗读 \(label)")
    }

    // MARK: - Sentence Section

    private var sentenceSection: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            if let cleaned = vm.cleaned, cleaned.wasCleaned {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 11))
                        .foregroundStyle(LFColor.info)
                    Text(cleaned.summary)
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.info)
                        .lineLimit(1)
                    Spacer()
                    Button("撤销") { vm.undoCleaning() }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }

            Text(vm.cleaned?.text ?? vm.query)
                .font(LFFont.body(scale: scale, serif: true))
                .foregroundStyle(LFColor.textSecondary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            Divider().overlay(LFColor.borderSubtle)

            if let translation = vm.translation, !translation.isEmpty {
                Text(translation)
                    .font(LFFont.bodyLarge(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLargeLineSpacing()
                    .lineLimit(10)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else if vm.isTranslating {
                VStack(alignment: .leading, spacing: 6) {
                    LFSkeletonBlock(width: 260, height: 14)
                    LFSkeletonBlock(width: 190, height: 14)
                }
            }
        }
    }

    // MARK: - Post-Collect Strip & Fixed Bottom Bar (44pt)

    private var postCollectStrip: some View {
        HStack(spacing: LFSpacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(LFColor.success)
            Text(vm.statusMessage?.isEmpty == false ? vm.statusMessage! : "已加入生词本")
                .font(LFFont.caption(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.accentSoftText)
                .lineLimit(1)
            Spacer()
            Button("去复习") { vm.openReview() }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            Button("生词本") { vm.openVocabulary() }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            if vm.lastCollectedIsNew {
                Button("撤销") { vm.undoCollect() }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(LFColor.accentSoft)
    }

    private var bottomActionBar: some View {
        HStack(spacing: LFSpacing.sm) {
            if vm.canShowWordSection {
                Button {
                    if vm.isCollected {
                        if vm.isAddingContext {
                            vm.isAddingContext = false
                        } else {
                            vm.beginAddContext()
                        }
                    } else {
                        vm.collectCurrent()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: vm.isCollected ? "star.fill" : "star")
                        Text(vm.isCollected ? "再存语境" : "收藏")
                    }
                }
                .buttonStyle(LFButtonStyle(variant: vm.isCollected ? .secondary : .primary, size: .small))
                .disabled(vm.isCollecting)
                .keyboardShortcut("s", modifiers: .command)
                .help(vm.isCollected ? "添加/编辑语境句子 ⌘S" : "收藏到生词本 ⌘S")

                Button {
                    vm.openInMainWindow()
                } label: {
                    Text("详情")
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                .keyboardShortcut(.return, modifiers: .command)
                .help("在翻译软件中查看详情 ⌘↩")
            }

            Spacer(minLength: 4)

            LFIconButton(systemImage: "doc.on.doc", tooltip: "复制 ⌘C", size: 28, iconSize: 13) {
                vm.copyCurrent()
            }
            .keyboardShortcut("c", modifiers: .command)

            LFIconButton(systemImage: "speaker.wave.2", tooltip: "朗读", size: 28, iconSize: 13) {
                if vm.canShowWordSection {
                    vm.speakWord(accent: "us")
                } else {
                    vm.speakSentence()
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }
}
