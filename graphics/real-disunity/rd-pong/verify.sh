#!/bin/sh
# After build.sh, test the same executable and input path as desktop play.
set -eu
cd "$(dirname "$0")"
export LD_LIBRARY_PATH=$PWD/target/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
export LIBRARY_PATH=$PWD/target/lib${LIBRARY_PATH:+:$LIBRARY_PATH}
"${ANDLANG:-andlang}" test --locked
out=target/replays
mkdir -p "$out"
replay() {
    name=$1
    ticks=$2
    ./play.sh --script "replays/$name.keys" --ticks "$ticks" \
        --capture "$out/$name.png" --wav "$out/$name.wav" > "$out/$name.log"
    grep -Fx "Final score: $3" "$out/$name.log"
    test -s "$out/$name.png"
}
replay sweep 2300 5:0
replay club 2100 0:5
./play.sh --capture "$out/return.png" --script replays/sweep.keys --ticks 280
# Lower both audio settings to zero, return to the table and let a serve play.
cat > "$out/mute.keys" <<'KEYS'
0 1 down
2 1 enter
4 1 down
6 1 left
8 1 left
10 1 left
12 1 down
14 1 left
16 1 left
18 1 left
20 1 left
22 1 escape
24 1 enter
KEYS
./play.sh --capture "$out/mute.png" --script "$out/mute.keys" --ticks 200 --wav "$out/mute.wav"
python3 - <<'PY'
import wave
from pathlib import Path

for name, ticks in [('sweep', 2300), ('club', 2100), ('mute', 200)]:
    with wave.open(str(Path('target/replays') / (name + '.wav'))) as clip:
        if (clip.getframerate(), clip.getsampwidth(), clip.getnchannels(), clip.getnframes()) != (24000, 2, 1, ticks * 400):
            raise SystemExit('Invalid audio format or duration: ' + name)
        if not any(clip.readframes(24000)):
            raise SystemExit('No sound on startup: ' + name)
        audible = any(clip.readframes(clip.getnframes()))
        if audible != (name != 'mute'):
            raise SystemExit('Unexpected audio after first second: ' + name)
print('Verified scores, audio duration, playback and mute. See target/replays/ for frames and WAVs.')
PY
