import SwiftUI

/// Lightweight celebration overlay shown when a lesson completes.
public struct CelebrationOverlay: View {
    public let accuracy: Double
    public let onDismiss: () -> Void
    public var onPlayAgain: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showContent = false

    public init(accuracy: Double, onDismiss: @escaping () -> Void, onPlayAgain: (() -> Void)? = nil) {
        self.accuracy = accuracy
        self.onDismiss = onDismiss
        self.onPlayAgain = onPlayAgain
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            if !reduceMotion {
                ConfettiView()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 20) {
                Group {
                    if reduceMotion {
                        Image(systemName: "star.circle.fill")
                    } else {
                        Image(systemName: "star.circle.fill")
                            .symbolEffect(.bounce, value: showContent)
                    }
                }
                .font(.system(size: 64))
                .foregroundStyle(KeyFlowColors.accent)

                Text("Lesson Complete!")
                    .font(KeyFlowTypography.largeTitle)

                AccuracyRing(accuracy: accuracy, size: 100)

                Text("Great work — keep practicing!")
                    .font(KeyFlowTypography.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                KeyFlowButton("Done", icon: "checkmark", action: onDismiss)
                    .padding(.horizontal, 32)

                if let onPlayAgain {
                    KeyFlowButton("Play Again", icon: "arrow.counterclockwise", style: .secondary, action: onPlayAgain)
                        .padding(.horizontal, 32)
                }
            }
            .padding(32)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .padding(.horizontal, 24)
            .scaleEffect(showContent ? 1 : 0.8)
            .opacity(showContent ? 1 : 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onAppear {
            withAnimation(KeyFlowAnimation.spring(duration: 0.5, reduceMotion: reduceMotion)) {
                showContent = true
            }
            KeyFlowHaptics.play(.success)
        }
    }
}

struct ConfettiView: View {
    private struct Particle: Identifiable {
        let id = UUID()
        let x: CGFloat
        let color: Color
        let delay: Double
        let rotation: Double
    }

    private let particles: [Particle] = (0..<40).map { _ in
        Particle(
            x: CGFloat.random(in: 0...1),
            color: [KeyFlowColors.accent, KeyFlowColors.correct, .orange, .pink, .yellow].randomElement()!,
            delay: Double.random(in: 0...0.5),
            rotation: Double.random(in: 0...360)
        )
    }

    @State private var animate = false

    var body: some View {
        GeometryReader { geo in
            ForEach(particles) { particle in
                RoundedRectangle(cornerRadius: 2)
                    .fill(particle.color)
                    .frame(width: 8, height: 12)
                    .rotationEffect(.degrees(animate ? particle.rotation + 180 : particle.rotation))
                    .position(
                        x: particle.x * geo.size.width,
                        y: animate ? geo.size.height + 20 : -20
                    )
                    .animation(
                        .easeIn(duration: 2.5).delay(particle.delay),
                        value: animate
                    )
            }
        }
        .ignoresSafeArea()
        .onAppear { animate = true }
    }
}
