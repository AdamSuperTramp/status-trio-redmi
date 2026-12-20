import SwiftUI

/// A pending unlock-and-switch request captured when a lock-blocked device
/// row is clicked. The names are preformatted because the alert can outlive a
/// panel state refresh while it is on screen.
struct PendingRouteUnlockSwitch: Equatable {
    let device: PanelAudioDeviceID
    let deviceName: String
    let lockedTargetName: String
}

/// The visible one-line form of a lock whose target is not in the device list.
/// The full explanation stays in the help and accessibility label; the unlock
/// action is a separate button and never truncates with the device name.
struct PanelRouteLockNotice: View {
    let text: String
    let help: String?
    let unlockLabel: String
    let onUnlock: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            Text(text)
                .panelText(.note)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(help ?? text)
                .accessibilityLabel(help ?? text)

            Spacer(minLength: 0)

            Button(action: onUnlock) {
                Text(unlockLabel)
                    .panelText(.note)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(PanelRowStyle())
            .fixedSize()
            .help(unlockLabel)
        }
    }
}
