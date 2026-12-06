# Pong in Andlang

A console Pong game: you (left paddle, up/down arrows) vs the computer
(right paddle). First to 2 points wins. The ball moves at human speed;
the AI is beatable but hard.

## Provenance

This game was built with an AI assistant (Qwen, via the LLxprt Code CLI)
in about five prompts: one to create it, then one prompt per bug report.
The bugs were not syntax errors. Andlang's type checker caught those at
once. Every bug was a gameplay or rendering bug: a screen full of
mangled diagonal garbage, a near-vertical ball that looked like several
balls, an AI that whiffed the opening serve, a frame that scrolled its
own top row, a sluggish paddle, and a computer paddle that vibrated in
place. The assistant made the same class of mistakes here that it makes
in Rust: integer fixed-point math that silently changed units, terminal
output flags that changed how every newline behaved, and control flow
that never called the function you thought it called. The compiler will
not catch that for you.

## Andlang version

Built and tested against the stage0 compiler at milestone v0.08
(`andlang stage0 0.0.1`, commit `4c6e500`). Andlang is pre-alpha and the
language is still moving, so newer compiler versions may need small
adjustments. To get the compiler, follow the build instructions in the
[andlang repository](https://github.com/acoliver/andlang).

## Build and run

You need a C compiler and the `andlang` binary on your PATH (or set the
`ANDLANG` environment variable to its location).

```sh
./build.sh   # compiles term.c, links, and writes ./pong
./pong
```

Under the hood, Andlang's `@link` only appends `-lname`; it cannot add
extra C source files. So the build script compiles the terminal shim as
a static library, puts it where the linker can find it, and lets Andlang
link against it:

```sh
cc -std=c11 -O2 -c term.c -o /tmp/term.o
ar rcs /tmp/libpong_term.a /tmp/term.o
LIBRARY_PATH=/tmp andlang run main.and
```

Or build an executable directly:

```sh
LIBRARY_PATH=/tmp andlang build main.and -o pong
./pong
```

## Files

- `main.and` - the game, in Andlang.
- `term.c` - the terminal shim: raw mode, non-blocking key reads, window
  size, sleep, and terminal restore on exit. Andlang has no terminal or
  timing stdlib, so this small C file provides it.
- `build.sh` - builds the shim into a static library and links the game.

## Controls

- Up arrow / Down arrow: move your paddle.
- `q`: quit.

The game resizes with the terminal window mid-play. It needs at least
42x15 characters; smaller terminals get a message and exit.

## How the AI works

The AI predicts where the ball will land, adds a persistent error (so a
wrong estimate stays wrong for the rally), reacts with a delay, moves
slower than you, and occasionally misreads completely mid-rally. Aim
away from where it thinks the ball will land and it cannot catch up.