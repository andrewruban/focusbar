import Testing
import Foundation
@testable import FocusBar

/// T5 — global-hotkeys AC-08: FocusBar never receives a key press other than its own two
/// combinations. The registrar claims exactly those from the system hot-key service, which needs no
/// permission; a key-event global monitor or an event tap would see every key typed in every app
/// (and would need the Accessibility or Input Monitoring permission AC-08 rules out).
///
/// NAMED RESIDUAL — R-TEXT: a text scan of `App/FocusBar`, not a symbol analysis. A monitor reached
/// through a name not in `forbiddenTokens` (or other than `globalMonitorToken`) is not seen.
@Suite("Key privacy: no global key monitoring (AC-08)")
struct KeyPrivacyTests {

    private static let appSources: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // App/FocusBarTests
        .deletingLastPathComponent()   // App
        .appendingPathComponent("FocusBar")

    /// APIs that see input meant for other apps whatever they are asked for: any use is a violation.
    static let forbiddenTokens = [
        "CGEvent.tapCreate",
        "CGEventTapCreate",
        "tapCreateForPid",
        "IOHIDManager",
        "IOHIDRequestAccess",
    ]

    /// A global `NSEvent` monitor is allowed for mouse events — `MenuBarController.watchOutsideClicks`
    /// closes the popover on a click in another app — but never for keys. Its event mask must be a
    /// literal list (so the scan can read it) naming no key event; anything else is a violation.
    static let globalMonitorToken = "addGlobalMonitorForEvents"
    static let keyMaskWords = ["keyDown", "keyUp", "flagsChanged", ".any", "keyboard", "KeyDown", "KeyUp"]

    /// Violations in `text`, ignoring `//` comments: any forbidden token, and any global monitor
    /// whose mask is not a literal list or names a key event.
    static func violations(in text: String) -> [String] {
        let code = text.components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? "" }
            .joined(separator: "\n")
        var found = code.components(separatedBy: "\n").filter { line in
            forbiddenTokens.contains { line.contains($0) }
        }
        var rest = Substring(code)
        while let hit = rest.range(of: globalMonitorToken) {
            let after = rest[hit.upperBound...]
            // The mask is the `matching:` argument, before the handler's opening brace.
            let mask = after.prefix { $0 != "{" }
            let isLiteralList = mask.contains("[") && mask.contains("]")
            if !isLiteralList || keyMaskWords.contains(where: { mask.contains($0) }) {
                found.append(globalMonitorToken + String(mask.prefix(80)))
            }
            rest = after
        }
        return found
    }

    @Test("no file in App/FocusBar installs a global key monitor or an event tap")
    func noGlobalKeyMonitoring() throws {
        let walker = try #require(FileManager.default.enumerator(at: Self.appSources, includingPropertiesForKeys: nil))
        let files = (walker.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        try #require(files.count > 20, "the scan found too few sources to be scanning the app: \(files.count)")
        #expect(files.contains { $0.lastPathComponent == "SystemHotKeyRegistrar.swift" },
                "the registrar adapter must be among the scanned files")
        for file in files {
            let found = Self.violations(in: try String(contentsOf: file, encoding: .utf8))
            #expect(found.isEmpty, "\(file.lastPathComponent): \(found)")
        }
    }

    @Test("the scanner flags a seeded monitor and ignores one named in a comment")
    func scannerFlagsASeededMonitor() {
        #expect(Self.violations(in: "NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { _ in }").count == 1)
        #expect(Self.violations(in: "NSEvent.addGlobalMonitorForEvents(\n  matching: [.leftMouseDown, .keyUp]\n) { _ in }").count == 1)
        #expect(Self.violations(in: "NSEvent.addGlobalMonitorForEvents(matching: mask) { _ in }").count == 1,
                "a mask the scan cannot read is a violation")
        #expect(Self.violations(in: "NSEvent.addGlobalMonitorForEvents(\n  matching: [.leftMouseDown, .rightMouseDown]\n) { _ in }").isEmpty,
                "a mouse-only monitor is allowed")
        #expect(Self.violations(in: "let tap = CGEvent.tapCreate(tap: .cgSessionEventTap)").count == 1)
        #expect(Self.violations(in: "// never addGlobalMonitorForEvents here").isEmpty)
    }
}
