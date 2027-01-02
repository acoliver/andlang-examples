#!/usr/bin/perl
# Rewrite TRANS.ASM, ASM.ASM or HEX2BIN.ASM, which are in Seattle Computer
# Products syntax, for NASM.
#   trans2nasm.pl TRANS.ASM >trans.nasm
# Labels get an L_ prefix because many are also mnemonics or registers.
use strict;
use warnings;

local $/;
my $text = <>;
$text =~ s/\x1a.*//s;
my @lines = split /\r?\n/, $text;
# ASM.ASM leaves the colon off three labels.
s/^([A-Z][A-Z0-9]*)(?=\s+(?:EQU|DM)\b)/$1:/ for @lines;
my (%label, @out);
/^([A-Z][A-Z0-9]*):/ and $label{$1} = 1 for @lines;

# Split at commas outside quotes.
sub fields {
    my ($s) = @_;
    my @f = ('');
    while ($s =~ /\G('(?:[^']|'')*'|"[^"]*"|,|[^'",]+)/g) {
        if ($1 eq ',') { push @f, '' } else { $f[-1] .= $1 }
    }
    s/^\s+|\s+$//g for @f;
    return @f;
}
sub quoted { my $s = substr $_[0], 1, -1; $s =~ s/''/'/g; return $s }
# One operand: characters become numbers and labels get their prefix.
sub operand {
    my ($s) = @_;
    $s =~ s/('(?:[^']|'')'|"[^"]")/ord quoted($1)/ge;
    $s =~ s/\b([A-Z][A-Z0-9]*)\b/$label{$1} ? "L_$1" : $1/ge;
    return $s;
}
sub bytes { return map { /^['"]/ ? unpack('C*', quoted($_)) : operand($_) } @_ }

my %plain = (UP => 'cld', DOWN => 'std', MOVB => 'movsb', LODB => 'lodsb',
    STOB => 'stosb', SCAB => 'scasb', MOVW => 'movsw', LODW => 'lodsw',
    STOW => 'stosw', CMPB => 'cmpsb', ALIGN => 'align 2, db 0');
my $rets = 0;
my $equates;    # the second ORG only numbers the register tokens
for my $line (@lines) {
    my ($code) = $line =~ /^((?:'(?:[^']|'')*'|"[^"]*"|[^;'"])*)/;
    my $name = $code =~ s/^([A-Z][A-Z0-9]*):// ? $1 : undef;
    $code =~ s/^\s+|\s+$//g;
    my ($op, $rest) = split ' ', $code, 2;
    $op //= '';
    my @arg = defined $rest ? fields($rest) : ();
    if ($op eq 'EQU') {
        my $value = operand($rest);
        # NASM divides only plain numbers, not addresses.
        $value =~ s/\b(L_\w+)/($1-\$\$+100H)/g if $value =~ m{/};
        push @out, "L_$name equ $value";
        next;
    }
    if ($op eq 'ORG' && $rest eq '1') { $equates = 1; next }
    if (defined $equates) {
        push @out, "L_$name equ $equates" if defined $name;
        $equates += $arg[0] if $op eq 'DS';
        next;
    }
    push @out, "L_$name:" if defined $name;
    next if $op eq '' || $op eq 'PUT';
    if ($op eq 'DB' || $op eq 'DM') {
        my @b = bytes(@arg);
        $b[-1] |= 0x80 if $op eq 'DM';    # the last byte is marked
        push @out, 'db ' . join ',', @b;
    } elsif ($op eq 'DS') {
        push @out, 'times ' . operand($arg[0]) . ' db 0';
    } elsif ($op eq 'SEG') {
        push @out, lc $rest;    # a segment prefix for the next line
    } elsif ($plain{$op}) {
        push @out, $plain{$op};
    } elsif ($op eq 'RET') {
        push @out, 'ret_' . $rets++ . ':', 'ret';
    } elsif ($op =~ /^J/ && @arg && $arg[0] eq 'RET') {
        # A jump to RET means any RET in range.
        push @out, "\0$op $rets";
    } else {
        if (@arg > 1 && $arg[0] eq 'B') { shift @arg; $arg[0] = "byte $arg[0]" }
        elsif (@arg && $arg[0] =~ /^\[/ && (@arg == 1 || $arg[1] !~ /^(?:[ABCD][XHL]|[SD]I|[SB]P|[CDES]S)$/)) {
            $arg[0] = "word $arg[0]";
        }
        shift @arg if @arg == 2 && $op =~ /^I?(?:MUL|DIV)$/;    # AL or AX is implied
        push @arg, 1 if $op =~ /^(RC[LR]|RO[LR]|SH[LR]|SA[LR])$/ && @arg == 1;
        if ($op eq 'JP' || $op eq 'JMPS') { $op = 'jmp short' }
        elsif ($op eq 'JMP' && $arg[0] !~ /^[A-D]X$/) { $op = 'jmp near' }
        push @out, join ' ', $op, join ',', map { operand($_) } @arg;
    }
}
for (@out) { s/^\0(\S+) (\d+)/$1 . ' ret_' . ($2 ? $2 - 1 : 0)/e }
print "cpu 8086\nbits 16\n", map { "$_\n" } @out;
