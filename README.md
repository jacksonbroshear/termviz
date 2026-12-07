# termviz

A retro scifi movie themed music visualizer that runs in your terminal and reacts to whatever your Mac is playing. No loopback driver, no virtual audio device: it captures system audio directly.

It has twelve modes, from plain spectrum bars to displays styled after the computer screens in old films and the classic Winamp visualizers.

Movies include: Alien, Jurassic Park, War Games, Escape from New York, Blade Runner, and Star Wars.

![termviz cycling through its modes](docs/demo.gif)

[Watch the clip at full quality](docs/demo.mp4)

## Requirements

- macOS 14.2 or later
- Apple's Command Line Tools (`xcode-select --install`). Xcode itself is not needed.
- A terminal with Unicode support. 24-bit colour looks best; 256 colours also works.

## Build

```bash
git clone https://github.com/jacksonbroshear/termviz.git
cd termviz
./build.sh
```

This produces `bin/termviz`.

## Permission

termviz needs macOS's audio-only capture permission, granted to the terminal app you run it in (Terminal, iTerm, Ghostty and so on):

1. Open System Settings → Privacy & Security → Screen & System Audio Recording.
2. Under **System Audio Recording Only**, add your terminal app and switch it on.
3. Quit and reopen the terminal.

It never records the screen. If the display stays flat while music is playing, the permission is the usual cause; `bin/termviz --probe` prints the captured levels so you can check.

## Run

```bash
bin/termviz
```

Play some music and it starts moving. To try it without any permission or audio, use the built-in synthetic beat:

```bash
bin/termviz --demo
```

### Keys

| Key | Action |
| --- | --- |
| `m` | Next mode |
| `a` | Auto-cycle through the modes, on or off |
| `+` / `-` | Lengthen or shorten the auto-cycle time (5 seconds to 10 minutes) |
| `c` | Next colour theme (bars and mirror modes) |
| `q` | Quit |

The current keys and auto-cycle time are shown in the bottom-left corner of every mode.

### Options

| Option | What it does |
| --- | --- |
| `--mode NAME` | Start in a given mode (see below) |
| `--cycle [SECS]` | Step through the modes automatically, every `SECS` seconds (default 20) |
| `--theme NAME` | Colour theme for bars and mirror: `aurora`, `sunset`, `ember`, `ice`, `spectrum`, `mono` |
| `--fps N` | Frames per second (default 60) |
| `--demo` | Use a built-in synthetic beat instead of capturing audio |
| `--probe [SECS]` | Print captured audio levels instead of drawing |
| `--snapshot WxH` | Print one plain-text frame, then exit |

For example, to cycle through everything with a new mode every 30 seconds:

```bash
bin/termviz --cycle 30
```

## Modes

| Mode | Styled after | How the music drives it |
| --- | --- | --- |
| `bars` | — | Spectrum bars with falling peak markers |
| `mirror` | — | The same bars mirrored around a centre line |
| `approach` | Alien (1979) | A corridor of frames along an approach path to a slowly turning planet; the path leans and the frames pulse with the music |
| `park` | Jurassic Park (1993) | A control-room console: doors unlock as their bands get loud, bass hits send tremor rings across the floor plan, loudness drives the tour car |
| `wargames` | WarGames (1983) | Six situation-room screens: drum hits launch tracks between continents, loudness sets the DEFCON level |
| `trench` | Star Wars (1977) | A targeting computer: trench walls are cut from the bass and treble, and the brackets lock on each hit |
| `glide` | Escape from New York (1981) | A wireframe city whose eight building columns are the spectrum |
| `tracker` | Aliens (1986) | A motion tracker: drum hits send out pings, sharp high hits drop in contacts that close on you |
| `spinner` | Blade Runner (1982) | A flying car's dashboard: corridor lines flow with the tempo, gates expand on each hit, the city either side is the spectrum |
| `winamp` | Winamp's main window (1997) | Nineteen segmented bars, green to red, with hanging peak markers and an oscilloscope |
| `milkdrop` | MilkDrop (2001) | The waveform drawn into an image that keeps zooming and rippling into itself |
| `avs` | Winamp AVS | A waveform ring pulled into a spiral, flashing on the beat |

The film modes are original displays made in the style of those screens, not copies of them. `milkdrop` and `avs` draw full-colour pixels and send much more data per frame; if they stutter in your terminal, try `--fps 30`.

Most modes need a reasonably large window. `wargames` wants at least 90 × 26, and they all look better full screen.

## How it works

- **Capture:** a Core Audio process tap reads the system's output mix, which is why only the audio-only permission is needed.
- **Analysis:** an FFT of the most recent audio gives log-spaced frequency bands, with automatic gain so quiet and loud music both fill the display. A second, much shorter FFT watches for sudden jumps in energy to detect drum hits.
- **Drawing:** line art is made of braille characters (a 2 × 4 grid of dots per cell), bars use block characters, and the pixel modes use half-block characters with separate foreground and background colours.

## Notes

- With Bluetooth headphones the picture can lead the sound slightly, because the audio reaches your ears later than it reaches the visualizer.
- macOS only. The capture code is specific to Core Audio.

## Licence

MIT. See [LICENSE](LICENSE).
