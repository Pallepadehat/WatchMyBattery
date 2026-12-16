import BatteryKit
import SwiftUI

/// What's New: shown once after an update that brings something worth turning on, with a switch for each feature
/// right there, applied the moment it's flipped, so closing it keeps them. Built from the welcome tour's pieces, so
/// it looks like part of the same app.
struct WhatsNewView: View {
    let model: AppModel
    /// Every release since the last one seen, newest first.
    let releases: [ReleaseNotes]
    let close: () -> Void

    static let width: CGFloat = 460

    var body: some View {
        VStack(spacing: 18) {
            header
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(releases) { release in
                        ReleaseSection(release: release, model: model, showsVersion: releases.count > 1)
                    }
                }
                .padding(.bottom, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)

            footer
        }
        .padding(.top, 28)
        .padding(.bottom, 22)
        .frame(width: Self.width)
        .overlay(alignment: .topLeading) { closeButton }
        .modifier(OnboardingWindowBackground(cornerRadius: 30))
        .onAppearAndReturn { Task { await model.notifier.refreshAuthorization() } }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("What's New in WatchMyBattery")
                    .font(.title2.weight(.semibold))
                if let newest = releases.first {
                    Text(newest.headline)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 380)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
    }

    /// Continue, and the same choice as Settings › Updates, where someone who'd rather not see this would look for it.
    private var footer: some View {
        @Bindable var settings = model.settings
        return VStack(spacing: 12) {
            Button(action: close) {
                Text("Continue")
                    .frame(minWidth: 140)
            }
            .buttonStyle(.borderedProminent)
            .tint(OnboardingView.tint)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            Toggle("Show this after updates", isOn: $settings.showsWhatsNew)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .foregroundStyle(.secondary)
                .help("You can change this, and open What's New again, in Settings › Updates.")
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(.tertiary)
                .padding(15)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help("Close")
        .accessibilityLabel("Close")
    }
}

/// One release's features, in a card; with its version above it when several releases are shown together.
private struct ReleaseSection: View {
    let release: ReleaseNotes
    let model: AppModel
    let showsVersion: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsVersion {
                Text("Version \(release.version.displayName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 40)
            }
            OnboardingCard {
                ForEach(release.features) { feature in
                    FeatureRow(feature: feature, model: model)
                }
                if model.notifier.isDenied, release.features.contains(where: \.isNotification) {
                    Label("Notifications are off for WatchMyBattery in System Settings.", systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(InlineIconLabelStyle(color: .orange))
                        .font(.caption)
                }
            }
        }
    }
}

/// A feature: what it is, and its switch or its way to Settings.
private struct FeatureRow: View {
    let feature: ReleaseNotes.Feature
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        OnboardingRow(title: Text(feature.title), detail: Text(feature.detail), symbol: feature.symbol, color: feature.color) {
            switch feature.action {
            case .toggle(let setting):
                switchFor($settings[dynamicMember: setting])
            case .notificationToggle(let setting):
                switchFor($settings[dynamicMember: setting])
                    .requestsNotifications(whenOn: settings[keyPath: setting], from: model.notifier)
            case .openSettings(let pane, let tab):
                Button("Show…") { model.openSettings(pane, tab: tab) }
            case nil:
                EmptyView()
            }
        }
    }

    private func switchFor(_ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(feature.title) }
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(OnboardingView.tint)
    }
}

extension ReleaseNotes.Feature {
    fileprivate var isNotification: Bool {
        if case .notificationToggle = action { true } else { false }
    }
}
