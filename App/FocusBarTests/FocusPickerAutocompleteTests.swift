import Testing
import Foundation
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

/// T9 (AC-01/AC-02/AC-03/AC-04): recent-task autocomplete on `FocusPickerModel`.
@MainActor
@Suite struct FocusPickerAutocompleteTests {

    @Test("an empty (untouched) title field offers no suggestions")
    func emptyFieldOffersNothing() async {
        let model = FocusPickerModel()
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames(["deep work", "review PRs"])
        await model.loadRecentTaskNames(from: store)

        model.title = ""
        #expect(model.suggestions.isEmpty)
    }

    @Test("typing one character offers case-insensitive prefix matches, most-recent-first")
    func onePlusCharactersOffersPrefixMatchesMostRecentFirst() async {
        let model = FocusPickerModel()
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames(["Deep Work", "Design Review", "dashboard cleanup", "deploy"])
        await model.loadRecentTaskNames(from: store)

        model.title = "de"
        #expect(model.suggestions == ["Deep Work", "Design Review", "deploy"])
    }

    @Test("at most 5 suggestions are offered even when more match")
    func atMost5Suggestions() async {
        let model = FocusPickerModel()
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames((1...7).map { "task-\($0)" })
        await model.loadRecentTaskNames(from: store)

        model.title = "task"
        #expect(model.suggestions.count == 5)
        #expect(model.suggestions == ["task-1", "task-2", "task-3", "task-4", "task-5"])
    }

    @Test("selecting a suggestion fills the field with that exact name")
    func selectingASuggestionFillsTheField() async {
        let model = FocusPickerModel()
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames(["Deep Work"])
        await model.loadRecentTaskNames(from: store)

        model.title = "de"
        model.selectSuggestion("Deep Work")

        #expect(model.title == "Deep Work")
    }

    @Test("a title exceeding 200 characters is still capped, unregressed by autocomplete (AC-01/AC-02)")
    func titleStillCappedAt200() async {
        let model = FocusPickerModel()
        model.title = String(repeating: "x", count: 250)
        #expect(model.title.count == FocusPickerModel.maxTitleLength)
    }

    @Test("starting a focus with no title typed remains fully optional, unregressed by autocomplete (AC-01)")
    func startingWithNoTitleStillOptional() {
        let model = FocusPickerModel()
        #expect(model.titleOrNil == nil)
    }

    @Test("suggestion filtering meets the ≤ 50 ms budget at a full 20-entry history (p95, 100 iterations, review F13)")
    func suggestionsLatencyAtFullHistory() async {
        let model = FocusPickerModel()
        let store = FakeAutocompleteEnrichmentStoring()
        await store.setStubbedNames((1...20).map { "task-\($0)" })
        await model.loadRecentTaskNames(from: store)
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
        print("FocusPickerModel.suggestions: p50=\(samples[samples.count / 2])ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50, "spec §6 budgets ≤ 50 ms from keystroke to offered list; measured p95 \(p95) ms")
    }
}

private extension FakeAutocompleteEnrichmentStoring {
    func setStubbedNames(_ names: [String]) { stubbedNames = names }
}
