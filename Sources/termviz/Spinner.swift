import Foundation

/// A flying car's dashboard screen: a teal six-pane display with a pink flight corridor down the middle
/// and the city streaming past on either side. Corridor lines flow outward from the horizon at the speed
/// of the music, drum hits send a new gate expanding from the centre, and the city blocks are the spectrum.
final class SpinnerScene {
    private enum Ink: UInt8 {
        case none, pink, cyan, white, seam, dimCyan
    }

    private static let palette: [RGB] = [
        RGB(r: 0, g: 0, b: 0), RGB(r: 255, g: 135, b: 235), RGB(r: 130, g: 245, b: 255),
        RGB(r: 250, g: 252, b: 255), RGB(r: 4, g: 30, b: 38), RGB(r: 70, g: 185, b: 205),
    ]
    private static let teal = RGB(r: 16, g: 104, b: 120)

    private var time: Float = 0
    private var flow: Float = 0
    private var cityFlow: Float = 0
    private var pulse: Float = 0
    private var bass: Float = 0
    private var mid: Float = 0
    private var level: Float = 0
    private var gates: [Float] = []
    private var sinceGate: Float = 0
    private var blips: [(position: Point, velocity: Point)] = []

    /// A repeatable pseudo-random value in 0...1 for an integer, used to give each city block a fixed character.
    private func noise(_ n: Int) -> Float {
        let x = sinf(Float(n) * 12.9898) * 43758.5453
        return x - x.rounded(.down)
    }

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        let bands = features.bands
        time += dt
        pulse = max(pulse * expf(-dt / 0.18), features.kick)
        bass += (features.bass - bass) * (1 - expf(-dt / 0.12))
        mid += (features.mid - mid) * (1 - expf(-dt / 0.25))
        let overall = bands.isEmpty ? 0 : bands.reduce(0, +) / Float(bands.count)
        level += (overall - level) * (1 - expf(-dt / 0.3))
        flow += dt * (0.2 + 1.3 * level)
        cityFlow += dt * (2 + 14 * level)
        sinceGate += dt
        if features.kick > 0 || sinceGate > 1.6 {
            gates.append(0)
            sinceGate = 0
        }
        gates = gates.map { $0 + dt / 1.1 }.filter { $0 < 1 }

        guard cols >= 60, rows >= 18 else {
            let message = "spinner mode needs a window of at least 60 x 18"
            return plain ? message + "\n" : "\u{1b}[H\u{1b}[2J" + message
        }

        var canvas = DotCanvas(cols: cols, rows: rows - 1)
        let w = canvas.width
        let h = canvas.height
        let horizon = h / 2
        let centre = w / 2 + sinf(time * 0.35) * w * 0.012 + (mid - 0.3) * w * 0.05
        let innerLeft = w * 0.29
        let innerRight = w * 0.71

        // City on both sides: thin blocks growing up and down from the horizon, streaming outward.
        let blockCount = Int(innerLeft / 3)
        let shift = Int(cityFlow)
        for j in 0..<blockCount {
            let character = noise(j - shift)
            guard character > 0.3 else { continue }
            let value = bandSlice(bands, j, of: blockCount)
            let reach = (0.08 + value) * h * 0.42 * (0.45 + 0.55 * character)
            let ink: Ink = value > 0.65 ? .white : (character > 0.7 ? .cyan : .dimCyan)
            for side in [Float(-1), 1] {
                let x = side < 0 ? innerLeft - 4 - Float(j) * 3 : innerRight + 4 + Float(j) * 3
                for dx in [Float(0), 1] {
                    canvas.path([Point(x + dx, horizon - reach), Point(x + dx, horizon + reach * 0.8)], color: ink.rawValue)
                }
            }
        }
        // Long diagonal streaks, as if lit towers were sliding past the glass.
        for k in 0..<3 {
            let drift = (time * 0.05 + Float(k) * 0.33).truncatingRemainder(dividingBy: 1)
            let top = innerLeft * (0.95 - drift * 0.9)
            canvas.path([Point(top, 0), Point(top - w * 0.07, h)], color: Ink.cyan.rawValue)
            canvas.path([Point(w - top, 0), Point(w - top + w * 0.07, h)], color: Ink.cyan.rawValue)
        }

        // Side circles breathing with the bass.
        let circle = h * 0.3 * (1 + 0.18 * bass + 0.1 * pulse)
        for x in [w * 0.27, w * 0.73] {
            canvas.path((0...48).map { i -> Point in
                let a = Float(i) / 48 * 2 * .pi
                return Point(x + cosf(a) * circle, horizon + sinf(a) * circle)
            }, color: Ink.pink.rawValue)
        }

        // Corridor lines, mirrored above and below the horizon, each dipping into the centre spine.
        let lineCount = 5
        let phase = flow - flow.rounded(.down)
        for k in 0..<lineCount {
            let u = (Float(k) + phase) / Float(lineCount)
            let distance = powf(u, 1.6) * h * 0.47 + 2
            let wide = u > 0.78
            let notchWidth = 5 + distance * 0.16
            let notchDepth = min(distance - 1, 3 + distance * 0.28)
            let ink: Ink = wide && pulse > 0.5 ? .white : .pink
            for side in [Float(-1), 1] {
                let y = horizon + side * distance
                let dip = y - side * notchDepth
                let left = wide ? 0 : innerLeft
                let right = wide ? w : innerRight
                canvas.path([Point(left, y), Point(centre - notchWidth, y), Point(centre - 1.5, dip)], color: ink.rawValue)
                canvas.path([Point(right, y), Point(centre + notchWidth, y), Point(centre + 1.5, dip)], color: ink.rawValue)
            }
        }
        for side in [Float(-1), 1] {
            for dx in [Float(-1.5), 1.5] {
                canvas.path([Point(centre + dx, horizon + side * 3), Point(centre + dx, horizon + side * h * 0.47)], color: Ink.pink.rawValue)
            }
        }

        // Gates: rounded frames around the horizon. Two stay put; each drum hit sends another expanding outward.
        func gate(_ size: Float, ink: Ink) {
            let halfHeight = h * (0.05 + 0.2 * size)
            let halfWidth = max(halfHeight, w * (0.07 + 0.15 * size))
            let flat = halfWidth - halfHeight
            var points: [Point] = [Point(centre - flat, horizon - halfHeight), Point(centre + flat, horizon - halfHeight)]
            for i in 0...16 {
                let a = -Float.pi / 2 + Float(i) / 16 * .pi
                points.append(Point(centre + flat + cosf(a) * halfHeight, horizon + sinf(a) * halfHeight))
            }
            for i in 0...16 {
                let a = Float.pi / 2 + Float(i) / 16 * .pi
                points.append(Point(centre - flat + cosf(a) * halfHeight, horizon + sinf(a) * halfHeight))
            }
            canvas.path(points, color: ink.rawValue, closed: true)
        }
        gate(0.3 + 0.08 * bass, ink: .pink)
        gate(0.62 + 0.1 * bass, ink: .pink)
        for age in gates { gate(age, ink: age < 0.25 ? .white : .pink) }

        // Heading arrow at the bottom, and contacts thrown outward by sharp high hits.
        let tip = Point(centre, h - 9)
        for inset in [Float(0), 1.5, 3] {
            canvas.path([tip + Point(0, inset), tip + Point(-5 + inset, 8), tip + Point(5 - inset, 8)], color: Ink.pink.rawValue, closed: true)
        }
        if features.snap > 0 {
            let side: Float = Bool.random() ? -1 : 1
            blips.append((Point(centre + side * w * 0.2, horizon + Float.random(in: -0.3...0.3) * h), Point(side * w * 0.25, Float.random(in: -0.1...0.1) * h)))
            if blips.count > 10 { blips.removeFirst() }
        }
        blips = blips.map { ($0.position + $0.velocity * dt, $0.velocity) }.filter { $0.position.x > 0 && $0.position.x < w }
        for blip in blips {
            for radius in [Float(1), 2.2] {
                canvas.path((0...10).map { i -> Point in
                    let a = Float(i) / 10 * 2 * .pi
                    return blip.position + Point(cosf(a), sinf(a)) * radius
                }, color: Ink.pink.rawValue)
            }
        }

        // Compose: canvas, pane seams, corner readouts, footer.
        var grid = CellGrid(cols: cols, rows: rows)
        grid.blit(canvas, x: 0, y: 0)
        let seamRow = (rows - 1) / 2
        for col in 0..<cols { grid.set(col, seamRow, "━", ink: Ink.seam.rawValue) }
        for seam in [cols / 3, cols * 2 / 3] {
            for row in 0..<rows - 1 { grid.set(seam, row, row == seamRow ? "╋" : "┃", ink: Ink.seam.rawValue) }
        }
        for line in 0..<3 {
            grid.put(String(format: "%04d", Int(bandSlice(bands, line, of: 6) * 9999)), x: 2, y: 1 + line, ink: Ink.cyan.rawValue)
            grid.put(String(format: "%04d", Int(bandSlice(bands, 3 + line, of: 6) * 9999)), x: cols - 6, y: 1 + line, ink: Ink.cyan.rawValue)
        }
        grid.put(" BLADE RUNNER (1982) · \(Footer.keys)", x: 0, y: rows - 1, ink: Ink.cyan.rawValue, limit: cols - 1)
        return grid.render(palette: Self.palette, depth: depth, plain: plain, background: Self.teal)
    }
}
