#!/bin/bash
# QEMU monitor helpers. Polls use new dump files and a second monitor
# command to flush each request before inspecting the snapshot.
VGA_POLL_ID=0
VGA_LAST_TEXT=
vga_text() {
    od -An -v -tu1 "$1" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d'
}
vga_count() {
    awk -v needle="$1" 'BEGIN { count=0 } { pos=1; while ((found=index(substr($0, pos), needle)) > 0) { count++; pos += found + length(needle) - 1 } } END { print count }' <<<"$2"
}
vga_wait() {
    local needle=$1 label=$2 timeout=${3:-20} deadline file flush text old_count new_count
    deadline=$((SECONDS + timeout))
    old_count=$(vga_count "$needle" "$VGA_LAST_TEXT")
    while (( SECONDS < deadline )); do
        VGA_POLL_ID=$((VGA_POLL_ID + 1))
        file="vga-$label-$VGA_POLL_ID.bin"
        flush="vga-flush-$VGA_POLL_ID.bin"
        rm -f "$file" "$flush"
        echo "pmemsave 0xb8000 4000 $file"
        echo "pmemsave 0xb8000 2 $flush"
        sleep .15
        [[ -s $flush && -s $file ]] || continue
        text=$(vga_text "$file")
        new_count=$(vga_count "$needle" "$text")
        if [[ $new_count -gt $old_count || (${4:-new} == present && $new_count -gt 0) ]]; then
            VGA_LAST_TEXT=$text
            VGA_LAST_FILE=$file
            return 0
        fi
    done
    echo "timed out after ${timeout}s waiting for VGA text: $needle" >&2
    [[ -s ${file:-} ]] && vga_text "$file" >&2
    return 1
}
vga_wait_prompt() {
    local label=$1 timeout=${2:-20} deadline file flush text old_count new_count
    deadline=$((SECONDS + timeout))
    old_count=$(grep -xc 'A>' <<<"$VGA_LAST_TEXT" || true)
    while (( SECONDS < deadline )); do
        VGA_POLL_ID=$((VGA_POLL_ID + 1))
        file="vga-$label-$VGA_POLL_ID.bin"
        flush="vga-flush-$VGA_POLL_ID.bin"
        rm -f "$file" "$flush"
        echo "pmemsave 0xb8000 4000 $file"
        echo "pmemsave 0xb8000 2 $flush"
        sleep .15
        [[ -s $flush && -s $file ]] || continue
        text=$(vga_text "$file")
        new_count=$(grep -xc 'A>' <<<"$text" || true)
        if [[ $new_count -gt $old_count ]] || [[ $(awk 'NF { last=$0 } END { print last }' <<<"$text") == 'A>' ]]; then
            VGA_LAST_TEXT=$text
            VGA_LAST_FILE=$file
            return 0
        fi
    done
    echo "timed out after ${timeout}s waiting for the A> prompt" >&2
    [[ -s ${file:-} ]] && vga_text "$file" >&2
    return 1
}
vga_wait_typed() {
    local label=$1 timeout=$2 key expected='A>'
    shift 2
    for key in "$@"; do
        case $key in
            spc) expected+=' ' ;;
            shift-8) expected+='*' ;;
            slash) expected+='/' ;;
            dot) expected+='.' ;;
            shift-equal) expected+='=' ;;
            ret) ;;
            *) expected+=$key ;;
        esac
    done
    expected=$(printf '%s' "$expected" | sed 's/ *$//')
    vga_wait "$expected" "$label" "$timeout"
}
vga_capture_last_command() {
    local output=$1 key expected='A>'
    shift
    for key in "$@"; do
        case $key in
            spc) expected+=' ' ;;
            shift-8) expected+='*' ;;
            slash) expected+='/' ;;
            dot) expected+='.' ;;
            shift-equal) expected+='=' ;;
            ret) ;;
            *) expected+=$key ;;
        esac
    done
    expected=$(printf '%s' "$expected" | sed 's/ *$//')
    awk -v expected="$expected" 'tolower($0) == tolower(expected) { start=NR }
         { lines[NR]=$0 }
         END { if (!start) exit 1; for (i=start; i<=NR; i++) print lines[i] }' <<<"$VGA_LAST_TEXT" >>"$output"
}
vga_keys() {
    local key delay=${VGA_KEY_DELAY:-.25}
    for key in "$@"; do
        echo "sendkey $key"
        sleep "$delay"
    done
}
vga_line() {
    vga_keys "$@" ret
}
