# My Screen Savior

*The One who saves your screen.*

**Matrix-inspired code rain for agentic workflows on macOS.** I wanted the look of a screen saver without locking my Mac while my AI agents worked in the background.

[![Mirrored green characters falling in staggered columns on black](Preview/rain.gif)](Preview/rain.mp4)

[Full 12-second preview](Preview/rain.mp4) · 1440 × 810 · 12 fps

On my Mac, a separate app displays the rain over the desktop. In my tests, an agent kept reading the app’s status while the animation ran. This repository contains the Objective-C and Metal renderer behind that effect, along with an offscreen demo.

Look closely at one character. It stays in place while the light moves down the column. Each column has its own clock, and the faint glow around each character comes from a second, blurred copy of the glyph.

## Try it on a Mac

With Xcode Command Line Tools installed, run this from the repository root on a Mac with Metal support.

```sh
make test
```

This renders four frames offscreen and checks the fade-in, green channel and peak brightness. It prints the measurements in your terminal. The renderer uses Hiragino Sans W6 and Menlo Bold from your Mac.

To make your own copy of the animation, install FFmpeg with the libx264 encoder and run

```sh
make preview
open build/rain.mp4
```

Both commands work locally. The project draws frames and exports video. It leaves your desktop and screen lock settings alone.

## Make it yours

Try changing `PreviewSeed` in [Tests/Render.m](Tests/Render.m) and running `make preview` again. Each seed gives the columns a different rhythm. Set it back to `83195` to reproduce the original sequence.

If you work with a coding agent, try this prompt.

> Run the frame checks. Render two previews using different seeds, save each under a different filename, and show me both. Leave the original source unchanged when you're done.

## Inside the renderer

- [CodeRain.m](Sources/CodeRain.m) draws the mirrored characters into a texture once. Each frame then needs just two bytes per grid cell, one for the glyph and one for its brightness.
- [CodeRain.metal](Sources/CodeRain.metal) draws the grid in a single pass. The brightest cells shift toward pale green, and the tails fade into black.
- [CodeRain.h](Sources/CodeRain.h) exposes the drawing interface. Pass a Metal drawable for onscreen rendering or `nil` to wait for an offscreen frame.

The sample in [Tests/Render.m](Tests/Render.m) renders to a BGRA texture. The project ships as source code and a preview, without a macOS `.saver` installer.

## License

Copyright © 2026 Bruno Rodrigues.

The [MIT License](LICENSE) covers the source code and documentation in this repository.

**The [animated GIF](Preview/rain.gif) and [preview video](Preview/rain.mp4) are excluded from the MIT License.**
