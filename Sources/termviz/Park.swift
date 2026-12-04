import Foundation

/// A grid of terminal cells that panels, text and braille canvases are composed onto before output.
struct CellGrid {
    let cols: Int
    let rows: Int
    private var chars: [Character]
    private var inks: [UInt8]
    private var reversed: [Bool]

    init(cols: Int, rows: Int) {
        self.cols = cols
        self.rows = rows
        chars = [Character](repeating: " ", count: cols * rows)
        inks = [UInt8](repeating: 0, count: cols * rows)
        reversed = [Bool](repeating: false, count: cols * rows)
    }

    mutating func set(_ x: Int, _ y: Int, _ ch: Character, ink: UInt8, reverse: Bool = false) {
        guard x >= 0, y >= 0, x < cols, y < rows else { return }
        let i = y * cols + x
        chars[i] = ch
        inks[i] = ink
        reversed[i] = reverse
    }

    /// Writes text left to right, stopping before column `limit`.
    mutating func put(_ text: String, x: Int, y: Int, ink: UInt8, reverse: Bool = false, limit: Int? = nil) {
        for (offset, ch) in text.enumerated() {
            if let limit, x + offset >= limit { break }
            set(x + offset, y, ch, ink: ink, reverse: reverse)
        }
    }

    mutating func fill(x: Int, y: Int, width: Int, height: Int, ink: UInt8, reverse: Bool) {
        for row in y..<y + height {
            for col in x..<x + width { set(col, row, " ", ink: ink, reverse: reverse) }
        }
    }

    mutating func box(x: Int, y: Int, width: Int, height: Int, ink: UInt8) {
        guard width >= 2, height >= 2 else { return }
        for col in x + 1..<x + width - 1 {
            set(col, y, "─", ink: ink)
            set(col, y + height - 1, "─", ink: ink)
        }
        for row in y + 1..<y + height - 1 {
            set(x, row, "│", ink: ink)
            set(x + width - 1, row, "│", ink: ink)
        }
        set(x, y, "┌", ink: ink)
        set(x + width - 1, y, "┐", ink: ink)
        set(x, y + height - 1, "└", ink: ink)
        set(x + width - 1, y + height - 1, "┘", ink: ink)
    }

    /// Copies the drawn cells of a braille canvas, leaving untouched cells as they were.
    mutating func blit(_ canvas: DotCanvas, x: Int, y: Int) {
        for row in 0..<canvas.rows {
            for col in 0..<canvas.cols {
                let (ch, ink) = canvas.character(col: col, row: row)
                if ink != 0 { set(x + col, y + row, ch, ink: ink) }
            }
        }
    }

    /// `background`, when given, fills every cell behind the characters.
    func render(palette: [RGB], depth: ColorDepth, plain: Bool, background: RGB? = nil) -> String {
        let codes = palette.map { depth.foreground($0) }
        // A background code is the foreground code with 38 swapped for 48.
        let backdrop = background.map { depth.foreground($0).replacingOccurrences(of: "[38;", with: "[48;") } ?? ""
        var out = plain ? "" : "\u{1b}[?2026h\u{1b}[H"
        out.reserveCapacity(cols * rows * 6)
        for row in 0..<rows {
            var ink: UInt8 = 0
            var reverse = false
            if !plain { out += backdrop }
            for col in 0..<cols {
                let i = row * cols + col
                if !plain {
                    if inks[i] != ink {
                        out += inks[i] == 0 ? "\u{1b}[39m" : codes[Int(inks[i])]
                        ink = inks[i]
                    }
                    if reversed[i] != reverse {
                        out += reversed[i] ? "\u{1b}[7m" : "\u{1b}[27m"
                        reverse = reversed[i]
                    }
                }
                out.append(chars[i])
            }
            if plain {
                out += "\n"
            } else {
                out += row < rows - 1 ? "\u{1b}[0m\r\n" : "\u{1b}[0m\u{1b}[?2026l"
            }
        }
        return out
    }
}

/// A theme-park control console: a floor plan with door locks, a tour vehicle panel and a system checklist.
/// The music runs the park. Each door and each checklist line listens to its own slice of the spectrum,
/// bass hits send tremor rings across the floor plan, and loudness drives the tour car.
final class ParkScene {
    private enum Ink: UInt8 {
        case none, grey, white, grid, red, green, yellow, blue, orange
    }

    private static let palette: [RGB] = [
        RGB(r: 0, g: 0, b: 0),
        RGB(r: 150, g: 160, b: 160),
        RGB(r: 245, g: 245, b: 245),
        RGB(r: 80, g: 90, b: 90),
        RGB(r: 255, g: 60, b: 50),
        RGB(r: 90, g: 230, b: 120),
        RGB(r: 240, g: 235, b: 70),
        RGB(r: 80, g: 150, b: 255),
        RGB(r: 255, g: 150, b: 60),
    ]

    private struct Ripple {
        var centre: Point
        var age: Float
    }

    private var time: Float = 0
    private var bass: Float = 0
    private var level: Float = 0
    private var pulse: Float = 0
    private var cooldown: Float = 0
    private var distance: Float = 0
    private var tremor: Float = 0
    private var ripples: [Ripple] = []
    private var doorHold = [Float](repeating: 0, count: 7)
    private var checkHold = [Float](repeating: 0, count: 6)

    private static let checks = ["Security grid", "Door locks", "Perimeter fence", "Phone lines", "Backup power", "Tour program"]

    /// Position of the tracked contact on the floor plan, as fractions of its width and height.
    private var contact: Point {
        Point(0.5 + 0.32 * sinf(time * 0.11), 0.52 + 0.3 * sinf(time * 0.17 + 1))
    }

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        let bands = features.bands
        func slice(_ index: Int, of count: Int) -> Float {
            guard !bands.isEmpty else { return 0 }
            let lower = min(bands.count - 1, index * bands.count / count)
            let upper = max(lower + 1, min(bands.count, (index + 1) * bands.count / count))
            return bands[lower..<upper].reduce(0, +) / Float(upper - lower)
        }

        // Advance the state the music drives.
        time += dt
        cooldown -= dt
        let hit = features.kick
        if hit > 0, cooldown <= 0 {
            ripples.append(Ripple(centre: contact, age: 0))
            if ripples.count > 6 { ripples.removeFirst() }
            cooldown = 0.2
        }
        pulse = max(pulse * expf(-dt / 0.16), min(1, max(0, hit)))
        bass += (features.bass - bass) * (1 - expf(-dt / 0.14))
        let overall = bands.isEmpty ? 0 : bands.reduce(0, +) / Float(bands.count)
        level += (overall - level) * (1 - expf(-dt / 0.25))
        tremor = max(tremor * expf(-dt / 0.5), pulse)
        distance += dt * (8 + 110 * level)
        ripples = ripples.map { Ripple(centre: $0.centre, age: $0.age + dt) }.filter { $0.age < 1.4 }
        for i in doorHold.indices { doorHold[i] = slice(i, of: doorHold.count) > 0.5 ? 0.3 : max(0, doorHold[i] - dt) }
        for i in checkHold.indices { checkHold[i] = slice(i, of: checkHold.count) > 0.55 ? 0.45 : max(0, checkHold[i] - dt) }

        guard cols >= 80, rows >= 24 else {
            let message = "park mode needs a window of at least 80 x 24"
            return plain ? message + "\n" : "\u{1b}[H\u{1b}[2J" + message
        }

        var grid = CellGrid(cols: cols, rows: rows)
        let bodyRows = rows - 1
        let leftCols = max(46, cols * 58 / 100)
        let rightCols = cols - leftCols
        let mapRows = bodyRows - 3

        // Floor plan panel, with a column of readouts down its left side.
        grid.box(x: 0, y: 0, width: leftCols, height: mapRows, ink: Ink.grey.rawValue)
        let infoCols = leftCols >= 56 ? 10 : 0
        var plan = DotCanvas(cols: leftCols - 2 - infoCols, rows: mapRows - 2)
        let labels = drawPlan(on: &plan)
        grid.blit(plan, x: 1 + infoCols, y: 1)
        for label in labels {
            grid.put(label.text, x: 1 + infoCols + label.col, y: 1 + label.row, ink: label.ink.rawValue, limit: leftCols - 1)
        }
        if infoCols > 0 {
            var lines: [(String, Ink, Bool)] = [
                ("location", .white, true),
                (String(format: " x=%02d", Int(contact.x * 99)), .white, false),
                (String(format: " y=%02d", Int(contact.y * 99)), .white, false),
                ("", .none, false),
                ("security", doorHold.contains { $0 > 0 } ? .red : .white, true),
                ("power", .white, true),
                ("fence", tremor > 0.4 ? .red : .white, true),
                ("", .none, false),
                ("gates", .white, true),
            ]
            let gateRows = max(0, mapRows - 2 - lines.count)
            for i in 0..<gateRows {
                let hot = slice(i, of: max(1, gateRows)) > 0.5
                lines.append((String(format: " g%03d", 99 - i * 3), hot ? .yellow : .grey, hot))
            }
            for (row, line) in lines.prefix(mapRows - 2).enumerated() {
                grid.put(line.0, x: 1, y: 1 + row, ink: line.1.rawValue, reverse: line.2, limit: infoCols)
            }
        }

        // Yellow title banner under the plan.
        grid.fill(x: 0, y: mapRows, width: leftCols, height: 3, ink: Ink.yellow.rawValue, reverse: true)
        let filled = min(8, Int((tremor * 8).rounded()))
        let banner = " LEVEL 2 ▐ VISITOR COMPLEX / PLAN VIEW ▌ TREMOR " + String(repeating: "■", count: filled) + String(repeating: "·", count: 8 - filled) + " "
        grid.put(banner, x: max(1, (leftCols - banner.count) / 2), y: mapRows + 1, ink: Ink.yellow.rawValue, reverse: true, limit: leftCols)

        // Vehicle panel, top right.
        let vehicleRows = bodyRows / 2
        grid.box(x: leftCols, y: 0, width: rightCols, height: vehicleRows, ink: Ink.grey.rawValue)
        grid.put(" VEHICLE STATUS ", x: leftCols + 2, y: 1, ink: Ink.white.rawValue, reverse: true, limit: cols - 1)
        let lamps = pulse > 0.3 ? " HEADLIGHTS HIGH " : " HEADLIGHTS ON "
        grid.put(lamps, x: cols - 2 - lamps.count, y: 1, ink: (pulse > 0.3 ? Ink.yellow : Ink.white).rawValue, reverse: true, limit: cols - 1)
        var road = DotCanvas(cols: rightCols - 2, rows: max(1, vehicleRows - 5))
        drawVehicle(on: &road)
        grid.blit(road, x: leftCols + 1, y: 2)
        let speedRow = vehicleRows - 3
        grid.put(String(format: " %2d ", Int(3 + 52 * level)), x: leftCols + 2, y: speedRow, ink: Ink.white.rawValue, reverse: true)
        grid.put("MPH", x: leftCols + 7, y: speedRow, ink: Ink.white.rawValue)
        grid.put("TOUR CARS", x: leftCols + 2, y: speedRow + 1, ink: Ink.grey.rawValue, limit: cols - 1)
        for car in 0..<4 {
            let hot = slice(car, of: 4) > 0.5
            grid.put(String(format: "●%02d", car + 4), x: leftCols + 13 + car * 5, y: speedRow + 1, ink: (hot ? Ink.red : Ink.green).rawValue, limit: cols - 1)
        }

        // System checklist and fence load, bottom right.
        let systemRows = bodyRows - vehicleRows
        grid.box(x: leftCols, y: vehicleRows, width: rightCols, height: systemRows, ink: Ink.grey.rawValue)
        grid.put(" SYSTEM ", x: leftCols + 2, y: vehicleRows + 1, ink: Ink.white.rawValue, reverse: true, limit: cols - 1)
        let listed = min(Self.checks.count, max(0, systemRows - 6))
        for i in 0..<listed {
            let row = vehicleRows + 2 + i
            let alarm = checkHold[i] > 0
            grid.put(alarm ? " CHECK " : " CLEAR ", x: leftCols + 2, y: row, ink: (alarm ? Ink.red : Ink.green).rawValue, reverse: true)
            let detail = "- " + Self.checks[i].padding(toLength: 16, withPad: " ", startingAt: 0) + String(format: "%3d%%", Int(slice(i, of: Self.checks.count) * 100))
            grid.put(detail, x: leftCols + 10, y: row, ink: (alarm ? Ink.white : Ink.grey).rawValue, limit: cols - 1)
        }
        let fenceRow = vehicleRows + systemRows - 3
        grid.put("PERIMETER FENCE LOAD", x: leftCols + 2, y: fenceRow, ink: Ink.grey.rawValue, limit: cols - 1)
        let sections = rightCols - 4
        let blocks: [Character] = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
        for i in 0..<max(0, sections) {
            let value = slice(i, of: sections)
            let ink: Ink = value > 0.7 ? .red : (value > 0.45 ? .yellow : .green)
            grid.set(leftCols + 2 + i, fenceRow + 1, blocks[min(7, Int(value * 8))], ink: ink.rawValue)
        }

        grid.put(" JURASSIC PARK (1993) · \(Footer.keys)", x: 0, y: rows - 1, ink: Ink.grey.rawValue, limit: cols - 1)
        return grid.render(palette: Self.palette, depth: depth, plain: plain)
    }

    private struct Label {
        var col: Int
        var row: Int
        var text: String
        var ink: Ink
    }

    private func drawPlan(on canvas: inout DotCanvas) -> [Label] {
        let w = canvas.width
        let h = canvas.height
        let unit = min(w, h)
        let degree = Float.pi / 180

        // Survey grid.
        let spacing: Float = 24
        var x: Float = 0
        while x < w {
            canvas.path([Point(x, 0), Point(x, h)], color: Ink.grid.rawValue)
            x += spacing
        }
        var y: Float = 0
        while y < h {
            canvas.path([Point(0, y), Point(w, y)], color: Ink.grid.rawValue)
            y += spacing
        }

        // Tremor rings spreading from the tracked contact.
        for ripple in ripples {
            let centre = Point(ripple.centre.x * w, ripple.centre.y * h)
            let radius = ripple.age * unit * 0.6
            let ring = (0...48).map { i -> Point in
                let a = Float(i) / 48 * 2 * .pi
                return centre + Point(cosf(a), sinf(a)) * radius
            }
            let ink: Ink = ripple.age < 0.45 ? .yellow : .orange
            canvas.path(ring, color: ink.rawValue, dash: ripple.age < 0.7 ? nil : (3, 3))
        }

        // Building: ring corridors swept around a point off the lower left corner,
        // a round hall above them, and a passage out to a stair room on the right.
        let hub = Point(w * 0.02, h * 1.08)
        func polar(_ radius: Float, _ angle: Float) -> Point {
            hub + Point(cosf(angle * degree), -sinf(angle * degree)) * radius
        }
        let rings: [Float] = [h * 0.3, h * 0.52, h * 0.74]
        for radius in rings {
            canvas.path(stride(from: Float(2), through: 88, by: 2).map { polar(radius, $0) }, color: Ink.white.rawValue)
        }
        for angle in [Float(28), 62] { canvas.path([polar(rings[0], angle), polar(rings[1], angle)], color: Ink.white.rawValue) }
        for angle in [Float(18), 44, 70] { canvas.path([polar(rings[1], angle), polar(rings[2], angle)], color: Ink.white.rawValue) }

        let hall = Point(w * 0.34, h * 0.2)
        let hallRadius = unit * 0.16
        canvas.path((0...40).map { i -> Point in
            let a = Float(i) / 40 * 2 * .pi
            return hall + Point(cosf(a), sinf(a)) * hallRadius
        }, color: Ink.white.rawValue)
        for k in 0..<3 {
            let a = Float(k) * 2.1 + 0.6
            let middle = hall + Point(cosf(a), sinf(a)) * hallRadius * 0.5
            let half = Point(unit * 0.035, unit * 0.02)
            canvas.path([middle - half, middle + Point(half.x, -half.y), middle + half, middle + Point(-half.x, half.y)], color: Ink.white.rawValue, closed: true)
        }
        let roomLeft = w * 0.72, roomRight = w * 0.95, roomTop = h * 0.08, roomBottom = h * 0.34
        canvas.path([Point(roomLeft, roomTop), Point(roomRight, roomTop), Point(roomRight, roomBottom), Point(roomLeft, roomBottom)], color: Ink.white.rawValue, closed: true)
        var stair = roomLeft + (roomRight - roomLeft) * 0.5
        while stair < roomRight - 2 {
            canvas.path([Point(stair, roomTop + 3), Point(stair, roomTop + (roomBottom - roomTop) * 0.5)], color: Ink.white.rawValue)
            stair += 4
        }
        let passageStart = hall + Point(hallRadius, 0)
        canvas.path([passageStart + Point(0, -5), Point(roomLeft, h * 0.17)], color: Ink.white.rawValue)
        canvas.path([passageStart + Point(0, 5), Point(roomLeft, h * 0.25)], color: Ink.white.rawValue)

        // Doors. Each one listens to its own band and unlocks while that band is loud.
        let doors: [(position: Point, outward: Point)] = [
            (polar(rings[2], 33), Point(0.6, -0.6)),
            (polar(rings[2], 78), Point(0.2, -1)),
            (polar(rings[1], 52), Point(0.6, -0.7)),
            (polar(rings[1], 12), Point(1, -0.2)),
            (polar(rings[0], 45), Point(0.7, -0.7)),
            (hall + Point(0, hallRadius), Point(0.3, 1)),
            (Point(roomLeft, h * 0.21), Point(-0.4, 1)),
        ]
        var labels: [Label] = []
        for (index, door) in doors.enumerated() {
            let open = doorHold[index] > 0
            let ink: Ink = open ? .red : .green
            let across = Point(-door.outward.y, door.outward.x) * 3
            for offset in [Float(-1), 0, 1] {
                let shift = door.outward * offset
                canvas.path([door.position - across + shift, door.position + across + shift], color: ink.rawValue)
            }
            let marker = door.position + door.outward * (open ? 9 + 2 * sinf(time * 14) : 8)
            canvas.path((0...10).map { i -> Point in
                let a = Float(i) / 10 * 2 * .pi
                return marker + Point(cosf(a), sinf(a)) * 2.5
            }, color: ink.rawValue)
            labels.append(Label(col: Int(marker.x / 2) + 2, row: Int(marker.y / 4), text: open ? "UNLOCKED" : "LOCKED", ink: ink))
        }

        // The tracked contact itself.
        let spot = Point(contact.x * w, contact.y * h)
        let size: Float = 3 + 3 * pulse
        canvas.path([spot + Point(0, -size), spot + Point(size, 0), spot + Point(0, size), spot + Point(-size, 0)], color: Ink.red.rawValue, closed: true)
        labels.append(Label(col: Int(spot.x / 2) + 3, row: Int(spot.y / 4) - 1, text: "MOTION", ink: .orange))
        return labels.filter { $0.row >= 0 && $0.row < canvas.rows && $0.col >= 0 }
    }

    private func drawVehicle(on canvas: inout DotCanvas) {
        let w = canvas.width
        let h = canvas.height
        let middle = h / 2
        let length = min(w * 0.4, h * 1.7)
        let width = min(h * 0.6, length * 0.45)
        let front = w * 0.62 - length / 2
        let rear = front + length
        let top = middle - width / 2
        let bottom = middle + width / 2

        // Road centre line scrolls past faster as the music gets louder.
        let scroll = Int(distance)
        canvas.path([Point(0, middle), Point(front - 3, middle)], color: Ink.yellow.rawValue, dash: (7, 7), phase: scroll)
        canvas.path([Point(rear + 3, middle), Point(w, middle)], color: Ink.yellow.rawValue, dash: (7, 7), phase: scroll - Int(rear + 3))

        // Headlight beams reach further and fan wider with the bass.
        let beam = min(1, 0.3 + 0.6 * bass + 0.35 * pulse)
        let reach = front * (0.25 + 0.75 * beam)
        let beamInk: Ink = pulse > 0.5 ? .white : .yellow
        for lamp in [top + width * 0.2, bottom - width * 0.2] {
            for ray in -2...2 {
                let spread = Float(ray) * reach * 0.16
                canvas.path([Point(front, lamp), Point(front - reach, lamp + spread)], color: beamInk.rawValue, dash: ray == -2 || ray == 2 ? nil : (2, 3), phase: -scroll)
            }
        }

        // Tour car seen from above, nose to the left.
        let corner = width * 0.18
        canvas.path([
            Point(front + corner, top), Point(rear - corner, top), Point(rear, top + corner),
            Point(rear, bottom - corner), Point(rear - corner, bottom), Point(front + corner, bottom),
            Point(front, bottom - corner), Point(front, top + corner),
        ], color: Ink.white.rawValue, closed: true)
        let screen = front + length * 0.3
        let cabinEnd = front + length * 0.82
        let inset = width * 0.14
        canvas.path([Point(screen, top + inset), Point(cabinEnd, top + inset), Point(cabinEnd, bottom - inset), Point(screen, bottom - inset)], color: Ink.white.rawValue, closed: true)
        canvas.path([Point(screen, top + inset), Point(screen - length * 0.07, top + 1)], color: Ink.white.rawValue)
        canvas.path([Point(screen, bottom - inset), Point(screen - length * 0.07, bottom - 1)], color: Ink.white.rawValue)
        canvas.path([Point(rear + 8, top + inset), Point(rear + 2, top + inset)], color: Ink.red.rawValue)
        canvas.path([Point(rear + 8, bottom - inset), Point(rear + 2, bottom - inset)], color: Ink.red.rawValue)
    }
}
