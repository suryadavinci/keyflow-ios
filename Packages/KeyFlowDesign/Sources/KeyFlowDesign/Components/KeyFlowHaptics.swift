#if canImport(UIKit)
import UIKit
#endif

/// Lightweight haptic feedback for practice interactions.
public enum KeyFlowHaptics {
    public enum Feedback {
        case success
        case error
        case light
    }

    public static func play(_ feedback: Feedback) {
        #if canImport(UIKit)
        switch feedback {
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .light:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        #endif
    }
}
