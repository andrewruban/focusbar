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
    private(set) var overtimeCountsAsFocus = true

    init(coordinator: SessionPersistenceCoordinator) {
        self.coordinator = coordinator
    }

    /// Called when the settings window opens. A preference that could not be read leaves the
    /// shown value alone: replacing it with the default would show a choice the Engineer did not
    /// make.
    func refresh() async {
        guard let stored = await coordinator.loadOvertimeCountsAsFocus() else { return }
        overtimeCountsAsFocus = stored
    }

    /// Assigns the displayed value only when the save succeeded — the rule
    /// `NotificationSoundSettingsModel.setSoundMuted` learned the hard way: showing the new value
    /// after a failed write tells the Engineer a choice is in effect that the next read will not
    /// find. The coordinator has already counted the failure and raised its notice.
    func setOvertimeCountsAsFocus(_ value: Bool) async {
        if await coordinator.saveOvertimeCountsAsFocus(value) { overtimeCountsAsFocus = value }
    }
}
