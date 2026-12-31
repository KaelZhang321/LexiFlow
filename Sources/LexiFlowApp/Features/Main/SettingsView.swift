import SwiftUI
import AppKit
import UniformTypeIdentifiers
import LexiFlowCore

struct SettingsView: View {
    @EnvironmentObject var appModel: AppModel
    @ObservedObject var ai: AIAssistantModel
    @ObservedObject var modelAssets: ModelAssetManager
    @ObservedObject var localLLM: LocalLLMModelManager
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText = ""
    @State private var revealAPIKey = false
    @State private var accessibilityMessage: String?

    private var filteredCategories: [SettingsCategory] {
        let q = searchText.trimmed.lowercased()
        guard !q.isEmpty else { return SettingsCategory.allCases }
        return SettingsCategory.allCases.filter {
            $0.title.lowercased().contains(q) || $0.searchKeywords.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebarPane
                    .frame(width: 210)
                Rectangle().fill(LFColor.borderSubtle).frame(width: 1)
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider().overlay(LFColor.borderSubtle)
            settingsFooter
        }
        .background(LFColor.bgWindow)
        .onAppear {
            appModel.refreshAccessibilityStatus()
            modelAssets.refresh()
            Task { await appModel.refreshTranslationAvailability() }
            if let term = appModel.settingsHighlightTerm, !term.isEmpty {
                searchText = term
                appModel.settingsHighlightTerm = nil
            }
        }
        .task(id: appModel.settingsAccessibilityTrusted) {
            // 仅在未授权时轮询，授权后立即停止，零后台唤醒。
            guard !appModel.settingsAccessibilityTrusted else { return }
            while !Task.isCancelled && !appModel.settingsAccessibilityTrusted {
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { break }
                appModel.refreshAccessibilityStatus()
            }
        }
        .onChange(of: searchText) { _, _ in
            if let first = filteredCategories.first, !filteredCategories.contains(appModel.settingsCategory) {
                appModel.settingsCategory = first
            }
        }
    }

    // MARK: - Sidebar

    private var sidebarPane: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSearchField(text: $searchText, placeholder: "搜索设置…", height: 30)
                .padding(.horizontal, LFSpacing.md)
                .padding(.top, LFSpacing.lg)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(filteredCategories) { cat in
                        let active = appModel.settingsCategory == cat
                        Button {
                            withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                                appModel.settingsCategory = cat
                            }
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(cat.badgeTint)
                                        .frame(width: 22, height: 22)
                                    Image(systemName: cat.systemImage)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(LFColor.textOnAccent)
                                }
                                Text(cat.title)
                                    .font(LFFont.callout(scale: scale, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? LFColor.accentSoftText : LFColor.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .background(active ? LFColor.accentSoft : .clear)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, LFSpacing.sm)
                .padding(.bottom, LFSpacing.lg)
            }
        }
        .background(LFColor.bgSidebar)
    }

    // MARK: - Detail Pane

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LFSpacing.xl) {
                Text(appModel.settingsCategory.title)
                    .font(LFFont.title1(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)

                switch appModel.settingsCategory {
                case .general: generalTab
                case .capture: captureTab
                case .voice: voiceTab
                case .learning: learningTab
                case .ai: aiTab
                case .shortcuts: shortcutsTab
                case .data: dataTab
                case .license: licenseTab
                case .about: aboutTab
                }
            }
            .padding(LFSpacing.xxl)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Footer

    private var settingsFooter: some View {
        HStack(spacing: LFSpacing.md) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(LFColor.success)
                Text("已自动保存到本机")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
            }
            Spacer()
            Button("关闭") {
                appModel.showSettings = false
            }
            .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
            .keyboardShortcut(.escape, modifiers: [])

            Button("保存并关闭") {
                appModel.updatePrefs { _ in }
                appModel.showToast("设置已保存")
                appModel.showSettings = false
            }
            .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, LFSpacing.xxl)
        .frame(height: 52)
        .background(LFColor.surface)
    }

    // MARK: - 1. General

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            settingsGroup(title: "外观") {
                settingRow(title: "主题模式", subtitle: "浅色 / 深色立即生效") {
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
                    .frame(width: 240)
                }

                Divider().overlay(LFColor.borderSubtle)

                settingRow(title: "强调色", subtitle: "默认使用 LexiFlow 沉静靛蓝") {
                    Picker("强调色", selection: Binding(
                        get: { appModel.prefs.accentStyle },
                        set: { value in appModel.updatePrefs { $0.accentStyle = value } }
                    )) {
                        Text("品牌靛蓝").tag("indigo")
                        Text("跟随系统").tag("system")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }

                Divider().overlay(LFColor.borderSubtle)

                settingRow(title: "界面字号", subtitle: "全局等比缩放正文与控件文字") {
                    Picker("界面字号", selection: Binding(
                        get: { appModel.prefs.fontScale },
                        set: { value in appModel.updatePrefs { $0.fontScale = value } }
                    )) {
                        Text("小").tag("small")
                        Text("标准").tag("standard")
                        Text("大").tag("large")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
            }

            settingsGroup(title: "启动") {
                settingRow(title: "默认首页", subtitle: "默认打开翻译中心；也可设为今日概览或按待复习数量自动切换") {
                    Picker("默认首页", selection: Binding(
                        get: { appModel.prefs.defaultHomeSection },
                        set: { value in appModel.updatePrefs { $0.defaultHomeSection = value } }
                    )) {
                        Text("翻译中心（默认）").tag("translate")
                        Text("今日概览").tag("today")
                        Text("智能切换").tag("auto")
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
            }

            settingsGroup(title: "默认翻译来源与百度翻译 API") {
                settingRow(title: "默认优先展示结果", subtitle: "翻译中心默认选中的结果标签页（Google / Baidu / 本机）") {
                    Picker("默认翻译来源", selection: Binding(
                        get: { TranslationEngineMode.fromStored(appModel.prefs.translationEngine).rawValue },
                        set: { value in appModel.updatePrefs { $0.translationEngine = value } }
                    )) {
                        Text("Google").tag(TranslationEngineMode.google.rawValue)
                        Text("Baidu").tag(TranslationEngineMode.baidu.rawValue)
                        Text("本机").tag(TranslationEngineMode.local.rawValue)
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
                Divider().overlay(LFColor.borderSubtle)
                settingRow(title: "百度翻译 APP ID", subtitle: "在百度翻译开放平台（fanyi-api.baidu.com）开发者信息中获取") {
                    TextField("输入 APP ID", text: Binding(
                        get: { appModel.prefs.baiduAppID },
                        set: { value in appModel.updatePrefs { $0.baiduAppID = value } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                }
                Divider().overlay(LFColor.borderSubtle)
                settingRow(title: "百度翻译密钥", subtitle: "仅保存在本机，用于计算 MD5 签名，绝不上传至其他服务器") {
                    SecureField("输入密钥", text: Binding(
                        get: { appModel.baiduSecretKey },
                        set: { value in appModel.baiduSecretKey = value }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                }
            }

            settingsGroup(title: "修订引擎（LanguageTool）") {
                settingRow(title: "LanguageTool 服务地址", subtitle: "默认使用官方公开接口，也可填写自建 Docker 地址（如 http://localhost:8010）") {
                    TextField("https://api.languagetool.org", text: Binding(
                        get: { appModel.prefs.languageToolEndpoint },
                        set: { value in appModel.updatePrefs { $0.languageToolEndpoint = value } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                }
            }
        }
    }

    // MARK: - 2. Capture & Floating Panel

    private var captureTab: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            settingsGroup(title: "划词与浮窗") {
                settingRow(title: "浮窗弹出位置", subtitle: "在任意应用取词时浮窗的默认定位方式") {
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
                    .frame(width: 260)
                }

                Divider().overlay(LFColor.borderSubtle)

                settingRow(title: "划词后自动加入生词本", subtitle: "划词或双击取词成功查到词条后自动收藏；手动输入不自动收藏") {
                    Toggle("", isOn: Binding(
                        get: { appModel.prefs.autoCollectAfterLookup },
                        set: { value in
                            appModel.updatePrefs { $0.autoCollectAfterLookup = value }
                            appModel.showToast(value ? "已开启划词自动收藏" : "已关闭划词自动收藏")
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider().overlay(LFColor.borderSubtle)

                settingRow(title: "临时复制回退", subtitle: "辅助功能不可用时，仅在按 ⌥D 瞬间读取并恢复剪贴板，不后台轮询") {
                    Toggle("", isOn: Binding(
                        get: { appModel.prefs.clipboardFallbackEnabled },
                        set: { value in appModel.updatePrefs { $0.clipboardFallbackEnabled = value } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }

            settingsGroup(title: "双击取词") {
                let toggleHK = HotKeyFormatter.format(HotKeyRegistry.effective(for: "doubleClick", prefs: appModel.prefs))
                settingRow(title: "启用双击英文取词", subtitle: "在任意应用双击英文单词即弹出浮窗；可用 \(toggleHK) 随时切换（可在「快捷键」中修改）") {
                    Toggle("", isOn: Binding(
                        get: { appModel.prefs.doubleClickLookupEnabled },
                        set: { appModel.setDoubleClickLookup(enabled: $0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider().overlay(LFColor.borderSubtle)

                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("排除的应用")
                                .font(LFFont.callout(scale: scale, weight: .medium))
                                .foregroundStyle(LFColor.textPrimary)
                            Text("密码管理器与安全输入框始终强制排除")
                                .font(LFFont.caption(scale: scale, weight: .regular))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                        Spacer()
                        Button("添加前台应用") {
                            appModel.addFrontmostApplicationToDoubleClickExclusions()
                        }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                        Button("选择应用…") {
                            appModel.addApplicationToDoubleClickExclusions()
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                    }

                    // Built-in locked row
                    HStack(spacing: LFSpacing.sm) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(LFColor.success)
                            .frame(width: 20)
                        Text("密码管理器与安全输入框（系统强制保护）")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                        Spacer()
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))

                    ForEach(appModel.prefs.doubleClickExcludedBundleIDs, id: \.self) { bundleID in
                        HStack(spacing: LFSpacing.sm) {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable()
                                    .frame(width: 20, height: 20)
                            } else {
                                Image(systemName: "app.dashed")
                                    .frame(width: 20, height: 20)
                                    .foregroundStyle(LFColor.textTertiary)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(appModel.displayName(for: bundleID))
                                    .font(LFFont.callout(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.textPrimary)
                                Text(bundleID)
                                    .font(LFFont.caption(scale: scale, weight: .regular))
                                    .foregroundStyle(LFColor.textTertiary)
                            }
                            Spacer()
                            LFIconButton(systemImage: "minus.circle", tooltip: "移除排除", tint: LFColor.danger, iconSize: 14) {
                                appModel.removeDoubleClickExclusion(bundleID)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(LFColor.fill)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                    }
                }
            }

            settingsGroup(title: "系统权限") {
                HStack(spacing: LFSpacing.md) {
                    Circle()
                        .fill(appModel.settingsAccessibilityTrusted ? LFColor.success : LFColor.warning)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(appModel.settingsAccessibilityTrusted ? "辅助功能已授权" : "辅助功能未授权")
                            .font(LFFont.callout(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textPrimary)
                        Text("用于 ⌥D 与双击取词读取当前选中文字；本页每 2 秒自动检测状态")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                    Spacer()
                    if appModel.settingsAccessibilityTrusted {
                        Button("系统设置") { appModel.openAccessibilitySettings() }
                            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                    } else {
                        Button("请求授权") {
                            appModel.requestAccessibilityPermission()
                            accessibilityMessage = "请在系统设置 → 隐私与安全性 → 辅助功能中勾选 LexiFlow。"
                        }
                        .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                    }
                }
                if let accessibilityMessage {
                    Text(accessibilityMessage)
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.warning)
                }
                Divider().overlay(LFColor.borderSubtle)
                settingRow(title: "设备端翻译语言包", subtitle: appModel.translationAvailabilityText) {
                    Button("重新检测") { Task { await appModel.refreshTranslationAvailability() } }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }
        }
    }

    // MARK: - 3. Voice

    private var voiceTab: some View {
        let ready: Bool = { if case .ready = modelAssets.phase { return true }; return false }()
        let busy: Bool = {
            switch modelAssets.phase {
            case .downloading, .verifying: return true
            default: return false
            }
        }()

        return settingsGroup(title: "Kokoro 本地神经语音") {
            HStack(spacing: LFSpacing.md) {
                Circle()
                    .fill(appModel.speech.isNeuralAvailable ? LFColor.success : LFColor.warning)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appModel.speech.isNeuralAvailable ? "Kokoro 神经语音已就绪（CoreML 离线）" : "当前使用 macOS 系统语音回退")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textPrimary)
                    Text(modelAssets.statusDetail)
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                Spacer()
            }

            Divider().overlay(LFColor.borderSubtle)

            settingRow(title: "英文神经声线", subtitle: "中文/日韩或模型缺失时自动回退高质量系统语音") {
                Picker("神经声线", selection: Binding(
                    get: { appModel.prefs.neuralVoice },
                    set: { value in appModel.updatePrefs { $0.neuralVoice = value } }
                )) {
                    Text("Heart · 女声").tag("heart")
                    Text("Michael · 男声").tag("michael")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            Divider().overlay(LFColor.borderSubtle)

            HStack(spacing: LFSpacing.sm) {
                if ready {
                    Button {
                        appModel.speech.speak(text: "Hello! This is LexiFlow's natural neural voice.", language: "en", accent: "us")
                    } label: {
                        Label("试听神经语音", systemImage: "play.fill")
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                } else {
                    Button {
                        modelAssets.startDownload()
                    } label: {
                        Label("下载神经语音包", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                    .disabled(busy)
                }
                if busy {
                    Button("取消下载") { modelAssets.cancelDownload() }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                }
                Button("重新检测") { modelAssets.refresh() }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .regular))
                Spacer()
            }
        }
    }

    // MARK: - 4. Learning

    private var learningTab: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            settingsGroup(title: "FSRS 间隔排程") {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("目标保留率")
                                .font(LFFont.callout(scale: scale, weight: .medium))
                                .foregroundStyle(LFColor.textPrimary)
                            Text("越高则复习间隔越短、记忆越稳固，推荐 90%")
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                        }
                        Spacer()
                        Text(String(format: "%.0f%%", appModel.prefs.desiredRetention * 100))
                            .font(LFFont.callout(scale: scale, weight: .semibold).monospacedDigit())
                            .foregroundStyle(LFColor.accent)
                    }
                    Slider(
                        value: Binding(
                            get: { appModel.prefs.desiredRetention },
                            set: { value in appModel.updatePrefs { $0.desiredRetention = (value * 100).rounded() / 100 } }
                        ),
                        in: 0.85...0.95,
                        step: 0.01
                    )
                }

                Divider().overlay(LFColor.borderSubtle)

                settingRow(title: "每日新词上限", subtitle: "范围 0–50 个") {
                    Stepper(
                        value: Binding(
                            get: { appModel.prefs.dailyNewLimit },
                            set: { value in appModel.updatePrefs { $0.dailyNewLimit = value } }
                        ),
                        in: 0...50
                    ) {
                        Text("\(appModel.prefs.dailyNewLimit) 个")
                            .font(LFFont.callout(scale: scale, weight: .medium).monospacedDigit())
                            .frame(width: 56, alignment: .trailing)
                    }
                }

                Divider().overlay(LFColor.borderSubtle)

                settingRow(title: "每日复习上限", subtitle: "范围 0–300 张，步进 10") {
                    Stepper(
                        value: Binding(
                            get: { appModel.prefs.dailyReviewLimit },
                            set: { value in appModel.updatePrefs { $0.dailyReviewLimit = value } }
                        ),
                        in: 0...300,
                        step: 10
                    ) {
                        Text("\(appModel.prefs.dailyReviewLimit) 张")
                            .font(LFFont.callout(scale: scale, weight: .medium).monospacedDigit())
                            .frame(width: 56, alignment: .trailing)
                    }
                }

                Divider().overlay(LFColor.borderSubtle)

                settingRow(title: "默认复习模式", subtitle: "进入学习中心时默认选中的训练模式") {
                    Picker("默认模式", selection: Binding(
                        get: { appModel.prefs.defaultReviewMode },
                        set: { value in appModel.updatePrefs { $0.defaultReviewMode = value } }
                    )) {
                        ForEach(ReviewMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
            }

            settingsGroup(title: "复习提醒") {
                settingRow(title: "每日 20:00 复习通知", subtitle: "本地系统通知，不依赖网络与账号") {
                    Toggle("", isOn: Binding(
                        get: { appModel.prefs.dailyReminderEnabled },
                        set: { value in Task { await appModel.setDailyReminder(enabled: value) } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }
        }
    }

    // MARK: - 5. AI Assistant (Embedded 0.6B / Ollama / BYOK)

    private var aiTab: some View {
        let currentProvider = ai.providerKind(from: appModel.prefs)
        return VStack(alignment: .leading, spacing: LFSpacing.lg) {
            settingsGroup(title: "AI 助手（默认内置 0.6B 离线模型，可切换 Ollama / BYOK）") {
                // 4 Provider Radio Cards (2x2 Grid)
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFOverline(title: "选择引擎与服务商")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: LFSpacing.sm), GridItem(.flexible(), spacing: LFSpacing.sm)], spacing: LFSpacing.sm) {
                        ForEach(AIProviderKind.allCases) { provider in
                            let active = currentProvider == provider
                            Button {
                                appModel.setAIProvider(provider)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Image(systemName: providerIcon(provider))
                                            .foregroundStyle(active ? LFColor.ai : LFColor.textSecondary)
                                        Spacer()
                                        Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(active ? LFColor.ai : LFColor.textDisabled)
                                    }
                                    Text(provider.title)
                                        .font(LFFont.callout(scale: scale, weight: .semibold))
                                        .foregroundStyle(LFColor.textPrimary)
                                    Text(provider.subtitle)
                                        .font(LFFont.caption(scale: scale, weight: .regular))
                                        .foregroundStyle(LFColor.textTertiary)
                                }
                                .padding(LFSpacing.md)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(active ? LFColor.aiSoft : LFColor.fill)
                                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                                        .stroke(active ? LFColor.ai : .clear, lineWidth: 1.5)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().overlay(LFColor.borderSubtle)

                if currentProvider == .embedded {
                    embeddedLLMSection
                } else {
                    remoteOrOllamaAISection(currentProvider: currentProvider)
                }
            }

            settingsGroup(title: "本地缓存") {
                settingRow(title: "AI 响应缓存", subtitle: "相同任务与输入会优先命中本地 SQLite 缓存以节省算力、费用与响应时间") {
                    Button("清空 AI 缓存") {
                        Task { await appModel.clearAICache() }
                    }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                }
            }
        }
    }

    private func providerIcon(_ provider: AIProviderKind) -> String {
        switch provider {
        case .embedded: return "cpu"
        case .ollama: return "desktopcomputer"
        case .openAICompatible: return "cloud"
        case .anthropic: return "sparkles.rectangle.stack"
        }
    }

    @ViewBuilder
    private var embeddedLLMSection: some View {
        let ready = localLLM.isInstalled
        let busy = localLLM.phase.isBusy
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack(spacing: LFSpacing.sm) {
                Circle()
                    .fill(ready ? LFColor.success : (busy ? LFColor.ai : LFColor.warning))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ready ? "内置 Qwen3-0.6B 已就绪（llama.cpp Metal 离线）" : "内嵌 llama.cpp（XCFramework）· 无需安装 Ollama")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textPrimary)
                    Text(localLLM.statusDetail)
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                Spacer()
            }

            if case .downloading(let received, let total) = localLLM.phase, total > 0 {
                ProgressView(value: Double(received), total: Double(total))
                    .tint(LFColor.ai)
            } else if case .verifying = localLLM.phase {
                HStack(spacing: LFSpacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("正在校验 GGUF 完整性…")
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.textSecondary)
                }
            }

            HStack(spacing: LFSpacing.sm) {
                if ready {
                    Button {
                        Task { await ai.testConnection(prefs: appModel.prefs) { appModel.showToast($0) } }
                    } label: {
                        HStack(spacing: 5) {
                            if ai.isTestingConnection {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "bolt.fill")
                            }
                            Text("测试本地推理")
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                    .disabled(ai.isTestingConnection)

                    if ai.isEmbeddedModelLoaded {
                        Button("释放内存") {
                            Task { await ai.unloadEmbeddedModel { appModel.showToast($0) } }
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                    }
                } else {
                    Button {
                        localLLM.startDownload()
                    } label: {
                        Label("一键下载 Qwen3-0.6B（~397 MB）", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                    .disabled(busy)
                }

                if busy {
                    Button("暂停下载") { localLLM.cancelDownload() }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                }

                Button("导入本地 GGUF…") {
                    importLocalGGUFFile()
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                .disabled(busy)

                if ready {
                    Button("卸载") {
                        Task {
                            await ai.unloadEmbeddedModel()
                            do {
                                try localLLM.uninstall()
                                appModel.showToast("已卸载内置 0.6B 模型")
                            } catch {
                                appModel.showToast("卸载失败：\(error.localizedDescription)")
                            }
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .regular))
                }

                Spacer()
            }

            if let status = ai.testStatus, !status.isEmpty {
                Text(status)
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(ai.testSucceeded == true ? LFColor.success : (ai.testSucceeded == false ? LFColor.danger : LFColor.textSecondary))
                    .textSelection(.enabled)
            }

            Text("原理与资源策略：模型文件独立存放在本机 Application Support 目录，不打入安装包；首次使用时按需 mmap 加载至 Apple Silicon Metal，闲置 3 分钟自动卸载归零内存，无后台常驻进程、零数据外发。")
                .font(LFFont.caption(scale: scale, weight: .regular))
                .foregroundStyle(LFColor.textTertiary)
                .lfBodyLineSpacing()
        }
    }

    private func importLocalGGUFFile() {
        let panel = NSOpenPanel()
        panel.title = "选择本地 GGUF 模型文件"
        panel.message = "支持任何 4-bit / 8-bit 量化 GGUF 模型（推荐 Qwen3-0.6B-Q4_K_M.gguf）"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await ai.unloadEmbeddedModel()
            do {
                try localLLM.importLocalGGUF(from: url)
                appModel.updatePrefs { $0.aiModel = localLLM.activeDisplayName }
                appModel.showToast("已导入本地模型：\(localLLM.activeDisplayName)")
            } catch {
                appModel.showToast(error.localizedDescription)
            }
        }
    }

    @ViewBuilder
    private func remoteOrOllamaAISection(currentProvider: AIProviderKind) -> some View {
        // Base URL
        HStack(spacing: LFSpacing.md) {
            Text("Base URL")
                .font(LFFont.callout(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.textPrimary)
                .frame(width: 84, alignment: .leading)
            TextField(currentProvider.defaultBaseURL, text: Binding(
                get: { appModel.prefs.aiBaseURL },
                set: { value in appModel.updatePrefs { $0.aiBaseURL = value } }
            ))
            .textFieldStyle(.plain)
            .font(LFFont.mono(scale: scale, size: 12.5))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        }

        // Model (or Ollama Discovery)
        if currentProvider == .ollama {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: LFSpacing.sm) {
                    Text("本地模型")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textPrimary)
                        .frame(width: 84, alignment: .leading)

                    if ai.localModels.isEmpty {
                        TextField(currentProvider.defaultModel, text: aiModelBinding)
                            .textFieldStyle(.plain)
                            .font(LFFont.mono(scale: scale, size: 12.5))
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(LFColor.fill)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    } else {
                        Picker("本地模型", selection: aiModelBinding) {
                            if !appModel.prefs.aiModel.isEmpty && !ai.localModels.contains(appModel.prefs.aiModel) {
                                Text(appModel.prefs.aiModel).tag(appModel.prefs.aiModel)
                            }
                            ForEach(ai.localModels, id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                        .labelsHidden()
                    }

                    Button {
                        Task {
                            await ai.discoverLocalModels(prefs: appModel.prefs) { model in
                                appModel.updatePrefs { $0.aiModel = model }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if ai.isDiscoveringModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text("发现模型")
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                    .disabled(ai.isDiscoveringModels)
                }
                if let status = ai.modelDiscoveryStatus, !status.isEmpty {
                    Text(status)
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(status.hasPrefix("发现失败") ? LFColor.warning : LFColor.textSecondary)
                }
            }
        } else {
            HStack(spacing: LFSpacing.md) {
                Text("模型")
                    .font(LFFont.callout(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textPrimary)
                    .frame(width: 84, alignment: .leading)
                TextField(currentProvider.defaultModel, text: aiModelBinding)
                    .textFieldStyle(.plain)
                    .font(LFFont.mono(scale: scale, size: 12.5))
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
            }
        }

        // API Key with Show/Hide
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: LFSpacing.sm) {
                Text("API Key")
                    .font(LFFont.callout(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textPrimary)
                    .frame(width: 84, alignment: .leading)

                HStack(spacing: 4) {
                    Group {
                        if revealAPIKey {
                            TextField("输入 API Key（仅存本机钥匙串）", text: $ai.keyInput)
                        } else {
                            SecureField("输入 API Key（仅存本机钥匙串）", text: $ai.keyInput)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(LFFont.mono(scale: scale, size: 12.5))

                    LFIconButton(
                        systemImage: revealAPIKey ? "eye.slash" : "eye",
                        tooltip: revealAPIKey ? "隐藏密钥" : "显示密钥",
                        iconSize: 12
                    ) {
                        revealAPIKey.toggle()
                    }
                }
                .padding(.leading, 10)
                .padding(.trailing, 4)
                .frame(height: 32)
                .background(LFColor.fill)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))

                Button("保存") { ai.saveKey { appModel.showToast($0) } }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                if ai.keyStored {
                    Button("清除") { ai.clearKey { appModel.showToast($0) } }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .regular))
                }
            }

            HStack(spacing: LFSpacing.sm) {
                Image(systemName: ai.keyStored ? "lock.fill" : "key")
                    .font(.system(size: 11))
                    .foregroundStyle(ai.keyStored ? LFColor.success : LFColor.textTertiary)
                Text(ai.keyStored ? "已保存在 macOS 钥匙串（不写入偏好、日志与备份）" : "未保存密钥（Ollama 本地服务可留空）")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textSecondary)
                Spacer()
                Button {
                    Task { await ai.testConnection(prefs: appModel.prefs) { appModel.showToast($0) } }
                } label: {
                    HStack(spacing: 5) {
                        if ai.isTestingConnection {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                        }
                        Text("测试连接")
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                .disabled(ai.isTestingConnection)
            }

            if let status = ai.testStatus, !status.isEmpty {
                Text(status)
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(ai.testSucceeded == true ? LFColor.success : (ai.testSucceeded == false ? LFColor.danger : LFColor.textSecondary))
                    .textSelection(.enabled)
            }
        }
    }

    private var aiModelBinding: Binding<String> {
        Binding(
            get: { appModel.prefs.aiModel },
            set: { value in appModel.updatePrefs { $0.aiModel = value } }
        )
    }

    // MARK: - 6. Shortcuts (Interactive Recorder + Conflict Detection)

    private var shortcutsTab: some View {
        let allBindings = HotKeyRegistry.allEffective(prefs: appModel.prefs)
        return VStack(alignment: .leading, spacing: LFSpacing.lg) {
            settingsGroup(title: "全局快捷键（点击录制，支持冲突检测）") {
                ForEach(Array(HotKeyRegistry.all.enumerated()), id: \.element.id) { idx, spec in
                    settingRow(title: spec.title, subtitle: spec.subtitle) {
                        LFShortcutRecorder(
                            title: spec.title,
                            keyID: spec.id,
                            currentHotKey: allBindings[spec.id] ?? spec.defaultHotKey,
                            defaultHotKey: spec.defaultHotKey,
                            allBindings: allBindings
                        ) { newKey in
                            appModel.setCustomHotKey(id: spec.id, hotKey: newKey)
                        }
                    }
                    if idx < HotKeyRegistry.all.count - 1 {
                        Divider().overlay(LFColor.borderSubtle)
                    }
                }
            }

            settingsGroup(title: "窗口内快捷键") {
                inAppShortcutRow("命令面板", "⌘K")
                Divider().overlay(LFColor.borderSubtle)
                inAppShortcutRow("切换页面（今日 / 翻译 / 词典 / 生词本 / 学习 / 统计）", "⌘0 – ⌘5")
                Divider().overlay(LFColor.borderSubtle)
                inAppShortcutRow("全局搜索", "⌘⇧F")
                Divider().overlay(LFColor.borderSubtle)
                inAppShortcutRow("查词历史后退 / 前进", "⌘[  /  ⌘]")
                Divider().overlay(LFColor.borderSubtle)
                inAppShortcutRow("切换 AI 助手检查器", "⌘⌥I")
                Divider().overlay(LFColor.borderSubtle)
                inAppShortcutRow("收起 / 展开侧边栏", "⌃⌘S")
            }
        }
    }

    private func inAppShortcutRow(_ label: String, _ key: String) -> some View {
        HStack {
            Text(label)
                .font(LFFont.callout(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
            Spacer()
            LFKeycap(text: key)
        }
    }

    // MARK: - 7. Data & Backup

    private var dataTab: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            settingsGroup(title: "生词本与本地数据库") {
                settingRow(title: "导出生词 CSV", subtitle: "包含词条、标签、备注、查询次数与全部语境") {
                    Button("导出 CSV") { Task { await appModel.exportCSV() } }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                }
                Divider().overlay(LFColor.borderSubtle)
                settingRow(title: "导入生词 CSV", subtitle: "自动按原形归并，不覆盖已有语境") {
                    Button("导入 CSV") { Task { await appModel.importCSV() } }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                }
                Divider().overlay(LFColor.borderSubtle)
                settingRow(title: "导出一致性 SQLite 备份", subtitle: "保存在本机，不含许可证、钥匙串与偏好设置") {
                    Button("导出备份") { Task { await appModel.exportBackup() } }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                }
                Divider().overlay(LFColor.borderSubtle)
                settingRow(title: "恢复本地 SQLite 备份", subtitle: "校验完整性后原子替换，恢复前自动保存当前快照（保留最近 3 份）") {
                    Button("恢复备份…") { Task { await appModel.restoreBackup() } }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                }
            }

            settingsGroup(title: "外部例句包") {
                settingRow(title: "导入外部例句", subtitle: "支持 Anki .apkg、CSV 与 TSV；本地标注来源，请自行确认内容许可") {
                    HStack(spacing: LFSpacing.sm) {
                        Button("导入例句…") { Task { await appModel.importExternalExamples() } }
                            .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                        Button("清空导入") { Task { await appModel.clearExternalExamples() } }
                            .buttonStyle(LFButtonStyle(variant: .ghost, size: .regular))
                    }
                }
            }
        }
    }

    // MARK: - 8. License

    private var licenseTab: some View {
        settingsGroup(title: "许可与试用") {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("当前状态")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textPrimary)
                    Text("14 天全功能试用，无需注册。试用到期后已有词条仍可查询、复习与导出。")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                Spacer()
                LFBadge(style: .custom(
                    text: appModel.trialState.badgeText,
                    color: appModel.trialState.isLicensed ? LFColor.success : (appModel.trialState.canAddContent ? LFColor.accent : LFColor.warning)
                ))
            }

            if !appModel.trialState.isLicensed {
                Divider().overlay(LFColor.borderSubtle)
                HStack(spacing: LFSpacing.sm) {
                    TextField("粘贴离线许可证密钥（LEX1-…）", text: $appModel.licenseKeyInput)
                        .textFieldStyle(.plain)
                        .font(LFFont.mono(scale: scale, size: 12.5))
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(LFColor.fill)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    Button("激活") { appModel.activateLicense() }
                        .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                        .disabled(appModel.licenseKeyInput.trimmed.isEmpty)
                }
                Text("Ed25519 离线验签，激活不联网、不上报设备信息。")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }
        }
    }

    // MARK: - 9. About & Privacy

    private var aboutTab: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            // Brand Hero Card
            HStack(spacing: LFSpacing.lg) {
                AppLogoView(size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("LexiFlow")
                        .font(LFFont.title2(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                    Text("原生 macOS 语言学习工作台 · 翻译 → 理解 → 收藏 → 复习 → 掌握")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                Spacer()
                Button("重新查看引导") {
                    appModel.showSettings = false
                    appModel.showOnboarding = true
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
            }
            .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)

            settingsGroup(title: "隐私承诺") {
                Text("• 无账号、无广告、无分析或崩溃上报 SDK；核心功能全程离线。\n• 选中文本、译文、截图与剪贴板仅在本机内存和本地 SQLite 中处理。\n• 密码管理器与安全输入框始终强制阻止读取。\n• AI 助手默认使用内置 0.6B 离线小模型，数据不出本机；切换到云端服务时发送前需确认。")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .lfBodyLineSpacing()
            }

            settingsGroup(title: "已装词典与许可（\(appModel.sources.count)）") {
                ForEach(Array(appModel.sources.enumerated()), id: \.element.id) { idx, source in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(source.name)
                                .font(LFFont.callout(scale: scale, weight: .medium))
                                .foregroundStyle(LFColor.textPrimary)
                            MetaChip(text: source.license)
                            if let ver = source.version, !ver.isEmpty {
                                Text(ver)
                                    .font(LFFont.caption(scale: scale, weight: .regular))
                                    .foregroundStyle(LFColor.textTertiary)
                            }
                        }
                        Text(source.attribution)
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                    if idx < appModel.sources.count - 1 {
                        Divider().overlay(LFColor.borderSubtle)
                    }
                }
                if appModel.dictionarySearchMilliseconds > 0 {
                    Divider().overlay(LFColor.borderSubtle)
                    Text("最近一次离线词典查询耗时：\(appModel.dictionarySearchMilliseconds) ms")
                        .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                        .foregroundStyle(LFColor.textTertiary)
                }
            }
        }
    }

    // MARK: - Form Group & Row Helpers

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            LFOverline(title: title)
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
        }
    }

    private func settingRow<Control: View>(title: String, subtitle: String? = nil, @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .center, spacing: LFSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(LFFont.callout(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: LFSpacing.sm)
            control()
        }
        .frame(minHeight: 32)
    }
}
