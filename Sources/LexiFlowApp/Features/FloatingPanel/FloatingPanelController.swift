import AppKit
import SwiftUI
import Combine
import LexiFlowCore

extension Notification.Name {
    static let lexiflowClosePanel = Notification.Name("com.lexiflow.panel.close")
    static let lexiflowResetPanelPosition = Notification.Name("com.lexiflow.panel.resetPosition")
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingPanelController: NSObject, NSWindowDelegate {
    let panel: FloatingPanel
    let viewModel: PanelViewModel
    private let hosting: NSHostingController<AnyView>
    private let originKey = "lexiflow.floatingPanelOrigin"
    private let widthKey = "lexiflow.floatingPanelWidth"
    private let defaultCompactWidth: CGFloat = 320
    private var userMoved = false
    private var isProgrammaticPositioning = false
    private var cancellables = Set<AnyCancellable>()
    private var outsideClickMonitor: Any?

    private var currentPanelWidth: CGFloat {
        let saved = UserDefaults.standard.double(forKey: widthKey)
        if saved >= 280 && saved <= 560 { return CGFloat(saved) }
        return defaultCompactWidth
    }

    init(appModel: AppModel) {
        let model = PanelViewModel(appModel: appModel)
        self.viewModel = model
        let root = FloatingCardView()
            .environmentObject(model)
            .environment(\.lfFontScale, appModel.fontScale)
            .environment(\.lfAccentStyle, appModel.prefs.accentStyle)
        self.hosting = NSHostingController(rootView: AnyView(root))

        let initialWidth: CGFloat = {
            let saved = UserDefaults.standard.double(forKey: "lexiflow.floatingPanelWidth")
            return (saved >= 280 && saved <= 560) ? CGFloat(saved) : 320
        }()
        let rect = NSRect(x: 0, y: 0, width: initialWidth, height: 220)
        self.panel = FloatingPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.minSize = NSSize(width: 280, height: 90)
        panel.maxSize = NSSize(width: 560, height: 480)

        panel.contentViewController = hosting
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleCloseNotification),
            name: .lexiflowClosePanel,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleResetPositionNotification),
            name: .lexiflowResetPanelPosition,
            object: nil
        )

        model.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.refreshLayout()
                }
            }
            .store(in: &cancellables)
    }

    deinit {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
        NotificationCenter.default.removeObserver(self)
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.panel.isVisible, !self.viewModel.isPinned else { return }
                let mouse = NSEvent.mouseLocation
                if !self.panel.frame.contains(mouse) {
                    self.hide()
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    @objc private func handleCloseNotification() {
        hide()
    }

    @objc private func handleResetPositionNotification() {
        resetPosition()
    }

    var isVisible: Bool { panel.isVisible }

    func show(capture: CaptureResult?, targetApp: NSRunningApplication? = nil) {
        viewModel.show(capture: capture, targetApp: targetApp)
        refreshLayout(forcePosition: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        if viewModel.isManual {
            panel.makeKey()
        }
        installOutsideClickMonitor()
    }

    func showRevision(capture: CaptureResult, targetApp: NSRunningApplication?) {
        viewModel.showRevision(capture: capture, targetApp: targetApp)
        refreshLayout(forcePosition: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        installOutsideClickMonitor()
    }

    func showManual() {
        viewModel.showManual()
        refreshLayout(forcePosition: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        installOutsideClickMonitor()
    }

    func hide() {
        removeOutsideClickMonitor()
        panel.orderOut(nil)
        panel.alphaValue = 1
    }

    private func refreshLayout(forcePosition: Bool = false) {
        guard panel.isVisible || forcePosition else { return }
        let needsWideForRevision = viewModel.isRevisionMode || !viewModel.sentenceRevisionIssues.isEmpty
        let targetWidth = needsWideForRevision ? max(currentPanelWidth, 430) : currentPanelWidth
        let contentH = viewModel.measuredContentHeight > 0 ? viewModel.measuredContentHeight : 80
        let height = min(max(ceil(contentH) + 39, 90), 460)
        var frame = panel.frame
        let top = frame.maxY
        frame.size = NSSize(width: targetWidth, height: height)
        if forcePosition || frame.origin.equalTo(.zero) {
            frame.origin = targetOrigin(for: frame.size)
        } else {
            frame.origin.y = top - height
            frame.origin = clampedOrigin(frame.origin, size: frame.size)
        }
        isProgrammaticPositioning = true
        panel.setFrame(frame, display: true)
        isProgrammaticPositioning = false
    }

    func windowDidResize(_ notification: Notification) {
        guard !isProgrammaticPositioning else { return }
        let w = min(max(panel.frame.width, 280), 560)
        UserDefaults.standard.set(Double(w), forKey: widthKey)
    }

    private func targetOrigin(for size: NSSize) -> NSPoint {
        let mode = AppModel.shared.prefs.panelPosition
        if mode == "last", let saved = savedOrigin() {
            let center = NSPoint(x: saved.x + size.width / 2, y: saved.y + size.height / 2)
            if let screen = screenContaining(point: center) {
                return clampedOrigin(saved, size: size, visibleFrame: screen.visibleFrame)
            }
        }
        let screen = screenContaining(point: NSEvent.mouseLocation) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        if mode == "corner" {
            let origin = NSPoint(x: visible.maxX - size.width - 16, y: visible.maxY - size.height - 16)
            return clampedOrigin(origin, size: size, visibleFrame: visible)
        }
        let mouse = NSEvent.mouseLocation
        var origin = NSPoint(x: mouse.x + 12, y: mouse.y - size.height - 12)
        if origin.x + size.width > visible.maxX - 8 {
            origin.x = mouse.x - size.width - 12
        }
        if origin.y < visible.minY + 8 {
            origin.y = mouse.y + 12
        }
        return clampedOrigin(origin, size: size, visibleFrame: visible)
    }

    private func clampedOrigin(_ raw: NSPoint, size: NSSize) -> NSPoint {
        let center = NSPoint(x: raw.x + size.width / 2, y: raw.y + size.height / 2)
        let visible = screenContaining(point: center)?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return clampedOrigin(raw, size: size, visibleFrame: visible)
    }

    private func clampedOrigin(_ raw: NSPoint, size: NSSize, visibleFrame visible: NSRect) -> NSPoint {
        var x = min(max(raw.x, visible.minX + 8), visible.maxX - size.width - 8)
        var y = min(max(raw.y, visible.minY + 8), visible.maxY - size.height - 8)
        if x < visible.minX + 8 { x = visible.minX + 8 }
        if y < visible.minY + 8 { y = visible.minY + 8 }
        return NSPoint(x: x.rounded(), y: y.rounded())
    }

    private func screenContaining(point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
    }

    private func savedOrigin() -> NSPoint? {
        guard let string = UserDefaults.standard.string(forKey: originKey) else { return nil }
        let parts = string.split(separator: ",")
        guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) else { return nil }
        return NSPoint(x: x, y: y)
    }

    private func saveOrigin(_ origin: NSPoint) {
        UserDefaults.standard.set("\(origin.x),\(origin.y)", forKey: originKey)
    }

    func resetPosition() {
        userMoved = false
        UserDefaults.standard.removeObject(forKey: originKey)
        refreshLayout(forcePosition: true)
    }

    // MARK: NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticPositioning, panel.isVisible else { return }
        userMoved = true
        saveOrigin(panel.frame.origin)
        refreshLayout()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible, !viewModel.isPinned else { return }
        hide()
    }
}
