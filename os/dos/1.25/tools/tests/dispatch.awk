# Extract selected INT 21h arms, including their selectors, for host adapters.
# Pass the first selector of each arm in -v arms="0x01 0x02 ...".
BEGIN {
    n = split(arms, keys, " ")
    for (i = 1; i <= n; i++) wanted[keys[i]] = 1
    print "        match fn_num {"
}
/^fn dispatch21\(/ { dispatch = 1 }
dispatch && /^        match fn_num \{/ { table = 1; next }
table && /^        \}$/ { exit }
table && /^            0x[0-9A-F]+ .*=> \{/ { active = ($1 in wanted) }
active { print }
active && /^            \},$/ { active = 0; count++ }
END {
    if (count != n) {
        print "missing or duplicate dispatch arms: " arms > "/dev/stderr"
        exit 1
    }
    print "            _ => 0xFFFF,\n        }"
}
