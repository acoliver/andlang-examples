#!/usr/bin/perl
# Read and edit the root directory of the 1.44 MB FAT12 test images
# built by tools/mkboot.and (2 sectors per cluster, 224 root entries).
# Usage: fat12.pl IMAGE COMMAND [ARGS]
#   put NAME.EXT HOSTFILE [ATTR]  add a file
#   fill N                        allocate FILL.DAT so N clusters stay free
#   fillroot                      add empty files until the root is full
#   entry NAME.EXT                print the 32-byte directory entry in hex
#   cat NAME.EXT                  write the file's bytes to stdout
#   sector NAME.EXT N             print the disk sector holding the file's sector N
#   exists NAME.EXT               exit 0 when the root has the file
#   free                          print the number of free clusters
#   slots                         print the number of free root slots
#   check                         verify FAT copies, chains and ownership
use strict;
use warnings;

my ($SEC, $CLUSTER, $ROOT, $DATA, $ENTRIES, $LAST) = (512, 1024, 19 * 512, 33 * 512, 224, 1424);
my ($path, $cmd, @args) = @ARGV;
open my $fh, '+<:raw', $path or die "$path: $!\n";
my $disk = do { local $/; <$fh> };

sub fat_get {
    my ($c) = @_;
    my $pair = unpack 'v', substr($disk, $SEC + int(3 * $c / 2), 2);
    return $c % 2 ? $pair >> 4 : $pair & 0xFFF;
}
sub fat_set {
    my ($c, $v) = @_;
    for my $base ($SEC, 10 * $SEC) {
        my $off = $base + int(3 * $c / 2);
        my $pair = unpack 'v', substr($disk, $off, 2);
        $pair = $c % 2 ? ($pair & 0x000F) | ($v << 4) : ($pair & 0xF000) | $v;
        substr($disk, $off, 2) = pack 'v', $pair;
    }
}
sub name11 {
    my ($name, $ext) = split /\./, uc shift, 2;
    return sprintf '%-8s%-3s', $name, $ext // '';
}
sub entry { return substr($disk, $ROOT + 32 * $_[0], 32) }
sub used { my $first = ord substr(entry($_[0]), 0, 1); return $first != 0 && $first != 0xE5 }
sub find {
    my $want = name11($_[0]);
    for my $slot (0 .. $ENTRIES - 1) {
        return $slot if used($slot) && substr(entry($slot), 0, 11) eq $want;
    }
    return undef;
}
sub free_clusters { return grep { fat_get($_) == 0 } 2 .. $LAST }
sub chain {
    my ($c) = @_;
    my @chain;
    while ($c) {
        die "bad cluster $c\n" if $c < 2 || $c > $LAST || @chain > $LAST;
        push @chain, $c;
        $c = fat_get($c);
        die "chain reaches a free cluster\n" if $c == 0;
        last if $c >= 0xFF8;
    }
    return @chain;
}
sub add {
    my ($name, $data, $attr) = @_;
    die "$name already present\n" if defined find($name);
    my ($slot) = grep { !used($_) } 0 .. $ENTRIES - 1;
    die "root directory full\n" unless defined $slot;
    my $need = int((length($data) + $CLUSTER - 1) / $CLUSTER);
    my @free = free_clusters();
    die "disk full\n" if @free < $need;
    my @own = @free[0 .. $need - 1];
    for my $i (0 .. $#own) {
        fat_set($own[$i], $i == $#own ? 0xFFF : $own[$i + 1]);
        my $piece = substr($data, $i * $CLUSTER, $CLUSTER);
        substr($disk, $DATA + ($own[$i] - 2) * $CLUSTER, $CLUSTER) = $piece . "\0" x ($CLUSTER - length $piece);
    }
    substr($disk, $ROOT + 32 * $slot, 32) =
        pack 'a11 C x10 v v v V', name11($name), $attr, 0, 0, $need ? $own[0] : 0, length $data;
}
sub save { seek $fh, 0, 0; print {$fh} $disk; close $fh or die "$path: $!\n" }

if ($cmd eq 'put') {
    open my $in, '<:raw', $args[1] or die "$args[1]: $!\n";
    my $data = do { local $/; <$in> } // '';
    add($args[0], $data, $args[2] ? hex $args[2] : 0x20);
    save();
} elsif ($cmd eq 'fill') {
    my $take = free_clusters() - $args[0];
    add('FILL.DAT', 'F' x ($take * $CLUSTER), 0x20);
    save();
} elsif ($cmd eq 'fillroot') {
    my $n = 0;
    add(sprintf('R%03d.DAT', $n++), '', 0x20) while grep { !used($_) } 0 .. $ENTRIES - 1;
    save();
} elsif ($cmd eq 'entry') {
    my $slot = find($args[0]);
    die "$args[0] not found
" unless defined $slot;
    print unpack('H*', entry($slot)), "
";
} elsif ($cmd eq 'cat') {
    my $slot = find($args[0]);
    die "$args[0] not found\n" unless defined $slot;
    my (undef, $first, $size) = unpack 'a26 v V', entry($slot);
    binmode STDOUT;
    print substr(join('', map { substr($disk, $DATA + ($_ - 2) * $CLUSTER, $CLUSTER) } chain($first)), 0, $size);
} elsif ($cmd eq 'sector') {
    my $slot = find($args[0]);
    die "$args[0] not found\n" unless defined $slot;
    my @chain = chain(unpack 'x26 v', entry($slot));
    my $index = int($args[1] * $SEC / $CLUSTER);
    die "$args[0] has no sector $args[1]\n" if $index > $#chain;
    print +($DATA + ($chain[$index] - 2) * $CLUSTER) / $SEC + $args[1] % ($CLUSTER / $SEC), "\n";
} elsif ($cmd eq 'exists') {
    exit(defined find($args[0]) ? 0 : 1);
} elsif ($cmd eq 'free') {
    print scalar(free_clusters()), "\n";
} elsif ($cmd eq 'slots') {
    print scalar(grep { !used($_) } 0 .. $ENTRIES - 1), "\n";
} elsif ($cmd eq 'check') {
    die "FAT copies differ\n" unless substr($disk, $SEC, 9 * $SEC) eq substr($disk, 10 * $SEC, 9 * $SEC);
    my %owner;
    for my $slot (grep { used($_) } 0 .. $ENTRIES - 1) {
        my ($name, $first, $size) = unpack 'a11 x15 v V', entry($slot);
        my @chain = chain($first);
        die "$name: $size bytes in @{[scalar @chain]} clusters\n"
            unless @chain == int(($size + $CLUSTER - 1) / $CLUSTER);
        die "$name: cross-linked\n" if grep { $owner{$_}++ } @chain;
    }
    my @lost = grep { fat_get($_) && !$owner{$_} } 2 .. $LAST;
    die "lost clusters: @lost\n" if @lost;
} else {
    die "unknown command $cmd\n";
}
