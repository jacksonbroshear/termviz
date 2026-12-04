import Foundation

let usage = """
termviz — a terminal visualizer for whatever your Mac is playing

Usage: termviz [options]

  --theme NAME    \(Theme.all.map(\.name).joined(separator: ", "))
  --mode NAME     \(Mode.allCases.map(\.rawValue).joined(separator: ", "))
  --cycle [SECS]  step through the modes automatically, every SECS seconds (default 20)
  --fps N         frames per second (default 60)
  --demo          use a built-in synthetic beat instead of capturing audio
  --probe [SECS]  print captured audio levels instead of drawing (default 5 seconds)
  --snapshot WxH  print one plain-text frame after a moment of audio, then exit
  --help

Keys while running: m next mode, a auto-cycle on/off, - and + shorten or lengthen
the auto-cycle time, c colour (bars and mirror), q quit.

Capture needs the audio-only permission for your terminal app: System Settings →
Privacy & Security → Screen & System Audio Recording → System Audio Recording Only.
If the display stays flat while music plays, add your terminal there and reopen it.
"""

struct Options {
    var themeIndex = 0
    var mode = Mode.bars
    var fps = 60.0
    var cycleSeconds: Float? = nil
    var demo = false
    var probeSeconds: Double? = nil
    var snapshot: (cols: Int, rows: Int)? = nil
}

func fail(_ message: String) -> Never {
    printError("termviz: \(message)")
    exit(1)
}

func parseOptions() -> Options {
    var options = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    func value(for flag: String) -> String {
        guard !args.isEmpty else { fail("\(flag) needs a value") }
        return args.removeFirst()
    }
    while !args.isEmpty {
        let arg = args.removeFirst()
        switch arg {
        case "--help", "-h":
            print(usage)
            exit(0)
        case "--theme":
            let name = value(for: arg)
            guard let index = Theme.all.firstIndex(where: { $0.name == name }) else { fail("unknown theme \(name)") }
            options.themeIndex = index
        case "--mode":
            let name = value(for: arg)
            guard let mode = Mode(rawValue: name) else { fail("unknown mode \(name)") }
            options.mode = mode
        case "--fps":
            guard let fps = Double(value(for: arg)), fps >= 1, fps <= 240 else { fail("--fps takes a number from 1 to 240") }
            options.fps = fps
        case "--cycle":
            if let next = args.first, let seconds = Float(next) {
                args.removeFirst()
                guard seconds >= 5, seconds <= 600 else { fail("--cycle takes a number of seconds from 5 to 600") }
                options.cycleSeconds = seconds
            } else {
                options.cycleSeconds = 20
            }
        case "--demo":
            options.demo = true
        case "--probe":
            if let next = args.first, let seconds = Double(next) {
                args.removeFirst()
                options.probeSeconds = seconds
            } else {
                options.probeSeconds = 5
            }
        case "--snapshot":
            let parts = value(for: arg).lowercased().split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2, parts[0] > 0, parts[1] > 1 else { fail("--snapshot takes a size such as 80x24") }
            options.snapshot = (parts[0], parts[1])
        default:
            fail("unknown option \(arg) (try --help)")
        }
    }
    return options
}

let options = parseOptions()
let ring = SampleRing(capacity: Visualizer.fftSize * 4)
let capture = SystemAudioCapture(ring: ring)
let demo = DemoSource(ring: ring)
var sources: [DispatchSourceProtocol] = []

func quit(_ message: String? = nil, code: Int32 = 0) -> Never {
    Term.leave()
    if let message { printError(message) }
    exit(code)
}

func startAudio() async {
    if options.demo {
        demo.start()
        return
    }
    capture.onStop = { error in
        DispatchQueue.main.async { quit("termviz: audio capture stopped: \(error.localizedDescription)", code: 1) }
    }
    do {
        try await capture.start()
    } catch {
        quit("""
        termviz: could not start system audio capture: \(error.localizedDescription)

        Your terminal app may need permission: System Settings → Privacy & Security →
        Screen & System Audio Recording → System Audio Recording Only. Add the terminal you are
        running this in, then quit and reopen it. Run with --demo to see the display without it.
        """, code: 1)
    }
}

func runProbe(seconds: Double) {
    var samples = [Float](repeating: 0, count: 4096)
    var elapsed = 0.0
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
    timer.setEventHandler {
        ring.latest(into: &samples)
        var sum: Float = 0
        var peak: Float = 0
        for s in samples {
            sum += s * s
            peak = max(peak, abs(s))
        }
        let rms = 20 * log10f((sum / Float(samples.count)).squareRoot() + 1e-9)
        let meter = String(repeating: "█", count: max(0, min(40, Int((rms + 80) / 2))))
        print(String(format: "rms %7.1f dB   peak %7.1f dB   %@", rms, 20 * log10f(peak + 1e-9), meter))
        elapsed += 0.25
        if elapsed >= seconds {
            if !options.demo {
                print("frames received: \(capture.framesReceived)")
                if capture.framesReceived == 0 {
                    print("No audio frames arrived: the capture device never started.")
                } else if peak == 0 {
                    print("Frames arrived but all silent. If something was playing, macOS is withholding the audio:")
                    print("add this terminal under Privacy & Security → Screen & System Audio Recording → System Audio Recording Only.")
                }
            }
            exit(0)
        }
    }
    timer.resume()
    sources.append(timer)
}

func runSnapshot(cols: Int, rows: Int) {
    let visualizer = Visualizer(ring: ring, renderer: Renderer(depth: .ansi256, plain: true), mode: options.mode, themeIndex: options.themeIndex)
    if let seconds = options.cycleSeconds {
        visualizer.setCycleSeconds(seconds)
        visualizer.autoCycle = true
    }
    var frames = 0
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now(), repeating: 1.0 / 60)
    timer.setEventHandler {
        let frame = visualizer.frame(cols: cols, rows: rows, dt: 1.0 / 60)
        frames += 1
        if frames == 150 {
            print(frame, terminator: "")
            print(String(format: "level %.1f dB", visualizer.level))
            exit(0)
        }
    }
    timer.resume()
    sources.append(timer)
}

func runInteractive() {
    guard Term.isInteractive else { fail("needs to run in a terminal (try --probe or --snapshot 80x24)") }
    let visualizer = Visualizer(ring: ring, renderer: Renderer(depth: .detect()), mode: options.mode, themeIndex: options.themeIndex)
    if let seconds = options.cycleSeconds {
        visualizer.setCycleSeconds(seconds)
        visualizer.autoCycle = true
    }
    Term.enter()

    for sig in [SIGINT, SIGTERM, SIGHUP] {
        signal(sig, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        source.setEventHandler { quit() }
        source.resume()
        sources.append(source)
    }

    let keys = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
    keys.setEventHandler {
        var buffer = [UInt8](repeating: 0, count: 32)
        let n = read(STDIN_FILENO, &buffer, buffer.count)
        guard n > 0 else { return }
        for byte in buffer[0..<n] {
            switch byte {
            case UInt8(ascii: "q"), UInt8(ascii: "Q"), 3, 4: quit()
            case UInt8(ascii: "m"), UInt8(ascii: "M"): visualizer.nextMode()
            case UInt8(ascii: "c"), UInt8(ascii: "C"): visualizer.nextTheme()
            case UInt8(ascii: "a"), UInt8(ascii: "A"): visualizer.toggleAutoCycle()
            case UInt8(ascii: "+"), UInt8(ascii: "="): visualizer.adjustCycle(longer: true)
            case UInt8(ascii: "-"), UInt8(ascii: "_"): visualizer.adjustCycle(longer: false)
            default: break
            }
        }
    }
    keys.resume()
    sources.append(keys)

    var last = DispatchTime.now()
    let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
    timer.schedule(deadline: .now(), repeating: 1.0 / options.fps, leeway: .milliseconds(1))
    timer.setEventHandler {
        let now = DispatchTime.now()
        let dt = Float(now.uptimeNanoseconds - last.uptimeNanoseconds) / 1e9
        last = now
        let size = Term.size()
        Term.write(visualizer.frame(cols: size.cols, rows: size.rows, dt: min(0.1, max(0.001, dt))))
    }
    timer.resume()
    sources.append(timer)
}

Task {
    await startAudio()
    DispatchQueue.main.async {
        if let seconds = options.probeSeconds {
            runProbe(seconds: seconds)
        } else if let size = options.snapshot {
            runSnapshot(cols: size.cols, rows: size.rows)
        } else {
            runInteractive()
        }
    }
}

dispatchMain()
