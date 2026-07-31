import Foundation
import SwiftUI
import KeyFlowRecognition

/// Scroll position and zoom state for sheet music display.
public struct SheetMusicViewport: Sendable {
    public var scrollOffset: CGFloat = 0
    public var zoom: CGFloat = 1.0
    public var playheadPosition: TimeInterval = 0

    public init() {}
}

private enum SheetLayout {
    static let measureWidth: CGFloat = 216
    static let noteAreaWidth: CGFloat = 160
    static let noteAreaInset: CGFloat = 28
    static let grandStaffHeight: CGFloat = 148
    static let staffSpacing: CGFloat = 10
}

/// Renders scrolling sheet music with playhead tracking.
public struct ScrollingSheetMusicView: View {
    public let score: Score
    @Binding public var playheadTime: TimeInterval
    @Binding public var feedback: [UUID: NoteFeedback]
    public var handFilter: Hand?

    @State private var autoScroll = true

    public init(
        score: Score,
        playheadTime: Binding<TimeInterval>,
        feedback: Binding<[UUID: NoteFeedback]>,
        handFilter: Hand? = nil
    ) {
        self.score = score
        self._playheadTime = playheadTime
        self._feedback = feedback
        self.handFilter = handFilter
    }

    private var visibleNotes: [ScoreNote] {
        if let hand = handFilter, hand != .both {
            return score.notes(for: hand)
        }
        return score.notes
    }

    private var measureDuration: TimeInterval {
        let beatDuration = 60.0 / score.tempo
        return beatDuration * Double(score.timeSignature.beatsPerMeasure)
    }

    private var activeMeasure: Int {
        measureAt(time: playheadTime)
    }

    public var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        HStack(spacing: 0) {
                            ForEach(measureGroups(), id: \.measure) { group in
                                MeasureView(
                                    measure: group.measure,
                                    notes: group.notes,
                                    feedback: feedback,
                                    timeSignature: score.timeSignature,
                                    isActive: group.measure == activeMeasure,
                                    isPast: group.measure < activeMeasure
                                )
                                .id(group.measure)
                            }
                        }

                        PlayheadCursorLine(
                            xOffset: playheadXOffset,
                            height: SheetLayout.grandStaffHeight + 28
                        )
                        .animation(.linear(duration: 1.0 / 60.0), value: playheadTime)
                    }
                    .padding(.horizontal, geometry.size.width * 0.3)
                }
                .onChange(of: playheadTime) { _, newTime in
                    guard autoScroll else { return }
                    let measure = measureAt(time: newTime)
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo(measure, anchor: .center)
                    }
                }
            }
        }
        .background(sheetBackgroundColor)
        .accessibilityLabel("Sheet music for \(score.title)")
    }

    private var sheetBackgroundColor: Color {
        #if canImport(UIKit)
        Color(.systemBackground)
        #else
        Color(red: 1, green: 1, blue: 1)
        #endif
    }

    private var playheadXOffset: CGFloat {
        let measure = measureAt(time: playheadTime)
        let timeInMeasure = playheadTime - Double(measure) * measureDuration
        let progress = measureDuration > 0 ? timeInMeasure / measureDuration : 0
        let clampedProgress = min(max(progress, 0), 1)

        return CGFloat(measure) * SheetLayout.measureWidth
            + SheetLayout.noteAreaInset
            + CGFloat(clampedProgress) * SheetLayout.noteAreaWidth
    }

    private func measureGroups() -> [(measure: Int, notes: [ScoreNote])] {
        var groups: [Int: [ScoreNote]] = [:]
        for note in visibleNotes {
            let time = note.startTime(tempo: score.tempo)
            let measure = Int(time / measureDuration)
            groups[measure, default: []].append(note)
        }

        let maxMeasure = groups.keys.max() ?? 0
        return (0...maxMeasure).map { ($0, groups[$0] ?? []) }
    }

    private func measureAt(time: TimeInterval) -> Int {
        guard measureDuration > 0 else { return 0 }
        return max(0, Int(time / measureDuration))
    }
}

public enum NoteFeedback: String, Sendable {
    case pending
    case correct
    case early
    case late
    case wrong
    case missed
}

struct PlayheadCursorLine: View {
    let xOffset: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.accentColor.opacity(0.05),
                            Color.accentColor.opacity(0.18),
                            Color.accentColor.opacity(0.05)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 18, height: height)

            Rectangle()
                .fill(Color.accentColor)
                .frame(width: 2, height: height)
                .shadow(color: Color.accentColor.opacity(0.35), radius: 3, y: 0)
        }
        .offset(x: xOffset - 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MeasureView: View {
    let measure: Int
    let notes: [ScoreNote]
    let feedback: [UUID: NoteFeedback]
    let timeSignature: TimeSignature
    let isActive: Bool
    let isPast: Bool

    private var trebleNotes: [ScoreNote] {
        notes.filter { $0.staff == .treble }
    }

    private var bassNotes: [ScoreNote] {
        notes.filter { $0.staff == .bass }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(measure + 1)")
                .font(.caption2.weight(isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Color.accentColor : .secondary)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(backgroundFill)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: isActive ? 2 : 1)
                    }

                HStack(alignment: .top, spacing: 6) {
                    GrandStaffBrace()
                        .padding(.top, 18)

                    VStack(spacing: SheetLayout.staffSpacing) {
                        StaffLane(
                            notes: trebleNotes,
                            feedback: feedback,
                            timeSignature: timeSignature,
                            staff: .treble
                        )
                        StaffLane(
                            notes: bassNotes,
                            feedback: feedback,
                            timeSignature: timeSignature,
                            staff: .bass
                        )
                    }
                    .padding(.vertical, 8)
                    .padding(.trailing, 8)
                }
            }
            .frame(width: SheetLayout.measureWidth - 16, height: SheetLayout.grandStaffHeight)
        }
        .padding(8)
        .animation(.easeInOut(duration: 0.25), value: isActive)
    }

    private var backgroundFill: Color {
        if isActive {
            return Color.accentColor.opacity(0.08)
        }
        if isPast {
            return Color.primary.opacity(0.03)
        }
        return Color.clear
    }

    private var borderColor: Color {
        isActive ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.12)
    }
}

struct StaffLane: View {
    let notes: [ScoreNote]
    let feedback: [UUID: NoteFeedback]
    let timeSignature: TimeSignature
    let staff: Staff

    var body: some View {
        ZStack(alignment: .topLeading) {
            StaffLines()
            ForEach(notes) { note in
                NoteHeadView(
                    note: note,
                    feedback: feedback[note.id] ?? .pending
                )
                .offset(x: xOffset(for: note), y: yOffset(for: note))
            }
        }
        .frame(width: SheetLayout.noteAreaWidth, height: 56)
    }

    private func xOffset(for note: ScoreNote) -> CGFloat {
        let beatInMeasure = note.startBeat.truncatingRemainder(dividingBy: Double(timeSignature.beatsPerMeasure))
        return CGFloat(beatInMeasure / Double(timeSignature.beatsPerMeasure)) * (SheetLayout.noteAreaWidth - 24) + 8
    }

    private func yOffset(for note: ScoreNote) -> CGFloat {
        let linePosition = pitchToLine(note.pitch, staff: staff)
        return CGFloat(28 - linePosition * 7)
    }

    private func pitchToLine(_ pitch: Int, staff: Staff) -> Int {
        let reference = staff == .treble ? 71 : 50 // B4 or D3
        return (pitch - reference) / 2
    }
}

struct GrandStaffBrace: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 8, y: 4))
            path.addQuadCurve(to: CGPoint(x: 8, y: 118), control: CGPoint(x: 0, y: 61))
            path.addQuadCurve(to: CGPoint(x: 8, y: 4), control: CGPoint(x: 16, y: 61))
        }
        .stroke(Color.primary.opacity(0.45), lineWidth: 1.5)
        .frame(width: 16, height: 122)
        .accessibilityHidden(true)
    }
}

struct StaffLines: View {
    var body: some View {
        VStack(spacing: 7) {
            ForEach(0..<5, id: \.self) { _ in
                Rectangle()
                    .fill(Color.primary.opacity(0.55))
                    .frame(height: 1)
            }
        }
        .padding(.top, 10)
    }
}

struct NoteHeadView: View {
    let note: ScoreNote
    let feedback: NoteFeedback

    @State private var pulseScale: CGFloat = 1.0

    var body: some View {
        Ellipse()
            .fill(feedbackColor)
            .frame(width: 14, height: 10)
            .overlay {
                if feedback == .wrong {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .scaleEffect(pulseScale)
            .onChange(of: feedback) { _, newValue in
                animateFeedback(newValue)
            }
            .accessibilityLabel("\(note.pitch) \(feedback.rawValue)")
    }

    private var feedbackColor: Color {
        switch feedback {
        case .pending: return .primary
        case .correct: return .green
        case .early, .late: return .orange
        case .wrong: return .red
        case .missed: return .gray
        }
    }

    private func animateFeedback(_ value: NoteFeedback) {
        switch value {
        case .correct, .early:
            pulse(to: 1.35, damping: 0.45)
        case .wrong, .missed:
            pulse(to: 1.25, damping: 0.55)
        case .late:
            pulse(to: 1.15, damping: 0.65)
        case .pending:
            break
        }
    }

    private func pulse(to peak: CGFloat, damping: CGFloat) {
        withAnimation(.spring(response: 0.18, dampingFraction: damping)) {
            pulseScale = peak
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.72).delay(0.12)) {
            pulseScale = 1.0
        }
    }
}
