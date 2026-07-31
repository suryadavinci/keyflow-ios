import Foundation

/// Sliding overlap buffer for feeding full FFT windows from small audio hops.
public struct AnalysisRingBuffer: Sendable {
    public let windowSize: Int
    public let hopSize: Int

    private var buffer: [Float]
    private var filled: Int

    public init(windowSize: Int, hopSize: Int) {
        self.windowSize = windowSize
        self.hopSize = hopSize
        self.buffer = [Float](repeating: 0, count: windowSize)
        self.filled = 0
    }

    public mutating func reset() {
        buffer = [Float](repeating: 0, count: windowSize)
        filled = 0
    }

    /// Append hop samples. Returns a full analysis window once enough samples have accumulated.
    public mutating func append(_ samples: [Float]) -> [Float]? {
        guard !samples.isEmpty else { return nil }

        if filled < windowSize {
            let toCopy = min(samples.count, windowSize - filled)
            buffer.replaceSubrange(filled..<(filled + toCopy), with: samples.prefix(toCopy))
            filled += toCopy
            if filled < windowSize { return nil }
            return buffer
        }

        // Shift left by hop and append new samples
        if hopSize < windowSize {
            buffer.replaceSubrange(0..<(windowSize - hopSize), with: buffer[hopSize..<windowSize])
        }
        let tailStart = windowSize - hopSize
        let toCopy = min(samples.count, hopSize)
        buffer.replaceSubrange(tailStart..<(tailStart + toCopy), with: samples.prefix(toCopy))
        return buffer
    }
}
