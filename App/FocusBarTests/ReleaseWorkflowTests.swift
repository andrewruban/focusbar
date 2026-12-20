import Testing
import Foundation

/// T8 — release-packaging AC-02, AC-03, AC-05 (ADR-0005): the rules of the release workflow that live
/// in `.github/workflows/release.yml` itself, checked on every gate run so a change that loosens one
/// turns the gate red before it can reach a tag.
///
/// - Only a push of a version tag of three whole numbers starts it: no branch, pull-request,
///   pull-request-target, manual or scheduled trigger (AC-02, AC-03).
/// - Every `uses:` names a 40-hex commit, and every job that builds pins its toolchain through
///   `scripts/release/setup-toolchain.sh` first, so the shipped app is built with the toolchain the
///   gate job tested (AC-05).
/// - A credential-free job checks that the tagged commit is on the main line before anything builds,
///   and the job that runs `release.sh` needs it and runs in the `release` environment, the only
///   job that names a secret (AC-05).
/// - Secrets reach a step only through `env:`: no `${{ … }}` inside a `run:` line, and nothing turns
///   on command tracing, so no credential is echoed into the log (AC-05, NFR "credentials exposed").
/// - Checkout fetches the full history, which the build number (the commit count, ADR-0004) needs;
///   `lib.sh rel_build_number` refuses a shallow clone.
///
/// Each rule is shown failing on a planted break of the real file (`mutations`), so a rule that no
/// longer reads the file cannot pass by finding nothing.
///
/// NAMED RESIDUAL — R-TEXT: `Workflow` reads the indentation-structured subset this repository's
/// workflows use (block mappings, `- ` step items, `|` run blocks), not YAML in general. A workflow
/// rewritten in flow style (`on: [push]`, `{ … }` mappings) is reported as a trigger violation
/// rather than parsed. The repository settings these rules rely on — the environment, its reviewer
/// and tag pattern, the tag rule — cannot be read from the source; the runbook lists them.
@Suite("Release workflow: tag-only, pinned, gated, credentials only in the release environment")
struct ReleaseWorkflowTests {

    static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // App/FocusBarTests
        .deletingLastPathComponent()   // App
        .deletingLastPathComponent()   // repository root

    static func read(_ path: String) throws -> String {
        try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8)
    }

    static let releasePath = ".github/workflows/release.yml"
    static let toolchainPath = "scripts/release/setup-toolchain.sh"

    // MARK: - The real files pass

    @Test("release.yml passes every rule")
    func releaseWorkflowPassesEveryRule() throws {
        let workflow = Workflow(try Self.read(Self.releasePath))
        #expect(workflow.jobs.count == 2, "expected the gate and release jobs, found \(workflow.jobs.map(\.id))")
        let found = Rule.allCases.flatMap { $0.violations(workflow) }
        #expect(found == [], "\(found)")
    }

    @Test("setup-toolchain.sh names Xcode 26.6 by path and XcodeGen 2.49.1 with its SHA-256 sum")
    func toolchainScriptPinsBothTools() throws {
        let found = ToolchainPins.violations(try Self.read(Self.toolchainPath))
        #expect(found == [], "\(found)")
    }

    @Test("no release script or workflow turns on command tracing")
    func nothingTracesCommands() throws {
        var files = [Self.releasePath, ".github/workflows/ci.yml"]
        let scripts = Self.repoRoot.appendingPathComponent("scripts/release")
        files += try FileManager.default.contentsOfDirectory(atPath: scripts.path)
            .filter { $0.hasSuffix(".sh") }
            .map { "scripts/release/\($0)" }
        #expect(files.count > 8, "expected the release scripts, found \(files)")
        for file in files {
            let lines = Tracing.lines(in: try Self.read(file))
            #expect(lines == [], "\(file) turns on command tracing: \(lines)")
        }
    }

    @Test("the pull-request workflow fetches the full history the release suite's build number needs")
    func pullRequestWorkflowFetchesFullHistory() throws {
        let workflow = Workflow(try Self.read(".github/workflows/ci.yml"))
        let checkouts = workflow.jobs.flatMap(\.steps).filter { $0.uses?.hasPrefix("actions/checkout@") == true }
        #expect(!checkouts.isEmpty)
        let shallow = Rule.fullHistory.violations(workflow)
        #expect(shallow == [], "\(shallow)")
        let expressions = Rule.secretsInRunLines.violations(workflow)
        #expect(expressions == [], "\(expressions)")
        #expect(!workflow.text.contains("secrets."), "ci.yml runs on pull requests and must name no secret")
    }

    // MARK: - Each rule fails on a planted break

    struct Mutation: Sendable, CustomTestStringConvertible {
        let name: String
        let rule: Rule
        let old: String
        let new: String
        var fromEnd = false
        var testDescription: String { name }
    }

    static let checkoutPin = "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1"

    static let mutations: [Mutation] = [
        Mutation(name: "a branch trigger", rule: .trigger,
                 old: "  push:\n    tags:", new: "  push:\n    branches: [main]\n    tags:"),
        Mutation(name: "a pull-request trigger", rule: .trigger,
                 old: "\non:\n", new: "\non:\n  pull_request:\n"),
        Mutation(name: "a pull-request-target trigger", rule: .trigger,
                 old: "\non:\n", new: "\non:\n  pull_request_target:\n"),
        Mutation(name: "a manual trigger", rule: .trigger,
                 old: "\non:\n", new: "\non:\n  workflow_dispatch:\n"),
        Mutation(name: "a tag pattern wider than three whole numbers", rule: .trigger,
                 old: "'v[0-9]+.[0-9]+.[0-9]+'", new: "'v*'"),
        Mutation(name: "a uses: on a movable tag", rule: .pinnedActions,
                 old: checkoutPin, new: "actions/checkout@v7"),
        Mutation(name: "a uses: on a short commit", rule: .pinnedActions,
                 old: checkoutPin, new: "actions/checkout@3d3c42e", fromEnd: true),
        Mutation(name: "the gate job building without setup-toolchain.sh", rule: .pinnedToolchain,
                 old: "run: scripts/release/setup-toolchain.sh", new: "run: echo toolchain"),
        Mutation(name: "the release job building without setup-toolchain.sh", rule: .pinnedToolchain,
                 old: "run: scripts/release/setup-toolchain.sh", new: "run: echo toolchain", fromEnd: true),
        Mutation(name: "the release job without the release environment", rule: .releaseEnvironment,
                 old: "    environment: release\n", new: ""),
        Mutation(name: "a secret in the credential-free gate job", rule: .releaseEnvironment,
                 old: "run: make vet && make test",
                 new: "run: make vet && make test\n        env:\n          KEY: ${{ secrets.NOTARY_API_KEY_ID }}"),
        Mutation(name: "a secret in a run: line", rule: .secretsInRunLines,
                 old: "run: scripts/release/ci-keychain.sh setup",
                 new: "run: KEYCHAIN_PASSWORD=${{ secrets.KEYCHAIN_PASSWORD }} scripts/release/ci-keychain.sh setup"),
        Mutation(name: "an expression in a run: block", rule: .secretsInRunLines,
                 old: "run: scripts/release/release.sh \"$GITHUB_REF_NAME\"",
                 new: "run: |\n          scripts/release/release.sh \"${{ github.ref_name }}\""),
        Mutation(name: "set -x in a run: block", rule: .tracing,
                 old: "run: scripts/release/release.sh \"$GITHUB_REF_NAME\"",
                 new: "run: |\n          set -x\n          scripts/release/release.sh \"$GITHUB_REF_NAME\""),
        Mutation(name: "a missing main-line check", rule: .mainLine,
                 old: "merge-base --is-ancestor", new: "rev-parse"),
        Mutation(name: "the release job not waiting for the gate", rule: .mainLine,
                 old: "    needs: gate\n", new: ""),
        Mutation(name: "the gate's checkout without full history", rule: .fullHistory,
                 old: "fetch-depth: 0", new: "fetch-depth: 1"),
        Mutation(name: "the release job's checkout without full history", rule: .fullHistory,
                 old: "        with:\n          fetch-depth: 0\n", new: "", fromEnd: true),
        Mutation(name: "write permission for the whole workflow", rule: .permissions,
                 old: "permissions:\n  contents: read", new: "permissions:\n  contents: write"),
    ]

    @Test("each rule fails on its planted break of release.yml", arguments: mutations)
    func ruleFailsOnPlantedBreak(_ mutation: Mutation) throws {
        let text = try Self.read(Self.releasePath)
        let broken = try #require(
            replacingOne(mutation.old, with: mutation.new, in: text, fromEnd: mutation.fromEnd),
            "the planted break no longer matches release.yml: \(mutation.old)")
        #expect(mutation.rule.violations(Workflow(text)) == [], "the rule fails on the real file")
        #expect(!mutation.rule.violations(Workflow(broken)).isEmpty, "\(mutation.rule) passed \(mutation.name)")
    }

    static let toolchainMutations: [(String, String)] = [
        ("/Applications/Xcode_26.6.app", "/Applications/Xcode.app"),
        ("85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b",
         "0000000000000000000000000000000000000000000000000000000000000000"),
        ("XCODEGEN_VERSION=2.49.1", "XCODEGEN_VERSION=latest"),
        ("shasum -a 256 -c", "true"),
    ]

    @Test("the toolchain check fails when a pin is loosened", arguments: toolchainMutations)
    func toolchainCheckFailsOnLoosenedPin(_ change: (String, String)) throws {
        let text = try Self.read(Self.toolchainPath)
        let broken = try #require(replacingOne(change.0, with: change.1, in: text, fromEnd: false),
                                  "setup-toolchain.sh no longer contains \(change.0)")
        #expect(!ToolchainPins.violations(broken).isEmpty, "a loosened pin passed: \(change.0)")
    }
}

/// `text` with one occurrence of `old` — the first, or the last when `fromEnd` — replaced; nil when
/// `old` does not occur, so a planted break that stopped matching fails instead of passing.
func replacingOne(_ old: String, with new: String, in text: String, fromEnd: Bool) -> String? {
    guard let range = text.range(of: old, options: fromEnd ? .backwards : []) else { return nil }
    return text.replacingCharacters(in: range, with: new)
}

// MARK: - Reading a workflow

/// A line-level reading of a GitHub Actions workflow in the indentation-structured subset this
/// repository writes: top-level keys at column 0, jobs at 2 spaces, a job's keys at 4, its steps as
/// `- ` items at 6, a step's keys at 8. Comment lines and blank lines are ignored.
struct Workflow {
    struct Step {
        let index: Int
        let text: String
        let keys: [Block]
        var name: String { keys.first { $0.key == "name" }?.value ?? "step \(index + 1)" }
        var uses: String? {
            keys.first { $0.key == "uses" }.map { $0.value.components(separatedBy: "#")[0]
                .trimmingCharacters(in: .whitespaces) }
        }
        /// The shell text of `run:` — the inline value, or the lines of a `|` / `>` block.
        var run: String {
            guard let block = keys.first(where: { $0.key == "run" }) else { return "" }
            return ["|", ">", "|-", ">-"].contains(block.value) ? block.body.joined(separator: "\n") : block.value
        }
    }

    struct Job {
        let id: String
        let keys: [Block]
        let steps: [Step]
        func value(_ key: String) -> String? { keys.first { $0.key == key }?.value }
        func body(_ key: String) -> [String] { keys.first { $0.key == key }?.body ?? [] }
        var text: String { keys.map { ([$0.header] + $0.body).joined(separator: "\n") }.joined(separator: "\n") }
        /// The index of the first step whose `run:` contains any of `needles`.
        func firstStep(running needles: [String]) -> Int? {
            steps.first { step in needles.contains { step.run.contains($0) } }?.index
        }
    }

    /// One `key: value` line at a given indentation, with the more-indented lines under it.
    struct Block {
        let header: String
        let body: [String]
        var key: String { String(header.trimmingCharacters(in: .whitespaces).split(separator: ":", maxSplits: 1).first ?? "") }
        var value: String {
            let parts = header.split(separator: ":", maxSplits: 1)
            return parts.count == 2 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        }
    }

    let text: String
    let topLevel: [Block]
    let jobs: [Job]

    init(_ text: String) {
        self.text = text
        let lines = text.components(separatedBy: "\n")
        topLevel = Self.blocks(lines, indent: 0)
        let jobBlocks = Self.blocks(topLevel.first { $0.key == "jobs" }?.body ?? [], indent: 2)
        jobs = jobBlocks.map { job in
            let keys = Self.blocks(job.body, indent: 4)
            let stepLines = keys.first { $0.key == "steps" }?.body ?? []
            return Job(id: job.key, keys: keys, steps: Self.steps(stepLines))
        }
    }

    func top(_ key: String) -> Block? { topLevel.first { $0.key == key } }

    /// Splits `lines` into blocks headed by a line indented exactly `indent` spaces.
    static func blocks(_ lines: [String], indent: Int) -> [Block] {
        var result: [Block] = []
        var header: String?
        var body: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                if header != nil { body.append(line) }
                continue
            }
            let leading = line.prefix { $0 == " " }.count
            if leading == indent {
                if let header { result.append(Block(header: header, body: body)) }
                header = line
                body = []
            } else if leading > indent, header != nil {
                body.append(line)
            }
        }
        if let header { result.append(Block(header: header, body: body)) }
        return result
    }

    /// The `- ` items of a `steps:` list (at 6 spaces), each read as blocks at 8 spaces.
    static func steps(_ lines: [String]) -> [Step] {
        var items: [[String]] = []
        for line in lines {
            if line.hasPrefix("      - ") {
                items.append(["        " + line.dropFirst(8)])
            } else if !items.isEmpty {
                items[items.count - 1].append(line)
            }
        }
        return items.enumerated().map { index, item in
            Step(index: index, text: item.joined(separator: "\n"), keys: blocks(item, indent: 8))
        }
    }
}

// MARK: - The rules

/// The workflow-file rules of ADR-0005. Each returns one line per violation, naming the job or step.
enum Rule: String, CaseIterable, Sendable {
    case trigger, pinnedActions, pinnedToolchain, releaseEnvironment, secretsInRunLines, tracing,
         mainLine, fullHistory, permissions

    static let tagPattern = "'v[0-9]+.[0-9]+.[0-9]+'"
    /// What makes a step a build: anything after it compiles, signs or tests the app.
    static let buildCommands = ["make ", "xcodebuild", "xcodegen", "scripts/release/release.sh",
                                "build-app.sh", "test-build"]

    func violations(_ workflow: Workflow) -> [String] {
        switch self {
        case .trigger: return Self.triggerViolations(workflow)
        case .pinnedActions:
            return workflow.jobs.flatMap { job in
                job.steps.compactMap { step in
                    guard let uses = step.uses else { return nil }
                    return uses.wholeMatch(of: /[A-Za-z0-9_.-]+\/[A-Za-z0-9_.\/-]+@[0-9a-f]{40}/) == nil
                        ? "\(job.id) / \(step.name): \(uses) is not pinned to a 40-hex commit" : nil
                }
            }
        case .pinnedToolchain:
            return workflow.jobs.compactMap { job in
                guard let build = job.firstStep(running: Self.buildCommands) else { return nil }
                let toolchain = job.firstStep(running: ["scripts/release/setup-toolchain.sh"])
                guard let toolchain, toolchain < build else {
                    return "\(job.id) builds (\(job.steps[build].name)) before scripts/release/setup-toolchain.sh"
                }
                return nil
            }
        case .releaseEnvironment:
            var found: [String] = []
            for job in workflow.jobs {
                let isReleaseJob = job.firstStep(running: ["scripts/release/release.sh"]) != nil
                let inEnvironment = job.value("environment") == "release"
                    || job.body("environment").contains { $0.trimmingCharacters(in: .whitespaces) == "name: release" }
                if isReleaseJob, !inEnvironment {
                    found.append("\(job.id) runs release.sh outside the release environment")
                }
                if job.text.contains("secrets."), !inEnvironment {
                    found.append("\(job.id) names a secret outside the release environment")
                }
            }
            if workflow.top("env")?.body.joined().contains("secrets.") == true {
                found.append("a workflow-level env names a secret")
            }
            return found
        case .secretsInRunLines:
            return workflow.jobs.flatMap { job in
                job.steps.filter { $0.run.contains("${{") }
                    .map { "\(job.id) / \($0.name): an expression inside run:, not through env:" }
            }
        case .tracing:
            return Tracing.lines(in: workflow.text)
        case .mainLine:
            var found: [String] = []
            let gates = workflow.jobs.filter { job in
                guard let check = job.steps.first(where: {
                    $0.run.contains("merge-base --is-ancestor") && $0.run.contains("origin/main")
                })?.index else { return false }
                let build = job.firstStep(running: Self.buildCommands) ?? Int.max
                return check < build && job.value("environment") == nil
            }
            if gates.isEmpty { found.append("no credential-free job checks the tag is on the main line before building") }
            for job in workflow.jobs where job.firstStep(running: ["scripts/release/release.sh"]) != nil {
                let needs = (job.value("needs") ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                if !gates.contains(where: { $0.id == needs }) {
                    found.append("\(job.id) does not need the main-line check job")
                }
            }
            return found
        case .fullHistory:
            return workflow.jobs.flatMap { job in
                job.steps.filter { $0.uses?.hasPrefix("actions/checkout@") == true }
                    .filter { step in !step.text.components(separatedBy: "\n").contains {
                        $0.trimmingCharacters(in: .whitespaces) == "fetch-depth: 0" } }
                    .map { "\(job.id) / \($0.name): checkout without fetch-depth: 0" }
            }
        case .permissions:
            var found: [String] = []
            let top = workflow.top("permissions")
            let granted = top?.body.map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            if granted != ["contents: read"] {
                found.append("the workflow's permissions are not exactly contents: read")
            }
            for job in workflow.jobs where job.body("permissions").joined().contains("write") {
                if job.firstStep(running: ["scripts/release/release.sh"]) == nil {
                    found.append("\(job.id) gets write permission without being the release job")
                }
            }
            return found
        }
    }

    static func triggerViolations(_ workflow: Workflow) -> [String] {
        guard let on = workflow.top("on") else { return ["no on: block"] }
        guard on.value.isEmpty else { return ["on: \(on.value) — the trigger must be a block naming only a tag push"] }
        var found: [String] = []
        let events = Workflow.blocks(on.body, indent: 2)
        for event in events where event.key != "push" {
            found.append("trigger \(event.key) is not a version-tag push")
        }
        guard let push = events.first(where: { $0.key == "push" }) else { return found + ["no push trigger"] }
        let filters = Workflow.blocks(push.body, indent: 4)
        for filter in filters where filter.key != "tags" {
            found.append("push filter \(filter.key) — only tags may start a release")
        }
        let tags = filters.first { $0.key == "tags" }
        let patterns = tags.map { tags in
            tags.value.isEmpty
                ? tags.body.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("- ") }
                    .map { String($0.dropFirst(2)) }
                : [String(tags.value.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")))]
        } ?? []
        if patterns != [tagPattern] {
            found.append("tag patterns \(patterns) — expected exactly \(tagPattern)")
        }
        return found
    }
}

/// Lines that turn on shell command tracing, which would echo a credential into the log.
enum Tracing {
    static func lines(in text: String) -> [String] {
        text.components(separatedBy: "\n").filter { line in
            let code = line.trimmingCharacters(in: .whitespaces)
            guard !code.hasPrefix("#") else { return false }
            return code.contains(/\bset\s+-[A-Za-z]*x/) || code.contains("xtrace") || code.contains("bash -x")
        }
    }
}

/// The pins `setup-toolchain.sh` must carry (ADR-0005; sad.md §4 decision 5).
enum ToolchainPins {
    static let xcodePath = "/Applications/Xcode_26.6.app"
    static let xcodegenVersion = "XCODEGEN_VERSION=2.49.1"
    static let xcodegenSHA256 = "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b"

    static func violations(_ script: String) -> [String] {
        var found: [String] = []
        if !script.contains(xcodePath) { found.append("Xcode is not selected by the path \(xcodePath)") }
        if !script.contains("DEVELOPER_DIR") { found.append("Xcode is not selected through DEVELOPER_DIR") }
        if !script.contains(xcodegenVersion) { found.append("XcodeGen is not pinned: \(xcodegenVersion)") }
        if !script.contains(xcodegenSHA256) { found.append("XcodeGen's download is not pinned to its SHA-256 sum") }
        if !script.contains("shasum -a 256 -c") { found.append("the XcodeGen download is not checked against its sum") }
        if script.contains("brew install") { found.append("a package-manager formula resolves to whatever is current") }
        return found
    }
}
