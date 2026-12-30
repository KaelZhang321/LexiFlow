import SwiftUI
import AppKit
import UniformTypeIdentifiers
import LexiFlowCore

/// 词头右侧 160×112 (4:3) 视觉记忆卡：
/// - 具象词：矢量图标 / 按需加载 Wikimedia Commons 实拍图（带署名）/ 本地自定义图
/// - 抽象词：原生 SwiftUI 程序化视觉图解（反义光谱尺 / 词根积木 / 搭配星图）
struct WordVisualCardView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale

    let entry: WordEntry
    let roots: [RootAffix]
    let emojiGlyph: String?

    @State private var mode: WordVisualMode = .autoDiagram
    @State private var isHovered = false
    @State private var customImage: NSImage?
    @State private var photoImage: NSImage?
    @State private var photoAttribution: WordPhotoAttribution?
    @State private var isLoadingPhoto = false
    @State private var photoError: String?
    @State private var showInspectorPopover = false

    private var route: WordVisualRoute {
        WordVisualService.route(for: entry, emojiGlyph: emojiGlyph, hasRoots: !roots.isEmpty)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            cardContent
                .frame(width: 160, height: 112)
                .background(LFColor.fill)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .strokeBorder(LFColor.borderSubtle, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                .onTapGesture {
                    showInspectorPopover = true
                }

            if isHovered || mode == .photo {
                modeMenu
                    .padding(LFSpacing.xs)
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .popover(isPresented: $showInspectorPopover, arrowEdge: .bottom) {
            detailPopover
        }
        .task(id: entry.normalizedWord) {
            await loadInitialVisualState()
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch mode {
        case .customLocal:
            if let customImage {
                Image(nsImage: customImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 160, height: 112)
                    .clipped()
            } else {
                diagramView
            }
        case .photo:
            if let photoImage {
                ZStack(alignment: .bottomLeading) {
                    Image(nsImage: photoImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 160, height: 112)
                        .clipped()
                    if let attr = photoAttribution {
                        Text(attr.license)
                            .font(LFFont.caption(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .padding(.horizontal, LFSpacing.xs)
                            .padding(.vertical, 2)
                            .background(LFColor.bgWindow)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                            .padding(LFSpacing.xs)
                    }
                }
            } else if isLoadingPhoto {
                VStack(spacing: LFSpacing.xs) {
                    ProgressView().controlSize(.small)
                    Text("加载实拍图…")
                        .font(LFFont.caption(scale: scale))
                        .foregroundStyle(LFColor.textTertiary)
                }
            } else {
                VStack(spacing: LFSpacing.xs) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(LFFont.body(scale: scale))
                        .foregroundStyle(LFColor.accent)
                    if let photoError {
                        Text(photoError)
                            .font(LFFont.caption(scale: scale))
                            .foregroundStyle(LFColor.textTertiary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, LFSpacing.xs)
                    } else {
                        Button("加载实拍图") {
                            Task { await loadWikimediaPhoto() }
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                    }
                }
            }
        case .icon:
            concreteIconView
        case .autoDiagram:
            diagramView
        }
    }

    @ViewBuilder
    private var diagramView: some View {
        switch route.diagramKind {
        case .spectrum:
            spectrumDiagram(left: route.leftAntonym ?? "opposite", right: entry.word)
        case .rootBlocks:
            rootBlocksDiagram
        case .collocStar:
            collocStarDiagram
        case .concreteIcon:
            concreteIconView
        }
    }

    private func spectrumDiagram(left: String, right: String) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            Text("反义光谱")
                .font(LFFont.caption(scale: scale, weight: .semibold))
                .foregroundStyle(LFColor.accent)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Circle()
                    .fill(LFColor.textDisabled)
                    .frame(width: 7, height: 7)
                Rectangle()
                    .fill(LFColor.accentSoft)
                    .frame(height: 3)
                Circle()
                    .fill(LFColor.accent)
                    .frame(width: 9, height: 9)
            }
            HStack {
                Text(left)
                    .font(LFFont.caption(scale: scale))
                    .foregroundStyle(LFColor.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(right)
                    .font(LFFont.footnote(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.textPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(LFSpacing.md)
    }

    private var rootBlocksDiagram: some View {
        VStack(alignment: .leading, spacing: LFSpacing.xs) {
            Text("词根积木")
                .font(LFFont.caption(scale: scale, weight: .semibold))
                .foregroundStyle(LFColor.accent)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(Array(roots.prefix(3).enumerated()), id: \.offset) { _, part in
                    VStack(spacing: 2) {
                        Text(part.text)
                            .font(LFFont.caption(scale: scale, weight: .semibold))
                            .foregroundStyle(LFColor.textPrimary)
                            .lineLimit(1)
                        Text(part.meaning)
                            .font(LFFont.caption(scale: scale))
                            .foregroundStyle(LFColor.textTertiary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, LFSpacing.xs)
                    .padding(.vertical, 4)
                    .background(LFColor.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(LFSpacing.sm)
    }

    private var collocStarDiagram: some View {
        let topPhrases: [String] = {
            if !entry.collocationItems.isEmpty {
                return Array(entry.collocationItems.prefix(3).map(\.phrase))
            }
            return Array(entry.collocations.prefix(3))
        }()
        return VStack(alignment: .leading, spacing: LFSpacing.xs) {
            Text("搭配星图")
                .font(LFFont.caption(scale: scale, weight: .semibold))
                .foregroundStyle(LFColor.accent)
            Spacer(minLength: 0)
            if topPhrases.isEmpty {
                Text(entry.word)
                    .font(LFFont.callout(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.textPrimary)
                    .lineLimit(1)
                Text("暂无语料搭配")
                    .font(LFFont.caption(scale: scale))
                    .foregroundStyle(LFColor.textTertiary)
            } else {
                ForEach(Array(topPhrases.enumerated()), id: \.offset) { _, phrase in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(LFColor.accent)
                            .frame(width: 5, height: 5)
                        Text(phrase)
                            .font(LFFont.caption(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textPrimary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(LFSpacing.md)
    }

    private var concreteIconView: some View {
        VStack(spacing: LFSpacing.xs) {
            if let emojiGlyph, !emojiGlyph.isEmpty {
                Text(emojiGlyph)
                    .font(LFFont.wordHero(scale: scale))
            } else {
                Image(systemName: "cube.transparent")
                    .font(LFFont.title2(scale: scale))
                    .foregroundStyle(LFColor.accent)
            }
            Text(entry.word)
                .font(LFFont.caption(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.textSecondary)
                .lineLimit(1)
        }
        .padding(LFSpacing.sm)
    }

    private var modeMenu: some View {
        Menu {
            Button("自动图解") { mode = .autoDiagram }
            Button("矢量图标") { mode = .icon }
            Button("实拍图（Wikimedia）") {
                mode = .photo
                if photoImage == nil {
                    Task { await loadWikimediaPhoto() }
                }
            }
            Divider()
            Button("上传本地图片…") {
                Task { await pickCustomImage() }
            }
            if customImage != nil {
                Button("清除本地图片", role: .destructive) {
                    clearCustomImage()
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(LFFont.footnote(scale: scale))
                .foregroundStyle(LFColor.textSecondary)
                .padding(2)
                .background(LFColor.bgWindow)
                .clipShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("切换配图模式")
    }

    private func clearCustomImage() {
        let word = entry.normalizedWord
        let fallback = route.defaultMode
        Task {
            await WordVisualService.shared.removeCustomImage(for: word)
            customImage = nil
            mode = fallback
        }
    }

    private var detailPopover: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            Text("\(entry.word) · 视觉记忆")
                .font(LFFont.callout(scale: scale, weight: .semibold))
                .foregroundStyle(LFColor.textPrimary)

            if mode == .customLocal, let customImage {
                Image(nsImage: customImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 300, maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
            } else if mode == .photo, let photoImage {
                Image(nsImage: photoImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 300, maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                if let attr = photoAttribution {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("来源：\(attr.sourceName) · \(attr.license)")
                            .font(LFFont.caption(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textSecondary)
                        Text("作者：\(attr.author)")
                            .font(LFFont.caption(scale: scale))
                            .foregroundStyle(LFColor.textTertiary)
                        if let url = URL(string: attr.pageURL) {
                            Link("查看原图与许可说明", destination: url)
                                .font(LFFont.caption(scale: scale))
                        }
                    }
                }
            } else {
                diagramView
                    .frame(width: 260, height: 150)
                    .background(LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                Text(route.isConcrete ? "具象词默认展示矢量图标，可按需加载 Wikimedia 实拍图或上传本地图。" : "抽象词默认采用程序化视觉记忆图解（0 版权风险、离线即时渲染）。")
                    .font(LFFont.caption(scale: scale))
                    .foregroundStyle(LFColor.textTertiary)
            }
        }
        .padding(LFSpacing.lg)
        .frame(width: 320)
    }

    private func loadInitialVisualState() async {
        photoError = nil
        photoImage = nil
        photoAttribution = nil
        customImage = nil

        if let customURL = await WordVisualService.shared.customImageURL(for: entry.normalizedWord),
           let img = NSImage(contentsOf: customURL) {
            customImage = img
            mode = .customLocal
            return
        }

        if let cached = await WordVisualService.shared.cachedPhoto(for: entry.normalizedWord),
           let img = NSImage(contentsOf: cached.imageURL) {
            photoImage = img
            photoAttribution = cached.attribution
            if route.isConcrete {
                mode = .photo
                return
            }
        }

        mode = route.defaultMode
        if route.isConcrete, appModel.prefs.allowOnlineWordPhotos, photoImage == nil {
            mode = .photo
            await loadWikimediaPhoto()
        }
    }

    private func loadWikimediaPhoto() async {
        guard !isLoadingPhoto else { return }
        isLoadingPhoto = true
        photoError = nil
        defer { isLoadingPhoto = false }
        do {
            let result = try await WordVisualService.shared.fetchWikimediaPhoto(
                for: entry.word,
                normalizedWord: entry.normalizedWord
            )
            if let img = NSImage(contentsOf: result.imageURL) {
                photoImage = img
                photoAttribution = result.attribution
            } else {
                photoError = "图片解码失败"
            }
        } catch {
            photoError = "未找到实拍图"
        }
    }

    private func pickCustomImage() async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .webP, .heic]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let saved = try await WordVisualService.shared.saveCustomImage(from: url, for: entry.normalizedWord)
            if let img = NSImage(contentsOf: saved) {
                customImage = img
                mode = .customLocal
            }
        } catch {
            appModel.showToast("保存本地图片失败：\(error.localizedDescription)")
        }
    }
}
