import Foundation

typealias Point = SIMD2<Float>

/// A drawing surface made of braille characters: each terminal cell holds a 2x4 grid of dots,
/// which is fine enough for vector-style line art. Each cell carries one colour.
struct DotCanvas {
    let cols: Int
    let rows: Int
    private(set) var bits: [UInt8]
    private(set) var colors: [UInt8]

    /// Braille dot masks indexed by (y % 4) * 2 + (x % 2).
    private static let masks: [UInt8] = [0x01, 0x08, 0x02, 0x10, 0x04, 0x20, 0x40, 0x80]

    init(cols: Int, rows: Int) {
        self.cols = cols
        self.rows = rows
        bits = [UInt8](repeating: 0, count: cols * rows)
        colors = [UInt8](repeating: 0, count: cols * rows)
    }

    var width: Float { Float(cols * 2) }
    var height: Float { Float(rows * 4) }

    mutating func plot(_ x: Int, _ y: Int, _ color: UInt8) {
        guard x >= 0, y >= 0, x < cols * 2, y < rows * 4 else { return }
        let cell = (y / 4) * cols + x / 2
        bits[cell] |= Self.masks[(y % 4) * 2 + x % 2]
        colors[cell] = color
    }

    /// Draws connected line segments. `dash` gives dot counts on and off; `phase` slides the dashes along the path.
    mutating func path(_ points: [Point], color: UInt8, closed: Bool = false, dash: (on: Int, off: Int)? = nil, phase: Int = 0) {
        guard points.count > 1 else { return }
        var counter = 0
        let segments = closed ? points.count : points.count - 1
        for i in 0..<segments {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            let steps = max(1, min(5000, Int(max(abs(b.x - a.x), abs(b.y - a.y)).rounded(.up))))
            let outside = (a.x < 0 && b.x < 0) || (a.y < 0 && b.y < 0) || (a.x > width && b.x > width) || (a.y > height && b.y > height)
            if outside {
                counter += steps
                continue
            }
            for s in 0..<steps {
                counter += 1
                if let dash {
                    let period = dash.on + dash.off
                    let position = ((counter + phase) % period + period) % period
                    if position >= dash.on { continue }
                }
                let p = a + (b - a) * (Float(s) / Float(steps))
                plot(Int(p.x.rounded()), Int(p.y.rounded()), color)
            }
        }
    }

    func character(col: Int, row: Int) -> (Character, UInt8) {
        let cell = row * cols + col
        guard bits[cell] != 0 else { return (" ", 0) }
        return (Character(UnicodeScalar(0x2800 + UInt32(bits[cell]))!), colors[cell])
    }
}

struct AudioFeatures {
    var bass: Float = 0
    var mid: Float = 0
    var high: Float = 0
    var bands: [Float] = []
    /// Strength of a drum hit detected on this frame (0 when there is none).
    var kick: Float = 0
    /// Strength of a sharp high-frequency hit (snare, hi-hat, clap) on this frame.
    var snap: Float = 0
    /// The most recent raw samples, oldest first, for drawing the waveform itself.
    var wave: [Float] = []
}

/// A retro navigation display: a slowly turning wireframe planet, a parking orbit around it,
/// and a corridor of nested frames marking the approach path. The music bends and twists the corridor.
final class ApproachScene {
    private enum Ink: UInt8, CaseIterable {
        case none, frame, dimBlue, cyan, green, lime, red, orange, white, teal
    }

    private static let inkColors: [RGB] = [
        RGB(r: 0, g: 0, b: 0),
        RGB(r: 50, g: 110, b: 255),
        RGB(r: 35, g: 70, b: 190),
        RGB(r: 90, g: 215, b: 255),
        RGB(r: 120, g: 255, b: 190),
        RGB(r: 215, g: 255, b: 140),
        RGB(r: 255, g: 85, b: 70),
        RGB(r: 255, g: 150, b: 70),
        RGB(r: 240, g: 255, b: 245),
        RGB(r: 40, g: 150, b: 170),
    ]

    private var time: Float = 0
    private var flow: Float = 0
    private var bass: Float = 0
    private var mid: Float = 0
    private var high: Float = 0
    /// Jumps to 1 on a bass hit and fades over a fraction of a second.
    private var pulse: Float = 0
    private var raw = AudioFeatures()

    /// Seconds for the ship marker to travel the approach path once.
    private let approachSeconds: Float = 32
    /// Seconds for one full turn of the planet.
    private let rotationSeconds: Float = 420

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        time += dt
        raw = features
        pulse = max(pulse * expf(-dt / 0.16), features.kick)
        let ease = 1 - expf(-dt / 0.14)
        bass += (features.bass - bass) * ease
        mid += (features.mid - mid) * ease
        high += (features.high - high) * ease
        flow += dt * (0.05 + 0.3 * (bass + mid) / 2 + 0.25 * pulse)

        guard cols >= 30, rows >= 10 else {
            let message = "window too small"
            return plain ? message + "\n" : "\u{1b}[H\u{1b}[2J" + message
        }

        let panelCols = cols >= 72 ? 22 : 0
        let viewCols = cols - 2 - (panelCols > 0 ? panelCols + 1 : 0)
        let viewRows = rows - 2
        var canvas = DotCanvas(cols: viewCols, rows: viewRows)
        let readout = draw(on: &canvas, bands: features.bands)
        let panel = panelCols > 0 ? panelLines(readout, width: panelCols) : []

        // Compose: border rows top and bottom, canvas in the middle, readout panel on the right.
        var lines: [[(Character, UInt8)]] = []
        lines.append(border(cols: cols, left: "┌", right: "┐", joint: "┬", jointAt: panelCols > 0 ? viewCols + 1 : nil, label: " ORBITAL APPROACH "))
        for row in 0..<viewRows {
            var line: [(Character, UInt8)] = [("│", Ink.frame.rawValue)]
            for col in 0..<viewCols { line.append(canvas.character(col: col, row: row)) }
            line.append(("│", Ink.frame.rawValue))
            if panelCols > 0 {
                let entry = row < panel.count ? panel[row] : ("", Ink.none)
                let padded = entry.0.padding(toLength: panelCols, withPad: " ", startingAt: 0)
                for ch in padded { line.append((ch, entry.1.rawValue)) }
                line.append(("│", Ink.frame.rawValue))
            }
            lines.append(line)
        }
        lines.append(border(cols: cols, left: "└", right: "┘", joint: "┴", jointAt: panelCols > 0 ? viewCols + 1 : nil, label: " ALIEN (1979) · \(Footer.keys) "))

        let codes = Self.inkColors.map { depth.foreground($0) }
        var out = plain ? "" : "\u{1b}[?2026h\u{1b}[H"
        out.reserveCapacity(cols * rows * 6)
        for (index, line) in lines.enumerated() {
            var current: UInt8 = 0
            for (ch, ink) in line {
                if !plain, ink != 0, ink != current {
                    out += codes[Int(ink)]
                    current = ink
                }
                out.append(ch)
            }
            if plain {
                out += "\n"
            } else {
                out += index < lines.count - 1 ? "\u{1b}[0m\r\n" : "\u{1b}[0m\u{1b}[?2026l"
            }
        }
        return out
    }

    private struct Readout {
        var secondsToOrbit: Float
        var correctionDegrees: Float
        var velocity: Float
        var burn: Float
        var bass: Float
        var mid: Float
        var high: Float
    }

    private func draw(on canvas: inout DotCanvas, bands: [Float]) -> Readout {
        let w = canvas.width
        let h = canvas.height

        // Planet: a large sphere mostly off the right edge, so only its curved limb is in view.
        let radius = h * 0.9
        let centre = Point(w * 0.64 + radius, h * 0.48)
        let rotation = time * 2 * .pi / rotationSeconds
        let tilt: Float = 0.35

        func surface(_ lat: Float, _ lon: Float) -> Point? {
            let x = cosf(lat) * sinf(lon + rotation)
            let y = sinf(lat)
            let z = cosf(lat) * cosf(lon + rotation)
            let tiltedY = y * cosf(tilt) - z * sinf(tilt)
            let tiltedZ = y * sinf(tilt) + z * cosf(tilt)
            guard tiltedZ > 0 else { return nil }
            return Point(centre.x + radius * x, centre.y - radius * tiltedY)
        }

        func drawSurface(_ coordinates: [(Float, Float)], ink: Ink) {
            var run: [Point] = []
            for (lat, lon) in coordinates {
                if let p = surface(lat, lon) {
                    run.append(p)
                } else {
                    canvas.path(run, color: ink.rawValue)
                    run.removeAll(keepingCapacity: true)
                }
            }
            canvas.path(run, color: ink.rawValue)
        }

        let degree = Float.pi / 180
        for k in 0..<12 {
            let lon = Float(k) * 30 * degree
            drawSurface(stride(from: Float(-88), through: 88, by: 4).map { ($0 * degree, lon) }, ink: .teal)
        }
        for lat in stride(from: Float(-60), through: 60, by: 30) {
            drawSurface(stride(from: Float(0), through: 360, by: 4).map { (lat * degree, $0 * degree) }, ink: .teal)
        }

        // Terrain contours: irregular loops fixed to the surface, so they drift past as the planet turns.
        for k in 0..<9 {
            let seed = Float(k) * 2.4
            let lat0 = sinf(seed * 1.7) * 38 * degree
            let lon0 = Float(k) * 40 * degree
            let size = (5 + 2.5 * sinf(seed * 3.1)) * degree
            var loop: [(Float, Float)] = []
            for step in 0...18 {
                let a = Float(step) / 18 * 2 * .pi
                let r = size * (0.75 + 0.2 * sinf(3 * a + seed) + 0.12 * sinf(5 * a + seed * 2))
                loop.append((lat0 + r * sinf(a), lon0 + r * cosf(a) / cosf(lat0)))
            }
            drawSurface(loop, ink: k % 3 == 0 ? .orange : .red)
        }

        func circle(_ r: Float, ink: Ink) {
            let points = (0...120).map { i -> Point in
                let a = Float(i) / 120 * 2 * .pi
                return Point(centre.x + r * cosf(a), centre.y + r * sinf(a))
            }
            canvas.path(points, color: ink.rawValue)
        }
        circle(radius * 1.045, ink: .dimBlue)
        circle(radius, ink: .cyan)

        // Parking orbit: a tilted ellipse around the planet. The far half is hidden where the planet covers it.
        let orbitA = radius * 1.14
        let orbitB = radius * 0.3
        let orbitTilt: Float = -0.16
        func orbit(_ angle: Float) -> Point {
            let x = orbitA * cosf(angle)
            let y = orbitB * sinf(angle)
            return Point(centre.x + x * cosf(orbitTilt) - y * sinf(orbitTilt), centre.y + x * sinf(orbitTilt) + y * cosf(orbitTilt))
        }
        var orbitRun: [Point] = []
        for i in 0...180 {
            let angle = Float(i) / 180 * 2 * .pi
            let p = orbit(angle)
            let offset = p - centre
            let front = sinf(angle) < 0
            if front || (offset * offset).sum() > radius * radius {
                orbitRun.append(p)
            } else {
                canvas.path(orbitRun, color: Ink.cyan.rawValue, dash: (5, 4))
                orbitRun.removeAll(keepingCapacity: true)
            }
        }
        canvas.path(orbitRun, color: Ink.cyan.rawValue, dash: (5, 4))

        // Approach path: a curve from the lower left that meets the orbit at its leftmost point.
        // The music moves the curve's control point, so the whole corridor leans and settles with the sound.
        let insertion = orbit(.pi)
        let start = Point(-w * 0.04, h * 0.74)
        let swayX = sinf(time * 0.45) * 0.025 + (mid - 0.25) * 0.34 + (high - 0.15) * 0.2
        let swayY = cosf(time * 0.31) * 0.03 - bass * 0.34 - pulse * 0.06
        let control = Point(insertion.x - w * (0.16 - swayX), insertion.y - h * (0.5 + swayY))
        func approach(_ u: Float) -> Point {
            let v = 1 - u
            return start * (v * v) + control * (2 * u * v) + insertion * (u * u)
        }

        // Uncorrected heading: where the ship would go without the turn onto the orbit.
        let heading = control - start
        canvas.path([start, start + heading * 3], color: Ink.dimBlue.rawValue, dash: (3, 5))

        // Corridor: frames flow from the orbit toward the viewer, growing and twisting as they come.
        let frames = 9
        let phase = flow - flow.rounded(.down)
        let twist = 0.9 + 2.6 * mid + 0.25 * sinf(time * 0.23)
        for i in 0..<frames {
            let depth = (Float(i) + phase) / Float(frames)
            let band = bands.isEmpty ? 0 : bands[min(bands.count - 1, i * bands.count / frames)]
            let side = h * 0.07 * powf(11.5, depth) * (1 + 0.16 * pulse + 0.22 * band)
            let middle = approach(1 - 0.56 * depth)
            let angle = time * 0.07 + (1 - depth) * twist + band * 0.9
            let c = cosf(angle) * side / 2
            let s = sinf(angle) * side / 2
            let corners = [
                middle + Point(c - s, s + c),
                middle + Point(-c - s, -s + c),
                middle + Point(-c + s, -s - c),
                middle + Point(c + s, s - c),
            ]
            var ink: Ink = depth < 0.07 || depth > 0.95 ? .dimBlue : (depth < 0.4 ? .cyan : (depth < 0.72 ? .green : .lime))
            if band > 0.7 || (pulse > 0.6 && i % 3 == 0) { ink = .white }
            canvas.path(corners, color: ink.rawValue, closed: true)
        }

        // The approach vector itself, with dashes marching toward the planet.
        let vector = (0...48).map { approach(Float($0) / 48) }
        canvas.path(vector, color: Ink.white.rawValue, dash: (6, 4), phase: -Int(time * 14))

        // Ship marker travelling the path, then registration crosses in the corners.
        let progress = (time / approachSeconds).truncatingRemainder(dividingBy: 1)
        let ship = approach(progress)
        let size: Float = 3.5 + (sinf(time * 6) > 0 ? 1 : 0) + 4 * pulse
        canvas.path([ship + Point(0, -size), ship + Point(size, 0), ship + Point(0, size), ship + Point(-size, 0)], color: Ink.lime.rawValue, closed: true)

        let arm = min(w, h) * 0.05
        for corner in [Point(w * 0.08, h * 0.12), Point(w * 0.92, h * 0.12), Point(w * 0.08, h * 0.88), Point(w * 0.92, h * 0.88)] {
            canvas.path([corner - Point(arm, 0), corner + Point(arm, 0)], color: Ink.frame.rawValue)
            canvas.path([corner - Point(0, arm), corner + Point(0, arm)], color: Ink.frame.rawValue)
        }

        return Readout(
            secondsToOrbit: (1 - progress) * approachSeconds,
            correctionDegrees: swayX * 60,
            velocity: 7.2 + 1.6 * (bass + mid + high) / 3,
            burn: bass,
            bass: raw.bass,
            mid: raw.mid,
            high: raw.high
        )
    }

    private func panelLines(_ r: Readout, width: Int) -> [(String, Ink)] {
        func meter(_ value: Float) -> String {
            let filled = min(10, max(0, Int((value * 10).rounded())))
            return String(repeating: "█", count: filled) + String(repeating: "░", count: 10 - filled)
        }
        let seconds = Int(r.secondsToOrbit)
        return [
            ("", .none),
            (" TIME TO ORBIT", .frame),
            (String(format: "  T-00:%02d:%02d", seconds / 60, seconds % 60), .cyan),
            ("", .none),
            (" PRESENT VELOCITY", .frame),
            (String(format: "  %.2f KM/S", r.velocity), .cyan),
            ("", .none),
            (" ATTITUDE", .frame),
            (" CORRECTION", .frame),
            (String(format: "  %+.1f DEG", r.correctionDegrees), .lime),
            ("", .none),
            (" RETRO BURN", .frame),
            (String(format: "  %.2f SEC", r.burn), .orange),
            ("", .none),
            (" SIGNAL", .frame),
            ("  LO " + meter(r.bass), .red),
            ("  MD " + meter(r.mid), .green),
            ("  HI " + meter(r.high), .cyan),
            ("", .none),
            (" AUTO-NAV  ENGAGED", .frame),
        ]
    }

    private func border(cols: Int, left: Character, right: Character, joint: Character, jointAt: Int?, label: String) -> [(Character, UInt8)] {
        var line = [(Character, UInt8)](repeating: ("─", Ink.frame.rawValue), count: cols)
        line[0].0 = left
        line[cols - 1].0 = right
        if let jointAt, jointAt < cols - 1 { line[jointAt].0 = joint }
        for (offset, ch) in label.enumerated() where offset + 2 < cols - 1 {
            line[offset + 2] = (ch, Ink.cyan.rawValue)
        }
        return line
    }
}
