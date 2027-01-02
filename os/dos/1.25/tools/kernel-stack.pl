# WLINK reports DGROUP as segment:offset followed by size. SS is its segment.
use strict;
use warnings;
my ($map, $dump) = @ARGV;
open my $in, '<', $map or die "$map: $!";
my ($base, $end);
while (<$in>) {
    next unless /^DGROUP\s+([0-9a-f]+):([0-9a-f]+)\s+([0-9a-f]+)/i;
    $base = 0x600 + 16 * hex($1);
    $end = hex($2) + hex($3);
}
die "missing DGROUP in $map\n" unless defined $end;
my ($low, $top) = (0x2800, 0x4800);
die "DGROUP reaches kernel stack\n" if $end > $low;
printf "DGROUP ends at %04Xh; kernel stack %04Xh..%04Xh\n", $end, $low, $top - 1;
my $resident = $base - 0x600 + $top + 4608;
print "One-drive kernel reservation: $resident bytes\n";
die "one-drive kernel exceeds 60,000 bytes\n" if $resident > 60000;
exit unless defined $dump;
open my $ram, '<:raw', $dump or die "$dump: $!";
seek $ram, $base + $low, 0 or die "cannot seek to kernel stack";
my $size = $top - $low;
read($ram, my $stack, $size) == $size or die "short guest RAM dump\n";
$stack =~ /\A((?:\x5a\xa5)*)/;
my $free = length $1;
die "stack marker missing or untouched\n" if !$free || $free == $size;
printf "Kernel stack watermark: %d of %d bytes; %d untouched\n", $size - $free, $size, $free;
die "less than 2 KiB stack margin\n" if $free < 2048;
