#!/bin/bash
# Run the transient shell's selector without a PSP or a trailing CR.
set -eu
cd "$(dirname "$0")/.."
: "${ANDLANG:?set ANDLANG to the host compiler}"
work=$(mktemp -d "${TMPDIR:?}/command-select.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export ANDLANG_CACHE_DIR="$work/cache"
sed -n '/^fn delim(/,/^}/p; /^enum Command {/,/^}/p;
    /^fn matches_word(/,/^}/p; /^fn command(/,/^}/p' command/src/main.and >"$work/select.and"
cat >>"$work/select.and" <<'EOF'
fn select(text: str) -> Command {
    var line: [u8; 128] = [0; 128]
    var n: usize = 0
    for c in text.bytes() {
        line[n] = c
        n += 1
    }
    command(line[..n])
}

fn main() {
    if select("rem x") is Command.Rem {} else { std.process.exit(1) }
    if select("pause") is Command.Pause {} else { std.process.exit(2) }
    if select("DaTe=1-2-84") is Command.Date {} else { std.process.exit(3) }
    if select("time") is Command.Time {} else { std.process.exit(4) }
    if select("COPY,old,new") is Command.Copy {} else { std.process.exit(5) }
    if select("rEn\ta b") is Command.Ren {} else { std.process.exit(6) }
    if select("Rename a b") is Command.Rename {} else { std.process.exit(7) }
    if select("del") is Command.Del {} else { std.process.exit(8) }
    if select("Erase a") is Command.Erase {} else { std.process.exit(9) }
    if select("dir") is Command.Dir {} else { std.process.exit(10) }
    if select("TYPE a") is Command.Type {} else { std.process.exit(11) }
    if select("") is Command.External {} else { std.process.exit(12) }
    if select("RE") is Command.External {} else { std.process.exit(13) }
    if select("RENAM") is Command.External {} else { std.process.exit(14) }
    if select("RENAME2") is Command.External {} else { std.process.exit(15) }
    if select("dir/w") is Command.External {} else { std.process.exit(16) }
    if select("TYPE.COM") is Command.External {} else { std.process.exit(17) }
    if select(" copy") is Command.External {} else { std.process.exit(18) }
    std.process.exit(0)
}
EOF
"$ANDLANG" build "$work/select.and" -o "$work/check"
"$work/check"
echo 'PASS: COMMAND built-ins, delimiters, aliases, prefixes and external names'
