import AppKit
import SwiftUI
import Combine
import LexiFlowCore

@MainActor
final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let appModel: AppModel
    let miniSession = ReviewSessionModel()
    private var cancellables = Set<AnyCancellable>()

    init(appModel: AppModel) {
        self.appModel = appModel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            if let logo = AppLogoImage.shared?.copy() as? NSImage {
                logo.size = NSSize(width: 18, height: 18)
                logo.isTemplate = false
                button.image = logo
            } else {
                let image = NSImage(systemSymbolName: "character.book.closed", accessibilityDescription: "LexiFlow")
                image?.isTemplate = true
                button.image = image
            }
            button.imagePosition = .imageOnly
            button.toolTip = "LexiFlow 迷你复习"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let root = MiniReviewView()
            .environmentObject(miniSession)
            .environmentObject(appModel)
            .environment(\.lfFontScale, appModel.fontScale)
            .environment(\.lfAccentStyle, appModel.prefs.accentStyle)
        popover.contentViewController = NSHostingController(rootView: root)
        popover.contentSize = NSSize(width: LFSpacing.popoverWidth, height: 380)
        popover.behavior = .transient
        popover.animates = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(closePopover),
            name: .lexiflowClosePopover,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func closePopover() {
        popover.performClose(nil)
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let toggleItem = NSMenuItem(
            title: "划词翻译",
            action: #selector(toggleSelectionLookup),
            keyEquivalent: ""
        )
        toggleItem.target = self
        toggleItem.state = appModel.prefs.doubleClickLookupEnabled ? NSControl.StateValue.on : NSControl.StateValue.off
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "打开 LexiFlow", action: #selector(openMain), keyEquivalent: "").target = self
        menu.addItem(withTitle: "偏好设置…", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 LexiFlow", action: #selector(quit), keyEquivalent: "q").target = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func toggleSelectionLookup() {
        let next = !appModel.prefs.doubleClickLookupEnabled
        appModel.updatePrefs { $0.doubleClickLookupEnabled = next }
        appModel.showToast(next ? "已开启划词翻译" : "已关闭划词翻译")
    }

    @objc private func openMain() {
        appModel.openMainWindow(section: .today)
    }

    @objc private func openSettings() {
        appModel.openMainWindow(section: .settings)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard appModel.isReady, appModel.userStore != nil else {
            appModel.openMainWindow(section: .today)
            return
        }
        if let store = appModel.userStore {
            miniSession.configure(
                store: store,
                configProvider: { [weak appModel] in
                    appModel?.prefs.schedulerConfig ?? SchedulerConfig()
                },
                entryProvider: { [weak appModel] word in
                    guard let dictionary = appModel?.dictionaryStore else { return nil }
                    return await dictionary.lookup(word).entry
                },
                glossProvider: { [weak appModel] words in
                    guard let dictionary = appModel?.dictionaryStore else { return [:] }
                    return await dictionary.glosses(for: words)
                }
            )
        }
        miniSession.mode = appModel.prefs.reviewMode
        NSApp.activate(ignoringOtherApps: true)
        if let button = statusItem.button {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
        Task { [weak self] in
            guard let self else { return }
            await self.miniSession.loadIfNeeded()
        }
    }
}
