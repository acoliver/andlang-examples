# Shared guest driver for the test-copy-{full,many,con}.sh tests.
# Sourced inside the qemutest container with /tools mounted and the
# current directory set to a disposable results directory.

fat() { perl /tools/tests/fat12.pl "$@"; }

die() {
    echo "FAIL: $*" >&2
    exit 1
}

# Read VGA text memory afresh into screen.txt (runs in the monitor feeder).
screen() {
    local i
    rm -f screen.bin
    echo 'pmemsave 0xb8000 4000 screen.bin'
    for i in {1..100}; do
        if [[ -f screen.bin && $(stat -c %s screen.bin) -eq 4000 ]]; then
            od -An -v -tu1 screen.bin |
                awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' |
                sed 's/ *$//' >screen.txt
            return 0
        fi
        sleep .05
    done
    die 'no VGA dump from the monitor'
}

# Wait until the screen matches an awk program's END status.
wait_screen() {
    local label=$1 program=$2 i
    for ((i = 0; i < ${WAIT_POLLS:-200}; i++)); do
        sleep .2
        screen
        if CMD=${3-} awk "$program" screen.txt; then return 0; fi
    done
    cat screen.txt >&2
    die "timed out waiting for $label"
}

wait_text() { wait_screen "$1" 'index($0, ENVIRON["CMD"]) {f=1} END {exit !f}' "$1"; }

# Type one string on the guest keyboard.
type_keys() {
    local text=$1 i c key
    for ((i = 0; i < ${#text}; i++)); do
        c=${text:i:1}
        case $c in
            [a-z0-9]) key=$c ;;
            [A-Z]) key=shift-${c,,} ;;
            ' ') key=spc ;;
            .) key=dot ;;
            +) key=shift-equal ;;
            '*') key=shift-8 ;;
            '?') key=shift-slash ;;
            /) key=slash ;;
            :) key=shift-semicolon ;;
            %) key=shift-5 ;;
            '[') key=bracket_left ;;
            ']') key=bracket_right ;;
            ,) key=comma ;;
            =) key=equal ;;
            -) key=minus ;;
            $'\x1a') key=ctrl-z ;;
            $'\x03') key=ctrl-c ;;
            $'\b') key=backspace ;;
            *) die "no key for [$c]" ;;
        esac
        echo "sendkey $key 30"
        sleep .08
    done
}
enter() { echo 'sendkey ret 30'; sleep .15; }

# With no AUTOEXEC.BAT the shell asks for date and time first.
skip_clock() {
    wait_text 'Enter new date:'
    enter
    wait_text 'Enter new time:'
    enter
    wait_screen prompt 'NF {last=$0} END {exit !(last == "A:")}'
}

# Lines printed between the echo of $1 and the next prompt.
output_of() {
    CMD="A:$1" awk '$0 == ENVIRON["CMD"] {n=0; on=1; next} on {line[++n]=$0}
        END {while (n && line[n] == "") n--; if (line[n] == "A:") n--;
             while (n && line[n] == "") n--; for (i=1;i<=n;i++) print line[i]}' screen.txt
}

wait_prompt_after() {
    wait_screen "prompt after $1" '$0 == ENVIRON["CMD"] {seen=1} NF {last=$0}
        END {exit !(seen && last == "A:")}' "A:$1"
}

# Compare the output of the finished command with the expected lines.
expect_output() {
    local cmd=$1 got want
    shift
    got=$(output_of "$cmd")
    want=$(printf '%s\n' "$@")
    printf '== %s\n%s\n' "$cmd" "$got" >>transcript.txt
    if [[ $got != "$want" ]]; then
        printf 'FAIL: %s\n--- expected\n%s\n--- got\n%s\n' "$cmd" "$want" "$got" >&2
        echo "$cmd" >>failures.txt
    fi
}

# Run one command and check its output.
run() {
    local cmd=$1
    type_keys "$cmd"
    enter
    wait_prompt_after "$cmd"
    expect_output "$@"
}

# Cold-boot the image and feed it the keystrokes produced by $2.
session() {
    local image=$1 script=$2
    rm -f screen.bin screen.txt
    {
        if ! (set -e; skip_clock; "$script"); then touch feeder-failed; fi
        echo quit
    } | timeout "${SESSION_TIMEOUT:-600}" qemu-system-i386 -m 4 -nic none -boot a -no-reboot \
        -display none ${QEMU_EXTRA:-} -drive file="$image",if=floppy,format=raw -monitor stdio >monitor.log
    [[ ! -e feeder-failed ]] || die "guest session $script did not complete"
}

# Persisted bytes of guest file $2 must equal host file $3.
same_file() {
    fat "$1" cat "$2" >got.bin || die "$2 missing from the image"
    cmp got.bin "$3" || {
        echo "$2: got"; od -An -c got.bin | head -20; echo 'expected'; od -An -c "$3" | head -20
        die "$2 bytes differ"
    } >&2
}
absent() { ! fat "$1" exists "$2" || die "$2 must not exist"; }
no_failures() { [[ ! -s failures.txt ]] || die "guest output mismatches: $(tr '\n' ';' <failures.txt)"; }
