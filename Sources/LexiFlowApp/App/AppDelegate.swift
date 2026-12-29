import AppKit
import Carbon.HIToolbox
import LexiFlowCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var floatingPanel: FloatingPanelController?
    private var menuBar: MenuBarController?
    private let screenshotController = ScreenshotController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let model = AppModel.shared
        floatingPanel = FloatingPanelController(appModel: model)
        menuBar = MenuBarController(appModel: model)
        registerHotKeys()
        Task { @MainActor in
            await model.bootstrap()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            AppModel.shared.openMainWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.speech.stop()
        AppModel.shared.translateTask?.cancel()
        GlobalHotKeyManager.shared.unregisterAll()
    }

    private func registerHotKeys() {
        let manager = GlobalHotKeyManager.shared
        let option = UInt32(optionKey)
        let shift = UInt32(shiftKey)

        // ⌥D 划词翻译
        manager.register(id: 1, keyCode: UInt32(kVK_ANSI_D), modifiers: option) { [weak self] in
            self?.triggerSelectionCapture()
        }
        // ⌥V 剪贴板翻译
        manager.register(id: 2, keyCode: UInt32(kVK_ANSI_V), modifiers: option) { [weak self] in
            self?.triggerClipboardTranslation()
        }
        // ⌥L 迷你复习
        manager.register(id: 3, keyCode: UInt32(kVK_ANSI_L), modifiers: option) { [weak self] in
            self?.menuBar?.togglePopover()
        }
        // ⌥B 打开生词本
        manager.register(id: 4, keyCode: UInt32(kVK_ANSI_B), modifiers: option) {
            AppModel.shared.openMainWindow(section: .vocabulary)
        }
        // ⌥⇧D 截图翻译（OCR）
        manager.register(id: 5, keyCode: UInt32(kVK_ANSI_D), modifiers: option | shift) { [weak self] in
            self?.triggerScreenshotTranslation()
        }
    }

    private func triggerScreenshotTranslation() {
        let model = AppModel.shared
        guard model.isReady, model.userStore != nil else { return }
        screenshotController.begin { [weak self] result in
            switch result {
            case .success(let text):
                let capture = CaptureResult(
                    text: text,
                    context: nil,
                    source: .ocr,
                    appName: "截图 OCR",
                    bundleID: nil,
                    isTruncated: false,
                    capturedAt: Date()
                )
                self?.floatingPanel?.show(capture: capture)
            case .failure(let error):
                if error is CancellationError { return }
                if let ocrError = error as? ScreenshotOCRError, ocrError == .permissionDenied { return }
                self?.floatingPanel?.show(capture: nil)
                self?.floatingPanel?.viewModel.errorMessage = error.localizedDescription
                self?.floatingPanel?.showManual()
                self?.floatingPanel?.viewModel.errorMessage = error.localizedDescription
            }
        }
    }

    private func triggerSelectionCapture() {
        let model = AppModel.shared
        guard model.isReady, model.userStore != nil else { return }
        let allowClipboard = model.prefs.clipboardFallbackEnabled
        Task { @MainActor in
            let result = await model.selectionCapture.captureSelection(allowClipboardFallback: allowClipboard)
            switch result {
            case .success(let capture):
                self.floatingPanel?.show(capture: capture)
            case .failure(let error):
                self.floatingPanel?.show(capture: nil)
                self.floatingPanel?.viewModel.errorMessage = Self.message(for: error)
                self.floatingPanel?.showManual()
                self.floatingPanel?.viewModel.errorMessage = Self.message(for: error)
            }
        }
    }

    private func triggerClipboardTranslation() {
        let model = AppModel.shared
        guard model.isReady, model.userStore != nil else { return }
        let result = model.selectionCapture.captureFromPasteboard()
        switch result {
        case .success(let capture):
            floatingPanel?.show(capture: capture)
        case .failure:
            floatingPanel?.show(capture: nil)
            floatingPanel?.viewModel.errorMessage = "剪贴板里没有可翻译的文本"
        }
    }

    private static func message(for error: CaptureError) -> String {
        switch error {
        case .accessibilityNotTrusted:
            return "需要辅助功能权限才能自动读取选中文字；可在偏好设置中授权，或直接在这里粘贴。"
        case .secureInputBlocked:
            return "已阻止：安全输入框中的内容不会被读取。"
        case .excludedApp(let name):
            return "已阻止：\(name) 是密码管理器或被排除的应用。"
        case .noSelection:
            return "没有读到选中文本，请手动输入或粘贴。"
        case .timeout:
            return "读取选中文本超时，请手动输入或粘贴。"
        case .userCancelled:
            return "已取消。"
        }
    }
}
