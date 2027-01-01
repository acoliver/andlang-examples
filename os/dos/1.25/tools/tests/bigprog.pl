#!/usr/bin/perl
# bigprog.pl com|exe CODE BYTES OUTPUT: extend a bigprog.asm image to BYTES
# with its paragraph pattern, behind an EXE header when asked.
use strict;
use warnings;
my ($kind, $code, $bytes, $output) = @ARGV;
open my $in, '<:raw', $code or die "$code: $!\n";
my $image = do { local $/; <$in> };
for my $n (length($image) / 16 .. int(($bytes + 15) / 16) - 1) {
    $image .= pack('v', $n) x 8;
}
$image = substr $image, 0, $bytes;
if ($kind eq 'exe') {
    # One-page header, no relocations, SS:SP at the end of the code block.
    my $size = 512 + $bytes;
    $image = pack('a2 v13 x4', 'MZ', $size % 512, int(($size + 511) / 512), 0, 32, 0, 0xFFFF,
        0, 1024, 0, 0, 0, 28, 0) . ("\0" x 480) . $image;
}
open my $out, '>:raw', $output or die "$output: $!\n";
print {$out} $image;
