#!/bin/bash
# Create both files through COMMAND. No host writes between boots.
set -eu
cd "$(dirname "$0")/.."
run=$(mktemp -d "$PWD/build/reboot.XXXXXXXX")
echo "Cold boot evidence: $run"
cp build/dos125.img "$run/test.img"
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools:/tools:ro" -v "$run:/results" -w /results qemutest:x86 bash -euo pipefail <<'EOF'
. /tools/tests/copy-lib.sh
printf 'saved on boot one\r\n\032' >note.exp
fat test.img cat HELLO.COM >hello.exp
absent test.img NOTE.TXT
absent test.img AGAIN.COM
save_files() {
    type_keys 'copy con note.txt'; enter
    wait_text 'A:copy con note.txt'
    type_keys 'saved on boot one'; enter
    type_keys $'\x1a'; enter
    wait_prompt_after 'copy con note.txt'
    run 'copy hello.com again.com' '        1 File(s) copied'
}
reopen_files() {
    run 'type note.txt' 'saved on boot one'
    type_keys 'again'; enter
    # HELLO emits a single ! without CRLF and returns to COMMAND.
    wait_screen 'copied program return' '$0 == "A:again" {seen=1} seen && $0 == "!" {ran=1} NF {last=$0}
        END {exit !(ran && last == "A:")}'
}
session test.img save_files
no_failures
mv monitor.log first.log
mv screen.txt first.txt
session test.img reopen_files
no_failures
fat test.img check
same_file test.img NOTE.TXT note.exp
same_file test.img AGAIN.COM hello.exp
echo 'PASS: created text and copied a COM, cold booted, read the text and ran the copy'
EOF
