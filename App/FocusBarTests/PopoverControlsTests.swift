import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T8 — the popover controls render exactly the state-valid action set (AC-04), let a focus start
/// (AC-01), and expose the overtime / awaitingNext actions so the loop is traversable (AC-07). The
/// render model `orderedActions(for:)` is the testable seam — the view renders exactly this list.
@MainActor
@Suite struct PopoverControlsTests {

    @Test("controls render exactly the AC-04 action set per state, in stable display order")
    func controlsPerState() {
        #expect(ControlsView.orderedActions(for: .idle) == [.start])
        #expect(ControlsView.orderedActions(for: .focus(remaining: .seconds(60))) == [.pause, .endEarly, .stop])
        #expect(ControlsView.orderedActions(for: .overtime(elapsed: .seconds(1))) == [.finishOvertime, .convertToBreak, .stop])
        #expect(ControlsView.orderedActions(for: .breakRunning(.shortBreak, remaining: .seconds(60))) == [.pause, .stop])
        #expect(ControlsView.orderedActions(for: .paused(Paused(segment: .focus, remaining: .seconds(60)))) == [.resume, .stop])
        #expect(ControlsView.orderedActions(for: .awaitingNext(next: .focus)) == [.startNext, .stop])
    }

    @Test("no invalid-for-state action is ever included (a running break offers only pause + stop)")
    func noInvalidAction() {
        let actions = Set(ControlsView.orderedActions(for: .breakRunning(.longBreak, remaining: .seconds(10))))
        #expect(actions.isDisjoint(with: [.start, .resume, .startNext, .endEarly, .finishOvertime, .convertToBreak]))
    }

    @Test("starting from idle with a valid duration transitions the controls to a running focus (AC-01)")
    func startTransitions() {
        let controller = SessionController(clock: TestClock())
        #expect(ControlsView.orderedActions(for: controller.state) == [.start])

        controller.start(focusDuration: .seconds(1500), title: nil)

        #expect(ControlsView.orderedActions(for: controller.state) == [.pause, .endEarly, .stop])
    }

    @Test("overtime exposes finish + convert; awaitingNext exposes start-next — loop is traversable (AC-07)")
    func loopActionsAvailable() {
        #expect(ControlsView.orderedActions(for: .overtime(elapsed: .seconds(3))).contains(.finishOvertime))
        #expect(ControlsView.orderedActions(for: .overtime(elapsed: .seconds(3))).contains(.convertToBreak))
        #expect(ControlsView.orderedActions(for: .awaitingNext(next: .shortBreak)).contains(.startNext))
    }
}
