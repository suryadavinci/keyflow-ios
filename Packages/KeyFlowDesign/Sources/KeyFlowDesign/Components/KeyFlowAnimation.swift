import SwiftUI

/// Animation helpers that respect Reduce Motion accessibility settings.
public enum KeyFlowAnimation {
    public static func spring(duration: Double = 0.5, reduceMotion: Bool) -> Animation {
        reduceMotion ? .linear(duration: 0.01) : .spring(duration: duration)
    }

    public static func easeInOut(duration: Double = 0.8, reduceMotion: Bool) -> Animation {
        reduceMotion ? .linear(duration: 0.01) : .easeInOut(duration: duration)
    }

    public static func pulse(repeating reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true)
    }
}

public struct ReduceMotionAwareModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation?
    @Binding var value: Bool

    public func body(content: Content) -> some View {
        content
            .animation(reduceMotion ? nil : animation, value: value)
    }
}
