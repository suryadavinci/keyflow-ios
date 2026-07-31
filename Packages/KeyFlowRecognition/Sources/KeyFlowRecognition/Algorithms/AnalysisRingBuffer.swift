import Foundation

/// Sliding overlap buffer for feeding full FFT windows from small audio hops.
public struct AnalysisRingBuffer: Sendable {
    public let windowSize: Int
    public let hopSize: Int

    private var buffer: [Float]
    private var filled: Int
    private var pending: [Float]

    public init(windowSize: Int, hopSize: Int) {
        self.windowSize = windowSize
        self.hopSize = hopSize
        self.buffer = [Float](repeating: 0, count: windowSize)
        self.filled = 0
        self.pending = []
    }

    public mutating func reset(prefill: Bool = true) {
        buffer = [Float](repeating: 0, count: windowSize)
        filled = prefill ? windowSize : 0
        pending = []
    }

    /// Append samples. Returns a full analysis window once enough samples have accumulated.
    public mutating func append(_ samples: [Float]) -> [Float]? {
        pending.append(contentsOf: samples)
        var output: [Float]?

        while pending.count >= hopSize {
            let hop = Array(pending.prefix(hopSize))
            pending.removeFirst(hopSize)

            if filled < windowSize {
                let toCopy = min(hop.count, windowSize - filled)
                buffer.replaceSubrange(filled..<(filled + toCopy), with: hop.prefix(toCopy))
                filled += toCopy
                if filled < windowSize { continue }
                output = buffer
            } else {
                if hopSize < windowSize {
                    buffer.replaceSubrange(0..<(windowSize - hopSize), with: buffer[hopSize..<windowSize])
                }
                let tailStart = windowSize - hopSize
                buffer.replaceSubrange(tailStart..<(tailStart + hop.count), with: hop)
                output = buffer
            }
        }

        return output
    }

    public var latestHop: [Float] {
        if pending.count >= hopSize {
            return Array(pending.suffix(hopSize))
        }
        if filled >= hopSize {
            return Array(buffer.suffix(hopSize))
        }
        return []
    }
}
