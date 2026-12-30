import SwiftUI
import LexiFlowCore

struct WindowBridge: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                AppModel.shared.openWindowAction = { id in
                    openWindow(id: id)
                }
            }
    }
}

@main
struct LexiFlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appModel = AppModel.shared

    var body: some Scene {
        Window("LexiFlow", id: "main") {
            MainWindowView()
                .environmentObject(appModel)
                .environment(\.lfFontScale, appModel.fontScale)
                .environment(\.lfAccentStyle, appModel.prefs.accentStyle)
                .background(WindowBridge())
                .preferredColorScheme(appModel.preferredColorScheme)
                .frame(minWidth: LFSpacing.mainMinWidth, minHeight: LFSpacing.mainMinHeight)
        }
        .defaultSize(width: LFSpacing.mainIdealWidth, height: LFSpacing.mainIdealHeight)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(replacing: .appSettings) {
                Button("偏好设置…") {
                    appModel.openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("导航") {
                Button("翻译") { appModel.section = .translate }.keyboardShortcut("1", modifiers: .command)
                Button("今日") { appModel.section = .today }.keyboardShortcut("0", modifiers: .command)
                Button("词典") { appModel.section = .dictionary }.keyboardShortcut("2", modifiers: .command)
                Button("生词本") { appModel.section = .vocabulary }.keyboardShortcut("3", modifiers: .command)
                Button("学习") { appModel.section = .learning }.keyboardShortcut("4", modifiers: .command)
                Button("统计") { appModel.section = .statistics }.keyboardShortcut("5", modifiers: .command)
                Divider()
                Button("命令面板") {
                    appModel.showCommandPalette.toggle()
                }.keyboardShortcut("k", modifiers: .command)
                Button("全局搜索") {
                    NotificationCenter.default.post(name: .lexiflowFocusGlobalSearch, object: nil)
                }.keyboardShortcut("f", modifiers: [.command, .shift])
                Button("切换 AI 助手") {
                    appModel.showAIAssistant.toggle()
                }.keyboardShortcut("i", modifiers: [.command, .option])
                Button("切换侧边栏") {
                    NotificationCenter.default.post(name: .lexiflowToggleSidebar, object: nil)
                }.keyboardShortcut("s", modifiers: [.control, .command])
                Divider()
                Button("返回上一词") {
                    appModel.goBackInTranslate()
                }.keyboardShortcut("[", modifiers: .command)
                    .disabled(appModel.translateBackStack.isEmpty)
                Button("前进下一词") {
                    appModel.goForwardInTranslate()
                }.keyboardShortcut("]", modifiers: .command)
                    .disabled(appModel.translateForwardStack.isEmpty)
            }
        }
    }
}
