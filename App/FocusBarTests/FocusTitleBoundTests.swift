import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// spec §6 — "Focus-title length: ≤ 200 characters, enforced at input; never truncated at save".
/// The bound belongs at the input seam (FocusPickerModel), the same place FocusDurationValidator
/// guards the custom-minutes field. Before review 2026-08-05 nothing enforced it, and the store
/// compensated by treating a long title as a damaged row — silently losing the completed focus.
@MainActor
@Suite("Focus title — the 200-character input bound (spec §6)")
struct FocusTitleBoundTests {

    @Test("the model refuses to hold more than 200 characters")
    func titleIsCappedAtInput() {
        let model = FocusPickerModel(onStart: { _, _ in })
        model.title = String(repeating: "z", count: 250)
        #expect(model.title.count == FocusPickerModel.maxTitleLength)
        #expect(model.title.count == 200)
    }

    @Test("a title exactly at the bound is kept whole — the bound is inclusive")
    func exactBoundIsAccepted() {
        let model = FocusPickerModel(onStart: { _, _ in })
        let atBound = String(repeating: "q", count: 200)
        model.title = atBound
        #expect(model.title == atBound)
    }

    @Test("an ordinary title is untouched")
    func shortTitleUnchanged() {
        let model = FocusPickerModel(onStart: { _, _ in })
        model.title = "deep-work block"
        #expect(model.title == "deep-work block")
    }

    @Test("the committed title is trimmed, and empty means no title")
    func titleOrNilTrimsAndNils() {
        let model = FocusPickerModel(onStart: { _, _ in })
        model.title = "   "
        #expect(model.titleOrNil == nil)
        model.title = "  refactor the parser  "
        #expect(model.titleOrNil == "refactor the parser")
    }

    @Test("a capped title reaches the start callback already within the bound")
    func startReceivesBoundedTitle() {
        // The title `commit` itself hands over (R8-F3), not one this test reads back from the model.
        var seen: String??
        let model = FocusPickerModel { _, title in seen = title }
        model.title = String(repeating: "w", count: 400)
        model.customMinutes = "25"
        model.commit()

        #expect(seen??.count == 200)
    }
}
