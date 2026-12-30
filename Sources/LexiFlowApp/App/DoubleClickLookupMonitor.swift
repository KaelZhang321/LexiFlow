import AppKit
import LexiFlowCore

@MainActor
final class DoubleClickLookupMonitor {
    private let selectionCapture: SelectionCaptureService
    private let onCapture: (CaptureResult) -> Void
    private var globalMonitor: Any?
    private var pendingTask: Task<Void, Never>?
    private var isEnabled = false
    private var excludedBundleIDs: [String] = []
    private var lastTrigger = Date.distantPast
    private var dragStartLocation: NSPoint?
    private var dragStartTime: Date?

    init(selectionCapture: SelectionCaptureService, onCapture: @escaping (CaptureResult) -> Void) {
        self.selectionCapture = selectionCapture
        self.onCapture = onCapture
    }

    func update(enabled: Bool, excludedBundleIDs: [String]) {
        self.excludedBundleIDs = excludedBundleIDs
        isEnabled = enabled
        if enabled {
            if globalMonitor == nil {
                globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.handle(event)
                    }
                }
            }
        } else {
            if let monitor = globalMonitor {
                NSEvent.removeMonitor(monitor)
                globalMonitor = nil
            }
            pendingTask?.cancel()
            pendingTask = nil
            dragStartLocation = nil
            dragStartTime = nil
        }
    }

    func stop() {
        update(enabled: false, excludedBundleIDs: excludedBundleIDs)
    }

    private func handle(_ event: NSEvent) {
        guard isEnabled else { return }
        if event.type == .leftMouseDown {
            if event.clickCount == 2 {
                dragStartLocation = nil
                dragStartTime = nil
                triggerLookup(maxLength: 80, delayNs: 110_000_000)
            } else if event.clickCount == 1 {
                dragStartLocation = NSEvent.mouseLocation
                dragStartTime = Date()
            }
            return
        }
        if event.type == .leftMouseUp, let start = dragStartLocation, let startTime = dragStartTime {
            dragStartLocation = nil
            dragStartTime = nil
            let end = NSEvent.mouseLocation
            let dist = hypot(end.x - start.x, end.y - start.y)
            let elapsed = Date().timeIntervalSince(startTime)
            // 鼠标拖拽划选超过 12pt 且持续 >= 0.12s，视为划选词句，自动弹出浮窗翻译
            if dist >= 12 && elapsed >= 0.12 {
                triggerLookup(maxLength: 1000, delayNs: 90_000_000)
            }
        }
    }

    private func triggerLookup(maxLength: Int, delayNs: UInt64) {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier
        if let bundleID, bundleID == Bundle.main.bundleIdentifier { return }
        if let bundleID, PasswordManagerGuard.isExcluded(bundleID: bundleID) { return }
        if let bundleID, excludedBundleIDs.contains(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame }) { return }
        guard AccessibilityPermission.isTrusted else { return }
        let now = Date()
        guard now.timeIntervalSince(lastTrigger) > 0.25 else { return }
        lastTrigger = now
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self, self.isEnabled else { return }
            let result = await self.selectionCapture.captureSelection(allowClipboardFallback: false)
            guard !Task.isCancelled, self.isEnabled else { return }
            if case .success(let capture) = result {
                let text = capture.text.trimmed
                guard !text.isEmpty, text.count <= maxLength else { return }
                self.onCapture(capture)
            }
        }
    }
}
