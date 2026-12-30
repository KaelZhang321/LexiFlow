import SwiftUI
import LexiFlowCore

/// 单词微课“视频”播放器：离线生成的分镜幻灯片 + 自动播放 + 语音朗读，不依赖任何网络视频资源。
struct WordLessonVideoView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: WordEntry

    @State private var slides: [LessonSlide]
    @State private var index = 0
    @State private var isPlaying = true
    @State private var elapsed: Double = 0

    init(entry: WordEntry) {
        self.entry = entry
        let groups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH ?? "")
        _slides = State(initialValue: WordLessonBuilder.build(for: entry, groups: groups))
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            stage
            controls
        }
        .background(LFColor.stageBackground)
        .onAppear { narrateCurrent() }
        .task(id: isPlaying) {
            guard isPlaying else { return }
            while !Task.isCancelled && isPlaying {
                try? await Task.sleep(for: .milliseconds(100))
                if !Task.isCancelled && isPlaying { tick() }
            }
        }
        .onDisappear { appModel.speech.stop() }
    }

    private var currentSlide: LessonSlide? {
        guard slides.indices.contains(index) else { return nil }
        return slides[index]
    }

    private var titleBar: some View {
        HStack(spacing: LFSpacing.md) {
            Image(systemName: "play.rectangle.fill")
                .foregroundStyle(LFColor.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("单词微课 · \(entry.word)")
                    .font(LFFont.callout(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.stageForeground)
                Text("离线分镜微课 · 共 \(slides.count) 幕 · 约 \(Int(totalDuration)) 秒")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.stageForegroundMuted)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LFColor.stageForeground)
                    .frame(width: 28, height: 28)
                    .background(LFColor.stageSurface)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("关闭单词微课")
            .accessibilityLabel("关闭单词微课")
        }
        .padding(.horizontal, LFSpacing.xl)
        .padding(.vertical, LFSpacing.md)
        .background(LFColor.stageSurface)
    }

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [LFColor.stageGradientStart, LFColor.stageGradientEnd],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(LFColor.tint(LFColor.accent, .medium))
                .frame(width: 260, height: 260)
                .blur(radius: 44)
                .offset(x: 180, y: -90)
            if let slide = currentSlide {
                VStack(spacing: LFSpacing.xl) {
                    ZStack {
                        Circle()
                            .fill(LFColor.tint(LFColor.accent, .medium))
                            .frame(width: 72, height: 72)
                        Image(systemName: slide.symbol)
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(LFColor.accent)
                    }
                    Text(slide.kicker)
                        .font(LFFont.overline(scale: scale))
                        .foregroundStyle(LFColor.accent)
                        .tracking(1.2)
                    Text(slide.title)
                        .font(slide.id == 0 ? LFFont.wordFocus(scale: scale) : LFFont.wordMedium(scale: scale))
                        .foregroundStyle(LFColor.stageForeground)
                        .multilineTextAlignment(.center)
                    VStack(spacing: LFSpacing.sm) {
                        ForEach(Array(slide.lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(LFFont.bodyLarge(scale: scale))
                                .foregroundStyle(LFColor.stageForegroundMuted)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 40)
                }
                .padding(LFSpacing.xxxl)
                .id(slide.id)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous))
        .padding(.horizontal, LFSpacing.xl)
        .padding(.vertical, LFSpacing.sm)
    }

    private var controls: some View {
        VStack(spacing: LFSpacing.md) {
            HStack(spacing: LFSpacing.xs) {
                ForEach(slides) { slide in
                    Capsule()
                        .fill(LFColor.stageSurface)
                        .frame(height: 4)
                        .overlay(alignment: .leading) {
                            GeometryReader { geo in
                                Capsule()
                                    .fill(LFColor.accent)
                                    .frame(width: geo.size.width * progress(for: slide.id))
                            }
                        }
                }
            }
            HStack(spacing: LFSpacing.md) {
                Button { previous() } label: {
                    Image(systemName: "backward.fill")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(index > 0 ? LFColor.stageForeground : LFColor.stageForegroundMuted)
                .disabled(index == 0)
                .help("上一幕")

                Button { togglePlay() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LFColor.textOnAccent)
                        .frame(width: 36, height: 36)
                        .background(LFColor.accentFill)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(isPlaying ? "暂停" : "播放")

                Button { next() } label: {
                    Image(systemName: "forward.fill")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(index < slides.count - 1 ? LFColor.stageForeground : LFColor.stageForegroundMuted)
                .disabled(index >= slides.count - 1)
                .help("下一幕")

                Spacer()

                Text("第 \(index + 1) / \(slides.count) 幕")
                    .font(LFFont.caption(scale: scale, weight: .medium).monospacedDigit())
                    .foregroundStyle(LFColor.stageForegroundMuted)

                Button {
                    appModel.speech.speak(text: entry.word, language: "en", accent: "us")
                } label: {
                    Label("朗读单词", systemImage: "speaker.wave.2.fill")
                        .font(LFFont.footnote(scale: scale))
                }
                .buttonStyle(.plain)
                .foregroundStyle(LFColor.stageForeground)
            }
        }
        .padding(.horizontal, LFSpacing.xxl)
        .padding(.top, LFSpacing.sm)
        .padding(.bottom, LFSpacing.xl)
    }

    private var totalDuration: Double {
        slides.reduce(0) { $0 + $1.duration }
    }

    private func progress(for slideID: Int) -> Double {
        if slideID < index { return 1 }
        if slideID > index { return 0 }
        guard let slide = currentSlide else { return 0 }
        return min(1, max(0, elapsed / max(slide.duration, 0.1)))
    }

    private func tick() {
        guard isPlaying, let slide = currentSlide else { return }
        elapsed += 0.1
        if elapsed >= slide.duration {
            if index + 1 < slides.count {
                withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                    index += 1
                }
                elapsed = 0
                narrateCurrent()
            } else {
                elapsed = slide.duration
                isPlaying = false
            }
        }
    }

    private func togglePlay() {
        if !isPlaying, index == slides.count - 1, elapsed >= (currentSlide?.duration ?? 0) {
            withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) { index = 0 }
            elapsed = 0
        }
        isPlaying.toggle()
        if isPlaying { narrateCurrent() } else { appModel.speech.stop() }
    }

    private func next() {
        guard index + 1 < slides.count else { return }
        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) { index += 1 }
        elapsed = 0
        narrateCurrent()
    }

    private func previous() {
        guard index > 0 else { return }
        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) { index -= 1 }
        elapsed = 0
        narrateCurrent()
    }

    private func narrateCurrent() {
        appModel.speech.stop()
        guard let slide = currentSlide else { return }
        if slide.kicker.contains("读音") {
            appModel.speech.speak(text: entry.word, language: "en", accent: "us")
        } else if slide.kicker.contains("例句"), let example = entry.examples.first {
            appModel.speech.speak(text: example.en, language: "en", accent: "us")
        }
    }
}
