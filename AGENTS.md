# KeyFlow — Agent Development Guide

KeyFlow is a native **iOS piano-learning app** (Swift 5.9, SwiftUI, SwiftData). There is no backend; all logic runs on-device.

## Cursor Cloud specific instructions

### Platform split

| Environment | What works |
|-------------|------------|
| **macOS + Xcode 15+** | Full workflow: `xcodegen generate`, `xcodebuild build/test`, iOS Simulator, app UI |
| **Linux (Cloud Agent VM)** | SwiftPM package tests for core algorithms (`swift test`), WAV fixture generation (`swift scripts/generate-test-tones.swift`). **Cannot** build or run the iOS app or Simulator. |

### Linux Cloud Agent workflow

Swift is installed at `/opt/swift` (5.10.1). Ensure `PATH` includes `/opt/swift/usr/bin`.

```bash
# Quick smoke test (fixtures + core SPM tests)
bash scripts/linux-smoke-test.sh

# Full SPM test suite (Linux subset of targets; see Package.swift #if os(Linux))
swift test --parallel

# Recognition benchmarks (same as CI job recognition-benchmark)
swift test --filter RecognitionBenchmarkTests

# Generate WAV fixtures for recognition tests
swift scripts/generate-test-tones.swift
```

**Linux SPM notes:**
- Root `Package.swift` omits `KeyFlowDesign` and `KeyFlowStorage` on Linux (SwiftUI/SwiftData).
- `KeyFlowMusic` excludes `Views/` on Linux; `NoteFeedback` lives in `Models/NoteFeedback.swift`.
- Combine shims in `Packages/*/Support/CombineShims.swift` enable `@Published` / `ObservableObject` on Linux.
- Three tests may fail on Linux due to numeric/FFT differences vs Accelerate on macOS: `testSchedulesFourFourDownbeats`, `testExpectedNoteTimingRespectsTempoMultiplier`, `testChordProgressionAccuracy`. Core recognition tests (YIN, harmonics, note tracker) pass.

### macOS workflow

```bash
brew install xcodegen
xcodegen generate
open KeyFlow.xcodeproj

# Build + run tests on Simulator (matches .github/workflows/ios-ci.yml)
xcodebuild build -scheme KeyFlow \
  -destination 'platform=iOS Simulator,name=iPhone 15' \
  CODE_SIGNING_ALLOWED=NO

xcodebuild test -scheme KeyFlow \
  -destination 'platform=iOS Simulator,name=iPhone 15' \
  CODE_SIGNING_ALLOWED=NO

swift test --parallel
```

Or run the all-in-one setup script:

```bash
bash scripts/setup-dev-environment.sh
```

### Auto-build hooks

Cursor agent hooks in `.cursor/hooks/` run `xcodegen` + `xcodebuild` after edits on **macOS only**. They fall back to SwiftPM when no Simulator is available.

### Services

No external services to start. Optional for manual E2E: microphone or USB/BLE MIDI keyboard on a physical device or Simulator.

### Key paths

- App entry: `KeyFlow/App/KeyFlowApp.swift`
- Recognition pipeline: `Packages/KeyFlowRecognition/`
- Lesson engine: `Packages/KeyFlowLessons/`
- CI reference: `.github/workflows/ios-ci.yml`
