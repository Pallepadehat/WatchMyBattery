import SwiftUI

/// Running low: offer Low Power Mode, the way the iPhone does at 20%.
struct LowPowerSuggestion: View {
    let turnOn: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 15))
                .foregroundStyle(.yellow)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Battery is low")
                    .font(.system(size: 12, weight: .semibold))
                Text("Low Power Mode makes it last longer, by reducing energy use.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Turn On Low Power Mode", action: turnOn)
                    .buttonStyle(.link)
                    .font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 0)
            DismissButton(action: dismiss)
        }
        .padding(10)
        .background(.yellow.opacity(0.16), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// An app that didn't quit when it was dragged out: say so, and offer to show it.
struct RefusalNotice: View {
    let refusal: QuitRefusal
    let show: () -> Void
    let forceQuit: () -> Void
    let dismiss: () -> Void
    @State private var isConfirmingForceQuit = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: refusal.icon)
                .resizable()
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(refusal.name) didn't quit")
                    .font(.system(size: 12, weight: .semibold))
                Text(
                    refusal.isApp
                        ? "It may be asking what to do with unsaved changes, or have stopped responding."
                        : "It may be finishing what it was doing, or ignoring the request to stop."
                )
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    if refusal.isApp { Button("Show \(refusal.name)", action: show) }
                    if isConfirmingForceQuit {
                        Button("Force Quit, Losing Unsaved Changes", action: forceQuit)
                            .foregroundStyle(.red)
                            .transition(.opacity)
                    } else {
                        Button("Force Quit…") { withAnimation(.snappy(duration: 0.2)) { isConfirmingForceQuit = true } }
                            .help("Quits it straight away, without asking about unsaved changes.")
                    }
                }
                .buttonStyle(.link)
                .font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 0)
            DismissButton(action: dismiss)
        }
        .padding(10)
        .background(.orange.opacity(0.14), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// The background check found a new version.
struct UpdateBanner: View {
    let version: String
    let install: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("Update available").font(.system(size: 12, weight: .semibold))
                Text("Version \(version) is ready to install.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Install", action: install)
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
        }
        .padding(10)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 10, style: .continuous))
    }
}

/// Explains how to hide Apple's battery icon, so this one replaces it.
struct ReplaceTip: View {
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "menubar.rectangle")
                .font(.system(size: 16))
                .foregroundStyle(.tint)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text("Two batteries in your menu bar?")
                    .font(.system(size: 12, weight: .semibold))
                Text("Hide the built-in one: Control Center › Battery › Don't Show in Menu Bar.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Control Center Settings", action: open)
                    .buttonStyle(.link)
                    .font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 0)
            DismissButton(action: dismiss)
        }
        .padding(10)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 10, style: .continuous))
    }
}
