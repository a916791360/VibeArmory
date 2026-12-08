import AppKit
import SwiftUI
import Combine

@MainActor
public class FloatingPanelController: NSObject, NSWindowDelegate {
    public static let shared = FloatingPanelController()

    private var panel: FloatingPanel?
    private var previousApp: NSRunningApplication?
    private var cancellables = Set<AnyCancellable>()
    private var lastShowTime: Date = .distantPast
    private var visibilityEpoch: UInt64 = 0
    private var pendingHideWorkItem: DispatchWorkItem?
    private var pendingResignWorkItem: DispatchWorkItem?

    public var isVisible: Bool {
        panel?.isVisible ?? false
    }

    private override init() {
        super.init()
        setupNotifications()
    }

    public func setup() {
        guard panel == nil else { return }

        let hudView = FloatingHUDView()
            .environmentObject(PromptStore.shared)

        let hostingView = NSHostingView(rootView: hudView)

        let initialRect = NSRect(x: 0, y: 0, width: 730, height: 510)
        let panel = FloatingPanel(contentRect: initialRect)
        panel.contentView = hostingView
        panel.delegate = self

        self.panel = panel
    }

    public func updateOverlayState(isFormActive: Bool, isSettingsActive: Bool) {
        panel?.isFormOverlayActive = isFormActive
        panel?.isSettingsOverlayActive = isSettingsActive
    }

    private func setupNotifications() {
        NotificationCenter.default.publisher(for: .vibeArmoryToggleRequested)
            .sink { [weak self] _ in
                self?.toggle()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .vibeArmoryPromptCopied)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.pendingHideWorkItem?.cancel()
                let epochAtCopy = self.visibilityEpoch
                let workItem = DispatchWorkItem { [weak self] in
                    guard let self = self, self.visibilityEpoch == epochAtCopy else { return }
                    self.hide(restoreFocus: true)
                }
                self.pendingHideWorkItem = workItem
                // Dismiss after a short delay so user sees feedback, then refocus previous app
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: workItem)
            }
            .store(in: &cancellables)
    }

    public func toggle() {
        if isVisible {
            hide(restoreFocus: true)
        } else {
            show()
        }
    }

    public func show() {
        pendingHideWorkItem?.cancel()
        pendingHideWorkItem = nil
        pendingResignWorkItem?.cancel()
        pendingResignWorkItem = nil

        visibilityEpoch &+= 1
        lastShowTime = Date()

        if panel == nil {
            setup()
        }
        guard let panel = panel else { return }

        // Save current frontmost application so we can restore focus upon paste
        if let frontApp = NSWorkspace.shared.frontmostApplication,
           frontApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            self.previousApp = frontApp
        }

        // Center on the screen currently under the mouse cursor (multi-monitor friendly)
        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
        if let screen = targetScreen {
            let screenRect = screen.visibleFrame
            let x = screenRect.midX - (panel.frame.width / 2)
            let y = screenRect.midY - (panel.frame.height / 2) + 60 // slightly higher than center
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
        }
    }

    public func hide(restoreFocus: Bool = true) {
        pendingHideWorkItem?.cancel()
        pendingHideWorkItem = nil
        pendingResignWorkItem?.cancel()
        pendingResignWorkItem = nil

        guard let panel = panel, panel.isVisible else { return }
        visibilityEpoch &+= 1
        let hideEpoch = visibilityEpoch
        let targetApp = self.previousApp

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self = self, self.visibilityEpoch == hideEpoch else { return }
                panel.orderOut(nil)
                if restoreFocus {
                    targetApp?.activate(options: [.activateIgnoringOtherApps])
                }
            }
        })
    }

    // Auto hide when clicking outside to another application
    public func windowDidResignKey(_ notification: Notification) {
        pendingResignWorkItem?.cancel()
        let resignEpoch = visibilityEpoch
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self, self.visibilityEpoch == resignEpoch else { return }
            // Ignore resignKey events within 0.35s of showing, preventing spurious hide from accessory activation
            if Date().timeIntervalSince(self.lastShowTime) < 0.35 {
                return
            }
            if let frontApp = NSWorkspace.shared.frontmostApplication,
               frontApp.bundleIdentifier != Bundle.main.bundleIdentifier,
               self.panel?.isKeyWindow == false {
                self.hide(restoreFocus: false)
            }
        }
        pendingResignWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: workItem)
    }
}
