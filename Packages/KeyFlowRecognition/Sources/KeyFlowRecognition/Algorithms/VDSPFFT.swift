import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

/// Real-valued FFT magnitude spectrum using vDSP when Accelerate is available.
public final class VDSPFFT: @unchecked Sendable {
    public let fftSize: Int

    #if canImport(Accelerate)
    private let fft: vDSP.FFT<DSPSplitComplex>
    private var realp: [Float]
    private var imagp: [Float]
    #endif

    public init(fftSize: Int) {
        self.fftSize = fftSize
        #if canImport(Accelerate)
        let log2n = vDSP_Length(log2(Double(fftSize)))
        self.fft = vDSP.FFT(log2n: log2n, radix: .radix2, ofType: DSPSplitComplex.self)!
        self.realp = [Float](repeating: 0, count: fftSize / 2)
        self.imagp = [Float](repeating: 0, count: fftSize / 2)
        #endif
    }

    /// Hann-windowed magnitude spectrum for the given samples.
    public func magnitudes(from samples: [Float], hannWindow: Bool = true, binRange: ClosedRange<Int>? = nil) -> [Float] {
        var padded = paddedSamples(from: samples)
        if hannWindow {
            Self.applyHannWindow(&padded)
        }
        return computeMagnitudes(padded: padded, binRange: binRange)
    }

    public static func applyHannWindow(_ samples: inout [Float]) {
        let count = samples.count
        guard count > 1 else { return }
        let denominator = Float(count - 1)
        for i in 0..<count {
            let window = 0.5 * (1 - cos(2 * Float.pi * Float(i) / denominator))
            samples[i] *= window
        }
    }

    private func paddedSamples(from samples: [Float]) -> [Float] {
        if samples.count == fftSize { return samples }
        if samples.count < fftSize {
            var padded = samples
            padded += [Float](repeating: 0, count: fftSize - samples.count)
            return padded
        }
        return Array(samples.prefix(fftSize))
    }

    private func computeMagnitudes(padded: [Float], binRange: ClosedRange<Int>?) -> [Float] {
        let binCount = fftSize / 2
        var magnitudes = [Float](repeating: 0, count: binCount)

        #if canImport(Accelerate)
        var input = padded
        realp.withUnsafeMutableBufferPointer { realBP in
            imagp.withUnsafeMutableBufferPointer { imagBP in
                var splitComplex = DSPSplitComplex(realp: realBP.baseAddress!, imagp: imagBP.baseAddress!)
                // Pack real samples into split-complex form, then run a complex FFT.
                let complexCount = fftSize / 2
                input.withUnsafeMutableBufferPointer { inputBP in
                    inputBP.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: complexCount) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &splitComplex, 1, vDSP_Length(complexCount))
                    }
                }
                fft.forward(input: splitComplex, output: &splitComplex)
                vDSP.absolute(splitComplex, result: &magnitudes)
            }
        }
        #else
        let range = binRange ?? 1...(binCount - 1)
        for k in range {
            var real: Float = 0
            var imag: Float = 0
            let omega = 2 * Float.pi * Float(k) / Float(fftSize)
            for n in 0..<fftSize {
                real += padded[n] * cos(omega * Float(n))
                imag -= padded[n] * sin(omega * Float(n))
            }
            magnitudes[k] = sqrt(real * real + imag * imag)
        }
        #endif

        return magnitudes
    }
}
