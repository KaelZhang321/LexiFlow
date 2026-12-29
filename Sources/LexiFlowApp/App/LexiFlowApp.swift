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
                .frame(minWidth: Theme.mainMinWidth, minHeight: Theme.mainMinHeight)
        }
        .defaultSize(width: Theme.mainIdealWidth, height: Theme.mainIdealHeight)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
