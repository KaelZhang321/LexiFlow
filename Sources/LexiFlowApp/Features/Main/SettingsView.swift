import SwiftUI
import LexiFlowCore

struct SettingsView: View {
    @EnvironmentObject var appModel: AppModel
    @State private var accessibilityMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle(title: "偏好设置", subtitle: "全部设置与数据保存在本机；无账号、无遥测、无云端同步")

                    appearanceSection
                    selectionSection
                    doubleClickSection
                    autoCollectSection
                    learningSection
                    voiceSection
                    floatingPanelSection
                    aiSection
                    dataSection
                    licenseSection
                    aboutSection
                }
                .padding(24)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().overlay(Theme.separator)
            settingsFooter
        }
        .onAppear {
            appModel.refreshAccessibilityStatus()
            Task { await appModel.refreshTranslationAvailability() }
        }
    }

    private var settingsFooter: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 12))
                .foregroundStyle(Theme.success)
            Text("设置修改已即时保存到本机")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Button("关闭") {
                appModel.showSettings = false
            }
            .buttonStyle(SecondaryButtonStyle())

            Button("保存并关闭") {
                saveAndClose()
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func saveAndClose() {
        appModel.updatePrefs { _ in }
        appModel.showToast("设置已保存")
        appModel.showSettings = false
    }

    // MARK: Selection & permissions

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "外观", subtitle: "浅色 / 深色主题立即生效，跟随系统为默认")
            HStack(spacing: 10) {
                Text("主题模式")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Picker("主题", selection: Binding(
                    get: { appModel.prefs.appearance },
                    set: { value in appModel.updatePrefs { $0.appearance = value } }
                )) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 260)
            }
        }
        .cardBackground()
    }

    private var doubleClickSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "双击取词", subtitle: "开启后在任意应用中双击单词即可弹出翻译浮窗；快捷键 ⌥⇧W 随时开启/关闭")
            HStack {
                Text("启用双击取词")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { appModel.prefs.doubleClickLookupEnabled },
                    set: { appModel.setDoubleClickLookup(enabled: $0) }
                ))
                .labelsHidden()
                .accessibilityLabel("启用双击取词")
            }
            if appModel.prefs.doubleClickLookupEnabled && !appModel.settingsAccessibilityTrusted {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                    Text("需要辅助功能权限才能读取双击选中的文字")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("请求授权") {
                        appModel.requestAccessibilityPermission()
                    }
                    .buttonStyle(GhostButtonStyle())
                }
            }
            Divider().overlay(Theme.separator)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("排除的应用")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text("在这些应用中双击不会触发取词（密码管理器始终自动排除）")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Button("添加当前前台应用") {
                    appModel.addFrontmostApplicationToDoubleClickExclusions()
                }
                .buttonStyle(GhostButtonStyle())
                Button("添加应用…") {
                    appModel.addApplicationToDoubleClickExclusions()
                }
                .buttonStyle(GhostButtonStyle())
            }
            if appModel.prefs.doubleClickExcludedBundleIDs.isEmpty {
                Text("暂无排除应用")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                VStack(spacing: 6) {
                    ForEach(appModel.prefs.doubleClickExcludedBundleIDs, id: \.self) { bundleID in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(appModel.displayName(for: bundleID))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(bundleID)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Theme.textTertiary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("移除") {
                                appModel.removeDoubleClickExclusion(bundleID)
                            }
                            .buttonStyle(GhostButtonStyle())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
        .cardBackground()
    }

    private var autoCollectSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "划词自动收藏", subtitle: "划词/双击取词查词成功后自动加入生词本（手动输入不会自动收藏）")
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("划词后自动加入生词本")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text("开启后，划词查词结果会自动进入学习队列；密码管理器与安全输入框始终不会读取或收藏。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { appModel.prefs.autoCollectAfterLookup },
                    set: { value in
                        appModel.updatePrefs { $0.autoCollectAfterLookup = value }
                        appModel.showToast(value ? "已开启划词自动收藏" : "已关闭划词自动收藏")
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityLabel("划词后自动加入生词本")
            }
        }
        .cardBackground()
    }

    private var voiceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "语音播报", subtitle: "Kokoro 本地神经语音（自然女声 Heart），中文/日韩或模型缺失时自动回退 macOS 系统语音")
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: appModel.speech.isNeuralAvailable ? "waveform.badge.mic" : "waveform")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(appModel.speech.isNeuralAvailable ? "Kokoro 神经语音已就绪（CoreML · 全程本地离线）" : "当前使用 macOS 系统语音")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(appModel.modelAssets.statusDetail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Text("神经声音")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Picker("神经声音", selection: Binding(
                    get: { appModel.prefs.neuralVoice },
                    set: { value in appModel.updatePrefs { $0.neuralVoice = value } }
                )) {
                    Text("Heart · 自然女声").tag("heart")
                    Text("Michael · 自然男声").tag("michael")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 280)
            }
            HStack(spacing: 8) {
                if voicePackReady {
                    Button {
                        appModel.speech.speak(text: "Hello! This is LexiFlow's natural neural voice.", language: "en", accent: "us")
                    } label: {
                        Label("试听神经语音", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button {
                        appModel.modelAssets.startDownload()
                    } label: {
                        Label("下载神经语音包", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(voicePackBusy)
                }
                if voicePackBusy {
                    Button("取消下载") {
                        appModel.modelAssets.cancelDownload()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                Button("重新检测") {
                    appModel.modelAssets.refresh()
                }
                .buttonStyle(GhostButtonStyle())
                Spacer(minLength: 0)
            }
        }
        .cardBackground()
        .onAppear {
            appModel.modelAssets.refresh()
        }
    }

    private var voicePackReady: Bool {
        if case .ready = appModel.modelAssets.phase { return true }
        return false
    }

    private var voicePackBusy: Bool {
        switch appModel.modelAssets.phase {
        case .downloading, .verifying: return true
        default: return false
        }
    }

    private var floatingPanelSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "浮窗与提醒", subtitle: "划词浮窗位置、固定与每日复习提醒")
            HStack(spacing: 10) {
                Text("浮窗位置")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Picker("浮窗位置", selection: Binding(
                    get: { appModel.prefs.panelPosition },
                    set: { value in appModel.updatePrefs { $0.panelPosition = value } }
                )) {
                    Text("跟随鼠标").tag("mouse")
                    Text("屏幕右上角").tag("corner")
                    Text("上次位置").tag("last")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 280)
            }
            Divider().overlay(Theme.separator)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("每日复习提醒")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                    Text("每天 20:00 通过系统通知提醒复习；可在系统设置中管理通知权限")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { appModel.prefs.dailyReminderEnabled },
                    set: { value in Task { await appModel.setDailyReminder(enabled: value) } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
        }
        .cardBackground()
    }

    private var selectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "划词与权限")
            Toggle(isOn: Binding(
                get: { appModel.prefs.clipboardFallbackEnabled },
                set: { value in appModel.updatePrefs { $0.clipboardFallbackEnabled = value } }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("辅助功能不可用时使用临时复制回退")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                    Text("仅在按下 ⌥D 时模拟一次 ⌘C，并在读取后恢复原剪贴板；不做后台轮询。密码管理器与安全输入框始终阻止。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)

            Divider()

            HStack(alignment: .center, spacing: 10) {
                Image(systemName: appModel.settingsAccessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.shield")
                    .foregroundStyle(appModel.settingsAccessibilityTrusted ? Theme.success : Theme.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appModel.settingsAccessibilityTrusted ? "辅助功能已授权" : "辅助功能未授权")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text("用于按下 ⌥D 时通过 Accessibility 读取当前选中的文字；未授权时仍可用临时复制回退或手动粘贴。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("检查状态") {
                    appModel.refreshAccessibilityStatus()
                }
                .buttonStyle(GhostButtonStyle())
                if appModel.settingsAccessibilityTrusted {
                    Button("打开系统设置") {
                        appModel.openAccessibilitySettings()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                } else {
                    Button("请求授权") {
                        appModel.requestAccessibilityPermission()
                        accessibilityMessage = "已发起授权请求；如未弹窗，请在系统设置 → 隐私与安全性 → 辅助功能中手动勾选 LexiFlow。"
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }

            if let accessibilityMessage {
                Text(accessibilityMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Text("当前环境")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Text(appModel.translationAvailabilityText)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    // MARK: Learning

    private var learningSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "学习")
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("目标保留率")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                    Text("FSRS 以目标保留率计算下次复习间隔，默认 90%")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(String(format: "%.0f%%", appModel.prefs.desiredRetention * 100))
                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, alignment: .trailing)
            }
            Slider(
                value: Binding(
                    get: { appModel.prefs.desiredRetention },
                    set: { value in appModel.updatePrefs { $0.desiredRetention = (value * 100).rounded() / 100 } }
                ),
                in: 0.85...0.95,
                step: 0.01
            )
            .accessibilityLabel("目标保留率")

            Divider()

            HStack {
                Text("每日新词上限")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Stepper(
                    value: Binding(
                        get: { appModel.prefs.dailyNewLimit },
                        set: { value in appModel.updatePrefs { $0.dailyNewLimit = value } }
                    ),
                    in: 0...50
                ) {
                    Text("\(appModel.prefs.dailyNewLimit) 个")
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .frame(width: 64, alignment: .trailing)
                }
                .accessibilityLabel("每日新词上限")
            }

            HStack {
                Text("每日复习上限")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Stepper(
                    value: Binding(
                        get: { appModel.prefs.dailyReviewLimit },
                        set: { value in appModel.updatePrefs { $0.dailyReviewLimit = value } }
                    ),
                    in: 0...300,
                    step: 10
                ) {
                    Text("\(appModel.prefs.dailyReviewLimit) 张")
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .frame(width: 64, alignment: .trailing)
                }
                .accessibilityLabel("每日复习上限")
            }

            HStack {
                Text("默认复习模式")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Picker("默认复习模式", selection: Binding(
                    get: { appModel.prefs.defaultReviewMode },
                    set: { value in appModel.updatePrefs { $0.defaultReviewMode = value } }
                )) {
                    ForEach(ReviewMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    // MARK: Data

    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "AI 助手（BYOK）", subtitle: "自带密钥调用外部模型；发送前确认、结果标注 AI 生成，失败不影响本地功能")
                Spacer()
                MetaChip(text: appModel.prefs.aiEnabled ? "已启用" : "未启用",
                         tint: appModel.prefs.aiEnabled ? Theme.success : Theme.textSecondary)
            }

            HStack(spacing: 10) {
                Text("启用 AI 助手")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { appModel.prefs.aiEnabled },
                    set: { value in appModel.updatePrefs { $0.aiEnabled = value } }
                ))
                .labelsHidden()
                .accessibilityLabel("启用 AI 助手")
            }

            HStack(spacing: 10) {
                Text("服务商")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Picker("服务商", selection: Binding(
                    get: { appModel.aiProviderKind },
                    set: { provider in appModel.setAIProvider(provider) }
                )) {
                    ForEach(AIProviderKind.allCases) { provider in
                        Text(provider.title).tag(provider)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }

            aiTextFieldRow(title: "Base URL",
                           placeholder: appModel.aiProviderKind.defaultBaseURL,
                           text: Binding(
                            get: { appModel.prefs.aiBaseURL },
                            set: { value in appModel.updatePrefs { $0.aiBaseURL = value } }
                           ),
                           accessibility: "AI 服务地址")

            if appModel.aiProviderKind == .ollama {
                localModelRow
            } else {
                aiTextFieldRow(title: "模型",
                               placeholder: appModel.aiProviderKind.defaultModel,
                               text: aiModelBinding,
                               accessibility: "AI 模型")
            }

            HStack(spacing: 8) {
                SecureField("输入 API Key（仅保存到本机钥匙串）", text: $appModel.aiKeyInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .monospaced))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Theme.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityLabel("AI API Key")
                Button("保存密钥") {
                    appModel.saveAIKey()
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("清除") {
                    appModel.clearAIKey()
                }
                .buttonStyle(GhostButtonStyle())
                .disabled(!appModel.aiKeyStored)
            }

            HStack(spacing: 8) {
                Image(systemName: appModel.aiKeyStored ? "checkmark.seal.fill" : "key")
                    .font(.system(size: 11.5))
                    .foregroundStyle(appModel.aiKeyStored ? Theme.success : Theme.textTertiary)
                Text(appModel.aiKeyStored
                     ? "API Key 已保存在 macOS 钥匙串，不写入偏好、日志或备份"
                     : "API Key 未保存（Ollama 本地服务可留空）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button {
                    Task { await appModel.testAIConnection() }
                } label: {
                    Label("测试连接", systemImage: "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            if let status = appModel.aiTestStatus, !status.isEmpty {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(status.hasPrefix("连接成功") ? Theme.success : Theme.textSecondary)
                    .textSelection(.enabled)
            }

            Text("隐私说明：AI 助手默认关闭。仅在你点击生成并在确认弹窗中允许后，输入与上下文才会发送到所选服务商（Ollama 可指向本机）；AI 结果独立显示在 AI 助手面板，不覆盖原文、译文或词典释义，并明确标注为 AI 生成。")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private var aiModelBinding: Binding<String> {
        Binding(
            get: { appModel.prefs.aiModel },
            set: { value in appModel.updatePrefs { $0.aiModel = value } }
        )
    }

    private var localModelRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("本地模型")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button {
                    Task { await appModel.discoverLocalModels() }
                } label: {
                    Label("发现本地模型", systemImage: "magnifyingglass")
                }
                .buttonStyle(SecondaryButtonStyle())

                if appModel.aiLocalModels.isEmpty {
                    TextField(appModel.aiProviderKind.defaultModel, text: aiModelBinding)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .frame(width: 220)
                        .background(Theme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityLabel("本地模型名称")
                } else {
                    Picker("本地模型", selection: aiModelBinding) {
                        if !appModel.prefs.aiModel.isEmpty && !appModel.aiLocalModels.contains(appModel.prefs.aiModel) {
                            Text(appModel.prefs.aiModel).tag(appModel.prefs.aiModel)
                        }
                        ForEach(appModel.aiLocalModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }
            }
            if let status = appModel.aiModelDiscoveryStatus, !status.isEmpty {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(status.hasPrefix("发现失败") ? Theme.warning : Theme.textSecondary)
                    .textSelection(.enabled)
            }
            Text("点击“发现本地模型”会请求 Ollama 的 /api/tags 接口列出已安装模型；发现后可从下拉框选择。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func aiTextFieldRow(title: String, placeholder: String, text: Binding<String>, accessibility: String) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, design: .monospaced))
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(width: 420)
                .background(Theme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel(accessibility)
        }
    }

    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "数据与备份", subtitle: "数据存储于本机 Application Support/LexiFlow；建议定期导出备份")
            HStack(spacing: 10) {
                Button {
                    Task { await appModel.exportCSV() }
                } label: {
                    Label("导出生词 CSV", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    Task { await appModel.exportBackup() }
                } label: {
                    Label("导出本地备份", systemImage: "externaldrive")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    Task { await appModel.importCSV() }
                } label: {
                    Label("导入 CSV", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    Task { await appModel.importExternalExamples() }
                } label: {
                    Label("导入外部例句…", systemImage: "square.and.arrow.down.on.square")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    Task { await appModel.clearExternalExamples() }
                } label: {
                    Label("清空导入例句", systemImage: "trash")
                }
                .buttonStyle(GhostButtonStyle())

                Spacer()
            }
            Text("CSV 包含词条、标签、备注、查询次数与全部语境；备份文件为一致性 SQLite 快照，不含许可证、钥匙串与设置。外部例句支持 Anki .apkg 与 CSV/TSV，仅保存在本地并标注来源，请自行确认导入内容的授权许可。")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    // MARK: License

    private var licenseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "许可与试用")
                Spacer()
                MetaChip(
                    text: appModel.trialState.badgeText,
                    tint: appModel.trialState.isLicensed ? Theme.success : (appModel.trialState.canAddContent ? Theme.accent : Theme.warning)
                )
            }
            Text("14 天全功能试用，无需注册与支付信息。试用到期后，已有词条可继续查询、复习与导出；新增收藏、语境与导入会被限制。正式版为一次性买断，AI 增强（V2）为自带密钥、不另收费。")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if !appModel.trialState.isLicensed {
                HStack(spacing: 8) {
                    TextField("粘贴许可证密钥（LEX1-…）", text: $appModel.licenseKeyInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(Theme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityLabel("许可证密钥")
                    Button("激活") {
                        appModel.activateLicense()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(appModel.licenseKeyInput.trimmed.isEmpty)
                }
                Text("许可证离线校验（Ed25519），激活不联网、不上报设备信息。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                Label("已激活正式版许可", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.success)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    // MARK: About

    private var productIntroCard: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("翻译，让理解更简单。")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text("输入单词、句子或文章，开始探索语言。词根词缀、例句、语法、英美读音与单词微课都在这里。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    introChip("⌥D 划词取词", icon: "text.cursor")
                    introChip("⌥⇧D 截图 OCR", icon: "viewfinder")
                    introChip("⌥V 剪贴板", icon: "doc.on.clipboard")
                    introChip("本地词库 · 设备端翻译", icon: "lock.shield")
                }
            }
            Spacer(minLength: 8)
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.brandGradient.opacity(0.16))
                    .frame(width: 64, height: 64)
                Image(systemName: "character.book.closed.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(Theme.brandGradient)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.heroGradient)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }

    private func introChip(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .medium))
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Theme.fill.opacity(0.9))
        .clipShape(Capsule())
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "关于与隐私")
        productIntroCard
            HStack {
                Text("LexiFlow 1.0.0")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("重新查看引导") {
                    appModel.updatePrefs { $0.onboardingCompleted = false }
                    appModel.section = .today
                }
                .buttonStyle(GhostButtonStyle())
            }
            Text("LexiFlow 是一款原生 macOS 语言学习工具：划词/截图 → 词典与设备端翻译 → 词形归并与语境收藏 → FSRS 间隔复习。核心功能完全离线，无账号、无广告、无埋点、无远程热更新。")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Text("已装词典与许可")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            if appModel.sources.isEmpty {
                Text("正在读取词库信息…")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                ForEach(appModel.sources) { source in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(source.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                            MetaChip(text: source.license)
                            if let version = source.version {
                                Text(version)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }
                        Text(source.attribution)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("隐私承诺")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text("• 不包含任何分析、广告或崩溃上报 SDK；静置时无任何出站网络请求。\n• 选中文本、译文、截图与剪贴板快照仅在本机内存/本地数据库处理，不上传。\n• 辅助功能仅在按下 ⌥D 时读取选中文本；密码管理器与安全输入框直接阻止。\n• 日志与诊断导出不包含查询内容、译文、剪贴板或密钥。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("快捷键")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text("⌥D 划词翻译 · ⌥⇧D 截图 OCR · ⌥V 剪贴板翻译 · ⌥B 生词本 · ⌥L 迷你复习 · ⌘⇧F 词典搜索")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}
