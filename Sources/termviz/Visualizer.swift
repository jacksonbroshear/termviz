import Accelerate
import Foundation

/// The key hints every mode shows in its bottom-left footer. Set once per frame by the visualizer.
enum Footer {
    static var keys = "m mode · a auto off · q quit"
}

/// Owns the per-frame state: reads samples, analyses them, eases the bars and draws.
final class Visualizer {
    static let fftSize = 4096

    private let ring: SampleRing
    private let spectrum = Spectrum(size: Visualizer.fftSize, sampleRate: Float(SystemAudioCapture.sampleRate))
    private var samples = [Float](repeating: 0, count: Visualizer.fftSize)
    private var decibels: [Float] = []
    private var shown: [Float] = []
    private var peaks: [Float] = []
    private var peakAge: [Float] = []

    /// Loudest recent band, in dB. The display's top edge follows it so quiet and loud music both fill the height.
    private var ceiling: Float = -30
    private var silentFor: Float = 0
    private let approach = ApproachScene()

    // Beat detection runs on a much shorter window than the bars, so hits are caught within a frame or two.
    private static let onsetSize = 1024
    private let onsetSpectrum = Spectrum(size: Visualizer.onsetSize, sampleRate: Float(SystemAudioCapture.sampleRate))
    private var lowHistory: [Float] = []
    private var highHistory: [Float] = []
    private var kickCooldown: Float = 0
    private var snapCooldown: Float = 0
    private var kick: Float = 0
    private var snap: Float = 0
    private let park = ParkScene()
    private let war = WarScene()
    private let trench = TrenchScene()
    private let glide = GlideScene()
    private let tracker = TrackerScene()
    private let classic = ClassicScene()
    private let milkdrop = MilkdropScene()
    private let avs = AVSScene()
    private let spinner = SpinnerScene()

    var renderer: Renderer
    var mode: Mode
    var themeIndex: Int
    private(set) var level: Float = -120

    /// When on, the display moves to the next mode every `cycleSeconds`.
    var autoCycle = false
    private(set) var cycleSeconds: Float = 20
    private var cycleElapsed: Float = 0

    init(ring: SampleRing, renderer: Renderer, mode: Mode, themeIndex: Int) {
        self.ring = ring
        self.renderer = renderer
        self.mode = mode
        self.themeIndex = themeIndex
    }

    var theme: Theme { Theme.all[themeIndex % Theme.all.count] }

    func nextTheme() { themeIndex = (themeIndex + 1) % Theme.all.count }

    func nextMode() {
        let modes = Mode.allCases
        mode = modes[(modes.firstIndex(of: mode)! + 1) % modes.count]
        cycleElapsed = 0
    }

    func toggleAutoCycle() {
        autoCycle.toggle()
        cycleElapsed = 0
    }

    /// Sets the time between automatic mode changes, kept between 5 seconds and 10 minutes.
    func setCycleSeconds(_ seconds: Float) {
        cycleSeconds = min(600, max(5, seconds))
    }

    /// Steps the interval by 5 seconds below a minute and by 15 above it.
    func adjustCycle(longer: Bool) {
        let step: Float = (longer ? cycleSeconds >= 60 : cycleSeconds > 60) ? 15 : 5
        setCycleSeconds(cycleSeconds + (longer ? step : -step))
        autoCycle = true
    }

    func frame(cols: Int, rows: Int, dt: Float) -> String {
        if autoCycle {
            cycleElapsed += dt
            if cycleElapsed >= cycleSeconds { nextMode() }
            Footer.keys = "m mode · a auto \(Int(cycleSeconds))s · -/+ time · q quit"
        } else {
            Footer.keys = "m mode · a auto off · q quit"
        }
        let layout = Layout(cols: cols)
        if shown.count != layout.count {
            decibels = [Float](repeating: -120, count: layout.count)
            shown = [Float](repeating: 0, count: layout.count)
            peaks = [Float](repeating: 0, count: layout.count)
            peakAge = [Float](repeating: 0, count: layout.count)
        }
        update(dt: dt)

        if mode == .approach {
            return approach.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .spinner {
            return spinner.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .winamp {
            return classic.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .milkdrop {
            return milkdrop.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .avs {
            return avs.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .trench {
            return trench.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .glide {
            return glide.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .tracker {
            return tracker.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .wargames {
            return war.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }
        if mode == .park {
            return park.render(cols: cols, rows: rows, dt: dt, features: features(), depth: renderer.depth, plain: renderer.plain)
        }

        var status = " termviz · \(mode.rawValue) · \(theme.name)    c colour · \(Footer.keys)"
        if silentFor > 1.5 { status += "    waiting for audio…" }
        return renderer.frame(cols: cols, rows: rows, layout: layout, bars: shown, peaks: peaks, mode: mode, theme: theme, status: status)
    }

    /// Average bar heights for the low, middle and high thirds of the spectrum.
    private func features() -> AudioFeatures {
        func mean(_ range: Range<Int>) -> Float {
            range.isEmpty ? 0 : shown[range].reduce(0, +) / Float(range.count)
        }
        let n = shown.count
        // Bass blends the average with the single loudest low bar, so a kick drum registers as a clear jump.
        let low = 0..<max(1, n / 4)
        let bass = 0.5 * mean(low) + 0.5 * (shown[low].max() ?? 0)
        return AudioFeatures(bass: bass, mid: mean(n / 4..<n * 3 / 5), high: mean(n * 3 / 5..<n), bands: shown, kick: kick, snap: snap, wave: Array(samples.suffix(1024)))
    }

    /// A hit is a frame whose energy stands well clear of the average of the last second or so.
    private func onset(_ energy: Float, history: inout [Float], cooldown: inout Float, ratio: Float, dt: Float) -> Float {
        cooldown -= dt
        var strength: Float = 0
        if history.count >= 20 {
            let average = history.reduce(0, +) / Float(history.count)
            if energy > 1e-6, energy > average * ratio, cooldown <= 0 {
                strength = min(1, 0.55 + 0.15 * (energy / max(average, 1e-9) - ratio))
                cooldown = 0.11
            }
        }
        history.append(energy)
        if history.count > 55 { history.removeFirst() }
        return strength
    }

    private func update(dt: Float) {
        ring.latest(into: &samples)
        onsetSpectrum.analyze(Array(samples[(samples.count - Self.onsetSize)...]))
        kick = onset(onsetSpectrum.energy(fromHz: 30, toHz: 190), history: &lowHistory, cooldown: &kickCooldown, ratio: 1.45, dt: dt)
        snap = onset(onsetSpectrum.energy(fromHz: 2500, toHz: 10000), history: &highHistory, cooldown: &snapCooldown, ratio: 1.6, dt: dt)
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        level = 20 * log10f(rms + 1e-9)
        let silent = level < -75
        silentFor = silent ? silentFor + dt : 0

        spectrum.analyze(samples)
        spectrum.bands(into: &decibels)

        let loudest = decibels.max() ?? -120
        if loudest > ceiling {
            ceiling += (loudest - ceiling) * min(1, dt * 18)
        } else {
            ceiling -= 2.5 * dt
        }
        ceiling = max(ceiling, -55)

        let range: Float = 42
        let floor = ceiling + 2 - range
        let attack = 1 - expf(-dt / 0.025)
        for i in 0..<shown.count {
            var target = silent ? 0 : min(1, max(0, (decibels[i] - floor) / range))
            target = powf(target, 1.8)

            if target >= shown[i] {
                shown[i] += (target - shown[i]) * attack
            } else {
                shown[i] = max(target, shown[i] - dt * (0.6 + 2.5 * shown[i]))
            }

            if shown[i] >= peaks[i] {
                peaks[i] = shown[i]
                peakAge[i] = 0
            } else {
                peakAge[i] += dt
                if peakAge[i] > 0.4 { peaks[i] -= dt * (0.5 + (peakAge[i] - 0.4) * 2.5) }
                peaks[i] = max(peaks[i], shown[i])
            }
        }
    }
}
