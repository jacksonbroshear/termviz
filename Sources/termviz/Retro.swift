import Foundation

/// Average of one slice of the spectrum when it is divided into `count` equal parts.
func bandSlice(_ bands: [Float], _ index: Int, of count: Int) -> Float {
    guard !bands.isEmpty, count > 0 else { return 0 }
    let lower = min(bands.count - 1, max(0, index) * bands.count / count)
    let upper = max(lower + 1, min(bands.count, (index + 1) * bands.count / count))
    return bands[lower..<upper].reduce(0, +) / Float(upper - lower)
}

private func tooSmall(_ message: String, plain: Bool) -> String {
    plain ? message + "\n" : "\u{1b}[H\u{1b}[2J" + message
}

// MARK: - Trench run

/// A targeting computer flying down a trench. Wall sections are cut from the music as it plays
/// (bass sets the left wall, treble the right) and rush toward you; drum hits snap the brackets shut.
final class TrenchScene {
    private enum Ink: UInt8 {
        case none, yellow, orange, red, dim, white
    }

    private static let palette: [RGB] = [
        RGB(r: 0, g: 0, b: 0), RGB(r: 255, g: 210, b: 60), RGB(r: 255, g: 140, b: 40),
        RGB(r: 255, g: 60, b: 50), RGB(r: 130, g: 100, b: 30), RGB(r: 255, g: 250, b: 235),
    ]

    private let sections = 11
    private var walls: [(left: Float, right: Float)]
    private var phase: Float = 0
    private var pulse: Float = 0
    private var level: Float = 0
    private var range: Float = 99_999

    init() {
        walls = [(left: Float, right: Float)](repeating: (0.3, 0.3), count: sections)
    }

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        pulse = max(pulse * expf(-dt / 0.18), features.kick)
        let overall = features.bands.isEmpty ? 0 : features.bands.reduce(0, +) / Float(features.bands.count)
        level += (overall - level) * (1 - expf(-dt / 0.3))
        phase += dt * (1.2 + 3.5 * level)
        while phase >= 1 {
            phase -= 1
            walls.removeLast()
            walls.insert((0.15 + 1.1 * features.bass, 0.15 + 1.4 * features.high), at: 0)
        }
        range -= dt * (900 + 7000 * level)
        if range < 0 { range = 99_999 }

        guard cols >= 40, rows >= 14 else { return tooSmall("trench mode needs a window of at least 40 x 14", plain: plain) }

        var grid = CellGrid(cols: cols, rows: rows)
        let viewRows = rows - 4
        grid.box(x: 0, y: 0, width: cols, height: viewRows, ink: Ink.orange.rawValue)
        var canvas = DotCanvas(cols: cols - 2, rows: viewRows - 2)
        let w = canvas.width
        let h = canvas.height
        let vanish = Point(w / 2, h * 0.45)

        // Each section is a U: left wall, floor, right wall. Index 0 is the farthest.
        var frames: [[Point]] = []
        for k in 0..<sections {
            let z = powf(0.1, (Float(k) + phase) / Float(sections))
            let half = w * 0.06 / z
            let floor = vanish.y + h * 0.05 / z
            let lift = 0.75 + 0.5 * pulse
            let leftTop = floor - walls[k].left * lift * h * 0.13 / z
            let rightTop = floor - walls[k].right * lift * h * 0.13 / z
            frames.append([Point(vanish.x - half, leftTop), Point(vanish.x - half, floor), Point(vanish.x + half, floor), Point(vanish.x + half, rightTop)])
        }
        canvas.path([Point(vanish.x, 0), Point(vanish.x, h)], color: Ink.dim.rawValue, dash: (2, 4))
        for k in 0..<sections {
            let ink: Ink = k < 2 ? .dim : (pulse > 0.6 && k % 2 == 0 ? .white : .yellow)
            canvas.path(frames[k], color: ink.rawValue)
            if k + 1 < sections {
                for corner in 0..<4 { canvas.path([frames[k][corner], frames[k + 1][corner]], color: (k < 2 ? Ink.dim : Ink.yellow).rawValue) }
            }
        }

        // Targeting brackets close on the centre with each hit.
        let gap = w * (0.04 + 0.13 * (1 - pulse))
        let reach = h * 0.12
        let locked = pulse > 0.45
        for side in [Float(-1), 1] {
            let x = vanish.x + side * gap
            canvas.path([Point(x - side * 4, vanish.y - reach), Point(x, vanish.y - reach), Point(x, vanish.y + reach), Point(x - side * 4, vanish.y + reach)], color: (locked ? Ink.red : Ink.orange).rawValue)
        }
        canvas.path([vanish - Point(4, 0), vanish + Point(4, 0)], color: Ink.red.rawValue)
        canvas.path([vanish - Point(0, 4), vanish + Point(0, 4)], color: Ink.red.rawValue)
        grid.blit(canvas, x: 1, y: 1)

        // Range readout.
        grid.box(x: 0, y: viewRows, width: cols, height: 3, ink: Ink.orange.rawValue)
        grid.put("RANGE", x: 3, y: viewRows + 1, ink: Ink.yellow.rawValue)
        let digits = String(format: "  %05d  ", Int(range))
        grid.put(digits, x: (cols - digits.count) / 2, y: viewRows + 1, ink: Ink.red.rawValue, reverse: true)
        let status = locked ? "TARGET LOCK" : "TRACKING"
        grid.put(status, x: cols - 3 - status.count, y: viewRows + 1, ink: (locked ? Ink.red : Ink.yellow).rawValue, reverse: locked)
        grid.put(" STAR WARS (1977) · \(Footer.keys)", x: 0, y: rows - 1, ink: Ink.dim.rawValue, limit: cols - 1)
        return grid.render(palette: Self.palette, depth: depth, plain: plain)
    }
}

// MARK: - Wireframe city glide

/// A glider's navigation display: a wireframe city sliding underneath. Each of the eight building columns
/// is a slice of the spectrum, so the skyline rises and falls with the music, and drum hits light the rooftops.
final class GlideScene {
    private enum Ink: UInt8 {
        case none, green, dim, white, amber
    }

    private static let palette: [RGB] = [
        RGB(r: 0, g: 0, b: 0), RGB(r: 70, g: 255, b: 130), RGB(r: 30, g: 125, b: 70),
        RGB(r: 240, g: 255, b: 245), RGB(r: 255, g: 190, b: 70),
    ]

    private static let columns: [Float] = [-7.5, -5.5, -3.5, -1.5, 1.5, 3.5, 5.5, 7.5]
    private let depthRows = 8
    private var blocks: [[Float]]
    private var time: Float = 0
    private var phase: Float = 0
    private var pulse: Float = 0
    private var level: Float = 0

    init() {
        blocks = (0..<8).map { _ in Self.columns.map { _ in Float.random(in: 0.5...1.4) } }
    }

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        let bands = features.bands
        time += dt
        pulse = max(pulse * expf(-dt / 0.18), features.kick)
        let overall = bands.isEmpty ? 0 : bands.reduce(0, +) / Float(bands.count)
        level += (overall - level) * (1 - expf(-dt / 0.3))
        phase += dt * (0.5 + 1.8 * level)
        while phase >= 1 {
            phase -= 1
            blocks.removeFirst()
            blocks.append(Self.columns.map { _ in Float.random(in: 0.5...1.4) })
        }

        guard cols >= 50, rows >= 16 else { return tooSmall("glide mode needs a window of at least 50 x 16", plain: plain) }

        var grid = CellGrid(cols: cols, rows: rows)
        grid.box(x: 0, y: 0, width: cols, height: rows - 1, ink: Ink.dim.rawValue)
        var canvas = DotCanvas(cols: cols - 2, rows: rows - 3)
        let w = canvas.width
        let h = canvas.height
        let centre = w / 2 + sinf(time * 0.2) * w * 0.04
        let horizon = h * 0.36
        let focal = w * 0.5
        let eye: Float = 2.8
        func project(_ x: Float, _ y: Float, _ z: Float) -> Point {
            Point(centre + x * focal / z, horizon + (eye - y) * focal / z)
        }

        canvas.path([Point(0, horizon), Point(w, horizon)], color: Ink.dim.rawValue)
        for edge in [Float(-0.6), 0.6] {
            canvas.path([project(edge, 0, 1), project(edge, 0, 40)], color: Ink.dim.rawValue, dash: (3, 3), phase: Int(time * 20))
        }

        // Far rows first, so nearer buildings draw over them.
        for row in stride(from: depthRows - 1, through: 0, by: -1) {
            let near = (Float(row) + 1 - phase) * 3 + 0.4
            guard near > 0.9 else { continue }
            let far = near + 1.6
            for (column, x) in Self.columns.enumerated() {
                let live = bandSlice(bands, column, of: Self.columns.count)
                let height = blocks[row][column] * (0.5 + 2.4 * live)
                let left = x - 0.7
                let right = x + 0.7
                let ink: Ink = row > 4 ? .dim : .green
                let front = [project(left, 0, near), project(left, height, near), project(right, height, near), project(right, 0, near)]
                let back = [project(left, 0, far), project(left, height, far), project(right, height, far), project(right, 0, far)]
                canvas.path(back, color: ink.rawValue)
                canvas.path(front, color: ink.rawValue, closed: true)
                canvas.path([front[1], back[1]], color: ink.rawValue)
                canvas.path([front[2], back[2]], color: ink.rawValue)
                if pulse > 0.5 || live > 0.75 {
                    canvas.path([front[1], front[2]], color: Ink.white.rawValue)
                    canvas.path([back[1], back[2]], color: Ink.white.rawValue)
                }
            }
        }
        grid.blit(canvas, x: 1, y: 1)

        grid.put("GLIDE PATH", x: 3, y: 1, ink: Ink.green.rawValue, reverse: pulse > 0.5)
        grid.put(String(format: "ALT %04d", 400 + Int(sinf(time * 0.3) * 40)), x: 3, y: 2, ink: Ink.green.rawValue)
        grid.put(String(format: "SPD %03d", Int(40 + 160 * level)), x: 3, y: 3, ink: Ink.amber.rawValue)
        let heading = String(format: "HDG %03d", (Int(180 + sinf(time * 0.2) * 12) + 360) % 360)
        grid.put(heading, x: cols - 3 - heading.count, y: 1, ink: Ink.green.rawValue)
        grid.put(" ESCAPE FROM NEW YORK (1981) · \(Footer.keys)", x: 0, y: rows - 1, ink: Ink.dim.rawValue, limit: cols - 1)
        return grid.render(palette: Self.palette, depth: depth, plain: plain)
    }
}

// MARK: - Motion tracker

/// A hand-held motion tracker. Every drum hit sends a ping out across the range arcs, sharp high hits
/// drop in new contacts that close on you faster as the music gets louder, and the outer arc is the spectrum.
final class TrackerScene {
    private enum Ink: UInt8 {
        case none, blue, dim, white, green, red
    }

    private static let palette: [RGB] = [
        RGB(r: 0, g: 0, b: 0), RGB(r: 80, g: 170, b: 255), RGB(r: 35, g: 75, b: 140),
        RGB(r: 245, g: 250, b: 255), RGB(r: 130, g: 255, b: 200), RGB(r: 255, g: 70, b: 60),
    ]

    private var contacts: [(angle: Float, distance: Float)] = []
    private var pings: [Float] = []
    private var pulse: Float = 0
    private var level: Float = 0
    private var idle: Float = 0

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        let bands = features.bands
        pulse = max(pulse * expf(-dt / 0.18), features.kick)
        let overall = bands.isEmpty ? 0 : bands.reduce(0, +) / Float(bands.count)
        level += (overall - level) * (1 - expf(-dt / 0.3))
        idle += dt
        if features.kick > 0 {
            pings.append(0)
            idle = 0
        }
        if features.snap > 0 || (features.kick > 0 && contacts.count < 3) {
            contacts.append((Float.random(in: 0.25...2.9), Float.random(in: 0.85...1)))
            if contacts.count > 12 { contacts.removeFirst() }
        }
        pings = pings.map { $0 + dt / 0.55 }.filter { $0 < 1 }
        contacts = contacts.map { ($0.angle, $0.distance - dt * (0.04 + 0.3 * level)) }.filter { $0.distance > 0.07 }

        guard cols >= 40, rows >= 14 else { return tooSmall("tracker mode needs a window of at least 40 x 14", plain: plain) }

        var grid = CellGrid(cols: cols, rows: rows)
        grid.box(x: 0, y: 0, width: cols, height: rows - 1, ink: Ink.dim.rawValue)
        var canvas = DotCanvas(cols: cols - 2, rows: rows - 5)
        let w = canvas.width
        let h = canvas.height
        let origin = Point(w / 2, h - 1)
        let reach = min(w / 2, h) * 0.9
        func polar(_ angle: Float, _ radius: Float) -> Point {
            origin + Point(-cosf(angle), -sinf(angle)) * radius
        }

        // Hiss: treble scatters static across the screen.
        for _ in 0..<Int(features.high * 60) {
            canvas.plot(Int.random(in: 0..<Int(w)), Int.random(in: 0..<Int(h)), Ink.dim.rawValue)
        }
        for spoke in 1..<6 {
            let angle = Float(spoke) * .pi / 6
            canvas.path([polar(angle, reach * 0.12), polar(angle, reach)], color: Ink.dim.rawValue, dash: (2, 4))
        }
        let steps = 72
        for arc in 1...4 {
            let outer = arc == 4
            let points = (0...steps).map { i -> Point in
                let swell = outer ? 1 + 0.14 * bandSlice(bands, i, of: steps + 1) : 1
                return polar(Float(i) / Float(steps) * .pi, reach * Float(arc) / 4 * swell)
            }
            canvas.path(points, color: (outer ? Ink.blue : Ink.dim).rawValue)
        }
        for ping in pings {
            canvas.path((0...steps).map { polar(Float($0) / Float(steps) * .pi, reach * ping) }, color: Ink.green.rawValue)
        }

        // Contacts show brightest as a ping passes over them.
        for contact in contacts {
            let at = polar(contact.angle, contact.distance * reach)
            let lit = pulse > 0.6 || pings.contains { abs($0 - contact.distance) < 0.1 }
            for radius in lit ? [Float(1), 2.2, 3.6] : [Float(1), 2] {
                canvas.path((0...12).map { i -> Point in
                    let a = Float(i) / 12 * 2 * .pi
                    return at + Point(cosf(a), sinf(a)) * radius
                }, color: (lit ? Ink.white : Ink.blue).rawValue)
            }
        }
        grid.blit(canvas, x: 1, y: 1)

        let nearest = contacts.map(\.distance).min()
        let reading = nearest.map { String(format: " %05.2f m ", $0 * 20) } ?? " --.-- m "
        let close = (nearest ?? 1) < 0.3
        grid.put(reading, x: (cols - reading.count) / 2, y: rows - 3, ink: (close ? Ink.red : Ink.green).rawValue, reverse: true)
        grid.put("CONTACTS \(contacts.count)", x: 3, y: rows - 3, ink: Ink.blue.rawValue)
        let state = close ? "PROXIMITY" : (idle < 0.3 ? "PING" : "SCANNING")
        grid.put(state, x: cols - 3 - state.count, y: rows - 3, ink: (close ? Ink.red : Ink.blue).rawValue)
        grid.put(" ALIENS (1986) · \(Footer.keys)", x: 0, y: rows - 1, ink: Ink.dim.rawValue, limit: cols - 1)
        return grid.render(palette: Self.palette, depth: depth, plain: plain)
    }
}
