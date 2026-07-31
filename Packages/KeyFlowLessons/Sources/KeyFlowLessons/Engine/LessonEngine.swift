import CoreFoundation
import Foundation
import KeyFlowRecognition
import KeyFlowMusic

/// Practice mode configuration.
public struct PracticeConfig: Sendable {
    public var tempoMultiplier: Double = 1.0
    public var handFilter: Hand? = nil
    public var autoPause: Bool = false
    public var waitMode: Bool = false  // Wait for correct note before advancing
    public var loopRange: ClosedRange<TimeInterval>? = nil
    public var metronomeEnabled: Bool = false

    public init() {}

    public var effectiveTempo: Double {
        get { _effectiveTempo }
        set { _effectiveTempo = newValue }
    }

    private var _effectiveTempo: Double = 120

    public mutating func apply(to score: Score) -> Double {
        _effectiveTempo = score.tempo * tempoMultiplier
        return _effectiveTempo
    }
}

/// Core lesson playback and scoring engine.
@MainActor
public final class LessonEngine: ObservableObject {
    public enum State: Sendable {
        case idle
        case countdown
        case playing
        case paused
        case waitingForNote
        case finished
    }

    @Published public private(set) var state: State = .idle
    @Published public private(set) var playheadTime: TimeInterval = 0
    @Published public private(set) var score: Score?
    @Published public private(set) var noteFeedback: [UUID: NoteFeedback] = [:]
    @Published public private(set) var accuracy: Double = 0
    @Published public private(set) var streak: Int = 0
    @Published public private(set) var config = PracticeConfig()
    @Published public private(set) var recentMetronomeClicks: [MetronomeClickGenerator.Click] = []

    public var onStateChange: ((State) -> Void)?
    public var onMetronomeClick: ((MetronomeClickGenerator.Click) -> Void)?

    private var expectedNotes: [ExpectedNote] = []
    private var scoreNotes: [ScoreNote] = []
    private var matchedExpected: Set<Int> = []
    private var displayLink: Timer?
    private var playbackEpoch: CFAbsoluteTime = 0
    private var pausedAt: TimeInterval = 0
    private var totalCorrect = 0
    private var totalNotes = 0
    private let matcher = NoteMatcher()
    private let metronome = MetronomeScheduler()

    public init() {
        metronome.onClick = { [weak self] click in
            self?.recentMetronomeClicks.append(click)
            self?.onMetronomeClick?(click)
        }
    }

    public func load(score: Score, config: PracticeConfig = PracticeConfig()) {
        self.score = score
        var cfg = config
        _ = cfg.apply(to: score)
        self.config = cfg

        let filtered = config.handFilter.map { score.notes(for: $0) } ?? score.notes
        scoreNotes = filtered
        expectedNotes = filtered.map { note in
            ExpectedNote(
                pitch: note.pitch,
                startTime: note.startTime(tempo: cfg.effectiveTempo),
                duration: note.duration(tempo: cfg.effectiveTempo),
                hand: note.hand
            )
        }

        noteFeedback = Dictionary(uniqueKeysWithValues: filtered.map { ($0.id, NoteFeedback.pending) })
        totalNotes = filtered.count
        totalCorrect = 0
        accuracy = 0
        streak = 0
        playheadTime = 0
        matchedExpected = []
        recentMetronomeClicks = []
        metronome.reset()
        state = .idle
    }

    public func start() {
        guard score != nil else { return }
        state = .countdown
        onStateChange?(.countdown)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.beginPlayback()
        }
    }

    /// Starts score playback immediately without the pre-roll countdown (for tests and debug).
    public func startPlaybackImmediately() {
        guard score != nil else { return }
        beginPlayback()
    }

    /// Advances metronome scheduling at an explicit playhead time (for unit tests).
    public func tickForTesting(playheadTime: TimeInterval) {
        guard config.metronomeEnabled, let score else { return }
        metronome.advance(
            playheadTime: playheadTime,
            tempo: config.effectiveTempo,
            beatsPerMeasure: score.timeSignature.beatsPerMeasure,
            enabled: true
        )
    }

    public func pause() {
        guard state == .playing else { return }
        pausedAt = playheadTime
        stopTimer()
        state = .paused
        onStateChange?(.paused)
    }

    public func resume() {
        guard state == .paused || state == .waitingForNote else { return }
        playbackEpoch = CFAbsoluteTimeGetCurrent() - pausedAt
        state = .playing
        startTimer()
        onStateChange?(.playing)
    }

    public func stop() {
        stopTimer()
        metronome.reset()
        state = .idle
        playheadTime = 0
        recentMetronomeClicks = []
        noteFeedback = [:]
        accuracy = 0
        streak = 0
        onStateChange?(.idle)
    }

    public func replay() {
        guard let score else { return }
        let cfg = config
        stop()
        load(score: score, config: cfg)
        start()
    }

    public func applyConfig(_ newConfig: PracticeConfig) {
        guard let score else { return }
        let savedTime = playheadTime
        let savedState = state
        let savedMatched = matchedExpected

        var cfg = newConfig
        _ = cfg.apply(to: score)
        config = cfg

        let filtered = cfg.handFilter.map { score.notes(for: $0) } ?? score.notes
        scoreNotes = filtered
        expectedNotes = filtered.map { note in
            ExpectedNote(
                pitch: note.pitch,
                startTime: note.startTime(tempo: cfg.effectiveTempo),
                duration: note.duration(tempo: cfg.effectiveTempo),
                hand: note.hand
            )
        }

        if savedState == .idle || savedState == .finished {
            noteFeedback = Dictionary(uniqueKeysWithValues: filtered.map { ($0.id, NoteFeedback.pending) })
            matchedExpected = []
        } else {
            matchedExpected = savedMatched
        }

        if savedState == .playing {
            playbackEpoch = CFAbsoluteTimeGetCurrent() - savedTime
            playheadTime = savedTime
            if displayLink == nil { startTimer() }
        }
    }

    public func togglePlayback() {
        switch state {
        case .playing:
            pause()
        case .paused, .waitingForNote:
            resume()
        case .idle, .finished:
            replay()
        case .countdown:
            break
        }
    }

    public var isPlaying: Bool { state == .playing }

    public func processNote(_ event: NoteEvent) {
        guard state == .playing || state == .waitingForNote else { return }

        let tolerance = NoteMatcher.defaultTolerance(tempoMultiplier: config.tempoMultiplier)
        let matches = matcher.match(
            played: event,
            expected: expectedNotes,
            playbackEpoch: playbackEpoch,
            tolerance: tolerance,
            alreadyMatched: matchedExpected
        )

        for match in matches {
            applyMatch(match)
        }

        if config.waitMode && state == .waitingForNote {
            let hasPending = noteFeedback.values.contains(.pending)
            if !hasPending || matches.contains(where: { $0.result == .correct }) {
                state = .playing
                onStateChange?(.playing)
            }
        }
    }

    private func beginPlayback() {
        playbackEpoch = CFAbsoluteTimeGetCurrent()
        pausedAt = 0
        playheadTime = 0
        metronome.reset()
        state = .playing
        startTimer()
        onStateChange?(.playing)
    }

    private func startTimer() {
        stopTimer()
        displayLink = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.tick()
            }
        }
    }

    private func stopTimer() {
        displayLink?.invalidate()
        displayLink = nil
    }

    private func tick() {
        guard state == .playing else { return }

        playheadTime = CFAbsoluteTimeGetCurrent() - playbackEpoch

        if config.metronomeEnabled, let score {
            metronome.advance(
                playheadTime: playheadTime,
                tempo: config.effectiveTempo,
                beatsPerMeasure: score.timeSignature.beatsPerMeasure,
                enabled: true
            )
        }

        // Mark missed notes
        for (index, expected) in expectedNotes.enumerated() {
            guard !matchedExpected.contains(index) else { continue }
            if playheadTime > expected.startTime + expected.duration + 0.3 {
                matchedExpected.insert(index)
                if index < scoreNotes.count {
                    noteFeedback[scoreNotes[index].id] = .missed
                }
                streak = 0
                if config.autoPause {
                    pause()
                    state = .waitingForNote
                    onStateChange?(.waitingForNote)
                }
            }
        }

        // Check if finished
        if let last = expectedNotes.last,
           playheadTime > last.startTime + last.duration + 1.0 {
            finish()
        }

        updateAccuracy()
    }

    private func applyMatch(_ match: NoteMatch) {
        guard let expected = match.expected,
              let index = expectedNotes.firstIndex(where: { $0.pitch == expected.pitch && $0.startTime == expected.startTime }) else { return }

        matchedExpected.insert(index)
        guard index < scoreNotes.count else { return }
        let noteId = scoreNotes[index].id

        switch match.result {
        case .correct:
            noteFeedback[noteId] = .correct
            totalCorrect += 1
            streak += 1
        case .early:
            noteFeedback[noteId] = .early
            totalCorrect += 1
            streak += 1
        case .late:
            noteFeedback[noteId] = .late
            totalCorrect += 1
            streak = max(0, streak - 1)
        case .wrongPitch:
            noteFeedback[noteId] = .wrong
            streak = 0
            if config.autoPause {
                pause()
                state = .waitingForNote
                onStateChange?(.waitingForNote)
            }
        case .missed:
            noteFeedback[noteId] = .missed
            streak = 0
        case .extra:
            break
        }

        if config.waitMode && match.result != .correct && match.result != .early {
            state = .waitingForNote
            onStateChange?(.waitingForNote)
        }

        updateAccuracy()
    }

    private func updateAccuracy() {
        let evaluated = noteFeedback.values.filter { $0 != .pending }.count
        guard evaluated > 0 else { return }
        let correct = noteFeedback.values.filter { $0 == .correct || $0 == .early }.count
        accuracy = Double(correct) / Double(evaluated)
    }

    private func finish() {
        stopTimer()
        state = .finished
        onStateChange?(.finished)
    }
}

/// Aligns played notes with expected score events.
public struct NoteMatcher: Sendable {
    public init() {}

    public static func defaultTolerance(tempoMultiplier: Double) -> TimeInterval {
        0.2 / max(tempoMultiplier, 0.25)
    }

    public func match(
        played: NoteEvent,
        expected: [ExpectedNote],
        playbackEpoch: TimeInterval,
        tolerance: TimeInterval,
        alreadyMatched: Set<Int>
    ) -> [NoteMatch] {
        guard played.phase == .attack else { return [] }

        let scoreTime = played.timestamp - playbackEpoch
        var results: [NoteMatch] = []
        var bestIndex: Int?
        var bestError = TimeInterval.infinity

        for (index, exp) in expected.enumerated() {
            guard !alreadyMatched.contains(index) else { continue }
            let timeError = abs(scoreTime - exp.startTime)
            guard timeError <= tolerance + 0.5 else { continue }

            if exp.pitch == played.pitch && timeError < bestError {
                bestError = timeError
                bestIndex = index
            }
        }

        if let index = bestIndex {
            let exp = expected[index]
            let timingError = scoreTime - exp.startTime
            let result: MatchResult
            if abs(timingError) <= tolerance * 0.5 {
                result = .correct
            } else if timingError < 0 {
                result = .early
            } else {
                result = .late
            }
            results.append(NoteMatch(
                expected: exp,
                played: played,
                result: result,
                timingErrorMs: timingError * 1000,
                confidence: played.confidence
            ))
        } else if played.confidence > 0.5 {
            results.append(NoteMatch(
                expected: nil,
                played: played,
                result: .extra,
                timingErrorMs: 0,
                confidence: played.confidence
            ))
        }

        // Check for wrong pitch (expected note at this time but different pitch played)
        for (index, exp) in expected.enumerated() {
            guard !alreadyMatched.contains(index) else { continue }
            let timeError = abs(scoreTime - exp.startTime)
            if timeError <= tolerance && exp.pitch != played.pitch {
                results.append(NoteMatch(
                    expected: exp,
                    played: played,
                    result: .wrongPitch,
                    timingErrorMs: timeError * 1000,
                    confidence: played.confidence
                ))
                break
            }
        }

        return results
    }
}
