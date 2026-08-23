import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T8/T14 — the popover's focus picker (review round 3, H8: AC-08's "the next focus is offered
/// the stored focus duration again" reached no production code — `FocusPickerView.quickPicks` was
/// a hardcoded `[15, 25, 45, 60]` unrelated to the stored rhythm, and the only guarding test called
/// `SessionController.start` directly, proving nothing about the picker itself).
@MainActor
@Suite("PopoverView — focus picker wiring (AC-08)")
struct PopoverViewTests {

    @Test("the popover's focus picker offers the stored focus duration, not a hardcoded quick-pick")
    func popoverPickerOffersStoredFocusDuration() {
        let controller = SessionController(clock: TestClock())
        let stored = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        )
        controller.applyCommittedSettings(stored, isLaunchSeed: true)

        let popover = PopoverView(controller: controller)

        #expect(popover.focusPicker.storedFocusDuration == .seconds(3000))
    }

    @Test("committing the stored-duration action starts a focus of exactly that length")
    func storedDurationActionStartsMatchingFocus() {
        let controller = SessionController(clock: TestClock())
        let stored = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        )
        controller.applyCommittedSettings(stored, isLaunchSeed: true)
        let popover = PopoverView(controller: controller)

        // Re-drives the exact call `FocusPickerView`'s primary button issues, since a SwiftUI
        // button tap cannot be simulated headlessly — proving the WIRING end to end: the value
        // `focusPicker` carries is the one that actually reaches `controller.start`.
        popover.focusPicker.onStart(popover.focusPicker.storedFocusDuration!, nil)

        #expect(controller.state == .focus(remaining: .seconds(3000)))
    }

    @Test("with no rhythm ever seeded, the stored-duration action is absent rather than showing a bogus value")
    func noSeedMeansNoStoredDurationAction() {
        let controller = SessionController(clock: TestClock())
        let popover = PopoverView(controller: controller)

        #expect(popover.focusPicker.storedFocusDuration == nil)
    }
}
