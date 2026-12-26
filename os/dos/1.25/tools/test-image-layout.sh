#!/bin/bash
# Check the standalone mkboot image independently of the emulator.
set -eu
cd "$(dirname "$0")/.."
perl - "${1:-build/dos125.img}" build/dos125.com build/command/COMMAND.COM <<'EOF'
use strict;
use warnings;
sub bytes {
    my ($path) = @_;
    open my $file, '<:raw', $path or die "$path: $!";
    local $/;
    return scalar <$file>;
}
my ($disk, $kernel, $shell) = map { bytes($_) } @ARGV;
die "unexpected disk size\n" unless length($disk) == 1474560;
my $fat = substr($disk, 512, 4608);
die "FAT copies differ\n" unless $fat eq substr($disk, 5120, 4608);
sub link_at {
    my ($c) = @_;
    my $pair = unpack 'v', substr($fat, int(3*$c/2), 2);
    return ($c % 2) ? $pair >> 4 : $pair & 4095;
}
for my $c (80..86) {
    die "fixture cluster $c occupied\n" if link_at($c);
}
my %seen;
for my $spec ([0, 'DOS125  COM', 2, $kernel], [1, 'COMMAND COM', 128, $shell]) {
    my ($slot, $name, $start, $original) = @$spec;
    my ($actual, $c, $size) = unpack 'a11x15vV', substr($disk, 19*512+32*$slot, 32);
    die "$name root entry mismatch\n" unless $actual eq $name && $c == $start && $size == length($original) && $size;
    my $data = '';
    while (length($data) < $size) {
        die "$name invalid or reused cluster $c\n" if $c < 2 || $c > 1424 || $seen{$c}++;
        $data .= substr($disk, 33*512+($c-2)*1024, 1024);
        $c = link_at($c);
    }
    die "$name missing EOC\n" if $c < 0xff8;
    die "$name data mismatch\n" unless substr($data,0,$size) eq $original;
    print "PASS: $name $size bytes from cluster $start\n";
}
print "PASS: matching FATs and free fixture clusters 80..86\n";
EOF
