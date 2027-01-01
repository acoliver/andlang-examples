#!/usr/bin/perl
# Disks for tools/tests/fatorder.asm.
#   fatorder.pl system OUT BOOT BIOS MSDOS PROGRAM   reference boot disk
#   fatorder.pl data OUT                             fragmented 320 KB disk
#   fatorder.pl same ONE TWO                         compare two data disks
use strict;
use warnings;

sub slurp {
    open my $in, '<:raw', $_[0] or die "$_[0]: $!\n";
    local $/;
    return <$in>;
}
sub spew {
    open my $out, '>:raw', $_[0] or die "$_[0]: $!\n";
    print {$out} $_[1];
    close $out or die "$_[0]: $!\n";
}
sub pack_fat {
    my (@links) = @_;
    push @links, 0 if @links % 2;
    my $fat = '';
    while (my ($a, $b) = splice @links, 0, 2) {
        $fat .= pack 'C3', $a & 255, ($a >> 8) | (($b & 15) << 4), $b >> 4;
    }
    return $fat;
}
sub entry { return pack 'A8 A3 C x14 v V', @_[0, 1], 0x20, @_[2, 3] }

my ($command, @args) = @ARGV;
if ($command eq 'system') {
    my ($out, $boot, $bios, $kernel, $program) = ($args[0], map { slurp($_) } @args[1 .. 4]);
    die "system files too large\n" if length($bios) > 2560 || length($kernel) > 13312;
    my $disk = "\0" x (640 * 512);
    my $clusters = int((length($program) + 1023) / 1024);
    my $fat = pack_fat(0xFFE, 0xFFF, (map { $_ + 3 } 0 .. $clusters - 2), 0xFFF);
    my %at = (0 => $boot, 1 => $bios, 6 => $kernel, 32 => $fat, 33 => $fat,
        34 => entry('BNDRY', 'COM', 2, length $program), 41 => $program);
    substr($disk, 512 * $_, length $at{$_}) = $at{$_} for keys %at;
    spew($out, $disk);
} elsif ($command eq 'data') {
    my $disk = "\0" x (640 * 512);
    # Every cluster is in use except the listed ones and the files below.
    my @links = (0xFFF, 0xFFF, (0xFFF) x 315);
    $links[$_] = 0 for 40, 45, 52, 58, 60, 200, 201, 202, 310, 316;
    @links[100, 101, 102] = (101, 102, 0xFFF);
    $links[120] = 0xF00;
    my $fat = pack_fat(@links);
    my $root = entry('OLD', 'DAT', 50, 1024) . entry('BIG', 'DAT', 100, 3072)
        . entry('BAD', 'DAT', 0xF00, 1024) . entry('BAD2', 'DAT', 0xF00, 1024)
        . entry('HURT', 'DAT', 120, 3072);
    my $boot = pack 'C3 A8 v C v C v v C v v v V', 0xEB, 0x3C, 0x90, 'DOS125', 512, 2, 1, 2,
        112, 640, 0xFF, 1, 8, 2, 0;
    my %at = (0 => $boot, 1 => $fat, 2 => $fat, 3 => $root);
    substr($disk, 512 * $_, length $at{$_}) = $at{$_} for keys %at;
    substr($disk, 510, 2) = "\x55\xAA";
    for my $n (10 .. 639) { substr($disk, 512 * $n, 512) = pack('v', $n) x 256 }
    spew($args[0], $disk);
} elsif ($command eq 'same') {
    my @disks = map { slurp($_) } @args;
    for my $disk (@disks) {
        # The reference BIOS has no clock, so ignore file dates and times.
        substr($disk, 3 * 512 + 32 * $_ + 22, 4) = "\0" x 4 for 0 .. 111;
    }
    my @differ = grep { substr($disks[0], 512 * $_, 512) ne substr($disks[1], 512 * $_, 512) } 0 .. 639;
    die "data disks differ in sectors @differ\n" if @differ;
} else {
    die "unknown command $command\n";
}
