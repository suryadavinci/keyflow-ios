import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Design System

public extension Color {
    init(light: Color, dark: Color) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
        #else
        self = light
        #endif
    }
}

public enum KeyFlowColors {
    public static let primary = Color(
        light: Color(red: 0.18, green: 0.44, blue: 0.96),
        dark: Color(red: 0.45, green: 0.67, blue: 1.0)
    )
    public static let accent = Color(
        light: Color(red: 0.55, green: 0.35, blue: 0.95),
        dark: Color(red: 0.72, green: 0.55, blue: 1.0)
    )
    public static let correct = Color(
        light: Color(red: 0.13, green: 0.70, blue: 0.35),
        dark: Color(red: 0.30, green: 0.85, blue: 0.50)
    )
    public static let wrong = Color(
        light: Color(red: 0.90, green: 0.22, blue: 0.22),
        dark: Color(red: 1.0, green: 0.40, blue: 0.40)
    )
    public static let pending = Color.primary.opacity(0.6)
    public static let surface = Color(
        light: Color(red: 0.95, green: 0.95, blue: 0.97),
        dark: Color(red: 0.11, green: 0.11, blue: 0.12)
    )
    public static let skeleton = Color(
        light: Color(red: 0.90, green: 0.90, blue: 0.92),
        dark: Color(red: 0.22, green: 0.22, blue: 0.24)
    )
}

public enum KeyFlowTypography {
    public static let largeTitle = Font.system(.largeTitle, design: .rounded, weight: .bold)
    public static let title = Font.system(.title2, design: .rounded, weight: .semibold)
    public static let title3 = Font.system(.title3, design: .rounded, weight: .semibold)
    public static let body = Font.system(.body, design: .default)
    public static let caption = Font.system(.caption, design: .default)
}

// MARK: - Components

public struct KeyFlowButton: View {
    public let title: String
    public let icon: String?
    public let style: Style
    public let action: () -> Void

    public enum Style { case primary, secondary, destructive }

    public init(_ title: String, icon: String? = nil, style: Style = .primary, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.style = style
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(KeyFlowTypography.title)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(backgroundColor)
            .foregroundStyle(foregroundColor)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .accessibilityLabel(title)
    }

    private var backgroundColor: Color {
        switch style {
        case .primary: return KeyFlowColors.primary
        case .secondary: return KeyFlowColors.surface
        case .destructive: return KeyFlowColors.wrong
        }
    }

    private var foregroundColor: Color {
        switch style {
        case .primary, .destructive: return .white
        case .secondary: return .primary
        }
    }
}

public struct AccuracyRing: View {
    public let accuracy: Double
    public let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(accuracy: Double, size: CGFloat = 80) {
        self.accuracy = accuracy
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(Color.gray.opacity(0.2), lineWidth: 8)
            Circle()
                .trim(from: 0, to: accuracy)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(KeyFlowAnimation.spring(duration: 0.5, reduceMotion: reduceMotion), value: accuracy)
            Text("\(Int(accuracy * 100))%")
                .font(.system(size: size * 0.25, weight: .bold, design: .rounded))
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Accuracy \(Int(accuracy * 100)) percent")
    }

    private var ringColor: Color {
        if accuracy >= 0.9 { return KeyFlowColors.correct }
        if accuracy >= 0.7 { return .orange }
        return KeyFlowColors.wrong
    }
}

public struct StreakBadge: View {
    public let streak: Int

    public init(streak: Int) { self.streak = streak }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .foregroundStyle(.orange)
            Text("\(streak)")
                .fontWeight(.bold)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.orange.opacity(0.15))
        .clipShape(Capsule())
        .accessibilityLabel("\(streak) note streak")
    }
}

public struct PianoKeyboardView: View {
    public let highlightedNotes: Set<Int>
    public let pressedNotes: Set<Int>
    public let range: ClosedRange<Int>
    public var onKeyPress: ((Int, Bool) -> Void)?

    public init(
        highlightedNotes: Set<Int> = [],
        pressedNotes: Set<Int> = [],
        range: ClosedRange<Int> = 48...72,
        onKeyPress: ((Int, Bool) -> Void)? = nil
    ) {
        self.highlightedNotes = highlightedNotes
        self.pressedNotes = pressedNotes
        self.range = range
        self.onKeyPress = onKeyPress
    }

    @State private var keysHeld: Set<Int> = []

    public var body: some View {
        GeometryReader { geo in
            let whiteKeys = (range.lowerBound...range.upperBound).filter { !isBlack($0) }
            let keyWidth = geo.size.width / CGFloat(whiteKeys.count)

            ZStack(alignment: .topLeading) {
                HStack(spacing: 1) {
                    ForEach(whiteKeys, id: \.self) { pitch in
                        KeyView(pitch: pitch, isBlack: false, isHighlighted: highlightedNotes.contains(pitch), isPressed: pressedNotes.contains(pitch))
                            .frame(width: keyWidth)
                            .contentShape(Rectangle())
                            .gesture(keyGesture(for: pitch))
                    }
                }
                ForEach(blackKeys(), id: \.pitch) { key in
                    KeyView(pitch: key.pitch, isBlack: true, isHighlighted: highlightedNotes.contains(key.pitch), isPressed: pressedNotes.contains(key.pitch))
                        .frame(width: keyWidth * 0.6)
                        .offset(x: key.offset)
                        .contentShape(Rectangle())
                        .gesture(keyGesture(for: key.pitch))
                }
            }
        }
        .frame(height: 120)
        .accessibilityLabel("Piano keyboard")
    }

    private func isBlack(_ pitch: Int) -> Bool {
        [1, 3, 6, 8, 10].contains(pitch % 12)
    }

    private struct BlackKeyPosition {
        let pitch: Int
        let offset: CGFloat
    }

    private func blackKeys() -> [BlackKeyPosition] {
        let whiteKeys = (range.lowerBound...range.upperBound).filter { !isBlack($0) }
        let keyWidth = 1.0 / CGFloat(whiteKeys.count)
        var result: [BlackKeyPosition] = []
        var whiteIndex = 0

        for pitch in range {
            if isBlack(pitch) {
                let offset = (CGFloat(whiteIndex) - 0.3) * keyWidth * CGFloat(whiteKeys.count)
                result.append(BlackKeyPosition(pitch: pitch, offset: offset))
            } else {
                whiteIndex += 1
            }
        }
        return result
    }

    private func keyGesture(for pitch: Int) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard onKeyPress != nil else { return }
                if !keysHeld.contains(pitch) {
                    keysHeld.insert(pitch)
                    onKeyPress?(pitch, true)
                }
            }
            .onEnded { _ in
                guard onKeyPress != nil else { return }
                if keysHeld.contains(pitch) {
                    keysHeld.remove(pitch)
                    onKeyPress?(pitch, false)
                }
            }
    }
}

struct KeyView: View {
    let pitch: Int
    let isBlack: Bool
    let isHighlighted: Bool
    let isPressed: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: isBlack ? 2 : 4)
            .fill(fillColor)
            .overlay {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: isBlack ? 2 : 4)
                        .stroke(KeyFlowColors.primary, lineWidth: 2)
                }
            }
            .shadow(color: isBlack ? .clear : .black.opacity(0.1), radius: 1, y: 1)
    }

    private var fillColor: Color {
        if isPressed { return isBlack ? .gray : KeyFlowColors.primary.opacity(0.3) }
        return isBlack ? .black : .white
    }
}

public struct ListeningIndicator: View {
    public let isListening: Bool
    public let inputLevel: Float
    public let source: String?

    public init(isListening: Bool, inputLevel: Float = 0, source: String? = nil) {
        self.isListening = isListening
        self.inputLevel = inputLevel
        self.source = source
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    public var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(isListening ? KeyFlowColors.correct : Color.gray)
                .frame(width: 12, height: 12)
                .scaleEffect(pulse && isListening && !reduceMotion ? 1.3 : 1.0)
                .animation(
                    isListening ? KeyFlowAnimation.pulse(repeating: reduceMotion) : .default,
                    value: pulse
                )

            if isListening {
                LevelMeter(level: inputLevel)
                if let source {
                    Text(source)
                        .font(KeyFlowTypography.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Tap to start listening")
                    .font(KeyFlowTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { pulse = true }
        .accessibilityLabel(isListening ? "Listening via \(source ?? "microphone")" : "Not listening")
    }
}

struct LevelMeter: View {
    let level: Float

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<8, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(Float(i) / 8.0 < level ? KeyFlowColors.correct : Color.gray.opacity(0.3))
                    .frame(width: 4, height: CGFloat(8 + i * 2))
            }
        }
    }
}
