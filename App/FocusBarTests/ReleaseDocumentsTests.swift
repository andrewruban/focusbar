import Testing
import Foundation

/// T10 — release-packaging AC-13: the deployment runbook names only what exists, and the install guide
/// has its four sections.
///
/// - Every code-formatted repository path in `docs/deployment/README.md` — in inline code and in
///   fenced code blocks — exists in the repository, and every `make` command names a target the
///   `Makefile` defines. The old runbook named a disk-image script and an export file that never
///   existed; `plantedMissingPathFails` replays exactly that.
/// - The runbook carries the Maintainer's one-time setup (the `release` environment, its reviewer and
///   tag pattern, the version-tag rule, every secret the workflow reads, the Developer-role key), the
///   test build, the tag release, the App Store steps, rollback and evidence, and no appcast: FocusBar
///   never updates itself (AC-08).
/// - The secrets the runbook lists, the ones `release.yml` reads and `lib.sh`'s
///   `REL_CREDENTIAL_VARIABLES` (which the release check looks for in the image) are the same set.
/// - `docs/user-guide/install.md` has each of its four fixed headings (AC-10, AC-11, AC-13).
/// - T11, AC-09: `docs/app-store/listing.md` has every field App Store Connect asks for, each within
///   its length limit; no placeholder text (a word in angle brackets, TBD, TODO, lorem, XXX); every
///   feature its description names traced to a spec in a feature folder that has a part report; and
///   every address a file address on the public repository's main line whose file exists.
///   `SUPPORT.md` sends Engineers to the repository's issues and holds no e-mail address; the README
///   links the install guide, the privacy policy and the support page.
///
/// What counts as a repository path: a token whose first component is a top-level entry of the
/// repository (`scripts/…`, `docs/…`, `.github/…`), or a token with no `/` ending in a source or
/// configuration extension (`rootFileExtensions`: `project.yml`, `PRIVACY.md`, an `.plist`), or
/// `Makefile`. Build output (`.build/…`) is not in the repository and is skipped, so the runbook may
/// say where a build leaves its files.
///
/// NAMED RESIDUAL — R-PROSE: a path written in plain prose, outside code formatting, is not checked;
/// the runbook's convention (AC-13) is to name every file in code formatting.
@Suite("Release documents: runbook, install guide, listing and support page (AC-09, AC-13)")
struct ReleaseDocumentsTests {

    static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // App/FocusBarTests
        .deletingLastPathComponent()   // App
        .deletingLastPathComponent()   // repository root

    static func read(_ path: String) throws -> String {
        try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8)
    }

    static let runbookPath = "docs/deployment/README.md"
    static let installGuidePath = "docs/user-guide/install.md"

    /// A token with no `/` is a repository path when it ends in one of these: a file at the root.
    static let rootFileExtensions = [".md", ".yml", ".yaml", ".plist", ".swift", ".sh", ".json", ".entitlements"]

    /// Top-level entries that are build output, not part of the repository.
    static let generated: Set<String> = [".build", "FocusBar.xcodeproj", "DerivedData"]

    // MARK: - Reading code out of Markdown

    /// The code a Markdown document holds: each inline code span, and each line of a fenced block.
    static func codeFragments(in markdown: String) -> [String] {
        var fragments: [String] = []
        var inFence = false
        for line in markdown.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inFence.toggle()
                continue
            }
            if inFence {
                fragments.append(line)
                continue
            }
            var rest = Substring(line)
            while let open = rest.firstIndex(of: "`") {
                let after = rest[rest.index(after: open)...]
                guard let close = after.firstIndex(of: "`") else { break }
                fragments.append(String(after[..<close]))
                rest = after[after.index(after: close)...]
            }
        }
        return fragments
    }

    /// The repository paths among a fragment's tokens.
    static func repositoryPaths(in fragment: String, topLevel: Set<String>) -> [String] {
        fragment.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" }).map(String.init)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'(),;:\\|")) }
            .filter { token in
                guard !token.isEmpty, !token.contains("<"), !token.contains("$") else { return false }
                if let first = token.split(separator: "/").first, token.contains("/") {
                    return topLevel.contains(String(first)) && !generated.contains(String(first))
                }
                return token == "Makefile" || rootFileExtensions.contains { token.hasSuffix($0) }
            }
    }

    /// The targets of every `make` command in a fragment (`make vet && make test` → vet, test).
    static func makeTargets(in fragment: String) -> [String] {
        fragment.components(separatedBy: "&&").flatMap { command -> [String] in
            let words = command.split(separator: " ").map(String.init)
            guard words.first == "make" else { return [] }
            return words.dropFirst().filter { !$0.contains("=") && !$0.hasPrefix("-") }
        }
    }

    static func makefileTargets() throws -> Set<String> {
        let makefile = try read("Makefile")
        return Set(makefile.components(separatedBy: "\n").compactMap { line -> String? in
            guard let colon = line.firstIndex(of: ":"), !line.hasPrefix("\t"), !line.hasPrefix("#"),
                  !line.contains("=") else { return nil }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            return name.isEmpty || name.contains(" ") || name.hasPrefix(".") ? nil : name
        })
    }

    static func topLevelEntries() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: repoRoot.path))
    }

    /// Every code-formatted path that does not exist and every `make` target the `Makefile` lacks.
    static func missingReferences(in markdown: String) throws -> [String] {
        let topLevel = try topLevelEntries()
        let targets = try makefileTargets()
        var missing: [String] = []
        for fragment in codeFragments(in: markdown) {
            for path in repositoryPaths(in: fragment, topLevel: topLevel) {
                let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
                if !FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent(trimmed).path) {
                    missing.append("\(path) — no such file in the repository")
                }
            }
            for target in makeTargets(in: fragment) where !targets.contains(target) {
                missing.append("make \(target) — no such target in the Makefile")
            }
        }
        return missing
    }

    // MARK: - The runbook

    @Test("every code-formatted path and make command in the runbook exists")
    func runbookNamesOnlyWhatExists() throws {
        let runbook = try Self.read(Self.runbookPath)
        let topLevel = try Self.topLevelEntries()
        let paths = Self.codeFragments(in: runbook).flatMap { Self.repositoryPaths(in: $0, topLevel: topLevel) }
        let targets = Self.codeFragments(in: runbook).flatMap(Self.makeTargets)
        #expect(paths.count >= 15, "expected the runbook's scripts and files, found \(paths)")
        #expect(Set(targets).isSuperset(of: ["test-build", "vet", "test", "test-release", "app-icon"]),
                "found make targets \(targets)")
        let missing = try Self.missingReferences(in: runbook)
        #expect(missing == [], "the runbook names what does not exist: \(missing)")
    }

    @Test("a planted missing path or make target fails, naming it")
    func plantedMissingPathFails() throws {
        let planted = """
            # Old runbook

            ```bash
            scripts/release/build-dmg.sh build/export/FocusBar.app
            ```

            Export with `ExportOptions.plist`, or with `docs/deployment/ExportOptions.yml`, then run
            `make notarize`.
            """
        let missing = try Self.missingReferences(in: planted)
        #expect(missing.contains { $0.hasPrefix("scripts/release/build-dmg.sh") })
        #expect(missing.contains { $0.hasPrefix("ExportOptions.plist") })
        #expect(missing.contains { $0.hasPrefix("docs/deployment/ExportOptions.yml") })
        #expect(missing.contains { $0.hasPrefix("make notarize") })
        #expect(try Self.missingReferences(in: "Run `scripts/release/release.sh`, then `make test`.") == [])
        #expect(try Self.missingReferences(in: "It leaves files in `.build/release-out/v1.0.0/`.") == [],
                "build output is not a repository path")
    }

    static let runbookSections = ["## One-time setup", "## A test build", "## A release from a version tag",
                                  "## The Mac App Store", "## Rollback", "## Evidence"]

    static func runbookViolations(_ runbook: String) throws -> [String] {
        var found: [String] = []
        let headings = Set(runbook.components(separatedBy: "\n").filter { $0.hasPrefix("## ") })
        for section in runbookSections where !headings.contains(section) {
            found.append("the runbook lacks the section \(section)")
        }
        let setup = section(named: "## One-time setup", in: runbook)
        for needed in ["`release`", "Required reviewers", "`v*.*.*`", "tag ruleset", "**Developer** role",
                       "`RELEASE_SIGNING_IDENTITY`", "`RELEASE_TEAM_ID`"] where !setup.contains(needed) {
            found.append("the one-time setup does not name \(needed)")
        }
        for secret in try credentialVariables() where !setup.contains("`\(secret)`") {
            found.append("the one-time setup does not list the secret \(secret)")
        }
        if runbook.lowercased().contains("appcast") {
            found.append("the runbook describes an appcast; FocusBar never updates itself")
        }
        return found
    }

    /// The text of one `## ` section, up to the next.
    static func section(named heading: String, in markdown: String) -> String {
        guard let start = markdown.range(of: heading + "\n") else { return "" }
        let rest = markdown[start.upperBound...]
        let end = rest.range(of: "\n## ")?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    /// `lib.sh`'s `REL_CREDENTIAL_VARIABLES`: the credentials the release check looks for in the image.
    static func credentialVariables() throws -> [String] {
        let lib = try read("scripts/release/lib.sh")
        guard let line = lib.components(separatedBy: "\n").first(where: { $0.hasPrefix("REL_CREDENTIAL_VARIABLES=") })
        else { return [] }
        return line.dropFirst("REL_CREDENTIAL_VARIABLES=".count)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            .split(separator: " ").map(String.init)
    }

    @Test("the runbook carries the one-time setup, test build, tag release, App Store, rollback and evidence, and no appcast")
    func runbookCarriesEverySection() throws {
        let found = try Self.runbookViolations(try Self.read(Self.runbookPath))
        #expect(found == [], "\(found)")
    }

    @Test("a runbook missing a section, a secret or the reviewer, or describing an appcast, fails")
    func runbookViolationsAreCaught() throws {
        let runbook = try Self.read(Self.runbookPath)
        let breaks = [
            runbook.replacingOccurrences(of: "## Rollback", with: "## Undo"),
            runbook.replacingOccurrences(of: "`NOTARY_API_ISSUER_ID`", with: "the issuer"),
            runbook.replacingOccurrences(of: "Required reviewers", with: "Reviewers"),
            runbook + "\nPublish the appcast entry.\n",
        ]
        for broken in breaks {
            #expect(broken != runbook)
            #expect(!(try Self.runbookViolations(broken)).isEmpty)
        }
    }

    @Test("the runbook, release.yml and lib.sh name the same credentials")
    func credentialsAgreeAcrossRunbookWorkflowAndLib() throws {
        let fromLib = Set(try Self.credentialVariables())
        #expect(fromLib.count == 6, "REL_CREDENTIAL_VARIABLES: \(fromLib)")
        let workflow = try Self.read(".github/workflows/release.yml")
        let fromWorkflow = Set(workflow.matches(of: /secrets\.([A-Z0-9_]+)/).map { String($0.1) })
        #expect(fromWorkflow == fromLib)
        let table = Self.section(named: "## One-time setup", in: try Self.read(Self.runbookPath))
        let fromRunbook = Set(table.matches(of: /\| `([A-Z0-9_]+)` \|/).map { String($0.1) })
        #expect(fromRunbook == fromLib)
    }

    // MARK: - The install guide

    static let installHeadings = [
        "## Installing from the disk image",
        "## The first open",
        "## Open at login needs FocusBar in Applications",
        "## macOS asks about existing data",
    ]

    static func missingHeadings(_ guide: String) -> [String] {
        let lines = Set(guide.components(separatedBy: "\n"))
        return installHeadings.filter { !lines.contains($0) }
    }

    @Test("the install guide has its four fixed headings")
    func installGuideHasItsHeadings() throws {
        let guide = try Self.read(Self.installGuidePath)
        let headings = Self.missingHeadings(guide)
        #expect(headings == [], "the install guide lacks \(headings)")
        let missing = try Self.missingReferences(in: guide)
        #expect(missing == [], "the install guide names what does not exist: \(missing)")
        #expect(guide.contains("com.focusbar.app"), "the guide names the bundle identifier a release keeps")
    }

    @Test("an install guide missing a heading fails, naming it", arguments: installHeadings)
    func missingHeadingIsNamed(_ heading: String) throws {
        let guide = try Self.read(Self.installGuidePath)
        let broken = guide.replacingOccurrences(of: heading + "\n", with: "## Something else\n")
        #expect(broken != guide)
        #expect(Self.missingHeadings(broken) == [heading])
    }

    // MARK: - The App Store listing (T11, AC-09)

    static let listingPath = "docs/app-store/listing.md"
    static let mainLine = "https://github.com/andrewruban/focusbar/blob/main/"

    /// Each field App Store Connect asks for, and the longest value it accepts (0: no limit checked).
    static let listingFields: [(heading: String, limit: Int)] = [
        ("## Name", 30), ("## Subtitle", 30), ("## Description", 4000), ("## Keywords", 100),
        ("## Category", 0), ("## Privacy", 0), ("## Age rating", 0), ("## Addresses", 0),
        ("## Screenshots", 0), ("## Feature traces", 0),
    ]

    /// The sizes the Mac App Store accepts for screenshots (16:10).
    static let screenshotSizes = ["1280 × 800", "1440 × 900", "2560 × 1600", "2880 × 1800"]

    /// The value of a field: its section without blank lines, and without the fence of a fenced block.
    static func fieldValue(_ heading: String, in listing: String) -> String {
        section(named: heading, in: listing).components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("```") }
            .joined(separator: "\n")
    }

    static func placeholders(in text: String) -> [String] {
        let patterns = [#"<[A-Za-z][A-Za-z0-9 _-]*>"#, #"(?i)\bTBD\b"#, #"(?i)\bTODO\b"#, #"(?i)\blorem\b"#,
                        #"(?i)\bXXX\b"#]
        return patterns.flatMap { pattern in
            text.ranges(of: try! Regex(pattern)).map { String(text[$0]) }
        }
    }

    /// The part-report folders that cite a feature folder (`docs/features/<slug>`) in their report.
    static func partReportsCiting(_ featureFolder: String) throws -> [String] {
        let reports = repoRoot.appendingPathComponent("reports")
        return try FileManager.default.contentsOfDirectory(atPath: reports.path)
            .filter { $0.hasPrefix("part") }
            .filter { part in
                let report = reports.appendingPathComponent("\(part)/exports/full-report.md")
                return (try? String(contentsOf: report, encoding: .utf8))?.contains(featureFolder) == true
            }
            .map { "reports/\($0)/" }
    }

    static func listingViolations(_ listing: String) throws -> [String] {
        var found: [String] = []
        let headings = Set(listing.components(separatedBy: "\n").filter { $0.hasPrefix("## ") })
        for field in listingFields {
            guard headings.contains(field.heading) else {
                found.append("the listing lacks the field \(field.heading)")
                continue
            }
            let value = fieldValue(field.heading, in: listing)
            if value.isEmpty { found.append("the listing's \(field.heading) is empty") }
            if field.limit > 0, value.count > field.limit {
                found.append("the listing's \(field.heading) is \(value.count) characters, over \(field.limit)")
            }
        }
        for placeholder in placeholders(in: listing) {
            found.append("the listing holds placeholder text: \(placeholder)")
        }
        if !fieldValue("## Category", in: listing).contains("Productivity") {
            found.append("the listing's category is not Productivity")
        }
        if !fieldValue("## Privacy", in: listing).contains("Data Not Collected") {
            found.append("the listing's privacy answer is not Data Not Collected")
        }
        if !fieldValue("## Age rating", in: listing).contains("4+") {
            found.append("the listing has no age rating answer")
        }
        let screenshots = fieldValue("## Screenshots", in: listing)
        if !screenshotSizes.contains(where: { screenshots.contains($0) }) || !screenshots.contains("clean") {
            found.append("the screenshot list names no accepted size, or not a clean account")
        }

        // Addresses: each one a main-line file address of a file that exists.
        let addresses = listing.matches(of: /https?:\/\/[^\s)>`]+/).map { String($0.0) }
        for address in addresses {
            guard address.hasPrefix(mainLine) else {
                found.append("\(address) is not a file address on the public repository's main line")
                continue
            }
            let path = String(address.dropFirst(mainLine.count))
            if !FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent(path).path) {
                found.append("\(address) — no such file in the repository")
            }
        }
        let addressBlock = fieldValue("## Addresses", in: listing)
        for page in ["PRIVACY.md", "SUPPORT.md"] where !addressBlock.contains(mainLine + page) {
            found.append("the listing's addresses lack \(mainLine + page)")
        }

        // Features: every bullet of the description traced, every trace to a spec with a part report.
        let bullets = fieldValue("## Description", in: listing).components(separatedBy: "\n")
            .filter { $0.hasPrefix("• ") }
            .map { String($0.dropFirst(2).components(separatedBy: " — ")[0]) }
        if bullets.isEmpty { found.append("the description names no feature") }
        var traced: [String: String] = [:]
        for row in fieldValue("## Feature traces", in: listing).components(separatedBy: "\n")
        where row.hasPrefix("| ") && !row.hasPrefix("| Feature") {
            let cells = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count >= 3 else { continue }
            let spec = cells[1].trimmingCharacters(in: CharacterSet(charactersIn: "`"))
            let report = cells[2].trimmingCharacters(in: CharacterSet(charactersIn: "`"))
            traced[cells[0]] = spec
            if !FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent(spec).path) {
                found.append("\(cells[0]) is traced to \(spec), which is not in the repository")
                continue
            }
            let folder = String(spec.dropLast("/spec.md".count))
            let citing = try partReportsCiting(folder)
            if citing.isEmpty {
                found.append("\(cells[0]): \(folder) has no part report")
            } else if !citing.contains(report) {
                found.append("\(cells[0]): \(report) is not a part report of \(folder) (those are \(citing))")
            }
        }
        for bullet in bullets where traced[bullet] == nil {
            found.append("the description names \"\(bullet)\" with no trace to a spec")
        }
        for feature in traced.keys where !bullets.contains(feature) {
            found.append("\"\(feature)\" is traced but not in the description")
        }
        return found
    }

    @Test("the listing has every field, no placeholder, every feature traced, every address a main-line file")
    func listingIsComplete() throws {
        let listing = try Self.read(Self.listingPath)
        let found = try Self.listingViolations(listing)
        #expect(found == [], "\(found)")
        let missing = try Self.missingReferences(in: listing)
        #expect(missing == [], "the listing names what does not exist: \(missing)")
    }

    static let listingBreaks: [(String, String, String)] = [
        ("a placeholder in angle brackets", "FocusBar\n\n## Subtitle", "<app name>\n\n## Subtitle"),
        ("TBD", "Secondary: none.", "Secondary: TBD."),
        ("a missing field", "## Keywords\n", "## Search terms\n"),
        ("a name over 30 characters", "FocusBar\n\n## Subtitle", "FocusBar — the focus timer for your Mac\n\n## Subtitle"),
        ("an untraced feature", "• A short welcome", "• A floating widget — always on top.\n• A short welcome"),
        ("a trace to a spec not in the repository", "`docs/features/menu-bar-mvp/spec.md`", "`docs/features/floating-widget/spec.md`"),
        ("a trace to a folder without that part report", "`reports/part1/`", "`reports/part9/`"),
        ("an address with no file", "blob/main/SUPPORT.md", "blob/main/HELP.md"),
        ("an address off the main line", "https://github.com/andrewruban/focusbar/blob/main/PRIVACY.md", "https://example.invalid/privacy"),
    ]

    @Test("each planted break of the listing fails", arguments: listingBreaks)
    func plantedListingBreakFails(_ planted: (String, String, String)) throws {
        let listing = try Self.read(Self.listingPath)
        let broken = try #require(replacingOne(planted.1, with: planted.2, in: listing, fromEnd: false),
                                  "the planted break no longer matches the listing: \(planted.0)")
        let found = try Self.listingViolations(broken)
        #expect(!found.isEmpty, "not caught: \(planted.0)")
    }

    // MARK: - The support page and the README (T11)

    static func emailAddresses(in text: String) -> [String] {
        text.matches(of: /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/).map { String($0.0) }
    }

    @Test("SUPPORT.md sends Engineers to the public issues and holds no e-mail address")
    func supportPageUsesPublicIssues() throws {
        let support = try Self.read("SUPPORT.md")
        #expect(support.contains("https://github.com/andrewruban/focusbar/issues"))
        let emails = Self.emailAddresses(in: support)
        #expect(emails == [], "SUPPORT.md holds an e-mail address: \(emails)")
        #expect(Self.emailAddresses(in: "write to someone@example.invalid") == ["someone@example.invalid"])
        let missing = try Self.missingReferences(in: support)
        #expect(missing == [], "\(missing)")
    }

    @Test("the README links the install guide, the privacy policy and the support page")
    func readmeLinksTheReleaseDocuments() throws {
        let readme = try Self.read("README.md")
        for link in ["(docs/user-guide/install.md)", "(PRIVACY.md)", "(SUPPORT.md)"] {
            #expect(readme.contains(link), "README.md does not link \(link)")
        }
    }

    @Test("ci.yml no longer calls the runner's Xcode the one the app is developed with")
    func ciHeaderIsCorrected() throws {
        let ci = try Self.read(".github/workflows/ci.yml")
        #expect(!ci.contains("whose default Xcode is the 26.x line the app is developed with"))
        #expect(ci.contains("Xcode 26.6") || ci.contains("is 26.6"))
    }
}
