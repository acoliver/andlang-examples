#!/usr/bin/env perl
use strict;
use warnings;

sub fail {
    my ($message) = @_;
    die "boot arithmetic: $message\n";
}

sub source_lines {
    my ($path) = @_;
    open my $source, '<', $path or fail("cannot read $path: $!");
    my @lines;
    while (my $raw = <$source>) {
        $raw =~ s/;.*//;
        $raw = lc $raw;
        $raw =~ s/^\s+|\s+$//g;
        push @lines, $raw if length $raw;
    }
    close $source or fail("cannot close $path: $!");
    return \@lines;
}

sub between {
    my ($lines, $start, $end) = @_;
    my ($first, $last);
    for my $i (0 .. $#$lines) {
        $first = $i + 1 if !defined($first) && $lines->[$i] eq $start;
        $last = $i if defined($first) && $lines->[$i] eq $end;
    }
    fail("missing source context $start .. $end") unless defined $last;
    return [ @{$lines}[$first .. $last - 1] ];
}

sub instruction {
    my ($lines, $pattern, $description) = @_;
    my @matches = grep { $_ =~ /\A(?:$pattern)\z/ } @$lines;
    fail("expected one $description; found " . scalar @matches) unless @matches == 1;
    return $matches[0];
}

sub require_order {
    my ($lines, $patterns, $description) = @_;
    my @positions;
    for my $pattern (@$patterns) {
        my @found = grep { $lines->[$_] =~ /\A(?:$pattern)\z/ } 0 .. $#$lines;
        fail("expected one instruction in $description: $pattern") unless @found == 1;
        push @positions, $found[0];
    }
    for my $i (1 .. $#positions) {
        fail("instructions out of order in $description") if $positions[$i - 1] > $positions[$i];
    }
    return @positions;
}

sub simulate_fat {
    my ($cluster, $entries) = @_;
    my $offset = int($cluster * 3 / 2);
    my $word = $entries->[$offset] | ($entries->[$offset + 1] << 8);
    return ($word >> ($cluster & 1 ? 4 : 0)) & 0x0fff;
}

sub main {
    my ($path) = @_;
    my $lines = source_lines($path);
    my $fat = between($lines, '.load_loop:', '.load_done:');
    my $relocation = between($lines, '.load_done:', '.reloc_done:');
    my $copy = between($lines, '.reloc_done:', 'disk_error:');

    require_order($fat, [
        'mov al, 3', 'mul bx', 'shr ax, 1', 'mov si, ax',
    ], 'FAT12 offset');
    instruction($fat, 'mov cl, 9', 'FAT sector shift count');
    my ($cl_load) = grep { $fat->[$_] eq 'mov cl, 9' } 0 .. $#$fat;
    my @shift9 = grep { $_ > $cl_load && $fat->[$_] eq 'shr ax, cl' } 0 .. $#$fat;
    fail('expected FAT sector shift by CL=9') unless @shift9;
    for my $line (@{$fat}[$cl_load + 1 .. $shift9[0] - 1]) {
        fail('CL is clobbered before the FAT sector shift') if $line =~ /\b(?:cl|cx)\b/;
    }
    for my $count ($fat =~ /\b(?:shl|shr|sar)\s+\w+\s*,\s*(0x[0-9a-f]+|[0-9]+)\b/g) {
        fail('unsupported immediate shift in FAT arithmetic') if oct($count) != 1;
    }

    my ($count_load, $si_load, $zero_guard, $loop_label) = require_order($relocation, [
        'mov cx, \[es:0x06\]', 'mov si, \[es:0x18\]', 'jcxz \.reloc_done', '\.reloc_loop:',
    ], 'relocation count');
    my @loop = grep { $relocation->[$_] eq 'loop .reloc_loop' } 0 .. $#$relocation;
    fail('relocation loop is missing LOOP .reloc_loop') unless @loop == 1;
    my $loop_end = $loop[0];
    fail('relocation count load must precede the loop body') if $count_load >= $loop_label;
    fail('zero-count guard must follow the count load and precede the loop')
        unless $zero_guard > $count_load && $zero_guard < $loop_label && $loop_end > $loop_label;
    for my $line (@{$relocation}[$count_load + 1 .. $loop_end]) {
        next if $line eq 'jcxz .reloc_done' || $line eq 'loop .reloc_loop';
        fail('relocation body clobbers the live CX count') if $line =~ /\b(?:cx|cl|ch)\b/;
    }

    my $segment_count = instruction($relocation, 'times (\d+) shl dx, 1', 'segment paragraph shift');
    my $header_count = instruction($relocation, 'times (\d+) shl bx, 1', 'header paragraph shift');
    fail('paragraph-to-byte conversion must shift four times')
        unless $segment_count eq 'times 4 shl dx, 1' && $header_count eq 'times 4 shl bx, 1';
    for my $count ($relocation =~ /\b(?:shl|shr|sar)\s+\w+\s*,\s*(0x[0-9a-f]+|[0-9]+)\b/g) {
        fail('unsupported immediate shift in relocation arithmetic') if oct($count) != 1;
    }

    instruction($copy, 'mov cl, 4', 'header-byte shift count');
    my @shifts = grep { $copy->[$_] eq 'shl si, cl' } 0 .. $#$copy;
    fail('header byte conversion must shift SI by CL=4')
        unless @shifts == 1 && (grep { $copy->[$_] eq 'mov cl, 4' } 0 .. $shifts[0] - 1);
    my ($cl_four) = grep { $copy->[$_] eq 'mov cl, 4' } 0 .. $#$copy;
    for my $line (@{$copy}[$cl_four + 1 .. $shifts[0] - 1]) {
        fail('CL is clobbered before header-byte conversion') if $line =~ /\b(?:cl|cx)\b/;
    }

    my @fat_bytes = (0) x 4096;
    for my $entry ([130, 0x0abc], [131, 0x0789]) {
        my ($cluster, $value) = @$entry;
        my $offset = int($cluster * 3 / 2);
        my $word = $fat_bytes[$offset] | ($fat_bytes[$offset + 1] << 8);
        $word = $cluster % 2 == 0 ? (($word & 0xf000) | $value) : (($word & 0x000f) | ($value << 4));
        $fat_bytes[$offset] = $word & 0xff;
        $fat_bytes[$offset + 1] = ($word >> 8) & 0xff;
        fail("FAT12 even/odd arithmetic control failed at cluster $cluster")
            unless simulate_fat($cluster, \@fat_bytes) == $value;
    }
    fail('FAT12 shared-byte preservation control failed') unless simulate_fat(130, \@fat_bytes) == 0x0abc;

    for my $count (0, 1, 257) {
        my @relocations = map { [($_ * 13) & 0xffff, ($_ * 7) & 0xffff] } 0 .. $count - 1;
        my ($visited, $cx) = (0, $count);
        while ($cx) {
            my ($offset, $segment) = @{$relocations[$visited]};
            my $address = (0x0a * 16) + ($segment * 16) + $offset;
            my $expected = 0xa0 + $segment * 16 + $offset;
            fail('relocation paragraph arithmetic control failed') unless $address == $expected;
            ++$visited;
            --$cx;
        }
        fail("relocation count control failed for $count") unless $visited == $count;
    }
    print "PASS: source-driven FAT12 and MZ arithmetic (five shift sites; 0/1/257 relocations)\n";
}

@ARGV == 1 or fail('usage: test-boot-arithmetic.pl boot/boot.asm');
main($ARGV[0]);
