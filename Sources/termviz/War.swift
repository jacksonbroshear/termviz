import Foundation

/// A wall of situation-room screens: world and regional maps, launch tracks, detection rings and a tactical plot.
/// Bass hits launch tracks between the continents, each site and detection ring listens to its own band,
/// the lamp strip between the screens is the spectrum, and overall loudness sets the alert level.
final class WarScene {
    private enum Ink: UInt8 {
        case none, white, blue, red, green, dim, orange
    }

    private static let palette: [RGB] = [
        RGB(r: 0, g: 0, b: 0),
        RGB(r: 245, g: 245, b: 245),
        RGB(r: 80, g: 175, b: 255),
        RGB(r: 255, g: 70, b: 60),
        RGB(r: 70, g: 200, b: 120),
        RGB(r: 95, g: 95, b: 105),
        RGB(r: 255, g: 150, b: 60),
    ]

    /// A map window in degrees of longitude and latitude.
    private struct Region {
        var lon0: Float, lon1: Float, lat0: Float, lat1: Float

        func project(_ p: Point, width: Float, height: Float) -> Point {
            Point((p.x - lon0) / (lon1 - lon0) * width, (lat1 - p.y) / (lat1 - lat0) * height)
        }

        static let world = Region(lon0: -170, lon1: 182, lat0: -58, lat1: 84)
        static let west = Region(lon0: -132, lon1: -60, lat0: 12, lat1: 58)
        static let east = Region(lon0: 18, lon1: 150, lat0: 28, lat1: 78)
    }

    private struct Track {
        var from: Point
        var to: Point
        var bulge: Float
        var age: Float
    }

    private static func outline(_ ink: Ink, _ values: [Float]) -> (ink: Ink, points: [Point]) {
        (ink, stride(from: 0, to: values.count - 1, by: 2).map { Point(values[$0], values[$0 + 1]) })
    }

    /// Hand-simplified coastlines as longitude, latitude pairs. Coarse on purpose: this is a vector display.
    private static let land: [(ink: Ink, points: [Point])] = [
        outline(.blue, [-168, 66, -156, 71, -141, 70, -128, 70, -110, 68, -95, 69, -94, 60, -85, 55, -80, 52, -79, 62, -65, 60, -56, 52,
                        -66, 45, -70, 42, -75, 36, -81, 31, -80, 25, -83, 29, -90, 29, -97, 27, -97, 21, -91, 18, -90, 21, -87, 21,
                        -88, 16, -84, 15, -83, 10, -79, 9, -77, 8, -80, 7, -85, 10, -92, 15, -97, 16, -105, 20, -109, 26, -113, 31,
                        -117, 33, -124, 40, -124, 48, -131, 55, -140, 60, -152, 59, -162, 55, -166, 62]),
        outline(.green, [-77, 8, -72, 12, -62, 10, -52, 5, -50, 0, -35, -6, -39, -14, -41, -22, -48, -27, -54, -34, -58, -38, -65, -42,
                         -68, -52, -72, -53, -74, -45, -72, -30, -70, -18, -76, -14, -81, -5, -80, 1]),
        outline(.green, [-17, 15, -16, 22, -10, 30, -6, 35, 10, 37, 11, 33, 20, 32, 32, 31, 34, 28, 37, 21, 43, 12, 51, 12, 48, 5, 40, -3,
                         39, -10, 40, -16, 35, -24, 32, -29, 26, -34, 19, -34, 15, -27, 12, -17, 13, -8, 9, -1, 9, 4, 4, 6, -4, 5, -8, 4, -13, 8]),
        outline(.red, [-9, 37, -9, 43, -1, 44, -4, 48, 3, 51, 8, 54, 7, 58, 5, 61, 13, 68, 25, 71, 40, 68, 44, 66, 60, 69, 70, 73, 88, 76,
                       105, 78, 113, 74, 130, 71, 150, 71, 170, 70, 180, 68, 178, 65, 170, 60, 163, 58, 162, 55, 156, 51, 155, 58, 143, 59,
                       135, 54, 141, 53, 140, 48, 132, 43, 128, 40, 129, 35, 126, 35, 125, 39, 121, 39, 118, 38, 122, 37, 121, 31, 118, 24,
                       110, 21, 108, 18, 109, 12, 105, 9, 100, 13, 101, 7, 104, 1, 98, 8, 97, 16, 94, 18, 91, 22, 87, 21, 80, 15, 80, 9,
                       77, 8, 73, 17, 72, 21, 67, 24, 57, 25, 59, 22, 52, 17, 44, 13, 39, 21, 35, 28, 36, 36, 28, 36, 26, 40, 23, 38,
                       22, 37, 19, 42, 13, 45, 12, 44, 18, 40, 16, 38, 12, 42, 9, 44, 3, 43, 0, 39, -2, 37]),
        outline(.green, [114, -22, 122, -17, 130, -12, 136, -12, 142, -11, 146, -19, 153, -27, 150, -37, 144, -38, 138, -35, 131, -31, 124, -33, 115, -34]),
        outline(.green, [-45, 60, -22, 70, -20, 80, -35, 83, -58, 82, -70, 77, -55, 70, -52, 64]),
        outline(.green, [-5, 50, 1, 51, 0, 54, -3, 58, -6, 57, -3, 54]),
        outline(.red, [131, 32, 136, 34, 141, 36, 141, 41, 145, 44, 142, 46, 140, 41, 136, 36]),
    ]

    private static let westSites: [Point] = [
        Point(-122, 47), Point(-118, 34), Point(-105, 40), Point(-97, 33), Point(-101, 48), Point(-97, 48), Point(-104, 44),
        Point(-90, 39), Point(-84, 34), Point(-77, 39), Point(-74, 41), Point(-71, 43), Point(-96, 41), Point(-112, 34),
    ]
    private static let eastSites: [Point] = [
        Point(37, 56), Point(30, 60), Point(61, 55), Point(83, 55), Point(104, 52), Point(132, 43), Point(30, 50),
        Point(50, 53), Point(73, 55), Point(158, 53), Point(116, 40), Point(44, 41), Point(69, 41), Point(92, 67),
    ]
    /// Offshore contacts, each paired with the inland point it threatens.
    private static let contacts: [(at: Point, target: Point)] = [
        (Point(-129, 46), Point(-104, 44)), (Point(-127, 38), Point(-97, 48)), (Point(-123, 30), Point(-105, 40)), (Point(-118, 23), Point(-97, 33)),
        (Point(-64, 42), Point(-90, 39)), (Point(-66, 34), Point(-96, 41)), (Point(-70, 27), Point(-84, 34)), (Point(-88, 24), Point(-112, 34)),
    ]

    private var time: Float = 0
    private var bass: Float = 0
    private var mid: Float = 0
    private var level: Float = 0
    private var pulse: Float = 0
    private var cooldown: Float = 0
    private var tracks: [Track] = []
    private var blips: [(line: Int, along: Float)] = []
    private var contactHold = [Float](repeating: 0, count: 8)
    private var bands: [Float] = []

    private let flight: Float = 0.55
    private let trackLife: Float = 1.3

    private func slice(_ index: Int, of count: Int) -> Float {
        guard !bands.isEmpty, count > 0 else { return 0 }
        let lower = min(bands.count - 1, index * bands.count / count)
        let upper = max(lower + 1, min(bands.count, (index + 1) * bands.count / count))
        return bands[lower..<upper].reduce(0, +) / Float(upper - lower)
    }

    func render(cols: Int, rows: Int, dt: Float, features: AudioFeatures, depth: ColorDepth, plain: Bool) -> String {
        bands = features.bands
        time += dt
        cooldown -= dt
        let hit = features.kick
        if hit > 0 || features.snap > 0 {
            blips.append((Int.random(in: 0..<Self.airways.count), 0))
            if blips.count > 14 { blips.removeFirst() }
        }
        blips = blips.map { ($0.line, $0.along + dt * 0.9) }.filter { $0.along < 1 }
        if hit > 0, cooldown <= 0 {
            // Each bass hit launches a volley; louder music launches more at once.
            for _ in 0..<(1 + Int(level * 4)) {
                let west = Self.westSites.randomElement()!
                let east = Self.eastSites.randomElement()!
                let outbound = Bool.random()
                tracks.append(Track(from: outbound ? west : east, to: outbound ? east : west, bulge: Float.random(in: 22...40), age: 0))
            }
            if tracks.count > 40 { tracks.removeFirst(tracks.count - 40) }
            cooldown = 0.1
        }
        pulse = max(pulse * expf(-dt / 0.16), min(1, max(0, hit)))
        bass += (features.bass - bass) * (1 - expf(-dt / 0.14))
        mid += (features.mid - mid) * (1 - expf(-dt / 0.14))
        let overall = bands.isEmpty ? 0 : bands.reduce(0, +) / Float(bands.count)
        level += (overall - level) * (1 - expf(-dt / 0.4))
        tracks = tracks.map { Track(from: $0.from, to: $0.to, bulge: $0.bulge, age: $0.age + dt) }.filter { $0.age < trackLife }
        for i in contactHold.indices { contactHold[i] = slice(i, of: contactHold.count) > 0.5 ? 0.35 : max(0, contactHold[i] - dt) }

        guard cols >= 90, rows >= 26 else {
            let message = "wargames mode needs a window of at least 90 x 26"
            return plain ? message + "\n" : "\u{1b}[H\u{1b}[2J" + message
        }

        var grid = CellGrid(cols: cols, rows: rows)
        let bodyRows = rows - 1
        let stripRows = 3
        let topRows = (bodyRows - stripRows) / 2
        let bottomRows = bodyRows - stripRows - topRows
        let panelCols = cols / 3

        for index in 0..<6 {
            let column = index % 3
            let x = column * panelCols
            let width = column == 2 ? cols - 2 * panelCols : panelCols
            let y = index < 3 ? 0 : topRows + stripRows
            let height = index < 3 ? topRows : bottomRows
            grid.box(x: x, y: y, width: width, height: height, ink: (pulse > 0.75 ? Ink.orange : Ink.white).rawValue)
            var canvas = DotCanvas(cols: width - 2, rows: height - 2)
            var title = ""
            var titleAtTop = false
            var overlay: [(col: Int, row: Int, text: String, ink: Ink)] = []
            switch index {
            case 0:
                drawLand(on: &canvas, region: .world)
                drawTracks(on: &canvas, region: .world)
                title = "MISSILE WARNING"
            case 1:
                drawLand(on: &canvas, region: .west)
                drawSites(on: &canvas, region: .west, sites: Self.westSites, ink: .blue)
                drawTracks(on: &canvas, region: .west)
                title = "CONTINENTAL TRACK"
            case 2:
                drawLand(on: &canvas, region: .west)
                drawContacts(on: &canvas)
                title = "SUB-LAUNCH DETECTION"
                titleAtTop = true
            case 3:
                drawLand(on: &canvas, region: .east)
                drawSites(on: &canvas, region: .east, sites: Self.eastSites, ink: .orange)
                drawTracks(on: &canvas, region: .east)
                title = "FORWARD SITES"
            case 4:
                drawLand(on: &canvas, region: .world)
                drawSites(on: &canvas, region: .world, sites: Self.westSites + Self.eastSites, ink: .white)
                let sweep = (time * 0.12).truncatingRemainder(dividingBy: 1) * canvas.width
                canvas.path([Point(sweep, 0), Point(sweep, canvas.height)], color: Ink.dim.rawValue, dash: (2, 3))
                title = "GLOBAL STATUS"
            default:
                overlay = drawTactical(on: &canvas)
                title = "TACTICAL PLOT"
            }
            grid.blit(canvas, x: x + 1, y: y + 1)
            for label in overlay {
                grid.put(label.text, x: x + 1 + label.col, y: y + 1 + label.row, ink: label.ink.rawValue, limit: x + width - 1)
            }
            grid.put(title, x: x + 3, y: titleAtTop ? y + 1 : y + height - 2, ink: Ink.white.rawValue, limit: x + width - 1)
        }

        // Lamp strip between the two rows of screens: one cluster of lamps and a readout per band.
        let clusters = cols / 8
        for cluster in 0..<clusters {
            let value = slice(cluster, of: clusters)
            let x = cluster * 8 + 2
            grid.put("▄▄▄▄", x: x, y: topRows, ink: (pulse > 0.6 || value > 0.4 ? Ink.white : Ink.dim).rawValue)
            grid.put(String(format: "%04d", Int(value * 9999)), x: x, y: topRows + 1, ink: (value > 0.7 ? Ink.orange : Ink.red).rawValue)
            grid.put("▀▀▀▀", x: x, y: topRows + 2, ink: (value > 0.5 ? Ink.red : Ink.blue).rawValue)
        }

        // Alert level: quiet is 5, flat-out is 1.
        let alert = max(1, min(5, 5 - Int(level * 6)))
        let alertText = " DEFCON \(alert) "
        grid.put(" WARGAMES (1983) · \(Footer.keys)", x: 0, y: rows - 1, ink: Ink.dim.rawValue, limit: cols - alertText.count - 2)
        grid.put(alertText, x: cols - alertText.count - 1, y: rows - 1, ink: (alert <= 2 ? Ink.red : (alert == 3 ? Ink.orange : Ink.green)).rawValue, reverse: true)
        return grid.render(palette: Self.palette, depth: depth, plain: plain)
    }

    private func ring(on canvas: inout DotCanvas, centre: Point, radius: Float, ink: Ink) {
        let segments = max(8, Int(radius * 2))
        canvas.path((0...segments).map { i -> Point in
            let a = Float(i) / Float(segments) * 2 * .pi
            return centre + Point(cosf(a), sinf(a)) * radius
        }, color: ink.rawValue)
    }

    private func drawLand(on canvas: inout DotCanvas, region: Region) {
        for shape in Self.land {
            let points = shape.points.map { region.project($0, width: canvas.width, height: canvas.height) }
            canvas.path(points, color: shape.ink.rawValue, closed: true)
        }
    }

    /// Sites are small squares that swell and turn white while their band is loud.
    private func drawSites(on canvas: inout DotCanvas, region: Region, sites: [Point], ink: Ink) {
        for (index, site) in sites.enumerated() {
            let value = slice(index, of: sites.count)
            let p = region.project(site, width: canvas.width, height: canvas.height)
            let half: Float = value > 0.5 ? 2.5 : 1
            let corners = [p + Point(-half, -half), p + Point(half, -half), p + Point(half, half), p + Point(-half, half)]
            canvas.path(corners, color: (value > 0.5 ? Ink.white : ink).rawValue, closed: true)
        }
    }

    /// Tracks climb north out of one continent and come down on the other, then leave a spreading impact ring.
    private func drawTracks(on canvas: inout DotCanvas, region: Region) {
        for track in tracks {
            let progress = min(1, track.age / flight)
            let steps = 36
            let reached = max(1, Int(Float(steps) * progress))
            let points = (0...reached).map { k -> Point in
                let t = Float(k) / Float(steps)
                let position = track.from + (track.to - track.from) * t
                return region.project(Point(position.x, position.y + track.bulge * sinf(.pi * t)), width: canvas.width, height: canvas.height)
            }
            let landed = track.age > flight
            if track.age < 0.2 {
                // Launch flash, on the beat itself.
                ring(on: &canvas, centre: region.project(track.from, width: canvas.width, height: canvas.height), radius: 2 + track.age * 30, ink: .white)
            }
            canvas.path(points, color: Ink.white.rawValue, dash: landed ? (2, 2) : nil)
            if landed {
                let target = region.project(track.to, width: canvas.width, height: canvas.height)
                ring(on: &canvas, centre: target, radius: 2 + (track.age - flight) * 9, ink: .red)
                ring(on: &canvas, centre: target, radius: 1.5, ink: .white)
            }
        }
    }

    /// Offshore detection rings. A ring whose band is loud draws a line to its target and marks it.
    private func drawContacts(on canvas: inout DotCanvas) {
        let region = Region.west
        for (index, contact) in Self.contacts.enumerated() {
            let value = slice(index, of: Self.contacts.count)
            let at = region.project(contact.at, width: canvas.width, height: canvas.height)
            let live = contactHold[index] > 0
            ring(on: &canvas, centre: at, radius: 3 + 3 * value, ink: live ? .white : .red)
            canvas.path([at + Point(-2, 0), at + Point(2, 0)], color: Ink.red.rawValue)
            if live {
                let target = region.project(contact.target, width: canvas.width, height: canvas.height)
                canvas.path([at, target], color: Ink.white.rawValue, dash: (4, 2), phase: -Int(time * 20))
                ring(on: &canvas, centre: target, radius: 2.5, ink: .white)
                ring(on: &canvas, centre: target, radius: 1.2, ink: .white)
            }
        }
    }

    private static let airways: [(Point, Point)] = [
        (Point(0, 0.25), Point(1, 0.8)), (Point(0, 0.45), Point(1, 0.62)), (Point(0.05, 1), Point(0.75, 0)),
        (Point(0.35, 0), Point(1, 0.45)), (Point(0, 0.7), Point(1, 0.95)),
    ]
    private static let shoreline: [Point] = [
        Point(0, 0.12), Point(0.12, 0.2), Point(0.18, 0.1), Point(0.3, 0.22), Point(0.27, 0.38), Point(0.4, 0.5),
        Point(0.36, 0.66), Point(0.5, 0.72), Point(0.48, 0.9), Point(0.6, 1),
    ]
    private static let waypoints: [(line: Int, along: Float)] = [(0, 0.55), (1, 0.3), (2, 0.6), (3, 0.5), (4, 0.75)]

    /// A fixed chart of airways, a shoreline and a red threat zone. The geometry holds still;
    /// the music shows up as contacts running down the airways and the zone swelling on each hit.
    private func drawTactical(on canvas: inout DotCanvas) -> [(col: Int, row: Int, text: String, ink: Ink)] {
        let w = canvas.width
        let h = canvas.height
        let unit = min(w, h)
        func place(_ p: Point) -> Point { Point(p.x * w, p.y * h) }
        var labels: [(col: Int, row: Int, text: String, ink: Ink)] = []

        canvas.path(Self.shoreline.map(place), color: Ink.white.rawValue)
        for airway in Self.airways {
            canvas.path([place(airway.0), place(airway.1)], color: Ink.dim.rawValue)
        }

        // Threat zone: two nested irregular pentagons and a heading arrow.
        let centre = place(Point(0.62, 0.42))
        let reach = unit * 0.2 * (1 + 0.3 * bass + 0.35 * pulse)
        let shape: [Float] = [1, 0.8, 1.1, 0.9, 0.75]
        func zone(_ scale: Float) -> [Point] {
            shape.enumerated().map { k, radius -> Point in
                let a = 0.3 + Float(k) / Float(shape.count) * 2 * .pi
                return centre + Point(cosf(a), sinf(a)) * radius * reach * scale
            }
        }
        canvas.path(zone(1), color: Ink.red.rawValue, closed: true)
        canvas.path(zone(0.55), color: Ink.red.rawValue, closed: true)
        let heading = -0.7 + 0.5 * sinf(time * 0.3)
        let direction = Point(cosf(heading), sinf(heading))
        let tail = centre + direction * reach * 0.6
        let tip = tail + direction * unit * 0.3
        let side = Point(-direction.y, direction.x)
        canvas.path([tail, tip], color: Ink.red.rawValue)
        canvas.path([tip - direction * 7 + side * 4, tip, tip - direction * 7 - side * 4], color: Ink.red.rawValue, closed: true)

        // Fixed waypoints, each showing its band as a four-digit readout.
        for (index, waypoint) in Self.waypoints.enumerated() {
            let airway = Self.airways[waypoint.line]
            let p = place(airway.0 + (airway.1 - airway.0) * waypoint.along)
            let value = slice(index, of: Self.waypoints.count)
            ring(on: &canvas, centre: p, radius: 2, ink: value > 0.5 ? .white : .blue)
            labels.append((Int(p.x / 2) + 2, Int(p.y / 4), String(format: "%04d", Int(value * 9999)), value > 0.5 ? .orange : .red))
        }

        // Contacts launched by drum hits run the length of their airway.
        for blip in blips {
            let airway = Self.airways[blip.line]
            let p = place(airway.0 + (airway.1 - airway.0) * blip.along)
            ring(on: &canvas, centre: p, radius: 3, ink: .white)
            ring(on: &canvas, centre: p, radius: 1.2, ink: .white)
        }
        return labels.filter { $0.row >= 0 && $0.row < canvas.rows - 1 }
    }
}
