import Testing
import Foundation

/// today-worklog T14, AC-10 "the feature has no other egress" (test-plan.md, unit row): a source
/// check over the feature's production files.
///
/// What it pins:
/// - `NSPasteboard` is mentioned in exactly one of the feature's files (`Pasteboarding.swift`), and
///   within it only in code inside `SystemPasteboard`; and no other file of the whole app target
///   (`App/FocusBar/**/*.swift`) mentions it. The pasteboard is the one sanctioned way session text
///   leaves the app, and only `TodayModel.copy()` reaches it through `Pasteboarding`.
/// - None of the feature's files names a file-write, network or sharing API (`forbiddenTokens`).
///
/// How it reads the source: the "mentioned in" checks are on the raw text, comments included, so a
/// second mention anywhere fails. The forbidden-token check ignores comment lines (a line whose
/// first non-blank characters are `//`, which covers `///`), so a doc comment may say "never writes
/// to a file" without tripping `.write(to`. Block comments (`/* */`) are not recognised; the files
/// use none, and a token inside one would fail the check, which errs on the safe side.
///
/// It cannot fail vacuously: a listed file that is missing, an empty file list, or a scan that does
/// not find the one sanctioned mention each fail the suite, and `theScannerFlagsASeededMention`
/// runs the scanner on synthetic text to show it detects what it claims to.
///
/// MUTATION CHECK: mutation-checked on 2026-12-17: a throwaway function using `NSPasteboard.general`
/// was appended to `TodayModel.swift`; `onlyPasteboardingMentionsNSPasteboard` and
/// `noOtherAppFileMentionsNSPasteboard` both failed with `NSPasteboard is mentioned in
/// ["Pasteboarding.swift", "TodayModel.swift"]`; the file was restored from git (production diff
/// empty) and the suite re-run green. Not mutation-checked: the in-file check
/// (`nsPasteboardIsInsideSystemPasteboardOnly`) and the forbidden-token check; the latter is
/// exercised on synthetic text by `theScannerFlagsASeededMention`.
///
/// NAMED RESIDUALS:
/// - R-TEXT: this is a text scan, not a symbol analysis. An egress reached through a name the token
///   list does not hold (a third-party library, a dynamically looked-up class, an API added to
///   Apple's SDKs later) is not seen. The list is the one the DoD names.
/// - R-SCOPE: only the files listed in `featureFiles` are scanned for the tokens. A file the feature
///   gains later must be added there or in `App/FocusBar/Today/`, which is scanned as a directory.
/// - R-ENTITLEMENTS: that the app has no network entitlement is a build setting, not source, and is
///   not checked here.
@Suite("Today worklog: no other egress (AC-10)", .timeLimit(.minutes(1)))
struct TodayWorklogEgressTests {

    // MARK: Locating the source

    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // App/FocusBarTests
        .deletingLastPathComponent()   // App
        .deletingLastPathComponent()   // repository root

    private static var appSources: URL { repoRoot.appendingPathComponent("App/FocusBar") }

    private static func swiftFiles(under directory: URL) -> [URL] {
        guard let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return [] }
        return (walker.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
            .sorted { $0.path < $1.path }
    }

    /// Every `.swift` in `App/FocusBar/Today/` plus the named settings and store files.
    private static func featureFiles() -> [URL] {
        let named = [
            "App/FocusBar/Settings/WorklogSettingsModel.swift",
            "App/FocusBar/Settings/WorklogSectionView.swift",
            "Packages/FocusData/Sources/FocusData/WorklogStore.swift",
            "Packages/FocusData/Sources/FocusData/WorklogReading.swift",
            "Packages/FocusData/Sources/FocusData/WorklogPreferenceStoring.swift",
        ].map { repoRoot.appendingPathComponent($0) }
        return swiftFiles(under: appSources.appendingPathComponent("Today")) + named
    }

    /// The text of each file, failing the test if the list is empty or any file is unreadable.
    private static func sources(of files: [URL], sourceLocation: SourceLocation = #_sourceLocation) throws -> [(name: String, text: String)] {
        try #require(!files.isEmpty, "the scan has nothing to scan", sourceLocation: sourceLocation)
        return try files.map { url in
            guard FileManager.default.fileExists(atPath: url.path) else {
                Issue.record("a file the scan lists is missing: \(url.path)", sourceLocation: sourceLocation)
                throw MissingSource()
            }
            return (url.lastPathComponent, try String(contentsOf: url, encoding: .utf8))
        }
    }

    private struct MissingSource: Error {}

    // MARK: Scanning

    private static func codeLines(of text: String) -> [(index: Int, line: String)] {
        text.components(separatedBy: "\n").enumerated()
            .filter { !$0.element.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .map { (index: $0.offset, line: $0.element) }
    }

    /// The forbidden tokens found in the code (not comment) lines of `text`.
    static func forbiddenTokens(in text: String) -> [String] {
        let lines = codeLines(of: text)
        return Self.forbiddenTokenList.filter { token in lines.contains { $0.line.contains(token) } }
    }

    private static let forbiddenTokenList = [
        "URLSession", "URLRequest", "import Network", "NWConnection", "FileManager", "FileHandle",
        ".write(to", "NSSavePanel", "NSSharingService", "NSWorkspace.shared.open", "Process(",
        "OutputStream",
    ]

    // MARK: Tests

    @Test("the scan covers the Today directory and the named files, and every one exists")
    func theScanCoversTheFeature() throws {
        let files = Self.featureFiles()
        let sources = try Self.sources(of: files)
        let names = sources.map(\.name)
        for expected in [
            "TodayModel.swift", "TodayView.swift", "WorklogFormatter.swift", "WorklogAggregator.swift",
            "Pasteboarding.swift", "DayWindow.swift", "WorklogDay.swift", "WorklogSettingsModel.swift",
            "WorklogSectionView.swift", "WorklogStore.swift", "WorklogReading.swift",
            "WorklogPreferenceStoring.swift",
        ] {
            #expect(names.contains(expected), "the scan does not cover \(expected)")
        }
    }

    @Test("NSPasteboard is mentioned in exactly one of the feature's files: Pasteboarding.swift")
    func onlyPasteboardingMentionsNSPasteboard() throws {
        let sources = try Self.sources(of: Self.featureFiles())

        let mentioning = sources.filter { $0.text.contains("NSPasteboard") }.map(\.name)

        #expect(mentioning == ["Pasteboarding.swift"], "NSPasteboard is mentioned in \(mentioning)")
    }

    @Test("within Pasteboarding.swift the code that uses NSPasteboard sits inside SystemPasteboard, and nowhere else")
    func nsPasteboardIsInsideSystemPasteboardOnly() throws {
        let text = try #require(try Self.sources(of: Self.featureFiles()).first { $0.name == "Pasteboarding.swift" }).text
        let lines = text.components(separatedBy: "\n")
        let declaration = try #require(
            lines.firstIndex { $0.contains("struct SystemPasteboard") },
            "the one type that uses the pasteboard is no longer called SystemPasteboard")

        // The type's extent by brace matching from its declaration line.
        var depth = 0
        var opened = false
        var end = declaration
        scan: for index in declaration..<lines.count {
            for character in lines[index] {
                if character == "{" { depth += 1; opened = true }
                if character == "}" { depth -= 1 }
                if opened && depth == 0 { end = index; break scan }
            }
        }
        try #require(opened && end > declaration, "could not find the end of SystemPasteboard")

        let uses = Self.codeLines(of: text).filter { $0.line.contains("NSPasteboard") }.map(\.index)
        #expect(!uses.isEmpty, "the sanctioned use was not found: the scan would pass vacuously")
        #expect(uses.allSatisfy { declaration...end ~= $0 },
                "NSPasteboard is used in code outside SystemPasteboard (lines \(uses.map { $0 + 1 }))")
    }

    @Test("no other file of the app target mentions NSPasteboard")
    func noOtherAppFileMentionsNSPasteboard() throws {
        let files = Self.swiftFiles(under: Self.appSources)
        try #require(files.count > 20, "the app target scan found only \(files.count) files")
        let sources = try Self.sources(of: files)

        let mentioning = sources.filter { $0.text.contains("NSPasteboard") }.map(\.name)

        #expect(mentioning == ["Pasteboarding.swift"], "NSPasteboard is mentioned in \(mentioning)")
    }

    @Test("no feature file names a file-write, network or sharing API")
    func noFileWriteOrNetworkTokens() throws {
        let sources = try Self.sources(of: Self.featureFiles())

        for source in sources {
            let found = Self.forbiddenTokens(in: source.text)
            #expect(found.isEmpty, "\(source.name) names \(found)")
        }
    }

    @Test("the scanner flags a seeded mention and ignores a comment, so a clean result means something")
    func theScannerFlagsASeededMention() {
        for token in Self.forbiddenTokenList {
            #expect(Self.forbiddenTokens(in: "let x = 1\nlet y = \(token)\n") == [token], "\(token) was not detected")
            #expect(Self.forbiddenTokens(in: "    /// never uses \(token)\n// \(token)\nlet x = 1\n").isEmpty,
                    "a comment line mentioning \(token) must be ignored")
        }
    }
}
