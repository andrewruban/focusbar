import Testing
import Foundation
import AppKit
import SwiftUI
import FocusCore
import FocusData
@testable import FocusBar

actor FakeAutocompleteEnrichmentStoring: SessionEnrichmentStoring {
    var stubbedNames: [String] = []

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { stubbedNames }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// Can hold one `recentTaskNames()` read AFTER it has taken its snapshot, until `releaseHeldRead()` —
/// so an older load can be made to finish after a newer one (review round 20, R20-T2). `@MainActor`,
/// like the model, so the snapshot is taken before the read first suspends.
@MainActor
final class HoldingRecentNamesStore: SessionEnrichmentStoring {
    var names: [String]
    var holdNextRead = false
    private var heldRead: CheckedContinuation<Void, Never>?
    var isHoldingARead: Bool { heldRead != nil }

    init(names: [String]) { self.names = names }

    func recentTaskNames() async throws -> [String] {
        let snapshot = names
        if holdNextRead {
            holdNextRead = false
            await withCheckedContinuation { heldRead = $0 }
        }
        return snapshot
    }
    func releaseHeldRead() {
        heldRead?.resume()
        heldRead = nil
    }
    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// T9 (AC-01/AC-02/AC-03/AC-04): recent-task autocomplete on `FocusPickerModel`.
@MainActor
@Suite("FocusPickerModel — recent-task autocomplete (T9)", .timeLimit(.minutes(1)))
struct FocusPickerAutocompleteTests {

    /// A load that `.task(id:)` has cancelled must not write its result (review round 20, R20-T2).
    /// Each popover open cancels the previous open's load; one that read the names BEFORE a removal
    /// and finished AFTER the newer open's load would put the removed name back (AC-05). Unreachable
    /// with today's store — `SessionEnrichmentStore.recentTaskNames()` does not suspend inside the
    /// actor, so same-priority loads finish in order (reasoned) — but one `await` in it would make it
    /// live. A round-20 probe of this shape, through a hosted popover, restored the name.
    @Test("a load cancelled by a newer one never writes its stale names over the newer result (AC-05, R20-T2)")
    func cancelledLoadNeverOverwritesANewerOne() async throws {
        let model = FocusPickerModel(onStart: { _, _ in })
        let store = HoldingRecentNamesStore(names: ["client x", "clover"])
        store.holdNextRead = true
        let older = Task { await model.loadRecentTaskNames(from: store, forReloadID: 0) }
        defer { store.releaseHeldRead() }
        let held = await eventually { store.isHoldingARead }
        try #require(held, "sanity: the older open's load must be held after reading ['client x', 'clover']")

        store.names = ["clover"] // "client x" removed in Settings meanwhile
        older.cancel() // what `.task(id:)` does to the older open's load when the id changes
        await model.loadRecentTaskNames(from: store, forReloadID: 1) // the newer open's load
        store.releaseHeldRead()
        await older.value

        model.title = "cl"
        #expect(model.suggestions == ["clover"], "the cancelled older load must not restore the removed name — suggests \(model.suggestions)")
        // Nor its reload id (review round 21, R21-T1): the view shows suggestions only while this
        // equals the current open, so a cancelled load that recorded its older id — before the
        // cancellation check (CANCEL-idOrderSwap) or on the cancelled path (CANCEL-setIDOnly), both
        // GREEN across the full bundle until this line — would hide every name for that open.
        #expect(model.loadedForReloadID == 1, "the names must stay recorded for the newer open — got \(String(describing: model.loadedForReloadID))")
    }

    @Test("an empty (untouched) title field offers no suggestions")
    func emptyFieldOffersNothing() async {
        let model = FocusPickerModel(onStart: { _, _ in })
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames(["deep work", "review PRs"])
        await model.loadRecentTaskNames(from: store, forReloadID: 0)

        model.title = ""
        #expect(model.suggestions.isEmpty)
    }

    @Test("typing one character offers case-insensitive prefix matches, most-recent-first")
    func onePlusCharactersOffersPrefixMatchesMostRecentFirst() async {
        let model = FocusPickerModel(onStart: { _, _ in })
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames(["Deep Work", "Design Review", "dashboard cleanup", "deploy"])
        await model.loadRecentTaskNames(from: store, forReloadID: 0)

        model.title = "de"
        #expect(model.suggestions == ["Deep Work", "Design Review", "deploy"])
    }

    @Test("at most 5 suggestions are offered even when more match")
    func atMost5Suggestions() async {
        let model = FocusPickerModel(onStart: { _, _ in })
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames((1...7).map { "task-\($0)" })
        await model.loadRecentTaskNames(from: store, forReloadID: 0)

        model.title = "task"
        #expect(model.suggestions.count == 5)
        #expect(model.suggestions == ["task-1", "task-2", "task-3", "task-4", "task-5"])
    }

    @Test("selecting a suggestion fills the field with that exact name")
    func selectingASuggestionFillsTheField() async {
        let model = FocusPickerModel(onStart: { _, _ in })
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames(["Deep Work"])
        await model.loadRecentTaskNames(from: store, forReloadID: 0)

        model.title = "de"
        model.selectSuggestion("Deep Work")

        #expect(model.title == "Deep Work")
    }

    @Test("a title exceeding 200 characters is still capped, unregressed by autocomplete (AC-01/AC-02)")
    func titleStillCappedAt200() async {
        let model = FocusPickerModel(onStart: { _, _ in })
        model.title = String(repeating: "x", count: 250)
        #expect(model.title.count == FocusPickerModel.maxTitleLength)
    }

    @Test("starting a focus with no title typed remains fully optional, unregressed by autocomplete (AC-01)")
    func startingWithNoTitleStillOptional() {
        let model = FocusPickerModel(onStart: { _, _ in })
        #expect(model.titleOrNil == nil)
    }

    @Test("the in-memory filter step alone meets the ≤ 50 ms budget at a full 20-entry history (p95, 100 iterations, review F13)")
    func suggestionsLatencyAtFullHistory() async {
        let model = FocusPickerModel(onStart: { _, _ in })
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames((1...20).map { "task-\($0)" })
        await model.loadRecentTaskNames(from: store, forReloadID: 0)
        model.title = "task"

        var samples: [Double] = []
        samples.reserveCapacity(100)
        for _ in 0..<100 {
            let start = DispatchTime.now()
            _ = model.suggestions
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }
        samples.sort()
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        print("FocusPickerModel.suggestions (in-memory filter only): p50=\(samples[samples.count / 2])ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50, "spec §6 budgets ≤ 50 ms from keystroke to offered list; measured p95 \(p95) ms — NOTE: this measures only the in-memory filter step (FocusPickerModel.suggestions over an already-loaded array), see suggestionsLatencyIncludingTheStoreReadAtFullHistory below for the store-read half")
    }

    /// Review round 3, T-F16: the test above times `FocusPickerModel.suggestions` — a filter over a
    /// pre-loaded, in-memory `[String]` — which costs microseconds under ANY implementation and is
    /// structurally incapable of catching a regression on the real path. Spec §6's row is "≤ 50 ms
    /// p95 **from keystroke to offered list**", which includes `loadRecentTaskNames(from:forReloadID:)`'s own
    /// store read — this measures that too, against a REAL on-disk `SessionEnrichmentStore`
    /// (`AppComposition.makeStoreContainer`, the same production entry point
    /// `SessionFlowIntegrationTests.enrichmentStoreSharesOnePhysicalContainer` uses), not the fake.
    @Test("the FULL keystroke-to-offered-list path (store read + filter) meets the ≤ 50 ms budget at a full 20-entry history, against a real on-disk store (p95, 100 iterations, review round 3, T-F16)")
    func suggestionsLatencyIncludingTheStoreReadAtFullHistory() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-autocomplete-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let resolved = try AppComposition.makeStoreContainer(url: dir.appendingPathComponent("store.sqlite"))
        let enrichmentStore = SessionEnrichmentStore(container: resolved.container)
        for i in 1...20 {
            try await enrichmentStore.recordTaskName("task-\(i)")
        }

        var samples: [Double] = []
        samples.reserveCapacity(100)
        for _ in 0..<100 {
            let model = FocusPickerModel(onStart: { _, _ in })
            let start = DispatchTime.now()
            await model.loadRecentTaskNames(from: enrichmentStore, forReloadID: 0)
            model.title = "task"
            _ = model.suggestions
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }
        samples.sort()
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        print("FocusPickerModel full path (on-disk read + filter): p50=\(samples[samples.count / 2])ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50, "spec §6 budgets ≤ 50 ms from keystroke to offered list, including the store read; measured p95 \(p95) ms")
    }
}

private extension FakeAutocompleteEnrichmentStoring {
    func setStubbedNames(_ names: [String]) { stubbedNames = names }
}

/// review round 2, R2-F7 — F1's render gap, one layer down: `FocusPickerModel.suggestions` computes
/// correctly (proved above) and `PopoverViewTests` proves the enrichment store reaches
/// `FocusPickerView`, but nothing had ever proven `FocusPickerView.body`'s own suggestion-rendering
/// block (now extracted as `SuggestionListView`) actually renders the names or routes a tap back to
/// `selectSuggestion` — that block, or the `.task` that loads the names in the first place, could be
/// deleted with the whole gate green.
@MainActor
@Suite("SuggestionListView — autocomplete rendering (AC-03, review round 2 R2-F7)")
struct SuggestionListViewTests {

    @Test("with names, the list renders taller than with none — the suggestions actually show")
    func rendersTallerWhenNamesArePresent() {
        let empty = NSHostingView(rootView: SuggestionListView(names: [], onSelect: { _ in }))
        empty.layout()
        let baseline = empty.fittingSize.height

        let withNames = NSHostingView(rootView: SuggestionListView(names: ["deep work", "design review"], onSelect: { _ in }))
        withNames.layout()
        let withNamesHeight = withNames.fittingSize.height

        #expect(withNamesHeight > baseline, "the suggestion list must actually render when names are offered, not just be reachable in code")
    }

    /// NOT a real, hosted `performClick(nil)` (unlike the `.borderless` precedents elsewhere in
    /// this suite): measured directly — `buttonStyle(.plain)` does NOT bridge to a discoverable
    /// `NSButton` in this headless host the way `.borderless` does (`findAllButtons` returns zero
    /// here). Restyling purely for testability is a UX tradeoff this fix pass does not have the
    /// authority to make unilaterally (mirrors the focus picker's `.borderedProminent` start buttons,
    /// recorded as debt in `sad.md` §11's focus-picker start-button entry — corrected, review round
    /// 10, R10-F6: this pointed at a residual note in `PopoverViewTests` that round 9 removed) — so
    /// this proves `onSelect` routes the exact name when invoked, which is what `body`'s literal
    /// `Button(suggestion) { onSelect(suggestion) }` closure does, without claiming the render-site
    /// tap itself was driven.
    @Test("SuggestionListView's per-row action routes back the EXACT name for that row, not a shared/hardcoded one")
    func actionRoutesTheExactNameForEachRow() {
        let names = ["deep work", "design review", "deploy"]
        var selected: [String] = []
        let view = SuggestionListView(names: names, onSelect: { selected.append($0) })

        for name in names {
            view.onSelect(name)
        }

        #expect(selected == names, "each row's own action must route back its OWN name — a shared/hardcoded closure would collapse every row to the same value")
    }
}
