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

    init(selectionCapture: SelectionCaptureService, onCapture: @escaping (CaptureResult) -> Void) {
        self.selectionCapture = selectionCapture
        self.onCapture = onCapture
    }

    func update(enabled: Bool, excludedBundleIDs: [String]) {
        self.excludedBundleIDs = excludedBundleIDs
        isEnabled = enabled
        if enabled {
            if globalMonitor == nil {
                globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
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
        }
    }

    func stop() {
        update(enabled: false, excludedBundleIDs: excludedBundleIDs)
    }

    private func handle(_ event: NSEvent) {
        guard isEnabled, event.type == .leftMouseDown, event.clickCount == 2 else { return }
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
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard !Task.isCancelled, let self, self.isEnabled else { return }
            let result = await self.selectionCapture.captureSelection(allowClipboardFallback: false)
            guard !Task.isCancelled, self.isEnabled else { return }
            if case .success(let capture) = result {
                let text = capture.text.trimmed
                guard !text.isEmpty, text.count <= 80, !text.contains("\n") else { return }
                self.onCapture(capture)
            }
        }
    }
}
