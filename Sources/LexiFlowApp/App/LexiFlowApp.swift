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
                .background(WindowBridge())
                .preferredColorScheme(appModel.preferredColorScheme)
                .frame(minWidth: Theme.mainMinWidth, minHeight: Theme.mainMinHeight)
        }
        .defaultSize(width: Theme.mainIdealWidth, height: Theme.mainIdealHeight)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandMenu("导航") {
                Button("翻译") { appModel.section = .translate }.keyboardShortcut("1", modifiers: .command)
                Button("词典") { appModel.section = .dictionary }.keyboardShortcut("2", modifiers: .command)
                Button("生词本") { appModel.section = .vocabulary }.keyboardShortcut("3", modifiers: .command)
                Button("学习") { appModel.section = .learning }.keyboardShortcut("4", modifiers: .command)
                Divider()
                Button("全局搜索") {
                    NotificationCenter.default.post(name: .lexiflowFocusGlobalSearch, object: nil)
                }.keyboardShortcut("f", modifiers: [.command, .shift])
            }
        }
    }
}
