import Testing
import Foundation

/// T9 — release-packaging AC-08: the privacy policy (`PRIVACY.md`) states only what a check proves,
/// and this suite is the check for the claims that live in source.
///
/// - The code that ships — `App/FocusBar` and `Packages/*/Sources`, not their tests — names no API
///   that opens a network connection, sends analytics or crash reports, or writes a log to the
///   console or to macOS's log (`forbidden`). Each violation names the file, the call and the claim
///   in `PRIVACY.md` it breaks, so a change that needs one of them has to change the policy, the
///   listing's privacy answer and this list together.
/// - The app builds only from packages in this repository: no `Package.swift` and no `project.yml`
///   package names a remote URL.
/// - `PRIVACY.md` holds each claim (`Claim.sentence`) and names the check behind it, so the policy
///   cannot keep a claim whose check was removed, nor drop a claim silently.
///
/// The exact-entitlements check in `scripts/release/check-release.sh` (AC-07) keeps a network
/// permission out of the built app; `KeyPrivacyTests` backs the claim about other apps' keys.
///
/// How it reads the source: comment lines (first non-blank characters `//`, which covers `///`) and
/// `/* … */` blocks are ignored, so a doc comment may say "never logs". String literals are not, so
/// a token inside one fails the check, which errs on the safe side.
///
/// MUTATION CHECK: on 2026-12-20 a function calling `print("x")` was appended to
/// `Packages/FocusCore/Sources/FocusCore/FocusCore.swift`; `shippedCodeHasNoNetworkAnalyticsOrLogging`
/// failed naming that file, `print` and the claim "FocusBar writes no log, …"; the file was restored
/// from a copy (git diff empty) and the suite re-run green. The other tokens are exercised on
/// synthetic text by `plantedCallFails`.
///
/// NAMED RESIDUAL — R-TEXT: a text scan, not a symbol analysis. An API reached through a name the
/// list does not hold (a dynamically looked-up class, an API Apple adds later) is not seen; the
/// sandbox entitlements are the backstop for the network.
@Suite("Shipped code privacy: no network, analytics or logs; no outside packages (AC-08)")
struct ShippedCodePrivacyTests {

    static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // App/FocusBarTests
        .deletingLastPathComponent()   // App
        .deletingLastPathComponent()   // repository root

    /// The claims of `PRIVACY.md` that a check in the gate backs, with the sentence the policy must
    /// hold word for word.
    enum Claim: String, CaseIterable, Sendable {
        case noNetwork, noDataCollected, noLog, onTheMac, noOutsideCode, noOtherAppsKeys

        var sentence: String {
            switch self {
            case .noNetwork: "FocusBar makes no network connection."
            case .noDataCollected: "FocusBar collects no data: no analytics, no crash reports, no usage statistics."
            case .noLog: "FocusBar writes no log, to the console or to macOS's log."
            case .onTheMac: "Everything FocusBar records stays on your Mac, in FocusBar's own sandboxed container."
            case .noOutsideCode: "FocusBar is built only from code in its public repository, with no third-party package."
            case .noOtherAppsKeys: "FocusBar receives no key typed in another app; it registers only its own two shortcuts."
            }
        }

        /// The check the policy must name for this claim.
        var check: String {
            switch self {
            case .noNetwork, .noDataCollected, .noLog, .noOutsideCode: "ShippedCodePrivacyTests"
            case .onTheMac: "scripts/release/check-release.sh"
            case .noOtherAppsKeys: "KeyPrivacyTests"
            }
        }
    }

    /// Calls that break a claim, each with the claim it breaks. Matched as whole identifiers.
    static let forbidden: [(token: String, claim: Claim)] = [
        // Network connections.
        ("URLSession", .noNetwork), ("URLRequest", .noNetwork), ("NSURLConnection", .noNetwork),
        ("NWConnection", .noNetwork), ("NWListener", .noNetwork), ("NWBrowser", .noNetwork),
        ("NWPathMonitor", .noNetwork), ("import Network", .noNetwork), ("CFSocket", .noNetwork),
        ("CFStreamCreatePairWithSocket", .noNetwork), ("getaddrinfo", .noNetwork),
        ("WKWebView", .noNetwork), ("import WebKit", .noNetwork), ("SCNetworkReachability", .noNetwork),
        ("NSURLDownload", .noNetwork), ("CloudKit", .noNetwork), ("CKContainer", .noNetwork),
        // Analytics and crash reports.
        ("MetricKit", .noDataCollected), ("MXMetricManager", .noDataCollected),
        ("Analytics", .noDataCollected), ("Crashlytics", .noDataCollected), ("Sentry", .noDataCollected),
        ("Firebase", .noDataCollected), ("TelemetryDeck", .noDataCollected), ("Mixpanel", .noDataCollected),
        ("Amplitude", .noDataCollected),
        // Logs, to the console or to macOS's log, at any level.
        ("print", .noLog), ("debugPrint", .noLog), ("dump", .noLog), ("NSLog", .noLog),
        ("os_log", .noLog), ("Logger", .noLog), ("OSLog", .noLog), ("os_signpost", .noLog),
        ("OSSignposter", .noLog), ("standardError", .noLog), ("standardOutput", .noLog),
        ("fputs", .noLog), ("printf", .noLog),
    ]

    /// Violations in one Swift source file: one line per forbidden call, naming the file, the call
    /// and the claim it breaks.
    static func violations(in text: String, file: String) -> [String] {
        let code = withoutComments(text)
        return forbidden.compactMap { entry in
            let pattern = "(?<![A-Za-z0-9_])" + NSRegularExpression.escapedPattern(for: entry.token)
                + "(?![A-Za-z0-9_])"
            guard code.range(of: pattern, options: .regularExpression) != nil else { return nil }
            return "\(file): \(entry.token) — breaks the privacy policy's claim \"\(entry.claim.sentence)\""
        }
    }

    /// `text` without `/* … */` blocks and without lines whose first non-blank characters are `//`.
    static func withoutComments(_ text: String) -> String {
        let noBlocks = text.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
        return noBlocks.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// Violations in a package manifest or `project.yml`: a package fetched from outside the
    /// repository.
    static func dependencyViolations(in text: String, file: String) -> [String] {
        let lines = withoutComments(text).components(separatedBy: "\n")
        return lines.compactMap { line in
            let code = line.trimmingCharacters(in: .whitespaces)
            let remote = code.contains(".package(url:") || code.contains(".package(name:")
                || code.contains(".package(id:") || code.hasPrefix("url:") || code.hasPrefix("github:")
            return remote ? "\(file): \(code) — breaks the privacy policy's claim \"\(Claim.noOutsideCode.sentence)\"" : nil
        }
    }

    /// Every `.swift` file that ships: the app target's sources and each package's `Sources`.
    static func shippedSwiftFiles() throws -> [URL] {
        var roots = [repoRoot.appendingPathComponent("App/FocusBar")]
        let packages = repoRoot.appendingPathComponent("Packages")
        for name in try FileManager.default.contentsOfDirectory(atPath: packages.path) {
            let sources = packages.appendingPathComponent(name).appendingPathComponent("Sources")
            if FileManager.default.fileExists(atPath: sources.path) { roots.append(sources) }
        }
        return roots.flatMap { root in
            (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
                .filter { $0.pathExtension == "swift" }
        }
    }

    static func relative(_ url: URL) -> String {
        String(url.path.dropFirst(repoRoot.path.count + 1))
    }

    // MARK: - The shipped code and the policy

    @Test("no shipped source names a network, analytics or logging call")
    func shippedCodeHasNoNetworkAnalyticsOrLogging() throws {
        let files = try Self.shippedSwiftFiles()
        #expect(files.count > 50, "expected the app's and packages' sources, found \(files.count)")
        #expect(files.contains { Self.relative($0).hasPrefix("Packages/FocusCore/Sources/") })
        #expect(files.contains { Self.relative($0).hasPrefix("Packages/FocusData/Sources/") })
        #expect(!files.contains { $0.path.contains("Tests/") }, "tests do not ship and are not scanned")
        let found = try files.flatMap { url in
            Self.violations(in: try String(contentsOf: url, encoding: .utf8), file: Self.relative(url))
        }
        #expect(found == [], "\(found)")
    }

    @Test("the app builds only from packages in this repository")
    func noPackageFromOutsideTheRepository() throws {
        var manifests = ["project.yml"]
        let packages = Self.repoRoot.appendingPathComponent("Packages")
        for name in try FileManager.default.contentsOfDirectory(atPath: packages.path)
        where FileManager.default.fileExists(atPath: packages.appendingPathComponent("\(name)/Package.swift").path) {
            manifests.append("Packages/\(name)/Package.swift")
        }
        #expect(manifests.count == 3, "expected project.yml and the two package manifests, found \(manifests)")
        for manifest in manifests {
            let text = try String(contentsOf: Self.repoRoot.appendingPathComponent(manifest), encoding: .utf8)
            let found = Self.dependencyViolations(in: text, file: manifest)
            #expect(found == [], "\(found)")
        }
    }

    @Test("PRIVACY.md holds every claim and names the check behind it")
    func policyHoldsEachClaimAndItsCheck() throws {
        let policy = try String(contentsOf: Self.repoRoot.appendingPathComponent("PRIVACY.md"), encoding: .utf8)
        let found = Self.policyViolations(policy)
        #expect(found == [], "\(found)")
    }

    static func policyViolations(_ policy: String) -> [String] {
        let flat = policy.components(separatedBy: .newlines).joined(separator: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        var found: [String] = []
        for claim in Claim.allCases {
            if !flat.contains(claim.sentence) { found.append("PRIVACY.md lacks the claim \"\(claim.sentence)\"") }
            if !flat.contains(claim.check) { found.append("PRIVACY.md does not name \(claim.check), the check behind \"\(claim.sentence)\"") }
        }
        return found
    }

    // MARK: - Each check fails on a planted break

    static let plantedCalls: [(String, Claim)] = [
        ("let task = URLSession.shared.dataTask(with: url)", .noNetwork),
        ("import Network\nlet monitor = NWPathMonitor()", .noNetwork),
        ("import MetricKit\nMXMetricManager.shared.add(self)", .noDataCollected),
        ("print(\"session ended\")", .noLog),
        ("let log = Logger(subsystem: \"com.focusbar.app\", category: \"timer\")\nlog.debug(\"tick\")", .noLog),
        ("NSLog(\"%@\", note)", .noLog),
        ("os_log(.info, \"started\")", .noLog),
    ]

    @Test("a planted network, analytics or logging call fails, naming the file, the call and the claim",
          arguments: plantedCalls)
    func plantedCallFails(_ planted: (String, Claim)) {
        let source = "import Foundation\n\nfunc planted() {\n    \(planted.0)\n}\n"
        let found = Self.violations(in: source, file: "App/FocusBar/Planted.swift")
        #expect(!found.isEmpty, "not caught: \(planted.0)")
        #expect(found.allSatisfy { $0.hasPrefix("App/FocusBar/Planted.swift: ") })
        #expect(found.contains { $0.contains(planted.1.sentence) }, "the claim is not named: \(found)")
    }

    @Test("comments, lock types and look-alike names do not trip the scan")
    func lookAlikesPass() {
        let source = """
            import os
            /// Never prints, never logs (no `print`, no `Logger`).
            // URLSession is not used here.
            /* NSLog would break the policy. */
            let lock = OSAllocatedUnfairLock(initialState: 0)
            func blueprint() {}
            let reprinted = 1
            """
        #expect(Self.violations(in: source, file: "x.swift") == [])
    }

    @Test("a package fetched from outside the repository fails, naming the manifest and the claim")
    func plantedRemotePackageFails() {
        let manifest = """
            dependencies: [
                .package(path: "../FocusCore"),
                .package(url: "https://example.invalid/some/library", from: "1.0.0"),
            ],
            """
        let found = Self.dependencyViolations(in: manifest, file: "Packages/FocusData/Package.swift")
        #expect(found.count == 1)
        #expect(found.first?.contains("Packages/FocusData/Package.swift") == true)
        #expect(found.first?.contains(Claim.noOutsideCode.sentence) == true)
        let project = "packages:\n  Remote:\n    url: https://example.invalid/remote\n    from: 1.0.0\n"
        #expect(Self.dependencyViolations(in: project, file: "project.yml").count == 1)
    }

    @Test("a policy that drops a claim or the check behind it fails")
    func policyMissingAClaimFails() throws {
        let policy = try String(contentsOf: Self.repoRoot.appendingPathComponent("PRIVACY.md"), encoding: .utf8)
        let withoutClaim = policy.replacingOccurrences(of: "FocusBar makes no network connection.", with: "")
        #expect(withoutClaim != policy)
        #expect(!Self.policyViolations(withoutClaim).isEmpty)
        let withoutCheck = policy.replacingOccurrences(of: "KeyPrivacyTests", with: "a test")
        #expect(withoutCheck != policy)
        #expect(!Self.policyViolations(withoutCheck).isEmpty)
    }
}
