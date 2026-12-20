import AppKit
import SwiftUI

/// The confirmation's surface (global-hotkeys AC-03): one borderless, non-activating panel owned
/// for the app's lifetime. It never becomes key or main and ignores the mouse, so a press in
/// another app leaves that app active and typing where it was; it joins every Space and shows over
/// full-screen apps; it is placed on the screen holding the pointer. Each shown text is posted as a
/// high-priority accessibility announcement, which interrupts an unfinished earlier one.
@MainActor
final class ShortcutConfirmationPanel: ConfirmationPresenting {
    let window: NSPanel
    private let label = NSTextField(labelWithString: "")

    init() {
        window = InertPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 56),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        window.isFloatingPanel = true
        window.level = .statusBar
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize + 2, weight: .medium)
        label.alignment = .center
        label.maximumNumberOfLines = 3
        label.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -18),
            label.topAnchor.constraint(equalTo: background.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -12),
        ])
        window.contentView = background
    }

    func present(_ text: String) {
        label.stringValue = text
        let size = window.contentView?.fittingSize ?? NSSize(width: 320, height: 56)
        let screen = Self.screenHoldingThePointer()
        window.setFrame(Self.frame(for: NSSize(width: max(size.width, 220), height: size.height),
                                   in: screen?.visibleFrame ?? .zero), display: true)
        window.orderFrontRegardless()
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    func dismiss() { window.orderOut(nil) }

    /// Centred horizontally, a fifth of the way up — where macOS shows its own volume and
    /// brightness indicators. Pure, so placement is tested without a screen.
    static func frame(for size: NSSize, in screenFrame: NSRect) -> NSRect {
        NSRect(x: screenFrame.midX - size.width / 2, y: screenFrame.minY + screenFrame.height / 5,
               width: size.width, height: size.height)
    }

    private static func screenHoldingThePointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }
}

/// An `NSPanel` that refuses key and main status whatever AppKit asks.
private final class InertPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
