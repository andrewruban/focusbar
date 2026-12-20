import Carbon.HIToolbox
import Foundation

/// Names a physical key by the character it types (global-hotkeys AC-15). The shortcut stays on its
/// key code whatever the input source; only its LABEL follows the layout.
@MainActor
protocol KeyLabelProviding: AnyObject {
    /// What the key types, unmodified, in the Engineer's current Latin (ASCII-capable) layout, or
    /// `nil` when there is no such layout or the key types nothing.
    func character(forKeyCode keyCode: UInt32) -> String?
    /// Called when the input source changes, so labels on screen can be re-read.
    var onChange: (() -> Void)? { get set }
}

extension GlobalShortcut {
    /// The key's label: the upper-cased character it types in the Latin layout, or the US letter
    /// when that is missing or not a printable character (AC-15).
    @MainActor func keyLabel(using provider: any KeyLabelProviding) -> String {
        guard let typed = provider.character(forKeyCode: keyCode),
              let scalar = typed.unicodeScalars.first, typed.unicodeScalars.count == 1,
              !CharacterSet.whitespacesAndNewlines.contains(scalar), !CharacterSet.controlCharacters.contains(scalar)
        else { return usLetter }
        return typed.uppercased()
    }

    /// The whole combination as macOS menus write it — Control, Option, Command, then the key.
    @MainActor func combinationLabel(using provider: any KeyLabelProviding) -> String {
        var label = ""
        if modifiers.contains(.control) { label += "⌃" }
        if modifiers.contains(.option) { label += "⌥" }
        if modifiers.contains(.command) { label += "⌘" }
        return label + keyLabel(using: provider)
    }
}

/// The system `KeyLabelProviding`: reads the current ASCII-capable keyboard layout through the
/// Text Input Sources service and translates the key code with `UCKeyTranslate`. Read-only — it
/// changes no input source. Re-read on every call (cheap, and only on screen refreshes), and
/// `onChange` fires on the system's "selected input source changed" notification.
@MainActor
final class SystemKeyLabelProvider: KeyLabelProviding {
    /// The distributed notification macOS posts when the selected input source changes.
    static let inputSourceChanged = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)

    var onChange: (() -> Void)?
    private let notificationCenter: NotificationCenter
    private var observer: (any NSObjectProtocol)?

    /// `notificationCenter` defaults to the distributed centre the system posts on; a test passes
    /// its own.
    init(notificationCenter: NotificationCenter = DistributedNotificationCenter.default()) {
        self.notificationCenter = notificationCenter
        observer = notificationCenter.addObserver(forName: Self.inputSourceChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
    }

    isolated deinit {
        if let observer { notificationCenter.removeObserver(observer) }
    }

    func character(forKeyCode keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeyState: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count, &length, &chars
            )
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}
