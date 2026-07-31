#!/usr/bin/env swift
// Generates WAV test fixtures for KeyFlowRecognition benchmarks.
// Usage: swift scripts/generate-test-tones.swift [output-directory]

import Foundation

let sampleRate: UInt32 = 44100
let bitsPerSample: UInt16 = 16
let numChannels: UInt16 = 1

struct ToneGenerator {
    let sampleRate: Double

    func pianoLikeTone(frequency: Double, duration: Double, amplitude: Float = 0.5) -> [Float] {
        let count = Int(sampleRate * duration)
        return (0..<count).map { i in
            let t = Double(i) / sampleRate
            let fundamental = sin(2 * .pi * frequency * t)
            let h2 = 0.5 * sin(2 * .pi * frequency * 2 * t)
            let h3 = 0.25 * sin(2 * .pi * frequency * 3 * t)
            return Float(fundamental + h2 + h3) * amplitude
        }
    }

    func sineTone(frequency: Double, duration: Double, amplitude: Float = 0.7) -> [Float] {
        let count = Int(sampleRate * duration)
        return (0..<count).map { i in
            Float(sin(2 * .pi * frequency * Double(i) / sampleRate)) * amplitude
        }
    }

    func silence(duration: Double) -> [Float] {
        [Float](repeating: 0, count: Int(sampleRate * duration))
    }

    func combine(_ tones: [[Float]]) -> [Float] {
        guard let longest = tones.map(\.count).max(), longest > 0 else { return [] }
        var combined = [Float](repeating: 0, count: longest)
        let scale = Float(1.0 / Double(max(1, tones.count)))
        for tone in tones {
            for i in 0..<min(tone.count, longest) {
                combined[i] += tone[i] * scale
            }
        }
        return combined
    }

    func midiFrequency(_ pitch: Int) -> Double {
        440.0 * pow(2.0, Double(pitch - 69) / 12.0)
    }
}

func writeWAV(url: URL, samples: [Float]) throws {
    var pcm = Data(capacity: samples.count * 2)
    for sample in samples {
        let clamped = max(-1, min(1, sample))
        let intSample = Int16(clamped * Float(Int16.max))
        var le = intSample.littleEndian
        withUnsafeBytes(of: &le) { pcm.append(contentsOf: $0) }
    }

    let byteRate = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
    let blockAlign = numChannels * bitsPerSample / 8
    let dataSize = UInt32(pcm.count)
    let chunkSize = 36 + dataSize

    var header = Data()
    header.append(contentsOf: "RIFF".utf8)
    header.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Data($0) })
    header.append(contentsOf: "WAVE".utf8)
    header.append(contentsOf: "fmt ".utf8)
    header.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Data($0) })
    header.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) })
    header.append(contentsOf: withUnsafeBytes(of: numChannels.littleEndian) { Data($0) })
    header.append(contentsOf: withUnsafeBytes(of: sampleRate.littleEndian) { Data($0) })
    header.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Data($0) })
    header.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Data($0) })
    header.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Data($0) })
    header.append(contentsOf: "data".utf8)
    header.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Data($0) })

    var fileData = header
    fileData.append(pcm)
    try fileData.write(to: url)
}

let outputDir = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    : URL(fileURLWithPath: "Packages/KeyFlowRecognition/Tests/KeyFlowRecognitionTests/Fixtures", isDirectory: true)

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let gen = ToneGenerator(sampleRate: Double(sampleRate))

let fixtures: [(name: String, samples: [Float])] = [
    ("middle_c", gen.pianoLikeTone(frequency: 261.63, duration: 0.5)),
    ("a440", gen.sineTone(frequency: 440, duration: 0.5)),
    ("c_major_chord", gen.combine([
        gen.pianoLikeTone(frequency: gen.midiFrequency(60), duration: 0.6),
        gen.pianoLikeTone(frequency: gen.midiFrequency(64), duration: 0.6),
        gen.pianoLikeTone(frequency: gen.midiFrequency(67), duration: 0.6),
    ])),
    ("melody_cdeg", {
        var melody: [Float] = []
        for pitch in [60, 62, 64, 67] {
            melody += gen.sineTone(frequency: gen.midiFrequency(pitch), duration: 0.3)
            melody += gen.silence(duration: 0.05)
        }
        return melody
    }()),
    ("f_major_chord", gen.combine([
        gen.pianoLikeTone(frequency: gen.midiFrequency(65), duration: 0.6),
        gen.pianoLikeTone(frequency: gen.midiFrequency(69), duration: 0.6),
        gen.pianoLikeTone(frequency: gen.midiFrequency(72), duration: 0.6),
    ])),
]

for fixture in fixtures {
    let url = outputDir.appendingPathComponent("\(fixture.name).wav")
    try writeWAV(url: url, samples: fixture.samples)
    print("Wrote \(url.path) (\(fixture.samples.count) samples)")
}

print("Generated \(fixtures.count) WAV fixtures in \(outputDir.path)")
