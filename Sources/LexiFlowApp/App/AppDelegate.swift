import AppKit
import Carbon.HIToolbox
import LexiFlowCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var floatingPanel: FloatingPanelController?
    private var menuBar: MenuBarController?
    private let screenshotController = ScreenshotController()
    private var doubleClickMonitor: DoubleClickLookupMonitor?
    private var prefsObserver: NSObjectProtocol?
    private var hotKeysObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Dock 图标直接使用 Bundle 内带 macOS 标准边距的 AppIcon.icns，不再用无边距 AppLogo.png 覆盖
        let model = AppModel.shared
        floatingPanel = FloatingPanelController(appModel: model)
        menuBar = MenuBarController(appModel: model)
        doubleClickMonitor = DoubleClickLookupMonitor(selectionCapture: model.selectionCapture) { [weak self] capture in
            self?.floatingPanel?.show(capture: capture)
        }
        prefsObserver = NotificationCenter.default.addObserver(forName: .lexiflowPrefsChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDoubleClickMonitor()
            }
        }
        hotKeysObserver = NotificationCenter.default.addObserver(forName: .lexiflowHotKeysChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.registerHotKeys()
            }
        }
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDoubleClickMonitor()
            }
        }
        registerHotKeys()
        refreshDoubleClickMonitor()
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
        doubleClickMonitor?.stop()
        if let prefsObserver { NotificationCenter.default.removeObserver(prefsObserver) }
        if let hotKeysObserver { NotificationCenter.default.removeObserver(hotKeysObserver) }
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        GlobalHotKeyManager.shared.unregisterAll()
    }

    private func refreshDoubleClickMonitor() {
        let model = AppModel.shared
        let enabled = model.prefs.doubleClickLookupEnabled && AccessibilityPermission.isTrusted
        doubleClickMonitor?.update(enabled: enabled, excludedBundleIDs: model.prefs.doubleClickExcludedBundleIDs)
    }

    private func toggleDoubleClickLookup() {
        let model = AppModel.shared
        model.setDoubleClickLookup(enabled: !model.prefs.doubleClickLookupEnabled)
    }

    private func registerHotKeys() {
        let manager = GlobalHotKeyManager.shared
        manager.unregisterAll()
        let prefs = AppModel.shared.prefs

        for spec in HotKeyRegistry.all {
            let hk = HotKeyRegistry.effective(for: spec.id, prefs: prefs)
            manager.register(id: spec.numericID, keyCode: hk.keyCode, modifiers: hk.modifiers) { [weak self] in
                switch spec.id {
                case "selection":
                    self?.triggerSelectionCapture()
                case "clipboard":
                    self?.triggerClipboardTranslation()
                case "miniReview":
                    self?.menuBar?.togglePopover()
                case "vocabulary":
                    AppModel.shared.openMainWindow(section: .vocabulary)
                case "screenshot":
                    self?.triggerScreenshotTranslation()
                case "doubleClick":
                    self?.toggleDoubleClickLookup()
                case "revision":
                    self?.triggerInPlaceRevision()
                default:
                    break
                }
            }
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
        let targetApp = NSWorkspace.shared.frontmostApplication
        Task { @MainActor in
            let result = await model.selectionCapture.captureSelection(allowClipboardFallback: allowClipboard)
            switch result {
            case .success(let capture):
                self.floatingPanel?.show(capture: capture, targetApp: targetApp)
            case .failure(let error):
                self.floatingPanel?.show(capture: nil)
                self.floatingPanel?.viewModel.errorMessage = Self.message(for: error)
                self.floatingPanel?.showManual()
                self.floatingPanel?.viewModel.errorMessage = Self.message(for: error)
            }
        }
    }

    private func triggerInPlaceRevision() {
        let model = AppModel.shared
        guard model.isReady, model.userStore != nil else { return }
        let allowClipboard = model.prefs.clipboardFallbackEnabled
        let targetApp = NSWorkspace.shared.frontmostApplication
        Task { @MainActor in
            let result = await model.selectionCapture.captureSelection(allowClipboardFallback: allowClipboard)
            switch result {
            case .success(let capture):
                self.floatingPanel?.showRevision(capture: capture, targetApp: targetApp)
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
