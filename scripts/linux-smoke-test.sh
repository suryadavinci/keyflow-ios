#!/usr/bin/env bash
# Linux cloud-agent smoke test: fixture generation + core SwiftPM tests.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export PATH="/opt/swift/usr/bin:${PATH:-}"

if ! command -v swift >/dev/null 2>&1; then
  echo "[smoke] Swift not found. Run: bash scripts/setup-dev-environment.sh"
  exit 1
fi

echo "[smoke] Generating recognition WAV fixtures..."
swift scripts/generate-test-tones.swift

echo "[smoke] Running core recognition + lesson tests..."
swift test --parallel --filter 'YINPitchDetectorTests|HarmonicAnalyzerTests|NoteTrackerTests|AnalysisRingBufferTests|LessonEngineTests|ScoreTests|NoteMatcherTests/testCorrectMatchUsesPlaybackEpoch|NoteMatcherTests/testPlayheadTimeDoesNotSkewMatching|NoteMatcherTests/testWrongPitchAtScoreTime|AdaptivePracticeTests|MusicXMLParserTests|SongLibraryTests'

echo "[smoke] All core tests passed."
