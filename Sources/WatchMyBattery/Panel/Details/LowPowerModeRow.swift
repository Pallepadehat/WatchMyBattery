import SwiftUI

/// "Low Power Mode" with a switch, like the one in System Settings.
struct LowPowerModeRow: View {
    let isOn: Bool
    let isChanging: Bool
    let set: (Bool) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text("Low Power Mode")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if isChanging {
                ProgressView()
                    .controlSize(.mini)
            }
            Toggle("Low Power Mode", isOn: Binding(get: { isOn }, set: { set($0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(isChanging)
        }
        .font(.system(size: 12))
        .help("Reduces energy use, so the battery lasts longer.")
    }
}
