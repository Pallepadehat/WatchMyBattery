import BatteryKit
import SwiftUI

/// The welcome tour: what WatchMyBattery does, then a step for each set of choices, the menu bar, how it moves, the
/// panel, notifications, and the finishing touches, each applied the moment it's made, so closing early keeps them.
/// It opens with ``OnboardingIntro``'s animation.
struct OnboardingView: View {
    let model: AppModel
    /// Done: close the tour, and open the panel, so it's clear where WatchMyBattery lives.
    let finish: () -> Void
    /// Closed early, with the ×.
    let close: () -> Void

    enum Step: Int, CaseIterable {
        case welcome, menuBar, motion, panel, notifications, finishing
    }

    @State private var step: Step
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
        OnboardingIntro(tint: Self.tint, compactLogo: step != .welcome, skipsOpening: skipsOpening) { isSettled in
            // WatchMyBattery's own icon, growing into place as the opening settles.
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .scaleEffect(isSettled ? 1 : 1.8)
        } content: { _ in
            VStack(spacing: 16) {
                header
                    .id(step)
                    .transition(slide)
                ZStack(alignment: .top) {
                    stepContent
                        .id(step)
                        .transition(slide)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                footer
                progressDots
            }
            .padding(.top, 18)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } onClose: {
            close()
        }
    }

    /// Steps slide in the way the tour goes, or just cross-fade with Reduce Motion.
    private var slide: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: isGoingBack ? .leading : .trailing).combined(with: .opacity),
            removal: .move(edge: isGoingBack ? .trailing : .leading).combined(with: .opacity))
    }

    private func go(to next: Step) {
        isGoingBack = next.rawValue < step.rawValue
        withAnimation(.snappy(duration: 0.35)) { step = next }
    }

    // MARK: - Header and footer

    private var header: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(step == .welcome ? .largeTitle.weight(.bold) : .title2.weight(.semibold))
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 400)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
    }

    private var title: LocalizedStringKey {
        switch step {
        case .welcome: "Welcome to WatchMyBattery"
        case .menuBar: "Your Menu Bar"
        case .motion: "How It Moves"
        case .panel: "What the Panel Shows"
        case .notifications: "Notifications"
        case .finishing: "Finishing Touches"
        }
    }

    private var subtitle: LocalizedStringKey {
        switch step {
        case .welcome: "See what's draining your battery, right from the menu bar."
        case .menuBar: "Pick how the battery looks up there, and what goes beside it."
        case .motion: "The battery can move while it charges, and while it's held at your limit."
        case .panel: "Choose what the panel shows when you click the battery. The apps draining it are always there."
        case .notifications: "A nudge at the right moment. All of them are off until you turn them on."
        case .finishing: "Open the panel from anywhere, keep WatchMyBattery running, and say hi if you like."
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if step != .welcome {
                Button("Back") { go(to: Step(rawValue: step.rawValue - 1) ?? .welcome) }
                    .controlSize(.large)
                    .keyboardShortcut("[", modifiers: .command)
                    .transition(.opacity)
            }
            Button {
                if let next = Step(rawValue: step.rawValue + 1) { go(to: next) } else { finish() }
            } label: {
                Text(step == .welcome ? "Get Started" : step == .finishing ? "Done" : "Continue")
                    .frame(minWidth: 140)
            }
            .buttonStyle(.borderedProminent)
            .tint(Self.tint)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .animation(.snappy(duration: 0.25), value: step)
    }

    /// Where in the tour it is.
    private var progressDots: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.self) { each in
                Capsule()
                    .fill(each == step ? AnyShapeStyle(Self.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: each == step ? 14 : 6, height: 6)
            }
        }
        .animation(.snappy(duration: 0.25), value: step)
        .accessibilityElement()
        .accessibilityLabel(Text("Step \(step.rawValue + 1) of \(Step.allCases.count)"))
    }

    // MARK: - The steps

    @ViewBuilder private var stepContent: some View {
        switch step {
        case .welcome: WelcomeStep()
        case .menuBar: MenuBarStep(model: model)
        case .motion: MotionStep(settings: model.settings)
        case .panel: PanelStep(model: model)
        case .notifications: NotificationsStep(model: model)
        case .finishing: FinishingStep(model: model)
        }
    }
}
