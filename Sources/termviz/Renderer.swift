import Foundation

struct RGB: Equatable {
    var r: Float
    var g: Float
    var b: Float

    func mixed(with other: RGB, _ t: Float) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }
}

struct Theme {
    let name: String
    /// Gradient stops, bottom to top (or left to right when `horizontal`). Empty means the terminal's own text colour.
    let stops: [RGB]
    let horizontal: Bool

    func color(at t: Float) -> RGB? {
        guard let first = stops.first else { return nil }
        guard stops.count > 1 else { return first }
        let position = min(max(t, 0), 1) * Float(stops.count - 1)
        let index = min(stops.count - 2, Int(position))
        return stops[index].mixed(with: stops[index + 1], position - Float(index))
    }

    static let all: [Theme] = [
        Theme(name: "aurora", stops: [RGB(r: 0, g: 190, b: 170), RGB(r: 60, g: 140, b: 255), RGB(r: 175, g: 95, b: 255)], horizontal: false),
        Theme(name: "sunset", stops: [RGB(r: 95, g: 40, b: 170), RGB(r: 235, g: 60, b: 130), RGB(r: 255, g: 140, b: 50), RGB(r: 255, g: 220, b: 100)], horizontal: false),
        Theme(name: "ember", stops: [RGB(r: 150, g: 20, b: 20), RGB(r: 240, g: 80, b: 20), RGB(r: 255, g: 210, b: 70)], horizontal: false),
        Theme(name: "ice", stops: [RGB(r: 30, g: 80, b: 220), RGB(r: 60, g: 200, b: 240), RGB(r: 235, g: 250, b: 255)], horizontal: false),
        Theme(name: "spectrum", stops: [RGB(r: 255, g: 70, b: 90), RGB(r: 255, g: 190, b: 50), RGB(r: 80, g: 220, b: 110), RGB(r: 50, g: 190, b: 255), RGB(r: 170, g: 100, b: 255)], horizontal: true),
        Theme(name: "mono", stops: [], horizontal: false),
    ]
}

enum Mode: String, CaseIterable {
    case bars
    case mirror
    case approach
    case park
    case wargames
    case trench
    case glide
    case tracker
    case winamp
    case milkdrop
    case avs
    case spinner
}

enum ColorDepth {
    case truecolor
    case ansi256

    static func detect() -> ColorDepth {
        let value = ProcessInfo.processInfo.environment["COLORTERM"]?.lowercased() ?? ""
        return value.contains("truecolor") || value.contains("24bit") ? .truecolor : .ansi256
    }

    func foreground(_ c: RGB) -> String {
        switch self {
        case .truecolor:
            return "\u{1b}[38;2;\(Int(c.r.rounded()));\(Int(c.g.rounded()));\(Int(c.b.rounded()))m"
        case .ansi256:
            func level(_ v: Float) -> Int { min(5, max(0, Int((v / 255 * 5).rounded()))) }
            return "\u{1b}[38;5;\(16 + 36 * level(c.r) + 6 * level(c.g) + level(c.b))m"
        }
    }
}

struct Layout {
    let barWidth: Int
    let gap: Int
    let count: Int
    let leftPad: Int

    init(cols: Int, barWidth: Int = 2, gap: Int = 1) {
        self.barWidth = barWidth
        self.gap = gap
        count = max(1, (cols + gap) / (barWidth + gap))
        leftPad = max(0, (cols - (count * (barWidth + gap) - gap)) / 2)
    }
}

struct Renderer {
    var depth: ColorDepth
    /// Plain output carries no escape codes at all; used for snapshots.
    var plain = false

    private static let blocks: [String] = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
    private static let white = RGB(r: 255, g: 255, b: 255)

    func frame(cols: Int, rows: Int, layout: Layout, bars: [Float], peaks: [Float], mode: Mode, theme: Theme, status: String) -> String {
        let height = max(1, rows - 1)
        var out = ""
        out.reserveCapacity(cols * rows * 4)
        if !plain { out += "\u{1b}[?2026h\u{1b}[H" }

        let pad = String(repeating: " ", count: layout.leftPad)
        let gap = String(repeating: " ", count: layout.gap)
        let empty = String(repeating: " ", count: layout.barWidth)
        let half = max(1, height / 2)
        let span = mode == .bars ? height : half

        for row in 0..<height {
            // `step` counts rows away from the baseline; `inverted` marks the lower half of mirror mode.
            var step = height - 1 - row
            var inverted = false
            var blank = false
            if mode == .mirror {
                if row < half {
                    step = half - 1 - row
                } else if row < half * 2 {
                    step = row - half
                    inverted = true
                } else {
                    blank = true
                }
            }

            var current: String? = nil
            out += pad
            if !blank {
                let rowT = Float(step) / Float(max(1, span - 1))
                for i in 0..<layout.count {
                    let level = max(1, Int((bars[i] * Float(span * 8)).rounded()))
                    let fill = min(8, max(0, level - step * 8))
                    let t = theme.horizontal ? Float(i) / Float(max(1, layout.count - 1)) : rowT
                    var glyph = empty
                    var color = theme.color(at: t)
                    var reverse = false

                    if fill > 0 {
                        if !inverted || fill == 8 {
                            glyph = String(repeating: Self.blocks[fill], count: layout.barWidth)
                        } else if plain {
                            glyph = fill >= 4 ? String(repeating: "▀", count: layout.barWidth) : empty
                        } else {
                            // No "upper N eighths" glyphs exist, so draw the complement in reverse video.
                            glyph = String(repeating: Self.blocks[8 - fill], count: layout.barWidth)
                            reverse = true
                        }
                    } else if mode == .bars {
                        let peak = Int((peaks[i] * Float(span * 8)).rounded())
                        if peak > level, min(peak - 1, span * 8 - 1) / 8 == step {
                            let sub = (peak - 1) % 8
                            glyph = String(repeating: sub < 3 ? "▁" : (sub < 6 ? "─" : "▔"), count: layout.barWidth)
                            color = color?.mixed(with: Self.white, 0.55)
                        } else {
                            color = nil
                        }
                    } else {
                        color = nil
                    }

                    if !plain, let color {
                        let code = depth.foreground(color)
                        if code != current {
                            out += code
                            current = code
                        }
                    }
                    if reverse { out += "\u{1b}[7m" }
                    out += glyph
                    if reverse { out += "\u{1b}[27m" }
                    if i < layout.count - 1 { out += gap }
                }
            }
            out += plain ? "\n" : "\u{1b}[0m\u{1b}[K\r\n"
        }

        let line = String(status.prefix(max(0, cols - 1)))
        out += plain ? line + "\n" : "\u{1b}[2m" + line + "\u{1b}[0m\u{1b}[K\u{1b}[?2026l"
        return out
    }
}
