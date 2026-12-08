import AppKit

public class FloatingPanel: NSPanel {
    /// Set by FloatingHUDView when a text-editing form overlay (Add / Edit) is active.
    public var isFormOverlayActive: Bool = false

    /// Set by FloatingHUDView when Settings overlay is active.
    public var isSettingsOverlayActive: Bool = false

    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.isMovableByWindowBackground = true
        self.isReleasedWhenClosed = false
        self.hasShadow = true
        self.backgroundColor = .clear
        self.isOpaque = false
    }

    public override var canBecomeKey: Bool {
        return true
    }

    public override var canBecomeMain: Bool {
        return true
    }

    /// True when the active text responder has an active IME composition (e.g., Chinese Pinyin candidate window).
    private var isComposingIME: Bool {
        if let textView = firstResponder as? NSTextView {
            return textView.hasMarkedText()
        }
        return false
    }

    /// True when focus is inside a multi-line TextEditor (not the single-line search field editor).
    private var isInMultiLineEditor: Bool {
        if let textView = firstResponder as? NSTextView {
            return !textView.isFieldEditor
        }
        return false
    }

    public override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            // Never steal keys from an active IME composition (Pinyin/Wubi candidate selection, commit, cancel)
            if isComposingIME {
                super.sendEvent(event)
                return
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let hasCommand = flags.contains(.command)

            // Esc always dismisses current overlay or hides HUD (when not composing IME)
            if event.keyCode == 53 {
                NotificationCenter.default.post(name: .vibeArmoryDismissOrBack, object: nil)
                return
            }

            // Inside Add / Edit form overlay: let TextField & TextEditor handle arrows & Enter normally;
            // only intercept Cmd+Enter to submit the form.
            if isFormOverlayActive || isInMultiLineEditor {
                if (event.keyCode == 36 || event.keyCode == 76) && hasCommand {
                    NotificationCenter.default.post(name: .vibeArmorySubmitForm, object: nil)
                    return
                }
                super.sendEvent(event)
                return
            }

            // Inside Settings overlay: do not hijack arrows/Enter/shortcuts
            if isSettingsOverlayActive {
                super.sendEvent(event)
                return
            }

            switch event.keyCode {
            case 125: // Down arrow
                NotificationCenter.default.post(name: .vibeArmoryMoveSelectionDown, object: nil)
                return
            case 126: // Up arrow
                NotificationCenter.default.post(name: .vibeArmoryMoveSelectionUp, object: nil)
                return
            case 36, 76: // Return or Keypad Enter
                if hasCommand {
                    NotificationCenter.default.post(name: .vibeArmoryConfirmAndDismiss, object: nil)
                } else {
                    NotificationCenter.default.post(name: .vibeArmoryConfirmSelection, object: nil)
                }
                return
            case 43 where hasCommand: // Command + , (Preferences)
                NotificationCenter.default.post(name: .vibeArmoryOpenSettingsRequested, object: "settings")
                return
            case 45 where hasCommand: // Command + N (New Custom Weapon)
                NotificationCenter.default.post(name: .vibeArmoryOpenSettingsRequested, object: "add")
                return
            case 34 where hasCommand: // Command + I (Get Info / Detail)
                NotificationCenter.default.post(name: .vibeArmoryOpenSettingsRequested, object: "detail")
                return
            default:
                break
            }
        }
        super.sendEvent(event)
    }

    public override func cancelOperation(_ sender: Any?) {
        guard !isComposingIME else { return }
        NotificationCenter.default.post(name: .vibeArmoryDismissOrBack, object: nil)
    }
}
