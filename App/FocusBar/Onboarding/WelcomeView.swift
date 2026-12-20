import SwiftUI
import FocusCore

/// The welcome's width and its sizing rule, shared by the view's tests and
/// `WelcomeWindowController`. A window gives hosted SwiftUI content the smallest size it accepts,
/// and a `Text` accepts almost none, so the page is pinned to a width and sized to its own height —
/// the rule `SettingsWindowController.sized` learned from the real app.
enum WelcomeWindowLayout {
    static let contentWidth: CGFloat = 440

    static func sized(_ content: AnyView) -> AnyView {
        AnyView(
            content
                .frame(width: contentWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        )
    }
}

/// The welcome's one page (first-run-onboarding spec AC-01): where FocusBar lives and how to reach
/// it, the preset, the Dock icon, open at login, the global shortcuts, the notifications row, and
/// Start / Skip. Every action goes through `WelcomeModel`, where it is tested — a hosted control is
/// not something a test can click on this host (`HostedToggleBridging`).
///
/// The switches reuse the settings window's own labels, so a control reads the same in both places.
struct WelcomeView: View {
    @Bindable var model: WelcomeModel

    static let title = "Welcome to FocusBar"
    static let whereText =
        "FocusBar lives in the menu bar at the top of your screen: look for the timer icon near the clock. "
            + "Click it to start a focus."
    static let ifHiddenText =
        "If you cannot see it — a crowded menu bar can hide it behind the camera notch — turn on the Dock icon "
            + "below, use the global shortcuts, or open FocusBar again from Finder, Launchpad or Spotlight, "
            + "which brings its window to the front."
    static let presetPickerLabel = "Rhythm"
    static let nextSegmentText = "A session is in progress: a new rhythm applies from the next segment."
    static let notificationsHeading = "Notifications"
    static let notificationsExplanation = "FocusBar tells you when a focus or a break ends."
    static let allowNotificationsLabel = "Allow Notifications…"
    static let startLabel = "Start"
    static let skipLabel = "Skip"

    /// The settings window's preset order.
    static let presetOrder: [RhythmPreset] = RhythmPreset.allCases

    /// "25 min focus, 5 min break".
    static func presetDetail(_ preset: RhythmPreset) -> String {
        "\(minutes(preset.focusDuration)) min focus, \(minutes(preset.shortBreakDuration)) min break"
    }

    static func notificationText(for state: NotificationPermissionState) -> String {
        switch state {
        case .notAsked: return "macOS has not asked yet."
        case .allowed: return "Notifications are on."
        case .denied: return "Notifications are off. Turn them on in System Settings › Notifications › FocusBar."
        }
    }

    /// Approval needed, named as the settings window names it (spec AC-01; app-chrome-settings AC-03).
    static func loginDetail(for model: WelcomeModel) -> String? {
        model.openingLoginState == .approvalNeeded ? AppChromeSectionView.approvalNeededText : nil
    }

    /// Every control's label, in reading order — each distinct, so VoiceOver announces each by what
    /// it does (spec §6, "Keyboard and VoiceOver").
    static let controlLabels: [String] = [
        presetPickerLabel, AppChromeSectionView.dockIconLabel, AppChromeSectionView.openAtLoginLabel,
        GlobalShortcutsSettingsModel.switchLabel, allowNotificationsLabel, skipLabel, startLabel,
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Self.title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(Self.whereText)
                .fixedSize(horizontal: false, vertical: true)
            Text(Self.ifHiddenText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Picker(Self.presetPickerLabel, selection: $model.choices.preset) {
                ForEach(Self.presetOrder, id: \.self) { preset in
                    Text("\(preset.displayName) — \(Self.presetDetail(preset))")
                        .tag(Optional(preset))
                }
            }
            .pickerStyle(.radioGroup)
            if model.showsNextSegmentLine {
                Text(Self.nextSegmentText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(AppChromeSectionView.dockIconLabel, isOn: $model.choices.showsDockIcon)

            VStack(alignment: .leading, spacing: 2) {
                Toggle(AppChromeSectionView.openAtLoginLabel, isOn: $model.choices.opensAtLogin)
                if let detail = Self.loginDetail(for: model) {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Toggle(GlobalShortcutsSettingsModel.switchLabel, isOn: $model.choices.usesGlobalShortcuts)
                ForEach(model.shortcutRows) { row in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(row.action)
                            Spacer()
                            Text(row.combination)
                                .monospaced()
                                .foregroundStyle(model.choices.usesGlobalShortcuts ? .primary : .secondary)
                        }
                        if let status = row.status {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout)
                    .padding(.leading, 20)
                    .accessibilityElement(children: .combine)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(Self.notificationsHeading)
                    .font(.subheadline)
                Text(Self.notificationsExplanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.offersNotificationButton {
                    Button(Self.allowNotificationsLabel) { Task { await model.allowNotifications() } }
                } else if let state = model.notificationState {
                    Text(Self.notificationText(for: state))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Spacer()
                Button(Self.skipLabel) { model.skip() }
                    .keyboardShortcut(.cancelAction)
                Button(Self.startLabel) { Task { await model.start() } }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }

    private static func minutes(_ duration: Duration) -> Int {
        Int(duration.components.seconds / 60)
    }
}
