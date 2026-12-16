# Meridian — rd-pong

A tabletop game of angles for one player. Defend the jade side, sweep a return
past the coral paddle, and get to five points first.

![Actual gameplay during a charged return](art/gameplay.png)

## Build and play on Linux

Install [Andlang](https://github.com/acoliver/andlang-build), Rust via rustup,
Git, a C toolchain, pkg-config and ALSA development files (`libasound2-dev` on
Debian/Ubuntu). Use a desktop session and a Vulkan-capable GPU driver. Software
Vulkan works for testing but can be slow for live play.

```sh
cd graphics/real-disunity/rd-pong
./build.sh
./play.sh
```

The first build downloads a pinned [Real Disunity SDK revision](https://github.com/acoliver/real-disunity/commit/8530609253391a861383f552ae602eb38f0116ba)
and builds the shared library. This can take several minutes. Later builds reuse
`target/`. Set `RD_DIR` to an absolute checkout of that exact revision to skip
fetching it. `ANDLANG` can point to the installed CLI. The launcher supplies the
library path for `target/andl/release/rd_pong`. To change window size, try
`./play.sh --size 960x540`.

## Controls

- **Enter** selects. Use **Up/Down** or **W/S** to navigate or move.
- **Settings** → **Left/Right** changes difficulty, music, effects and camera.
  Volume zero mutes that channel. Settings last for this session.
- Hit high or low on the paddle to aim. For a late-breaking swerve, move and
  tap **Space** just before contact (within 150 ms) near the center of the paddle.
- **P** or **Esc** pauses. **R** restarts during play. **Q** quits.

Novice sometimes deliberately steers away from an easy shot. Club angles its
returns, while Expert aims away from your position. Neither takes the novice dive.

## Play and capture offline

```sh
./verify.sh
./play.sh --script replays/sweep.keys --ticks 280 --capture target/return.png
./play.sh --script replays/club.keys --ticks 2100 --capture target/club.png --wav target/club.wav
```

`verify.sh` requires Python 3 and a working graphics driver, but no display or
speakers. It runs Andlang tests, replays a 5:0 win and a 0:5 loss, checks scores
and audio (including mute), and saves PNGs and mono 24 kHz WAVs to `target/replays/`.
The input format is `start_tick duration_ticks key` at 60 Hz, starting at tick 0.
Overlapping keys are held together. The sweep script uses only normal player inputs.
A capture without `--ticks` renders the title screen. Captures show the final
frame, not a video. Pixel output may differ by GPU.

## Implementation and verification plan

1. Keep the fixed-step state machine, shot physics, opponents, difficulty and
   settings in `src/model.and`. Test return timing, intentional misses, pause and
   match outcomes from the entry module `src/main.and`.
2. Compose the [original concept](art/concept.png) as a retained 3D table in
   `src/court.and`. It sets the camera, lights and geometry. `src/finishes.and`
   generates the marble textures and material palette. `src/lettering.and` draws
   the game font for `src/hud.and`. `src/music.and` synthesizes the soundtrack
   and effects. The game registers its own controls in `src/main.and`.
3. Use the engine's public `scene::plan::primitives` and `scene::viewer::desktop`
   APIs through the Andlang `desktop` package. The engine owns retained updates,
   input events, playback and capture. This is a handwritten binding, not automatic
   Rust API projection. The example contains no Rust or C source.
4. Check the same executable with deterministic inputs and inspect the frames.
   In a desktop session check title → settings → camera → play → move → pause →
   resume → quit. This also exercises real keyboard events, unlike offline replay.
