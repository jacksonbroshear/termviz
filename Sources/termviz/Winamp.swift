import Foundation

// MARK: - Pixel feedback engine

/// A full-colour pixel image drawn with half-block characters (two pixels per terminal cell).
/// It supports the trick the Geiss, AVS and MilkDrop plug-ins were built on: draw a little into the image,
/// then each frame replace the image with a slightly warped, slightly faded copy of itself.
struct PixelField {
    let width: Int
    let height: Int
    private var r: [Float]
    private var g: [Float]
    private var b: [Float]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        r = [Float](repeating: 0, count: width * height)
        g = r
        b = r
    }

    /// Longest half-extent in pixels; drawing coordinates run about -1...1 on the short axis.
    var scale: Float { Float(min(width, height)) / 2 }

    private func pixel(_ p: Point) -> Point {
        Point(Float(width) / 2 + p.x * scale, Float(height) / 2 + p.y * scale)
    }

    /// Replaces every pixel with the faded colour found at `source(position)` in the old image.
    mutating func warp(decay: Float, source: (Point) -> Point) {
        var nr = r, ng = g, nb = b
        for y in 0..<height {
            for x in 0..<width {
                let here = Point((Float(x) - Float(width) / 2) / scale, (Float(y) - Float(height) / 2) / scale)
                let from = pixel(source(here))
                let x0 = Int(from.x.rounded(.down))
                let y0 = Int(from.y.rounded(.down))
                let i = y * width + x
                guard x0 >= 0, y0 >= 0, x0 < width - 1, y0 < height - 1 else {
                    nr[i] = 0
                    ng[i] = 0
                    nb[i] = 0
                    continue
                }
                let fx = from.x - Float(x0)
                let fy = from.y - Float(y0)
                let a = y0 * width + x0
                let w00 = (1 - fx) * (1 - fy) * decay
                let w10 = fx * (1 - fy) * decay
                let w01 = (1 - fx) * fy * decay
                let w11 = fx * fy * decay
                nr[i] = r[a] * w00 + r[a + 1] * w10 + r[a + width] * w01 + r[a + width + 1] * w11
                ng[i] = g[a] * w00 + g[a + 1] * w10 + g[a + width] * w01 + g[a + width + 1] * w11
                nb[i] = b[a] * w00 + b[a + 1] * w10 + b[a + width] * w01 + b[a + width + 1] * w11
            }
        }
        r = nr
        g = ng
        b = nb
    }

    mutating func add(_ p: Point, _ color: RGB) {
        let at = pixel(p)
        let x = Int(at.x.rounded())
        let y = Int(at.y.rounded())
        guard x >= 0, y >= 0, x < width, y < height else { return }
        let i = y * width + x
        r[i] = min(255, r[i] + color.r)
        g[i] = min(255, g[i] + color.g)
        b[i] = min(255, b[i] + color.b)
    }

    mutating func line(_ from: Point, _ to: Point, _ color: RGB) {
        let delta = (to - from) * scale
        let steps = max(1, min(2000, Int(max(abs(delta.x), abs(delta.y)).rounded(.up))))
        for s in 0...steps { add(from + (to - from) * (Float(s) / Float(steps)), color) }
    }

    /// Lifts the whole image toward white, for an on-beat flash.
    mutating func flash(_ amount: Float) {
        for i in r.indices {
            r[i] = min(255, r[i] + amount)
            g[i] = min(255, g[i] + amount)
            b[i] = min(255, b[i] + amount)
        }
    }

    func render(depth: ColorDepth, plain: Bool, footer: String) -> String {
        let cellRows = height / 2
        var out = plain ? "" : "\u{1b}[?2026h\u{1b}[H"
        out.reserveCapacity(width * cellRows * 12)
        let ramp = Array(" .:-=+*#%@")

        // Colours are rounded to steps of 8 so neighbouring cells often share a code and it can be skipped.
        func key(_ i: Int) -> Int {
            (Int(r[i]) >> 3) << 10 | (Int(g[i]) >> 3) << 5 | (Int(b[i]) >> 3)
        }
        func code(_ key: Int, background: Bool) -> String {
            let red = (key >> 10) << 3, green = ((key >> 5) & 31) << 3, blue = (key & 31) << 3
            let lead = background ? 48 : 38
            switch depth {
            case .truecolor:
                return "\u{1b}[\(lead);2;\(red);\(green);\(blue)m"
            case .ansi256:
                func level(_ v: Int) -> Int { min(5, (v * 5 + 127) / 255) }
                return "\u{1b}[\(lead);5;\(16 + 36 * level(red) + 6 * level(green) + level(blue))m"
            }
        }

        for row in 0..<cellRows {
            var lastTop = -1
            var lastBottom = -1
            for col in 0..<width {
                let top = (row * 2) * width + col
                let bottom = top + width
                if plain {
                    let light = (r[top] + g[top] + b[top] + r[bottom] + g[bottom] + b[bottom]) / (6 * 255)
                    out.append(ramp[min(ramp.count - 1, Int(light * Float(ramp.count)))])
                    continue
                }
                let topKey = key(top)
                let bottomKey = key(bottom)
                if topKey != lastTop {
                    out += code(topKey, background: false)
                    lastTop = topKey
                }
                if bottomKey != lastBottom {
                    out += code(bottomKey, background: true)
                    lastBottom = bottomKey
                }
                out += "▀"
            }
            out += plain ? "\n" : "\u{1b}[0m\r\n"
        }
        out += plain ? footer + "\n" : "\u{1b}[2m" + footer + "\u{1b}[0m\u{1b}[K\u{1b}[?2026l"
        return out
    }
}

/// Converts a hue (0...1, wrapping) at full saturation to a colour of the given brightness (0...255).
private func hue(_ h: Float, _ brightness: Float) -> RGB {
    let x = (h - h.rounded(.down)) * 6
    let f = x - x.rounded(.down)
    let rising = f * brightness, falling = (1 - f) * brightness
    switch Int(x) {
    case 0: return RGB(r: brightness, g: rising, b: 0)
    case 1: return RGB(r: falling, g: brightness, b: 0)
    case 2: return RGB(r: 0, g: brightness, b: rising)
    case 3: return RGB(r: 0, g: falling, b: brightness)
    case 4: return RGB(r: rising, g: 0, b: brightness)
    default: return RGB(r: brightness, g: 0, b: falling)
    }
}

// MARK: - MilkDrop

/// MilkDrop (2001) and its ancestor Geiss (1998): the live waveform is drawn into the image, and the image
/// keeps zooming, turning and rippling into itself, so the sound leaves liquid trails that bloom outward.
final class MilkdropScene {
    private var field = PixelField(width: 2, height: 2)
    private var time: Float = 0
    private var colour: Float = 0
    private var pulse: Float = 0
    private var bass: Float = 0
    private var mid: Float = 0
    private var circular = false
    private var spin: Float = 1

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        guard cols >= 20, rows >= 8 else { return plain ? "window too small\n" : "\u{1b}[H\u{1b}[2Jwindow too small" }
        if field.width != cols || field.height != (rows - 1) * 2 { field = PixelField(width: cols, height: (rows - 1) * 2) }

        time += dt
        pulse = max(pulse * expf(-dt / 0.2), features.kick)
        bass += (features.bass - bass) * (1 - expf(-dt / 0.12))
        mid += (features.mid - mid) * (1 - expf(-dt / 0.12))
        colour += dt * 0.05 + features.kick * 0.09
        // Every so often a strong hit changes the "preset": line or ring waveform, and the direction of turn.
        if features.kick > 0.8, Int(time * 3) % 5 == 0 {
            circular.toggle()
            spin = -spin
        }

        let frames = dt * 60
        let zoom = powf(1.012 + 0.03 * bass + 0.05 * pulse, frames)
        let turn = spin * (0.008 + 0.03 * mid) * frames
        let (sine, cosine) = (sinf(turn), cosf(turn))
        let now = time
        field.warp(decay: powf(0.955, frames)) { p in
            let ripple = Point(sinf(p.y * 4.5 + now * 1.3), cosf(p.x * 4.5 + now * 1.1)) * 0.012
            let q = p / zoom
            return Point(q.x * cosine - q.y * sine, q.x * sine + q.y * cosine) + ripple
        }

        let wave = features.wave
        if wave.count > 1 {
            let aspect = Float(field.width) / Float(field.height)
            let points = 160
            var previous: Point?
            for i in 0...points {
                let sample = wave[i * (wave.count - 1) / points]
                let t = Float(i) / Float(points)
                let p: Point
                if circular {
                    let angle = t * 2 * .pi + now * 0.4
                    let radius = 0.42 + sample * 0.5
                    p = Point(cosf(angle), sinf(angle)) * radius
                } else {
                    p = Point((t * 2 - 1) * aspect * 0.8, sample * 0.75)
                }
                if let previous { field.line(previous, p, hue(colour + t * 0.35, 150 + 105 * pulse)) }
                previous = p
            }
        }
        return field.render(depth: depth, plain: plain, footer: " MILKDROP (2001) · \(Footer.keys)")
    }
}

// MARK: - AVS

/// Advanced Visualization Studio, in the spirit of its stock presets: a ring "superscope" traced from the
/// waveform, pulled into a spiral by a rotating blur, with the whole picture flashing on the beat.
final class AVSScene {
    private var field = PixelField(width: 2, height: 2)
    private var time: Float = 0
    private var pulse: Float = 0
    private var bass: Float = 0
    private var hot = false
    private var dots: [(position: Point, velocity: Point)] = []

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        guard cols >= 20, rows >= 8 else { return plain ? "window too small\n" : "\u{1b}[H\u{1b}[2Jwindow too small" }
        if field.width != cols || field.height != (rows - 1) * 2 { field = PixelField(width: cols, height: (rows - 1) * 2) }

        time += dt
        pulse = max(pulse * expf(-dt / 0.2), features.kick)
        bass += (features.bass - bass) * (1 - expf(-dt / 0.12))
        if features.kick > 0 { hot.toggle() }

        // Rotating blur toward the centre: everything spirals inward and fades.
        let frames = dt * 60
        let shrink = powf(1.035 + 0.03 * bass, frames)
        let turn = 0.035 * frames
        let (sine, cosine) = (sinf(turn), cosf(turn))
        field.warp(decay: powf(0.93, frames)) { p in
            let q = p * shrink
            return Point(q.x * cosine - q.y * sine, q.x * sine + q.y * cosine)
        }
        if features.kick > 0 { field.flash(26 * features.kick) }

        // Ring superscope.
        let wave = features.wave
        if wave.count > 1 {
            let points = 200
            var previous: Point?
            let base: Float = 0.6 + 0.12 * bass + 0.1 * pulse
            for i in 0...points {
                let t = Float(i) / Float(points)
                let sample = wave[i * (wave.count - 1) / points]
                let angle = t * 2 * .pi
                let p = Point(cosf(angle), sinf(angle)) * (base + sample * 0.4)
                let color = hot ? RGB(r: 255, g: 120 + 100 * t, b: 40) : RGB(r: 40, g: 150 + 80 * t, b: 255)
                if let previous { field.line(previous, p, color) }
                previous = p
            }
        }

        // Sharp high hits throw sparks outward from the middle.
        if features.snap > 0 {
            for _ in 0..<6 {
                let angle = Float.random(in: 0..<(2 * .pi))
                dots.append((Point(0, 0), Point(cosf(angle), sinf(angle)) * Float.random(in: 0.8...1.6)))
            }
            if dots.count > 60 { dots.removeFirst(dots.count - 60) }
        }
        dots = dots.map { ($0.position + $0.velocity * dt, $0.velocity) }.filter { abs($0.position.x) < 3 && abs($0.position.y) < 1.2 }
        for dot in dots { field.add(dot.position, RGB(r: 255, g: 255, b: 255)) }

        return field.render(depth: depth, plain: plain, footer: " WINAMP AVS · \(Footer.keys)")
    }
}

// MARK: - Classic analyzer

/// The Winamp main-window display, enlarged: a chunky spectrum analyzer that runs green at the bottom through
/// yellow to red at the top, with pale peak markers that hang and then fall, and the oscilloscope line above it.
final class ClassicScene {
    private enum Ink: UInt8 {
        case none, frame, text, scope, peak
    }

    private static let barCount = 19
    private static let gradient = Theme(name: "classic", stops: [
        RGB(r: 30, g: 190, b: 40), RGB(r: 150, g: 220, b: 40), RGB(r: 235, g: 215, b: 40), RGB(r: 240, g: 130, b: 30), RGB(r: 230, g: 40, b: 30),
    ], horizontal: false)

    private var peaks = [Float](repeating: 0, count: ClassicScene.barCount)
    private var peakAge = [Float](repeating: 0, count: ClassicScene.barCount)
    private var time: Float = 0

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        guard cols >= 44, rows >= 14 else { return plain ? "window too small\n" : "\u{1b}[H\u{1b}[2Jwindow too small" }
        time += dt

        // Palette: fixed inks first, then one colour per analyzer row.
        let barRows = (rows - 5) * 3 / 5
        var palette: [RGB] = [
            RGB(r: 0, g: 0, b: 0), RGB(r: 90, g: 95, b: 120), RGB(r: 60, g: 230, b: 60), RGB(r: 235, g: 240, b: 235), RGB(r: 200, g: 205, b: 215),
        ]
        let firstRowInk = palette.count
        for row in 0..<barRows {
            palette.append(Self.gradient.color(at: Float(row) / Float(max(1, barRows - 1)))!)
        }

        var grid = CellGrid(cols: cols, rows: rows)
        grid.box(x: 0, y: 0, width: cols, height: rows - 1, ink: Ink.frame.rawValue)

        // Title strip: a scrolling track line and a running clock, as on the player.
        let seconds = Int(time)
        grid.put(String(format: " %02d:%02d ", seconds / 60, seconds % 60), x: 2, y: 1, ink: Ink.text.rawValue, reverse: true)
        let message = "termviz  ·  system audio  ·  48 kHz stereo  ***  "
        let room = cols - 16
        let offset = Int(time * 6) % message.count
        let doubled = Array(message + message + message)
        if room > 0 {
            let visible = String(doubled[offset..<min(doubled.count, offset + room)])
            grid.put(visible, x: 12, y: 1, ink: Ink.text.rawValue, limit: cols - 2)
        }

        // Oscilloscope above the bars.
        let scopeRows = rows - 5 - barRows
        var scope = DotCanvas(cols: cols - 4, rows: max(1, scopeRows))
        let wave = features.wave
        if wave.count > 1 {
            let width = Int(scope.width)
            let points = (0..<width).map { x -> Point in
                let sample = wave[x * (wave.count - 1) / max(1, width - 1)]
                return Point(Float(x), scope.height / 2 - sample * scope.height * 0.9)
            }
            scope.path(points, color: Ink.scope.rawValue)
        }
        grid.blit(scope, x: 2, y: 2)

        // Nineteen bars built from stacked segments, each with a peak marker that hangs then drops.
        let top = 2 + scopeRows
        let pitch = (cols - 4) / Self.barCount
        let barWidth = max(1, pitch - 1)
        let left = 2 + (cols - 4 - pitch * Self.barCount + 1) / 2
        for bar in 0..<Self.barCount {
            let value = min(1, bandSlice(features.bands, bar, of: Self.barCount) * 1.15)
            if value >= peaks[bar] {
                peaks[bar] = value
                peakAge[bar] = 0
            } else {
                peakAge[bar] += dt
                if peakAge[bar] > 0.5 { peaks[bar] = max(value, peaks[bar] - dt * 0.55) }
            }
            let lit = Int((value * Float(barRows)).rounded())
            let peakRow = min(barRows - 1, Int(peaks[bar] * Float(barRows)))
            for row in 0..<barRows {
                let y = top + barRows - 1 - row
                for dx in 0..<barWidth {
                    if row < lit {
                        grid.set(left + bar * pitch + dx, y, "▆", ink: UInt8(firstRowInk + row))
                    } else if row == peakRow, peaks[bar] > 0.02 {
                        grid.set(left + bar * pitch + dx, y, "▂", ink: Ink.peak.rawValue)
                    }
                }
            }
        }
        grid.put(" WINAMP (1997) · \(Footer.keys)", x: 0, y: rows - 1, ink: Ink.frame.rawValue, limit: cols - 1)
        return grid.render(palette: palette, depth: depth, plain: plain)
    }
}
