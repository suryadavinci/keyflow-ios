import SwiftUI
import KeyFlowDesign
import KeyFlowRecognition

struct OnboardingView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 80
    @State private var page = 0
    @State private var micGranted = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: page == 0 ? "pianokeys" : "mic.fill")
                .font(.system(size: iconSize))
                .foregroundStyle(KeyFlowColors.primary)
                .symbolEffect(.bounce, value: page)

            VStack(spacing: 12) {
                Text(page == 0 ? "Welcome to KeyFlow" : "Enable Your Microphone")
                    .font(KeyFlowTypography.largeTitle)
                    .multilineTextAlignment(.center)
                Text(page == 0
                     ? "Play real piano. Get instant feedback. No cables needed."
                     : "We'll listen while you play — just like a teacher beside you.")
                    .font(KeyFlowTypography.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            if page == 1 {
                InputModeBar(recognition: appState.recognition, compact: true)
                    .padding(.horizontal, 24)

                if appState.recognition.inputMode == .microphone {
                    HStack(spacing: 8) {
                        Image(systemName: micGranted ? "checkmark.circle.fill" : "mic.circle")
                            .foregroundStyle(micGranted ? KeyFlowColors.correct : KeyFlowColors.primary)
                        Text(micGranted ? "You're all set!" : "Tap below to allow microphone access")
                            .font(KeyFlowTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            HStack(spacing: 8) {
                ForEach(0..<2, id: \.self) { i in
                    Circle()
                        .fill(i == page ? KeyFlowColors.primary : Color.gray.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }

            KeyFlowButton(buttonTitle, icon: page == 0 ? "arrow.right" : "checkmark") {
                handleAction()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
    }

    private var buttonTitle: String {
        if page == 0 { return "Let's Go" }
        if appState.recognition.inputMode == .microphone && !micGranted { return "Allow Microphone" }
        return "Start Playing"
    }

    private func handleAction() {
        if page == 0 {
            withAnimation { page = 1 }
            return
        }

        if appState.recognition.inputMode == .microphone && !micGranted {
            Task {
                let ok = await appState.recognition.startListening()
                micGranted = ok
                if !ok { appState.showMicPermissionAlert = true }
            }
            return
        }

        appState.completeOnboarding()
    }
}
