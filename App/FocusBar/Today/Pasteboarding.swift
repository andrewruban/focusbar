import AppKit

/// The one way worklog text leaves the app (today-worklog spec AC-10). A protocol so that tests
/// record what would have been copied instead of overwriting the machine's real clipboard.
@MainActor
protocol Pasteboarding {
    /// Replaces the pasteboard's contents with `string`. True only if the pasteboard accepted it —
    /// the caller confirms a copy on this answer and on nothing else (spec AC-09).
    func setString(_ string: String) -> Bool
}

/// The system's general pasteboard. Plain text only, with no marking for clipboard-history tools
/// or the shared clipboard (spec §8: resolved, no special marking).
///
/// This is the only type in the feature that touches `NSPasteboard`, and `TodayModel.copy()` is
/// its only caller.
@MainActor
struct SystemPasteboard: Pasteboarding {
    func setString(_ string: String) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(string, forType: .string)
    }
}
