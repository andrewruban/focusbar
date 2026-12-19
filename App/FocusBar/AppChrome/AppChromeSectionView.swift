import SwiftUI

/// The models the settings window's "App" section needs, passed as one value so the section is
/// either wholly present or wholly absent.
struct AppChromeSection {
    let model: AppChromeSettingsModel
    let resetPrompt: LocalDataResetPrompt
}

/// The "App" settings section (SAD §4, UI architecture): open at login, the Dock icon, what the
/// menu bar shows, and — set apart below a divider — "Reset local data…". Reuses the settings
/// form's `Toggle`, caption and subheadline conventions (`WorklogSectionView`); no new component.
/// Every action goes through `AppChromeSettingsModel` or `LocalDataResetPrompt`, which is where it
/// is tested: on this host a hosted checkbox is not a control a test can click
/// (`HostedToggleBridging`).
struct AppChromeSectionView: View {
    let section: AppChromeSection

    static let heading = "App"
    static let openAtLoginLabel = "Open at login"
    static let approvalNeededText =
        "macOS is waiting for your approval before it opens FocusBar at login. "
            + "Approve it in System Settings › General › Login Items."
    static let openLoginItemsLabel = "Open Login Items Settings…"
    static let dockIconLabel = "Show in the Dock and app switcher"
    static let formatLabel = "Menu bar shows"
    static let resetButtonLabel = "Reset local data…"

    static func title(for format: MenuBarTitleFormat) -> String {
        switch format {
        case .iconAndTime: return "Icon and time"
        case .timeOnly: return "Time only"
        case .iconOnly: return "Icon only"
        }
    }

    /// What a narrower format gives up, said where the Engineer chooses (spec AC-07).
    static func description(for format: MenuBarTitleFormat) -> String? {
        switch format {
        case .iconAndTime: return nil
        case .timeOnly: return "Hides which phase is running."
        case .iconOnly: return "Hides the time."
        }
    }

    private var model: AppChromeSettingsModel { section.model }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.heading)
                .font(.subheadline)

            Toggle(Self.openAtLoginLabel, isOn: openAtLoginBinding)
            if showsApprovalNeeded {
                Text(Self.approvalNeededText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(Self.openLoginItemsLabel) { model.openLoginItemsSettings() }
                    .buttonStyle(.borderless)
            }
            if let message = model.loginItemMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(Self.dockIconLabel, isOn: dockIconBinding)

            Picker(Self.formatLabel, selection: formatBinding) {
                ForEach(MenuBarTitleFormat.allCases, id: \.self) { format in
                    Text(Self.title(for: format)).tag(format)
                }
            }
            if let description = formatDescription {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()
            Button(Self.resetButtonLabel) { Task { await section.resetPrompt.run() } }
                .buttonStyle(.borderless)
                .disabled(isResetDisabled)
        }
    }

    // Not `private`, for the reason `WorklogSectionView.overtimeBinding` gives: a test drives what
    // `body` hands each control, since the hosted controls themselves cannot be clicked here.

    /// On only when macOS reports on; approval needed is shown as not on, with its own text
    /// (spec AC-02).
    var openAtLoginBinding: Binding<Bool> {
        Binding(get: { model.loginItemState == .on }, set: { model.setOpenAtLogin($0) })
    }

    var showsApprovalNeeded: Bool { model.loginItemState == .approvalNeeded }

    var dockIconBinding: Binding<Bool> {
        Binding(get: { model.dockIconVisible }, set: { model.setDockIconVisible($0) })
    }

    var formatBinding: Binding<MenuBarTitleFormat> {
        Binding(get: { model.format }, set: { model.setFormat($0) })
    }

    var formatDescription: String? { Self.description(for: model.format) }

    var isResetDisabled: Bool { section.resetPrompt.isBusy }
}
