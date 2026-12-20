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
///
/// What counts as a repository path: a token whose first component is a top-level entry of the
/// repository (`scripts/…`, `docs/…`, `.github/…`), or a token with no `/` ending in a source or
/// configuration extension (`rootFileExtensions`: `project.yml`, `PRIVACY.md`, an `.plist`), or
/// `Makefile`. Build output (`.build/…`) is not in the repository and is skipped, so the runbook may
/// say where a build leaves its files.
///
/// NAMED RESIDUAL — R-PROSE: a path written in plain prose, outside code formatting, is not checked;
/// the runbook's convention (AC-13) is to name every file in code formatting.
@Suite("Release documents: the runbook names only what exists; the install guide's sections (AC-13)")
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
}
