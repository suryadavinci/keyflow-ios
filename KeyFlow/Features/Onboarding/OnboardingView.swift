import SwiftUI
import KeyFlowDesign
import KeyFlowRecognition

struct OnboardingView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 80
    @State private var page = 0
    @State private var micGranted = false

    private let pages: [(icon: String, title: String, subtitle: String)] = [
        ("pianokeys", "Welcome to KeyFlow", "Learn piano with real-time feedback that listens to your playing."),
        ("mic.fill", "Your Piano, Your Phone", "Point your iPhone at any acoustic or digital piano. We listen continuously while you practice."),
        ("cable.connector", "MIDI Optional", "Have a USB keyboard? Switch to MIDI mode anytime in settings."),
        ("music.note", "You're Ready", "We'll keep the microphone on so you can jump straight into lessons."),
    ]

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            onboardingIcon
            onboardingText

            if page == 1 {
                InputModeBar(recognition: appState.recognition)
                    .padding(.horizontal, 24)
            }

            if page == 1 && appState.recognition.inputMode == .microphone {
                micPermissionSection
            }

            Spacer()

            pageIndicator

            HStack(spacing: 12) {
                if page > 0 {
                    Button("Back") {
                        withAnimation(KeyFlowAnimation.easeInOut(duration: 0.3, reduceMotion: reduceMotion)) {
                            page -= 1
                        }
                    }
                    .foregroundStyle(KeyFlowColors.primary)
                }

                KeyFlowButton(primaryButtonTitle, icon: page < pages.count - 1 ? "arrow.right" : "checkmark") {
                    handlePrimaryAction()
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .accessibilityElement(children: .contain)
    }

    private var primaryButtonTitle: String {
        if page == 1 && appState.recognition.inputMode == .microphone && !micGranted {
            return "Allow Microphone"
        }
        return page < pages.count - 1 ? "Continue" : "Start Playing"
    }

    private var micPermissionSection: some View {
        HStack(spacing: 8) {
            Image(systemName: micGranted ? "checkmark.circle.fill" : "mic.circle")
                .foregroundStyle(micGranted ? KeyFlowColors.correct : KeyFlowColors.primary)
            Text(micGranted ? "Microphone enabled" : "Microphone access required for piano mode")
                .font(KeyFlowTypography.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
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
            Text(pages[page].subtitle)
                .font(KeyFlowTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .accessibilityElement(children: .combine)
    }

    private var pageIndicator: some View {
        HStack(spacing: 8) {
            ForEach(0..<pages.count, id: \.self) { i in
                Circle()
                    .fill(i == page ? KeyFlowColors.primary : Color.gray.opacity(0.3))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityLabel("Page \(page + 1) of \(pages.count)")
    }

    private func handlePrimaryAction() {
        if page == 1 && appState.recognition.inputMode == .microphone && !micGranted {
            Task {
                let ok = await appState.recognition.startListening()
                micGranted = ok || appState.recognition.audioEngineRef.state == .running
                if !ok {
                    appState.showMicPermissionAlert = true
                }
            }
            return
        }

        if page < pages.count - 1 {
            withAnimation(KeyFlowAnimation.easeInOut(duration: 0.3, reduceMotion: reduceMotion)) {
                page += 1
            }
        } else {
            appState.completeOnboarding()
        }
    }
}
