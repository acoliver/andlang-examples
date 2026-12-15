# Pong in Andlang

A console Pong game: you (left paddle, up/down arrows) vs the computer
(right paddle). First to 2 points wins. The ball moves at human speed;
the AI is beatable but hard.

## Files

- `src/main.and` - the game, in Andlang.
- `src/term.and` - the terminal layer, also in Andlang: raw mode,
  non-blocking key reads, window size, sleep, and terminal restore on
  exit. It uses libc on Linux and macOS. The experimental Windows backend
  uses native console input events and requires a console that supports
  virtual terminal output. It has not been tested on Windows.
  There is no C in this package.

## Build and run

This is an Andlang package (`andlang.toml` + `src/`):

```sh
andlang build --locked --release
./target/andl/release/pong
```

On Linux and macOS, `./build.sh` also creates a `./pong` shortcut to the
release binary. After building, run `python3 tools/check-serve.py` to check
that the ball moves without keyboard input and quitting restores the terminal.

## Controls

- Up arrow / Down arrow: move your paddle.
- `q` or Ctrl-C: quit.

The game resizes with the terminal window mid-play. It needs at least
42x15 characters; smaller terminals get a message and exit.

## One difference from the old C-shim version

The C shim restored the terminal from an `atexit` handler, which ran even
when the program crashed. Andlang has no mutable globals and no atexit, so
`src/main.and` restores the terminal with `defer` instead. A panic (exit
code 101) skips `defer` and leaves the terminal in raw mode; if that
happens, run `reset` or `stty sane` to recover. Normal exits and `q`
restore the terminal cleanly.

## How the AI works

The AI predicts where the ball will land, adds a persistent error (so a
wrong estimate stays wrong for the rally), reacts with a delay, moves
slower than you, and occasionally misreads completely. Aim away from
where it thinks the ball will land and it cannot catch up.
