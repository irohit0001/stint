import AppKit
import Carbon.HIToolbox

/// Keyboard shortcuts that work in any app. Registered with the system, which calls back only when
/// one is pressed: no key logging, no Accessibility permission, nothing running in between.
final class HotKeyCenter {
    private let settings: SettingsStore
    private let perform: (HotKeyAction) -> Void
    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    /// Shortcuts another app already holds.
    private(set) var refused: Set<HotKeyAction> = []

    init(settings: SettingsStore, perform: @escaping (HotKeyAction) -> Void) {
        self.settings = settings
        self.perform = perform
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let index = Int(id.id)
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated {
                if HotKeyAction.allCases.indices.contains(index) { center.perform(HotKeyAction.allCases[index]) }
            }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
        register()
        settings.onChange { [weak self] old, new in if old.hotKeys != new.hotKeys { self?.register() } }
    }

    /// Off while a new shortcut is being typed, so pressing the old one records it instead of running it.
    var isSuspended = false { didSet { if isSuspended != oldValue { register() } } }

    private func register() {
        for key in registered { UnregisterEventHotKey(key) }
        registered = []
        refused = []
        guard !isSuspended else { return }
        for (index, action) in HotKeyAction.allCases.enumerated() {
            guard let key = settings.prefs.hotKeys[action.rawValue] else { continue }
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x5354_4E54, id: UInt32(index))   // "STNT"
            if RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr, let reference {
                registered.append(reference)
            } else {
                refused.insert(action)
            }
        }
    }
}

extension HotKey {
    /// Nil unless the event has a modifier that makes sense for a shortcut, or is a function key.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let isFunctionKey = event.specialKey.map { (0xF704...0xF72F).contains($0.rawValue) } ?? false
        guard isFunctionKey || !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        var mask = 0
        if flags.contains(.command) { mask |= cmdKey }
        if flags.contains(.option) { mask |= optionKey }
        if flags.contains(.control) { mask |= controlKey }
        if flags.contains(.shift) { mask |= shiftKey }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(mask), label: Self.name(of: event))
    }

    var display: String {
        let mask = Int(modifiers)
        return (mask & controlKey != 0 ? "⌃" : "") + (mask & optionKey != 0 ? "⌥" : "") + (mask & shiftKey != 0 ? "⇧" : "") + (mask & cmdKey != 0 ? "⌘" : "") + label
    }

    private static func name(of event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default: break
        }
        if let special = event.specialKey, (0xF704...0xF72F).contains(special.rawValue) { return "F\(special.rawValue - 0xF703)" }
        return (event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? "?").uppercased()
    }
}
