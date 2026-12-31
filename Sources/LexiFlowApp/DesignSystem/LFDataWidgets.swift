import SwiftUI
import AppKit
import Carbon.HIToolbox
import LexiFlowCore

// MARK: - Rating Bar (Shared by Learning & MiniReview)

struct LFRatingBar: View {
    let intervals: [ReviewRating: String]
    var compact: Bool = false
    var isBusy: Bool = false
    let onRate: (ReviewRating) -> Void

    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredRating: ReviewRating?
    @State private var flashedRating: ReviewRating?

    var body: some View {
        HStack(spacing: compact ? 6 : LFSpacing.sm) {
            ForEach(ReviewRating.allCases, id: \.self) { rating in
                let color = LFColor.ratingColor(rating)
                let isHovered = hoveredRating == rating
                let isFlashed = flashedRating == rating
                let interval = intervals[rating] ?? "—"
                Button {
                    trigger(rating)
                } label: {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: compact ? 2 : 4) {
                            Text(rating.label)
                                .font(LFFont.callout(scale: scale, weight: .semibold))
                                .foregroundStyle(isFlashed ? LFColor.textOnAccent : color)
                            Text(interval)
                                .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                                .foregroundStyle(isFlashed ? LFColor.textOnAccent.opacity(0.85) : LFColor.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: compact ? 44 : 56)

                        if !compact {
                            Text("\(rating.rawValue)")
                                .font(LFFont.keycap(scale: scale))
                                .foregroundStyle(isFlashed ? LFColor.textOnAccent.opacity(0.85) : color.opacity(0.75))
                                .padding(.horizontal, 6)
                                .padding(.top, 5)
                        }
                    }
                    .background(
                        isFlashed
                        ? color
                        : (isHovered ? LFColor.tint(color, .medium) : LFColor.tint(color, .soft))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: compact ? LFRadius.md : LFRadius.segmentContainer, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: compact ? LFRadius.md : LFRadius.segmentContainer, style: .continuous)
                            .stroke(LFColor.tint(color, isHovered ? .strong : .medium), lineWidth: 1)
                    )
                    .offset(y: isHovered && !reduceMotion ? -1 : 0)
                    .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isHovered)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .onHover { hovering in
                    if hovering { hoveredRating = rating }
                    else if hoveredRating == rating { hoveredRating = nil }
                }
                .keyboardShortcut(KeyEquivalent(Character(String(rating.rawValue))), modifiers: [])
                .accessibilityLabel("\(rating.label)，\(interval)后复习，快捷键 \(rating.rawValue)")
            }
        }
    }

    private func trigger(_ rating: ReviewRating) {
        flashedRating = rating
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            flashedRating = nil
            onRate(rating)
        }
    }
}

// MARK: - Unified Synonym / Antonym Grid (No Truncation, Full Chinese Gloss)

struct LFRelationGrid: View {
    let relations: [WordRelation]
    var glosses: [String: String] = [:]
    var compact: Bool = false
    var onSelect: ((String) -> Void)? = nil

    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredWord: String?

    private var synonyms: [String] { uniqueWords(for: .synonym) }
    private var antonyms: [String] { uniqueWords(for: .antonym) }
    private var hypernyms: [String] { uniqueWords(for: .hypernym) }
    private var hyponyms: [String] { uniqueWords(for: .hyponym) }
    private var similars: [String] { uniqueWords(for: .similar) }
    private var deriveds: [String] { uniqueWords(for: .derived) }
    private var hasAnyRelation: Bool {
        !synonyms.isEmpty || !antonyms.isEmpty || !hypernyms.isEmpty || !hyponyms.isEmpty || !similars.isEmpty || !deriveds.isEmpty
    }

    private func uniqueWords(for type: WordRelation.RelationType) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for r in relations where r.type == type {
            let word = r.word.trimmed
            let key = word.lowercased()
            guard !word.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(word)
        }
        return result
    }

    var body: some View {
        if !hasAnyRelation {
            Text("暂无近义词 / 反义词 / 语义关联数据")
                .font(LFFont.callout(scale: scale))
                .foregroundStyle(LFColor.textTertiary)
        } else {
            VStack(alignment: .leading, spacing: compact ? LFSpacing.sm : LFSpacing.md) {
                if !synonyms.isEmpty {
                    relationSection(
                        title: "近义词",
                        icon: "equal.circle",
                        words: synonyms,
                        tint: LFColor.synonym
                    )
                }
                if !antonyms.isEmpty {
                    relationSection(
                        title: "反义词",
                        icon: "arrow.left.arrow.right.circle",
                        words: antonyms,
                        tint: LFColor.antonym
                    )
                }
                if !hypernyms.isEmpty {
                    relationSection(
                        title: "上位词（更宽泛）",
                        icon: "arrow.up.circle",
                        words: hypernyms,
                        tint: LFColor.accent
                    )
                }
                if !hyponyms.isEmpty {
                    relationSection(
                        title: "下位词（更具体）",
                        icon: "arrow.down.circle",
                        words: hyponyms,
                        tint: LFColor.posVerb
                    )
                }
                if !similars.isEmpty {
                    relationSection(
                        title: "相似词",
                        icon: "circle.dashed",
                        words: similars,
                        tint: LFColor.info
                    )
                }
                if !deriveds.isEmpty {
                    relationSection(
                        title: "派生词",
                        icon: "arrow.triangle.branch",
                        words: deriveds,
                        tint: LFColor.textSecondary
                    )
                }
            }
        }
    }

    private func relationSection(title: String, icon: String, words: [String], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            LFOverline(title: title, count: words.count, systemImage: icon, tint: tint)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: compact ? 170 : 185), spacing: LFSpacing.sm, alignment: .leading)],
                alignment: .leading,
                spacing: LFSpacing.sm
            ) {
                ForEach(words, id: \.self) { word in
                    let meaning = (glosses[word] ?? glosses[word.lowercased()] ?? "").trimmed
                    let isHovered = hoveredWord == word && onSelect != nil
                    let chipView = VStack(alignment: .leading, spacing: 3) {
                        Text(word)
                            .font(LFFont.callout(scale: scale, weight: .semibold))
                            .foregroundStyle(tint)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if !meaning.isEmpty {
                            Text(meaning)
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, LFSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LFColor.tint(tint, isHovered ? .soft : .subtle))
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous)
                            .stroke(LFColor.tint(tint, isHovered ? .medium : .soft), lineWidth: 0.8)
                    )
                    .offset(y: isHovered && !reduceMotion ? -1 : 0)
                    .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isHovered)

                    if let onSelect {
                        Button { onSelect(word) } label: { chipView }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering { hoveredWord = word }
                                else if hoveredWord == word { hoveredWord = nil }
                            }
                            .help(meaning.isEmpty ? "查询 \(word)" : "\(word)：\(meaning)")
                            .accessibilityLabel(meaning.isEmpty ? "查询 \(word)" : "查询 \(word)，\(meaning)")
                    } else {
                        chipView
                            .help(meaning.isEmpty ? word : "\(word)：\(meaning)")
                    }
                }
            }
        }
    }
}

// MARK: - Root Formula (Formula Bar + Detailed Breakdown)

struct LFRootFormula: View {
    let roots: [RootAffix]
    var compact: Bool = false
    @Environment(\.lfFontScale) private var scale

    /// 合并词典内置词根与本地规则分析结果（去重；已有词根数据时忽略兜底提示）。
    static func merged(dictionaryRoots: [RootAffix], word: String) -> [RootAffix] {
        var result = dictionaryRoots
        for item in WordRootAnalyzer.analyze(word: word) {
            if item.kind == .note, !result.isEmpty { continue }
            if !result.contains(where: { $0.kind == item.kind && $0.text.lowercased() == item.text.lowercased() }) {
                result.append(item)
            }
        }
        return result
    }

    private var morphemes: [RootAffix] {
        roots.filter { $0.kind != .note }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? LFSpacing.sm : LFSpacing.md) {
            if !compact && morphemes.count >= 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(morphemes.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 {
                                Text("+")
                                    .font(LFFont.callout(scale: scale, weight: .semibold))
                                    .foregroundStyle(LFColor.textTertiary)
                            }
                            let color = LFColor.rootColor(item.kind)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.text)
                                    .font(LFFont.mono(scale: scale, size: 13, weight: .semibold))
                                    .foregroundStyle(color)
                                Text(item.kind.label)
                                    .font(LFFont.caption(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.textSecondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(LFColor.tint(color, .soft))
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: compact ? 6 : LFSpacing.sm) {
                ForEach(roots, id: \.id) { item in
                    let color = LFColor.rootColor(item.kind)
                    HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                        Text(item.kind.label)
                            .font(LFFont.caption(scale: scale, weight: .medium))
                            .foregroundStyle(color)
                            .padding(.horizontal, 6)
                            .padding(.vertical, LFSpacing.xxs)
                            .background(LFColor.tint(color, .soft))
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                        Text(item.text)
                            .font(LFFont.mono(scale: scale, size: compact ? 12 : 13, weight: .semibold))
                            .foregroundStyle(LFColor.textPrimary)
                        Text(item.meaning)
                            .font(LFFont.callout(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

// MARK: - Memory Strength Meter (4 Segments)

struct LFMemoryStrengthMeter: View {
    let level: Int // 0...4
    var showLabel: Bool = true
    @Environment(\.lfFontScale) private var scale

    private var activeColor: Color {
        switch level {
        case 4: return LFColor.success
        case 3: return LFColor.accent
        case 2: return LFColor.warning
        case 1: return LFColor.info
        default: return LFColor.textDisabled
        }
    }

    private var labelText: String {
        switch level {
        case 4: return "已稳固"
        case 3: return "较熟悉"
        case 2: return "巩固中"
        case 1: return "初学"
        default: return "新词"
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                ForEach(1...4, id: \.self) { idx in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(idx <= level ? activeColor : LFColor.fill)
                        .frame(width: 16, height: 4)
                }
            }
            if showLabel {
                Text("记忆强度 · \(labelText)")
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textTertiary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("记忆强度 \(level) / 4，\(labelText)")
    }
}

// MARK: - Heatmap (20-week or 52-week GitHub Style)

struct LFHeatmap: View {
    let points: [DailyReviewPoint]
    var weeks: Int = 20
    var cellSize: CGFloat = 11
    @Environment(\.lfFontScale) private var scale
    @State private var hoveredPoint: DailyReviewPoint?

    private var paddedWeeks: [[DailyReviewPoint?]] {
        let totalCells = weeks * 7
        let tail = Array(points.suffix(totalCells))
        var cells: [DailyReviewPoint?] = Array(repeating: nil, count: max(0, totalCells - tail.count))
        cells.append(contentsOf: tail.map { Optional($0) })
        var cols: [[DailyReviewPoint?]] = []
        for w in 0..<weeks {
            let start = w * 7
            cols.append(Array(cells[start..<min(start + 7, cells.count)]))
        }
        return cols
    }

    private var maxCount: Int {
        max(4, points.map(\.count).max() ?? 4)
    }

    private func cellColor(count: Int) -> Color {
        guard count > 0 else { return LFColor.fill }
        let ratio = Double(count) / Double(maxCount)
        if ratio >= 0.75 { return LFColor.accent }
        if ratio >= 0.45 { return LFColor.accent.opacity(0.70) }
        if ratio >= 0.20 { return LFColor.accent.opacity(0.45) }
        return LFColor.accent.opacity(0.22)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack {
                if let hovered = hoveredPoint {
                    Text("\(hovered.date.formatted(.dateTime.month().day())) · 复习 \(hovered.count) 张\(hovered.againCount > 0 ? "（重来 \(hovered.againCount)）" : "")")
                        .font(LFFont.caption(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.accent)
                } else {
                    Text("近 \(weeks) 周学习记录")
                        .font(LFFont.caption(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textTertiary)
                }
                Spacer()
                HStack(spacing: 4) {
                    Text("少").font(LFFont.caption(scale: scale)).foregroundStyle(LFColor.textTertiary)
                    ForEach([0.0, 0.22, 0.45, 0.70, 1.0], id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(level == 0 ? LFColor.fill : LFColor.accent.opacity(level))
                            .frame(width: 9, height: 9)
                    }
                    Text("多").font(LFFont.caption(scale: scale)).foregroundStyle(LFColor.textTertiary)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array(paddedWeeks.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: 3) {
                            ForEach(0..<week.count, id: \.self) { dayIdx in
                                let point = week[dayIdx]
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(cellColor(count: point?.count ?? 0))
                                    .frame(width: cellSize, height: cellSize)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .stroke(hoveredPoint?.id == point?.id && point != nil ? LFColor.textPrimary : .clear, lineWidth: 1)
                                    )
                                    .onHover { hovering in
                                        if hovering { hoveredPoint = point }
                                        else if hoveredPoint?.id == point?.id { hoveredPoint = nil }
                                    }
                                    .help(point.map { "\($0.dayKey)：复习 \($0.count) 张" } ?? "")
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Shortcut Recorder

struct LFShortcutRecorder: View {
    let title: String
    let keyID: String
    let currentHotKey: CustomHotKey
    let defaultHotKey: CustomHotKey
    let allBindings: [String: CustomHotKey]
    let onChange: (CustomHotKey?) -> Void

    @Environment(\.lfFontScale) private var scale
    @State private var isRecording = false
    @State private var conflictMessage: String?
    @State private var eventMonitor: Any?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    if isRecording { stopRecording() } else { startRecording() }
                } label: {
                    Text(isRecording ? "按下快捷键…" : HotKeyFormatter.format(currentHotKey))
                        .font(LFFont.keycap(scale: scale))
                        .foregroundStyle(isRecording ? LFColor.accent : LFColor.textPrimary)
                        .frame(width: 120, height: 28)
                        .background(isRecording ? LFColor.accentSoft : LFColor.fill)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous)
                                .stroke(conflictMessage != nil ? LFColor.danger : (isRecording ? LFColor.accent : LFColor.borderSubtle), lineWidth: isRecording || conflictMessage != nil ? 1.5 : 1)
                        )
                }
                .buttonStyle(.plain)
                .help("点击录制「\(title)」快捷键，按 Esc 取消")
                .accessibilityLabel("录制\(title)快捷键，当前 \(HotKeyFormatter.format(currentHotKey))")

                if currentHotKey != defaultHotKey {
                    LFIconButton(systemImage: "arrow.uturn.backward", tooltip: "恢复默认快捷键", iconSize: 12) {
                        stopRecording()
                        conflictMessage = nil
                        onChange(nil)
                    }
                }
            }
            if let conflictMessage {
                Text(conflictMessage)
                    .font(LFFont.caption(scale: scale))
                    .foregroundStyle(LFColor.danger)
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        conflictMessage = nil
        isRecording = true
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            let carbonMods = HotKeyFormatter.carbonModifiers(from: event.modifierFlags)
            guard carbonMods != 0 else {
                conflictMessage = "请组合 ⌘ / ⌥ / ⌃ / ⇧ 修饰键"
                return nil
            }
            let candidate = CustomHotKey(keyCode: UInt32(event.keyCode), modifiers: carbonMods)
            if let conflict = allBindings.first(where: { $0.key != keyID && $0.value == candidate }) {
                conflictMessage = "与「\(HotKeyRegistry.label(for: conflict.key))」冲突"
                return nil
            }
            conflictMessage = nil
            stopRecording()
            onChange(candidate)
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}

enum HotKeyRegistry {
    struct Spec: Identifiable {
        let id: String
        let numericID: UInt32
        let title: String
        let subtitle: String
        let defaultHotKey: CustomHotKey
    }

    static let all: [Spec] = [
        Spec(id: "selection", numericID: 1, title: "划词翻译", subtitle: "读取选中文字并弹出翻译浮窗",
             defaultHotKey: CustomHotKey(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(optionKey))),
        Spec(id: "clipboard", numericID: 2, title: "剪贴板翻译", subtitle: "翻译当前剪贴板文本",
             defaultHotKey: CustomHotKey(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(optionKey))),
        Spec(id: "miniReview", numericID: 3, title: "迷你复习", subtitle: "打开菜单栏快捷复习弹窗",
             defaultHotKey: CustomHotKey(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(optionKey))),
        Spec(id: "vocabulary", numericID: 4, title: "打开生词本", subtitle: "快速切到主窗口生词本",
             defaultHotKey: CustomHotKey(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(optionKey))),
        Spec(id: "screenshot", numericID: 5, title: "截图 OCR 翻译", subtitle: "框选屏幕区域识别文字并翻译",
             defaultHotKey: CustomHotKey(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(optionKey | shiftKey))),
        Spec(id: "doubleClick", numericID: 6, title: "开关划词翻译", subtitle: "全局快捷键快速开启或关闭划词/双击取词浮窗（可在设置中自定义）",
             defaultHotKey: CustomHotKey(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(optionKey))),
        Spec(id: "revision", numericID: 7, title: "全局原地修订", subtitle: "选中英文句子后一键检查拼写与语法，并直接替换回原应用",
             defaultHotKey: CustomHotKey(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(optionKey)))
    ]

    static func effective(for id: String, prefs: AppPreferences) -> CustomHotKey {
        if let custom = prefs.customHotKeys[id] { return custom }
        return all.first(where: { $0.id == id })?.defaultHotKey ?? CustomHotKey(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(optionKey))
    }

    static func allEffective(prefs: AppPreferences) -> [String: CustomHotKey] {
        var map: [String: CustomHotKey] = [:]
        for spec in all {
            map[spec.id] = effective(for: spec.id, prefs: prefs)
        }
        return map
    }

    static func label(for id: String) -> String {
        all.first(where: { $0.id == id })?.title ?? id
    }
}

enum HotKeyFormatter {
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    static func format(_ hotKey: CustomHotKey) -> String {
        var parts = ""
        if hotKey.modifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if hotKey.modifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if hotKey.modifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if hotKey.modifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        parts += keyName(for: hotKey.keyCode)
        return parts
    }

    private static func keyName(for code: UInt32) -> String {
        switch Int(code) {
        case kVK_ANSI_A: return "A"; case kVK_ANSI_B: return "B"; case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"; case kVK_ANSI_E: return "E"; case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"; case kVK_ANSI_H: return "H"; case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"; case kVK_ANSI_K: return "K"; case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"; case kVK_ANSI_N: return "N"; case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"; case kVK_ANSI_Q: return "Q"; case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"; case kVK_ANSI_T: return "T"; case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"; case kVK_ANSI_W: return "W"; case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"; case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"; case kVK_ANSI_1: return "1"; case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"; case kVK_ANSI_4: return "4"; case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"; case kVK_ANSI_7: return "7"; case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        default: return "K\(code)"
        }
    }
}

// MARK: - Mini Word Popover (Click-to-Lookup inside Translations & Examples)

struct LFMiniWordPopover: View {
    let word: String
    let contextSentence: String?
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.dismiss) private var dismiss

    @State private var outcome: LookupOutcome?
    @State private var isLoading = true
    @State private var collected = false

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            if isLoading {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFSkeletonBlock(width: 110, height: 22)
                    LFSkeletonBlock(width: 240, height: 14)
                    LFSkeletonBlock(width: 190, height: 14)
                }
            } else if let entry = outcome?.entry {
                HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                    Text(entry.word)
                        .font(LFFont.wordCompact(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                    if let phonetic = entry.phoneticUS ?? entry.phoneticUK, !phonetic.isEmpty {
                        Text("/\(phonetic)/")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                    Spacer()
                    LFIconButton(systemImage: "speaker.wave.2.fill", tooltip: "朗读", tint: LFColor.accent, iconSize: 13) {
                        appModel.speech.speak(text: entry.word, language: "en", accent: "us")
                    }
                }
                let groups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH)
                if !groups.isEmpty {
                    DefinitionListView(groups: Array(groups.prefix(3)), compact: true, maxSensesPerGroup: 3)
                } else if let en = entry.definitionEN, !en.isEmpty {
                    Text(en)
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .lineLimit(4)
                }
                Divider().overlay(LFColor.borderSubtle)
                HStack(spacing: LFSpacing.sm) {
                    Button {
                        Task {
                            await appModel.quickCollectWord(entry: entry, context: contextSentence)
                            collected = true
                        }
                    } label: {
                        Label(collected ? "已收藏" : "收藏", systemImage: collected ? "star.fill" : "star")
                    }
                    .buttonStyle(LFButtonStyle(variant: collected ? .secondary : .primary, size: .small))

                    Button("查看完整详解") {
                        dismiss()
                        appModel.lookupRelatedWord(entry.word)
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                    Spacer()
                }
            } else {
                Text("本地词典未收录「\(word)」")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                Button("在翻译中心查询") {
                    dismiss()
                    appModel.lookupRelatedWord(word)
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
            }
        }
        .padding(LFSpacing.lg)
        .frame(width: 310)
        .background(LFColor.surfaceRaised)
        .task(id: word) {
            isLoading = true
            if let store = appModel.dictionaryStore {
                outcome = await store.lookup(word)
                if let entry = outcome?.entry, let userStore = appModel.userStore {
                    collected = (try? await userStore.lookupInfo(normalizedLemma: entry.normalizedWord).existsInVocab) ?? false
                }
            }
            isLoading = false
        }
    }
}

/// 可点击的英文单词行（流式换行布局，悬停虚下划线，点击弹迷你词卡，⌘+点击跳完整词条）。
struct LFInteractiveWordWrap: View {
    let sentence: String
    var highlightWord: String? = nil
    var serif: Bool = true
    var fontSize: CGFloat = 15
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale

    @State private var popoverTokenIndex: Int?
    @State private var hoveredIdx: Int?

    private var tokens: [String] {
        sentence.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    }

    var body: some View {
        // 长文本（>60 词）直接渲染轻量 Text，避免数百个独立 Button/Popover 视图节点占用内存。
        if tokens.count > 60 {
            Text(sentence)
                .font(.system(size: fontSize * scale, weight: .regular, design: serif ? .serif : .default))
                .foregroundStyle(LFColor.textPrimary)
                .lfBodyLineSpacing()
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            LFFlowLayout(horizontalSpacing: 4, verticalSpacing: 4) {
                ForEach(Array(tokens.enumerated()), id: \.offset) { idx, rawToken in
                    let cleanWord = rawToken.trimmingCharacters(in: CharacterSet.letters.inverted)
                    let isEnglishWord = cleanWord.count >= 2 && cleanWord.unicodeScalars.allSatisfy { CharacterSet.letters.contains($0) && $0.isASCII }
                    let isTarget = highlightWord.map { !($0.isEmpty) && cleanWord.caseInsensitiveCompare($0) == .orderedSame } ?? false
                    let isHovered = hoveredIdx == idx && isEnglishWord

                    if isEnglishWord {
                        Button {
                            if NSEvent.modifierFlags.contains(.command) {
                                appModel.lookupRelatedWord(cleanWord)
                            } else {
                                popoverTokenIndex = idx
                            }
                        } label: {
                            Text(rawToken)
                                .font(.system(size: fontSize * scale, weight: isTarget ? .semibold : .regular, design: serif ? .serif : .default))
                                .foregroundStyle(isTarget ? LFColor.accentSoftText : LFColor.textPrimary)
                                .padding(.horizontal, isTarget ? 3 : 0)
                                .background(isTarget ? LFColor.accentSoft : (isHovered ? LFColor.fillHover : .clear))
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .underline(isHovered && !isTarget, pattern: .dot, color: LFColor.textTertiary)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering { hoveredIdx = idx }
                            else if hoveredIdx == idx { hoveredIdx = nil }
                        }
                        .popover(isPresented: Binding(
                            get: { popoverTokenIndex == idx },
                            set: { if !$0 && popoverTokenIndex == idx { popoverTokenIndex = nil } }
                        ), arrowEdge: .bottom) {
                            LFMiniWordPopover(word: cleanWord, contextSentence: sentence)
                                .environmentObject(appModel)
                        }
                        .help("点击查词「\(cleanWord)」，⌘+点击打开完整详解")
                    } else {
                        Text(rawToken)
                            .font(.system(size: fontSize * scale, weight: .regular, design: serif ? .serif : .default))
                            .foregroundStyle(LFColor.textPrimary)
                    }
                }
            }
        }
    }
}

/// 标准 SwiftUI FlowLayout（用于交互式单词换行、筛选药丸自动换行、标签输入等）。
struct LFFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            currentX += size.width + horizontalSpacing
            totalWidth = max(totalWidth, currentX - horizontalSpacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxWidth, totalWidth), height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX && currentX > bounds.minX {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
