import Carbon
import Cocoa

public enum HotKeyRegistrationStatus: Equatable {
    case registered(HotKeyOption)
    case conflictReverted(requested: HotKeyOption, active: HotKeyOption)
    case failed(requested: HotKeyOption)
}

@MainActor
public class HotKeyManager {
    public static let shared = HotKeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private let hotKeyID = EventHotKeyID(signature: OSType(0x5641524D), id: 1) // 'VARM' for VibeArmory
    private let userDefaultsKey = "VibeArmory_SavedHotKey"
    private var isPausedForRecording = false

    public private(set) var currentOption: HotKeyOption = .optionP

    public var currentKeyDisplayString: String {
        currentOption.displayString
    }

    private init() {
        loadSavedHotKey()
    }

    public func setup() {
        _ = registerHotKey(for: currentOption, allowFallback: true)
    }

    private func loadSavedHotKey() {
        if let data = UserDefaults.standard.data(forKey: userDefaultsKey),
           let saved = try? JSONDecoder().decode(HotKeyOption.self, from: data) {
            self.currentOption = saved
        } else {
            self.currentOption = .optionP
        }
    }

    private func persistOption(_ option: HotKeyOption) {
        if let data = try? JSONEncoder().encode(option) {
            UserDefaults.standard.set(data, forKey: userDefaultsKey)
        }
    }

    @discardableResult
    public func updateHotKey(_ option: HotKeyOption) -> HotKeyRegistrationStatus {
        let previousOption = self.currentOption
        isPausedForRecording = false

        if registerHotKey(for: option, allowFallback: false) {
            self.currentOption = option
            persistOption(option)
            NotificationCenter.default.post(name: .vibeArmoryHotKeyChanged, object: option)
            return .registered(option)
        }

        // Revert honestly to previous working option instead of silently lying to the UI
        if registerHotKey(for: previousOption, allowFallback: false) {
            self.currentOption = previousOption
            NotificationCenter.default.post(name: .vibeArmoryHotKeyChanged, object: previousOption)
            return .conflictReverted(requested: option, active: previousOption)
        }

        if registerHotKey(for: .cmdOptionP, allowFallback: false) {
            self.currentOption = .cmdOptionP
            persistOption(.cmdOptionP)
            NotificationCenter.default.post(name: .vibeArmoryHotKeyChanged, object: HotKeyOption.cmdOptionP)
            return .conflictReverted(requested: option, active: .cmdOptionP)
        }

        return .failed(requested: option)
    }

    public func pauseForRecording() {
        guard !isPausedForRecording else { return }
        isPausedForRecording = true
        unregisterHotKey()
    }

    public func resumeAfterRecording() {
        guard isPausedForRecording else { return }
        isPausedForRecording = false
        _ = registerHotKey(for: currentOption, allowFallback: true)
    }

    @discardableResult
    private func registerHotKey(for option: HotKeyOption, allowFallback: Bool) -> Bool {
        unregisterHotKey()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handlerBlock: EventHandlerUPP = { _, _, _ in
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .vibeArmoryToggleRequested, object: nil)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            handlerBlock,
            1,
            &eventType,
            nil,
            &eventHandler
        )

        let status = RegisterEventHotKey(
            option.keyCode,
            option.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if status == noErr {
            return true
        }

        print("VibeArmory: Failed to register hotkey \(option.displayString). Status: \(status).")
        unregisterHotKey()

        if allowFallback && option != .cmdOptionP {
            let fallbackStatus = RegisterEventHotKey(
                HotKeyOption.cmdOptionP.keyCode,
                HotKeyOption.cmdOptionP.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if fallbackStatus == noErr {
                InstallEventHandler(
                    GetApplicationEventTarget(),
                    handlerBlock,
                    1,
                    &eventType,
                    nil,
                    &eventHandler
                )
                self.currentOption = .cmdOptionP
                persistOption(.cmdOptionP)
                NotificationCenter.default.post(name: .vibeArmoryHotKeyChanged, object: HotKeyOption.cmdOptionP)
                return true
            }
        }

        return false
    }

    public func unregisterHotKey() {
        if let hotKeyRef = hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandler = eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }
}
