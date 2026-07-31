# KeyFlow

A native iOS piano learning app built to exceed Simply Piano in recognition accuracy, latency, pedagogy, and polish.

## Highlights

- **Real-time piano recognition** via microphone (YIN + harmonic analysis) or USB/BLE MIDI
- **Scrolling sheet music** with live playhead and per-note feedback
- **Practice modes**: auto-pause, wait-for-note, tempo adjustment (50%–125%), hand isolation
- **Adaptive practice** recommendations based on session history
- **Offline-first** with SwiftData persistence and family profiles
- **Modular Swift packages** with unit tests and CI benchmarks

## Architecture

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the full system design.

```
KeyFlow (iOS App)
├── KeyFlowRecognition   — Audio + MIDI → NoteEvent stream
├── KeyFlowLessons         — Lesson engine, scoring, adaptive practice
├── KeyFlowMusic           — Sheet music, MusicXML, scrolling renderer
├── KeyFlowStorage         — SwiftData persistence
└── KeyFlowDesign          — UI components, accessibility
```

## Requirements

- iOS 17.0+
- Xcode 15+
- iPhone or iPad with microphone (or USB MIDI keyboard)

## Getting Started

```bash
# Install XcodeGen
brew install xcodegen

# Generate Xcode project
xcodegen generate

# Open in Xcode
open KeyFlow.xcodeproj

# Run tests
xcodebuild test -scheme KeyFlow -destination 'platform=iOS Simulator,name=iPhone 15'
```

Or via Swift Package Manager:

```bash
swift test
```

## Live Progress

Track development progress and benchmark status: [docs/progress.html](docs/progress.html)

## Recognition Engine

The core recognition pipeline:

1. **AVAudioEngine** tap at 44.1kHz, 512-sample buffers (~11.6ms)
2. **Onset detection** via spectral flux + energy
3. **YIN pitch detection** for monophonic fundamentals
4. **Harmonic analyzer** for polyphonic chord recognition
5. **Note tracker** with attack/sustain/release state machine

MIDI input uses Core MIDI with sustain pedal (CC64) support.

## License

Proprietary — All rights reserved.
