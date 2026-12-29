import SwiftUI
import LexiFlowCore

struct OnboardingView: View {
    @EnvironmentObject var appModel: AppModel
    @State private var step = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                Image(systemName: "character.book.closed.fill")
                    .foregroundStyle(Theme.accent)
                Text("欢迎使用 LexiFlow")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("第 \(step + 1) 步 / 共 2 步")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }

            if step == 0 {
                accessibilityStep
            } else {
                environmentStep
            }
        }
        .padding(26)
        .frame(width: 540, height: 410)
        .background(Theme.windowBackground)
        .onAppear {
            appModel.refreshAccessibilityStatus()
            Task { await appModel.refreshTranslationAvailability() }
        }
    }

    private var accessibilityStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "hand.raised.square.on.square")
                .font(.system(size: 30))
                .foregroundStyle(Theme.accent)
            Text("划词读取需要辅助功能权限")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("按下 ⌥D 时，LexiFlow 通过系统的辅助功能接口读取当前选中的文字（以及所在句子作为语境）。它不会在后台监听键盘或鼠标，也不会读取密码框。\n\n可以现在授权，也可以跳过——之后仍可用手动粘贴、剪贴板翻译（⌥V）与翻译中心。")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Image(systemName: appModel.settingsAccessibilityTrusted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(appModel.settingsAccessibilityTrusted ? Theme.success : Theme.textTertiary)
                Text(appModel.settingsAccessibilityTrusted ? "辅助功能已授权" : "尚未授权")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("检查状态") {
                    appModel.refreshAccessibilityStatus()
                }
                .buttonStyle(GhostButtonStyle())
            }
            .padding(10)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))

            Spacer()
            HStack(spacing: 10) {
                if appModel.settingsAccessibilityTrusted {
                    Button("打开系统设置") {
                        appModel.openAccessibilitySettings()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                } else {
                    Button("请求授权") {
                        appModel.requestAccessibilityPermission()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("打开系统设置") {
                        appModel.openAccessibilitySettings()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                Spacer()
                Button("跳过") {
                    step = 1
                }
                .buttonStyle(SecondaryButtonStyle())
                Button("下一步") {
                    step = 1
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private var environmentStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "checklist")
                .font(.system(size: 30))
                .foregroundStyle(Theme.success)
            Text("本地词库与翻译环境")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "book.closed.fill")
                        .foregroundStyle(Theme.accent)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("内置离线词库")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text(appModel.sources.isEmpty ? "正在加载词库信息…" : appModel.sources.map { "\($0.name)（\($0.license)）" }.joined(separator: "、"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider()
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "globe")
                        .foregroundStyle(Theme.accent)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("设备端翻译")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text(appModel.translationAvailabilityText)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider()
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Theme.success)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("无需登录、无需 API Key、无需付费")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("14 天全功能试用；核心查词、收藏与复习完全离线运行。你的文本与学习记录只保存在本机。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))

            Spacer()
            HStack {
                Button("上一步") {
                    step = 0
                }
                .buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button("开始使用") {
                    appModel.completeOnboarding()
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }
}
