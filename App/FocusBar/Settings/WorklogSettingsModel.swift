import Foundation
import Observation

/// The seam behind the "Worklog" settings section (today-worklog T13, spec US-04): the
/// overtime-as-focus toggle. The same shape as `NotificationSoundSettingsModel` — a thin
/// `@Observable` layer holding the displayed value so the view never calls the coordinator
/// directly — except that it holds no store at all: both the read and the write go through the
/// coordinator.
@MainActor
@Observable
final class WorklogSettingsModel {
    private let coordinator: SessionPersistenceCoordinator

    /// `true` until `refresh()` — the value a store that never saved the preference reads as.
    /// Only meaningful once `isKnown`.
    private(set) var overtimeCountsAsFocus = true

    /// Whether `overtimeCountsAsFocus` is the stored value: a read or a save has succeeded. Until
    /// then the value above is a placeholder, and `WorklogSectionView` disables the toggle rather
    /// than show it as the Engineer's choice — a first read that fails would otherwise present a
    /// stored "off" as "on" (review round 2 of 2026-12-17). Every opening of the settings window
    /// reads again.
    private(set) var isKnown = false

    init(coordinator: SessionPersistenceCoordinator) {
        self.coordinator = coordinator
    }

    /// Called when the settings window opens. A preference that could not be read leaves the
    /// shown value alone: replacing it with the default would show a choice the Engineer did not
    /// make.
    func refresh() async {
        guard let stored = await coordinator.loadOvertimeCountsAsFocus() else { return }
        overtimeCountsAsFocus = stored
        isKnown = true
    }

    /// The local-data reset's re-seed (app-chrome-settings ADR-0004): the store now holds no
    /// preference row, which reads as the never-saved default, overtime counted (spec AC-14 of
    /// today-worklog). If even that read fails, the shown value stays — the same rule as
    /// `refresh()`, whose body this is.
    func resetToFirstLaunch() async {
        await refresh()
    }

    /// Assigns the displayed value only when the save succeeded — the rule
    /// `NotificationSoundSettingsModel.setSoundMuted` learned the hard way: showing the new value
    /// after a failed write tells the Engineer a choice is in effect that the next read will not
    /// find. The coordinator has already counted the failure and raised its notice. Nor when a
    /// local-data reset held the write and discarded it, which also answers success, after the
    /// reset's re-seed has shown the default (review 2026-12-19, finding 1).
    func setOvertimeCountsAsFocus(_ value: Bool) async {
        let generation = coordinator.localDataResetGeneration
        guard await coordinator.saveOvertimeCountsAsFocus(value),
              coordinator.localDataResetGeneration == generation else { return }
        overtimeCountsAsFocus = value
        isKnown = true
    }
}
