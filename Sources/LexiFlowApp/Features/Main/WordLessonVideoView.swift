import SwiftUI
import Combine
import LexiFlowCore

/// 单词微课“视频”播放器：离线生成的分镜幻灯片 + 自动播放 + 语音朗读，不依赖任何网络视频资源。
struct WordLessonVideoView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.dismiss) private var dismiss
    let entry: WordEntry

    @State private var slides: [LessonSlide]
    @State private var index = 0
    @State private var isPlaying = true
    @State private var elapsed: Double = 0

    private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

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
        .background(Color(red: 0.055, green: 0.065, blue: 0.09))
        .onAppear {
            narrateCurrent()
        }
        .onReceive(ticker) { _ in
            tick()
        }
        .onDisappear {
            appModel.speech.stop()
        }
    }

    private var currentSlide: LessonSlide? {
        guard slides.indices.contains(index) else { return nil }
        return slides[index]
    }

    private var titleBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "play.rectangle.fill")
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("单词微课 · \(entry.word)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text("离线生成的分镜微课 · 共 \(slides.count) 幕 · 约 \(Int(totalDuration)) 秒")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭单词微课")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.white.opacity(0.04))
    }

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.07, green: 0.11, blue: 0.2), Color(red: 0.08, green: 0.07, blue: 0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(Theme.accent.opacity(0.16))
                .frame(width: 260, height: 260)
                .blur(radius: 40)
                .offset(x: 180, y: -90)
            if let slide = currentSlide {
                VStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(Theme.accent.opacity(0.18))
                            .frame(width: 76, height: 76)
                        Image(systemName: slide.symbol)
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(Theme.accent)
                    }
                    Text(slide.kicker)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent.opacity(0.95))
                        .tracking(1.2)
                    Text(slide.title)
                        .font(.system(size: slide.id == 0 ? 46 : 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    VStack(spacing: 8) {
                        ForEach(Array(slide.lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 16, weight: .regular))
                                .foregroundStyle(.white.opacity(0.86))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 40)
                }
                .padding(30)
                .id(slide.id)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(slides) { slide in
                    Capsule()
                        .fill(progress(for: slide.id) > 0 ? Theme.accent : Color.white.opacity(0.14))
                        .frame(height: 3)
                        .overlay(alignment: .leading) {
                            GeometryReader { geo in
                                Capsule()
                                    .fill(Theme.accent)
                                    .frame(width: geo.size.width * progress(for: slide.id))
                            }
                        }
                }
            }
            HStack(spacing: 10) {
                Button {
                    previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(index > 0 ? 0.85 : 0.3))
                .disabled(index == 0)
                .accessibilityLabel("上一幕")

                Button {
                    togglePlay()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Theme.accent)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "暂停" : "播放")

                Button {
                    next()
                } label: {
                    Image(systemName: "forward.fill")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(index < slides.count - 1 ? 0.85 : 0.3))
                .disabled(index >= slides.count - 1)
                .accessibilityLabel("下一幕")

                Spacer()

                Text("第 \(index + 1) / \(slides.count) 幕")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))

                Button {
                    appModel.speech.speak(text: entry.word, language: "en", accent: "us")
                } label: {
                    Label("朗读单词", systemImage: "speaker.wave.2.fill")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.78))
                .accessibilityLabel("朗读单词")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .padding(.bottom, 18)
    }

    // MARK: Playback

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
                withAnimation(.easeInOut(duration: 0.25)) {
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
            withAnimation(.easeInOut(duration: 0.2)) { index = 0 }
            elapsed = 0
        }
        isPlaying.toggle()
        if isPlaying {
            narrateCurrent()
        } else {
            appModel.speech.stop()
        }
    }

    private func next() {
        guard index + 1 < slides.count else { return }
        withAnimation(.easeInOut(duration: 0.25)) { index += 1 }
        elapsed = 0
        narrateCurrent()
    }

    private func previous() {
        guard index > 0 else { return }
        withAnimation(.easeInOut(duration: 0.25)) { index -= 1 }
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
