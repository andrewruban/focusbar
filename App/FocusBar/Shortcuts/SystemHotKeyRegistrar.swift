import Carbon.HIToolbox
import Foundation

/// The `GlobalShortcutRegistering` adapter over the macOS hot-key service (`RegisterEventHotKey`)
/// — global-hotkeys ADR-0001. That service delivers only the registered combinations, needs no
/// permission and works in the App Sandbox (AC-08). Whether it delivers anything while another app
/// has secure keyboard entry on (a password field) is not verified — FocusBar neither relies on it
/// nor tries to get round it; the shortcuts may not work there (manual check in the test plan).
///
/// Its only jobs: translate a `GlobalShortcut` to the service's key code and modifier mask, turn the
/// service's status into a `ShortcutAvailability`, check the enabled system shortcuts for a clash,
/// and forward raw key-down / key-up events. Every rule about what those events mean lives in the
/// pure types the suite tests. Not exercised by the test host (it would claim the owner's real
/// combinations); covered by the real-app checks in the feature's test plan.
@MainActor
final class SystemHotKeyRegistrar: GlobalShortcutRegistering {
    var onEvent: ((ShortcutKeyEvent) -> Void)?

    private var refs: [GlobalShortcut: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    /// "FcsB" — tags our hot keys so the handler ignores any other registration in the process.
    private static let signature: OSType = 0x4663_7342

    func claim(_ shortcut: GlobalShortcut) -> ShortcutAvailability {
        if Self.clashesWithEnabledSystemShortcut(shortcut) {
            release(shortcut)
            return .clashesWithSystemShortcut
        }
        if refs[shortcut] != nil { return .available }
        guard installHandlerIfNeeded() else { return .refusedBySystem }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode, Self.carbonModifiers(shortcut.modifiers),
            EventHotKeyID(signature: Self.signature, id: Self.id(of: shortcut)),
            GetApplicationEventTarget(), 0, &ref
        )
        // Any failure — `eventHotKeyExistsErr` (another app holds it exclusively) or otherwise —
        // means FocusBar does not hold it, so it must never be shown available (AC-07).
        guard status == noErr, let ref else { return .refusedBySystem }
        refs[shortcut] = ref
        return .available
    }

    /// Releasing the last held combination also removes the event handler, so a released adapter
    /// (the quit path, or the user turning the shortcuts off) leaves nothing installed;
    /// `claim(_:)` installs it again when needed.
    func release(_ shortcut: GlobalShortcut) {
        guard let ref = refs.removeValue(forKey: shortcut) else { return }
        UnregisterEventHotKey(ref)
        if refs.isEmpty, let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    // MARK: Events

    private func installHandlerIfNeeded() -> Bool {
        if handler != nil { return true }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let status = InstallEventHandler(
            GetApplicationEventTarget(), systemHotKeyEventHandler, specs.count, &specs,
            Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        return status == noErr
    }

    /// Called by the C handler on the main thread (the application event target dispatches there).
    fileprivate func deliver(id: UInt32, pressed: Bool) {
        guard let shortcut = GlobalShortcut.allCases.first(where: { Self.id(of: $0) == id }) else { return }
        onEvent?(pressed ? .down(shortcut, at: .now) : .up(shortcut))
    }

    fileprivate static func isOurs(signature candidate: OSType) -> Bool { candidate == signature }

    // MARK: Translation

    private static func id(of shortcut: GlobalShortcut) -> UInt32 {
        switch shortcut {
        case .startPause: return 1
        case .finish: return 2
        }
    }

    private static func carbonModifiers(_ modifiers: GlobalShortcut.Modifiers) -> UInt32 {
        var mask = 0
        if modifiers.contains(.control) { mask |= controlKey }
        if modifiers.contains(.option) { mask |= optionKey }
        if modifiers.contains(.command) { mask |= cmdKey }
        return UInt32(mask)
    }

    /// Whether an ENABLED macOS system shortcut uses the same key and modifiers. Disabled entries
    /// are ignored: they reach nobody, so FocusBar may take the combination.
    private static func clashesWithEnabledSystemShortcut(_ shortcut: GlobalShortcut) -> Bool {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr, let array = unmanaged?.takeRetainedValue() else {
            return false
        }
        let relevant = UInt32(controlKey | optionKey | cmdKey | shiftKey)
        let wanted = carbonModifiers(shortcut.modifiers)
        for case let entry as [String: Any] in array as NSArray {
            guard (entry[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                  let code = (entry[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value,
                  let mods = (entry[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value
            else { continue }
            if code == shortcut.keyCode, mods & relevant == wanted { return true }
        }
        return false
    }
}

/// The C callback the hot-key service calls. Reads the hot key's id and hands it to the registrar.
private func systemHotKeyEventHandler(
    _: EventHandlerCallRef?, event: EventRef?, userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
    )
    guard status == noErr else { return status }
    let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    // Plain integers cross into the main-actor closure: a raw pointer and the Carbon struct are not
    // `Sendable`. The application event target calls this on the main thread, which is what
    // `assumeIsolated` asserts.
    let registrarAddress = UInt(bitPattern: userData)
    let (signature, id) = (hotKeyID.signature, hotKeyID.id)
    return MainActor.assumeIsolated {
        guard SystemHotKeyRegistrar.isOurs(signature: signature),
              let pointer = UnsafeMutableRawPointer(bitPattern: registrarAddress)
        else { return OSStatus(eventNotHandledErr) }
        Unmanaged<SystemHotKeyRegistrar>.fromOpaque(pointer).takeUnretainedValue()
            .deliver(id: id, pressed: pressed)
        return noErr
    }
}
