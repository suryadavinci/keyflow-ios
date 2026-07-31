# KeyFlow Architecture

KeyFlow is a native iOS piano learning app designed to exceed Simply Piano on recognition accuracy, latency, pedagogy, and polish.

## Design Principles

1. **Recognition-first** — Microphone and MIDI paths share a unified note event model.
2. **Low latency** — Target <25ms end-to-end feedback on MIDI; <40ms on microphone.
3. **Modular packages** — Testable Swift packages with clear boundaries.
4. **Offline-capable** — Lessons, songs, and progress work without network.
5. **Measurable quality** — Every subsystem has benchmark fixtures and critic review loops.

## Module Map

```
KeyFlow (iOS App)
├── KeyFlowRecognition   Audio + MIDI → NoteEvent stream
├── KeyFlowLessons       Lesson engine, scoring, adaptive practice
├── KeyFlowMusic         Sheet music model, scrolling renderer, MusicXML
├── KeyFlowStorage       SwiftData persistence, family profiles
└── KeyFlowDesign        Shared UI components, animations, accessibility
```

## Recognition Pipeline (Microphone)

```
AVAudioEngine tap (44.1kHz, 512-frame buffer)
  → Noise gate + AGC normalization
  → Onset detection (spectral flux + energy)
  → Polyphonic pitch (YIN per band + harmonic peak clustering)
  → Note tracker (attack/sustain/release state machine)
  → NoteEvent stream (pitch, velocity, timestamp, confidence)
```

## Recognition Pipeline (MIDI)

```
Core MIDI callback
  → USB/BLE device routing
  → Note on/off with velocity + sustain pedal (CC64)
  → Same NoteEvent model (confidence = 1.0)
```

## Lesson Engine

```
Score (MusicXML) → Timeline of ExpectedEvents
Live NoteEvents → Alignment engine (onset + pitch matching)
  → Per-note feedback (early/late/wrong/missed)
  → Hand filter (L/R/both)
  → Auto-pause on mistake
  → Tempo scaling (0.5x–1.25x)
```

## Benchmark Strategy

| Subsystem | Benchmark | Metric |
|-----------|-----------|--------|
| Mic recognition | Simply Piano + fixture recordings | Note F1, onset ms error |
| MIDI | Ground truth MIDI files | 100% accuracy |
| Latency | Tap-to-visual feedback | ms p50/p95 |
| Sheet music scroll | Simply Piano | Smoothness, readability |
| Lesson UX | Simply Piano blind A/B | Task completion time |

## Milestones

- **M0** Scaffolding, CI, progress page
- **M1** Recognition core + MIDI + tests
- **M2** Lesson engine + scrolling sheet music
- **M3** Practice modes + onboarding
- **M4** Song library + persistence + family profiles
- **M5** Polish, accessibility, offline hardening
- **M6** Critic-driven iteration until benchmark wins
