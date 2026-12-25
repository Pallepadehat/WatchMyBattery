import BatteryKit
import SwiftUI

/// The setup: how much WatchMyBattery should do, first in one go and then feature by feature, then the menu bar,
/// notifications (only those of the features that are on) and the finishing touches. Each choice is applied the moment
/// it's made, so closing early keeps them.
/// It opens with ``OnboardingIntro``'s animation.
struct OnboardingView: View {
    let model: AppModel
    /// Done: close the setup, and open the panel, so it's clear where WatchMyBattery lives.
    let finish: () -> Void
    /// Closed early, with the ×.
    let close: () -> Void

    enum Step: Int, CaseIterable {
        case welcome, amount, features, menuBar, notifications, finishing, ready
    }

    @State private var step: Step
    @State private var wallpaper = Wallpaper()
    /// Which way the last step went, so the next one slides in from the right side.
    @State private var isGoingBack = false
    /// Starts settled, without the opening: for the previews.
    private let skipsOpening: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let tint = Color(red: 0.2, green: 0.78, blue: 0.35)

    init(model: AppModel, startingAt step: Step = .welcome, skipsOpening: Bool = false, finish: @escaping () -> Void, close: @escaping () -> Void) {
        self.model = model
        _step = State(initialValue: step)
        self.skipsOpening = skipsOpening
        self.finish = finish
        self.close = close
    }

    var body: some View {
        OnboardingIntro(tint: Self.tint, hidesLogo: step != .welcome, skipsOpening: skipsOpening) { isSettled in
            // WatchMyBattery's own icon, growing into place as the opening settles.
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .scaleEffect(isSettled ? 1 : 1.8)
        } content: { _ in
            VStack(spacing: 0) {
                VStack(spacing: 26) {
                    header
                    stepContent
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 40)
                .padding(.top, step == .welcome ? 22 : 38)
                .id(step)
                .transition(slide)
                footer
            }
        } onClose: {
            close()
        }
        .task { await wallpaper.load() }
    }

    /// Steps slide in the way the setup goes, or just cross-fade with Reduce Motion.
    private var slide: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: isGoingBack ? .leading : .trailing).combined(with: .opacity),
            removal: .move(edge: isGoingBack ? .trailing : .leading).combined(with: .opacity))
    }

    private func go(to next: Step) {
        isGoingBack = next.rawValue < step.rawValue
        withAnimation(.smooth(duration: 0.4)) { step = next }
    }

    // MARK: - Header and footer

    private var header: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: step == .welcome ? 36 : 28, weight: .bold))
            Text(subtitle)
                .font(.system(size: step == .welcome ? 16 : 14))
                .foregroundStyle(.secondary)
                .frame(maxWidth: 560)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
    }

    private var title: LocalizedStringKey {
        switch step {
        case .welcome: "Welcome to WatchMyBattery"
        case .amount: "How Much Would You Like?"
        case .features: "Make It Yours"
        case .menuBar: "Your Menu Bar"
        case .notifications: "Notifications"
        case .finishing: "Finishing Touches"
        case .ready: "You're All Set"
        }
    }

    private var subtitle: LocalizedStringKey {
        switch step {
        case .welcome: "See what's draining your battery, right from the menu bar."
        case .amount: "Pick a starting point. You can change every part of it."
        case .features: "Keep what you'll use and switch off the rest."
        case .menuBar: "Pick how the battery looks up there, and what goes beside it."
        case .notifications: "A nudge at the right moment. All of them are off until you turn them on."
        case .finishing: "Open the panel from anywhere, and keep WatchMyBattery running."
        case .ready: "Click the battery in your menu bar whenever you're curious."
        }
    }

    /// Back and Continue at the edges with the progress between them, as in macOS's own setup. The first and last page
    /// have one thing to do, in the middle.
    @ViewBuilder private var footer: some View {
        Group {
            if step == .welcome || step == .ready {
                continueButton
            } else {
                HStack {
                    Button {
                        go(to: Step(rawValue: step.rawValue - 1) ?? .welcome)
                    } label: {
                        Text("Back").frame(minWidth: 76)
                    }
                    .keyboardShortcut("[", modifiers: .command)
                    Spacer()
                    continueButton
                }
                .overlay { SetupProgress(step: step.rawValue, count: Step.allCases.count) }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.bottom, step == .welcome ? 48 : 24)
    }

    private var continueButton: some View {
        Button {
            if let next = Step(rawValue: step.rawValue + 1) { go(to: next) } else { finish() }
        } label: {
            Text(step == .welcome ? "Get Started" : step == .ready ? "Open the Panel" : "Continue")
                .frame(minWidth: step == .welcome || step == .ready ? 150 : 76)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
    }

    // MARK: - The steps

    @ViewBuilder private var stepContent: some View {
        switch step {
        case .welcome: EmptyView()
        case .amount: AmountStep(settings: model.settings, wallpaper: wallpaper)
        case .features: FeaturesStep(settings: model.settings, wallpaper: wallpaper)
        case .menuBar: MenuBarStep(model: model)
        case .notifications: NotificationsStep(model: model)
        case .finishing: FinishingStep(model: model)
        case .ready: ReadyStep(features: model.settings.features, wallpaper: wallpaper, skipsOpening: skipsOpening)
        }
    }
}
