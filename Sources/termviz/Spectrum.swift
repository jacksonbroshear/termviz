import Accelerate
import Foundation

/// Turns a window of samples into log-spaced frequency bands in decibels.
final class Spectrum {
    let size: Int
    let sampleRate: Float

    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private var window: [Float]
    private var windowed: [Float]
    private let realp: UnsafeMutablePointer<Float>
    private let imagp: UnsafeMutablePointer<Float>
    private var magnitudes: [Float]

    init(size: Int, sampleRate: Float) {
        precondition(size > 0 && size & (size - 1) == 0, "FFT size must be a power of two")
        self.size = size
        self.sampleRate = sampleRate
        log2n = vDSP_Length(size.trailingZeroBitCount)
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: size)
        vDSP_hann_window(&window, vDSP_Length(size), Int32(vDSP_HANN_DENORM))
        windowed = [Float](repeating: 0, count: size)
        realp = .allocate(capacity: size / 2)
        imagp = .allocate(capacity: size / 2)
        magnitudes = [Float](repeating: 0, count: size / 2)
    }

    /// Computes magnitudes scaled so that a full-scale sine reads 1.0.
    func analyze(_ samples: [Float]) {
        precondition(samples.count == size)
        let half = vDSP_Length(size / 2)
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(size))
        var split = DSPSplitComplex(realp: realp, imagp: imagp)
        windowed.withUnsafeBytes { raw in
            vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, half)
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
        var scale = 2 / Float(size)
        magnitudes.withUnsafeMutableBufferPointer { out in
            vDSP_zvabs(&split, 1, out.baseAddress!, 1, half)
            vDSP_vsmul(out.baseAddress!, 1, &scale, out.baseAddress!, 1, half)
        }
    }

    /// Total energy between two frequencies, from the last `analyze` call.
    func energy(fromHz: Float, toHz: Float) -> Float {
        let binHz = sampleRate / Float(size)
        let lower = max(1, Int(fromHz / binHz))
        let upper = min(size / 2 - 1, max(lower, Int(toHz / binHz)))
        var sum: Float = 0
        for bin in lower...upper { sum += magnitudes[bin] * magnitudes[bin] }
        return sum
    }

    /// Fills `out` with one decibel value per band, low frequencies first.
    /// `tilt` adds decibels per octave above 1 kHz, because music carries far more energy in the bass.
    func bands(into out: inout [Float], minHz: Float = 40, maxHz: Float = 16_000, tilt: Float = 3) {
        let count = out.count
        guard count > 0 else { return }
        let binHz = sampleRate / Float(size)
        let top = min(maxHz, sampleRate / 2 * 0.95)
        let ratio = top / minHz
        let lastBin = size / 2 - 2

        for i in 0..<count {
            let f0 = minHz * powf(ratio, Float(i) / Float(count))
            let f1 = minHz * powf(ratio, Float(i + 1) / Float(count))
            let b0 = f0 / binHz
            let b1 = f1 / binHz
            var magnitude: Float = 0
            if b1 - b0 < 1.5 {
                // Band is narrower than the FFT resolution: interpolate between the two nearest bins.
                let centre = min(Float(lastBin), (b0 + b1) / 2)
                let lower = Int(centre)
                let fraction = centre - Float(lower)
                magnitude = magnitudes[lower] * (1 - fraction) + magnitudes[lower + 1] * fraction
            } else {
                let lower = min(lastBin, Int(b0.rounded(.up)))
                let upper = min(lastBin, max(lower, Int(b1.rounded(.down))))
                for bin in lower...upper { magnitude = max(magnitude, magnitudes[bin]) }
            }
            let centreHz = (f0 * f1).squareRoot()
            out[i] = 20 * log10f(magnitude + 1e-9) + tilt * log2f(centreHz / 1000)
        }
    }
}
