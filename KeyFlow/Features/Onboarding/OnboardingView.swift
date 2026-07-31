import SwiftUI
import KeyFlowDesign

struct OnboardingView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 80
    @State private var page = 0

    private let pages: [(icon: String, title: String, subtitle: String)] = [
        ("pianokeys", "Welcome to KeyFlow", "Learn piano with real-time feedback that listens to your playing."),
        ("mic.fill", "Play Any Piano", "Use your iPhone microphone with any acoustic or digital piano."),
        ("cable.connector", "Or Connect MIDI", "Plug in a USB keyboard for instant, perfect recognition."),
        ("music.note", "Start Playing", "Let's find Middle C and begin your journey."),
    ]

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            onboardingIcon
            onboardingText

            Spacer()

            pageIndicator

            KeyFlowButton(page < pages.count - 1 ? "Continue" : "Get Started", icon: "arrow.right") {
                if page < pages.count - 1 {
                    withAnimation(KeyFlowAnimation.easeInOut(duration: 0.3, reduceMotion: reduceMotion)) {
                        page += 1
                    }
                } else {
                    appState.completeOnboarding()
                }
            }
            .accessibilityHint(page < pages.count - 1 ? "Shows the next onboarding screen" : "Completes onboarding and opens the app")
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var onboardingIcon: some View {
        let icon = Image(systemName: pages[page].icon)
            .font(.system(size: iconSize))
            .foregroundStyle(KeyFlowColors.primary)
            .accessibilityHidden(true)

        if reduceMotion {
            icon
        } else {
            icon.symbolEffect(.bounce, value: page)
        }
    }

    private var onboardingText: some View {
        VStack(spacing: 12) {
            Text(pages[page].title)
                .font(KeyFlowTypography.largeTitle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(pages[page].subtitle)
                .font(KeyFlowTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(pages[page].title). \(pages[page].subtitle)")
    }

    private var pageIndicator: some View {
        HStack(spacing: 8) {
            ForEach(0..<pages.count, id: \.self) { i in
                Circle()
                    .fill(i == page ? KeyFlowColors.primary : Color.gray.opacity(0.3))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Page \(page + 1) of \(pages.count)")
        .accessibilityValue(pages[page].title)
    }
}
