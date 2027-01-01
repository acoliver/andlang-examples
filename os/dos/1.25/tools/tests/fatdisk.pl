#!/usr/bin/perl
# Host-side access to the disposable FAT12 test disks, independent of the
# kernel under test.
#   fatdisk.pl add IMAGE NAME.EXT SOURCE       add a root-directory file
#   fatdisk.pl del IMAGE NAME.EXT              delete a file and free its chain
#   fatdisk.pl cut IMAGE NAME.EXT COUNT        end a chain after COUNT clusters
#   fatdisk.pl size IMAGE NAME.EXT             print a file's directory size
#   fatdisk.pl list IMAGE                      print slot, name, size and bytes in hex
#   fatdisk.pl fats IMAGE                      require identical FAT copies
#   fatdisk.pl file IMAGE NAME.EXT TAG COUNT   check COUNT 512-byte records
#   fatdisk.pl sectors IMAGE TAG LBA COUNT     check raw pattern sectors
# Record i of a file is byte[j] = TAG + 7*i + j; raw sector n is
# byte[j] = TAG + n + j (all modulo 256).
use strict;
use warnings;

my ($command, $image, @args) = @ARGV;
open my $handle, '+<:raw', $image or die "$image: $!\n";
my $disk = do { local $/; <$handle> };

my ($bps, $spc, $reserved, $fats, $roots, $total, $media, $fatsize) =
    unpack 'x11 v C v C v v C v', $disk;
die "$image: not a test disk\n" unless $bps == 512 && $total * 512 == length $disk;
my $fat_start = $reserved * 512;
my $fat_bytes = $fatsize * 512;
my $root_start = $fat_start + $fats * $fat_bytes;
my $data_start = $root_start + $roots * 32;
my $cluster_bytes = $spc * 512;
my $max_cluster = int(($total * 512 - $data_start) / $cluster_bytes) + 1;

sub link_at {
    my ($c) = @_;
    my $pair = unpack 'v', substr($disk, $fat_start + int(3 * $c / 2), 2);
    return $c % 2 ? $pair >> 4 : $pair & 0xFFF;
}

sub set_link {
    my ($c, $value) = @_;
    for my $copy (0 .. $fats - 1) {
        my $at = $fat_start + $copy * $fat_bytes + int(3 * $c / 2);
        my $pair = unpack 'v', substr($disk, $at, 2);
        $pair = $c % 2 ? ($pair & 0x000F) | ($value << 4) : ($pair & 0xF000) | $value;
        substr($disk, $at, 2) = pack 'v', $pair;
    }
}

sub short_name {
    my ($name, $ext) = split /\./, shift;
    return pack 'A8 A3', $name, $ext // '';
}

sub find_entry {
    my $want = short_name($_[0]);
    for my $slot (0 .. $roots - 1) {
        my $at = $root_start + 32 * $slot;
        return $at if substr($disk, $at, 11) eq $want;
    }
    die "$image: $_[0] not found\n";
}

sub pattern {
    my ($seed, $length) = @_;
    return pack 'C*', map { ($seed + $_) & 0xFF } 0 .. $length - 1;
}

if ($command eq 'add') {
    my ($name, $source) = @args;
    open my $in, '<:raw', $source or die "$source: $!\n";
    my $data = do { local $/; <$in> };
    my $need = int((length($data) + $cluster_bytes - 1) / $cluster_bytes);
    my @chain = grep { link_at($_) == 0 } 2 .. $max_cluster;
    die "$image: disk full\n" if @chain < $need;
    $#chain = $need - 1;
    for my $i (0 .. $#chain) {
        set_link($chain[$i], $i == $#chain ? 0xFFF : $chain[$i + 1]);
        my $part = substr($data, $i * $cluster_bytes, $cluster_bytes);
        substr($disk, $data_start + ($chain[$i] - 2) * $cluster_bytes, length $part) = $part;
    }
    my ($slot) = grep {
        my $first = ord substr($disk, $root_start + 32 * $_, 1);
        $first == 0 || $first == 0xE5;
    } 0 .. $roots - 1;
    substr($disk, $root_start + 32 * $slot, 32) =
        pack 'a11 C x14 v V', short_name($name), 0x20, $chain[0] // 0, length $data;
    seek $handle, 0, 0;
    print {$handle} $disk;
} elsif ($command eq 'del') {
    my $at = find_entry($args[0]);
    my $c = unpack 'x26 v', substr($disk, $at, 32);
    while ($c >= 2 && $c <= $max_cluster) {
        my $next = link_at($c);
        set_link($c, 0);
        $c = $next;
    }
    substr($disk, $at, 1) = "\xE5";
    seek $handle, 0, 0;
    print {$handle} $disk;
} elsif ($command eq 'cut') {
    my ($name, $count) = @args;
    my $c = unpack 'x26 v', substr($disk, find_entry($name), 32);
    for my $n (1 .. $max_cluster) {
        my $next = link_at($c);
        die "$image: $name has only $n clusters\n" if $n <= $count && $next >= 0xFF8;
        set_link($c, $n < $count ? $next : $n == $count ? 0xFFF : 0);
        last if $next >= 0xFF8;
        $c = $next;
    }
    seek $handle, 0, 0;
    print {$handle} $disk;
} elsif ($command eq 'size') {
    print unpack('x28 V', substr($disk, find_entry($args[0]), 32)), "\n";
} elsif ($command eq 'list') {
    for my $slot (0 .. $roots - 1) {
        my ($name, $c, $size) = unpack 'a11 x15 v V', substr($disk, $root_start + 32 * $slot, 32);
        next if $name =~ /^[\0\xE5]/;
        my $data = '';
        while (length($data) < $size) {
            die "$image: $name bad chain at $c\n" if $c < 2 || $c > $max_cluster;
            $data .= substr($disk, $data_start + ($c - 2) * $cluster_bytes, $cluster_bytes);
            $c = link_at($c);
        }
        printf "%d %s %d %s\n", $slot, $name, $size, unpack 'H*', substr($data, 0, $size);
    }
} elsif ($command eq 'fats') {
    my $first = substr($disk, $fat_start, $fat_bytes);
    for my $copy (1 .. $fats - 1) {
        die "$image: FAT copies differ\n"
            unless $first eq substr($disk, $fat_start + $copy * $fat_bytes, $fat_bytes);
    }
} elsif ($command eq 'file') {
    my ($name, $tag, $count) = @args;
    my ($c, $size) = unpack 'x26 v V', substr($disk, find_entry($name), 32);
    die "$image: $name size $size\n" unless $size == 512 * $count;
    my $data = '';
    my %seen;
    while (length($data) < $size) {
        die "$image: $name bad chain at $c\n" if $c < 2 || $c > $max_cluster || $seen{$c}++;
        $data .= substr($disk, $data_start + ($c - 2) * $cluster_bytes, $cluster_bytes);
        $c = link_at($c);
    }
    die "$image: $name chain does not end\n" if $c < 0xFF8;
    for my $i (0 .. $count - 1) {
        die "$image: $name record $i differs\n"
            unless substr($data, 512 * $i, 512) eq pattern(oct($tag) + 7 * $i, 512);
    }
} elsif ($command eq 'sectors') {
    my ($tag, $lba, $count) = @args;
    for my $n ($lba .. $lba + $count - 1) {
        die "$image: LBA $n differs\n"
            unless substr($disk, 512 * $n, 512) eq pattern(oct($tag) + $n, 512);
    }
} else {
    die "unknown command $command\n";
}
