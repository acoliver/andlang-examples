#!/usr/bin/env perl
use strict;
use warnings;
use File::Path qw(make_path);
use File::Spec;

my ($source_dir, $output_dir) = @ARGV;
defined $source_dir && defined $output_dir or die "usage: assemble.pl SOURCE_DIR OUTPUT_DIR\n";

my %pins = (
    'STDDOS.ASM' => 'fccc3509ffac1e3bf9d363fc8b33db947fece172ebb2e69f4bcb3c2793424e9f',
    'MSDOS.ASM'  => 'a89742e6549854cf64b5d8f4644f076034b7693c7051feb348d5b2d6157fa7ec',
);
my %source;
for my $name (sort keys %pins) {
    my $path = File::Spec->catfile($source_dir, $name);
    open my $fh, '<:raw', $path or die "open $path: $!\n";
    local $/;
    my $input = <$fh>;
    close $fh or die "close $path: $!\n";
    open my $hash_pipe, '-|', 'sha256sum', $path or die "start sha256sum: $!\n";
    my $hash_line = <$hash_pipe>;
    close $hash_pipe or die "sha256sum failed for $path\n";
    my ($actual) = $hash_line =~ /\A([0-9a-f]{64})\s/;
    $actual eq $pins{$name} or die "$name hash mismatch: $actual\n";
    $source{$name} = $input;
}

my $std = $source{'STDDOS.ASM'};
$std =~ /^MSVER\s+EQU\s+TRUE\s*$/m or die "pinned STDDOS.ASM does not select MSVER=TRUE\n";
$std =~ /^IBM\s+EQU\s+FALSE\s*$/m or die "pinned STDDOS.ASM does not select IBM=FALSE\n";
$std =~ /^\s*INCLUDE\s+MSDOS\.ASM\s*$/mi or die "unexpected STDDOS include graph\n";

my $kernel = $source{'MSDOS.ASM'};
# MSVER's unmodified IBM=FALSE branch places its BIOS table at 0040h,
# which is the PC BIOS data area. Relocate the generated reference's
# absolute interface to the reserved 0060h paragraph; keep glue and kernel
# in agreement without changing either pinned upstream input.
my $biosseg_count = ($kernel =~ s/^(\s*BIOSSEG\s+EQU\s+)40H\s*$/${1}60H/m);
$biosseg_count == 1 or die "expected one MSVER BIOSSEG=40H definition to relocate\n";
my $counts = 0;
$kernel =~ s/^SEGBIOS\s+SEGMENT\s*\r?\nSEGBIOS\s+ENDS\s*\r?\n//m and ++$counts;
$counts == 1 or die "expected one absolute SEGBIOS segment declaration\n";
$counts = 0;
$counts += ($kernel =~ s/\b(IN|OUT|FSAVE)\b/ref_$1/gi);
$counts >= 1 or die "reserved-identifier lowering unexpectedly sparse\n";
$kernel =~ s/^IRET:/ref_IRET:/m or die "missing IRET label\n";
$kernel =~ s/DOSGROUP:IRET/DOSGROUP:ref_IRET/g or die "missing DOSGROUP IRET reference\n";
for my $symbol (qw(TEMP ENTFREE LASTENT DIRBUFID LASTPOS BUFSECNO BYTCNT1 SECCNT BYTSECPOS)) {
    $kernel =~ s/\b(PUSH|CMP|INC|MOV)(\s+)((?:CS:)?\[$symbol\])([,\s]|$)/$1$2WORD PTR $3$4/gi;
}
$kernel =~ s/MOV\s+DS:\[0\],20CDH/MOV     WORD PTR DS:[0],20CDH/i or die "missing expected PSP opcode store\n";
$kernel =~ s/NEAR\s+PTR\s+KILLSRCH1/KILLSRCH1/gi or die "missing expected near reference\n";

# OpenWatcom's MASM parser treats DOS source Ctrl-Z as physical input. Drop
# only that terminal marker; all other source bytes remain subject to checks.
for my $item ([STDDOS => $std], [MSDOS => $kernel]) {
    my ($name, $text) = @$item;
    $text =~ s/\x1a\z//;
    $text !~ /\x1a/ or die "$name contains an unexpected Ctrl-Z byte\n";
    $text =~ s/\r\n/\n/g;
    $text =~ /\n\z/ or die "$name lacks final newline after normalization\n";
    $item->[1] = $text;
}

make_path($output_dir);
for my $item ([STDDOS => $std], [MSDOS => $kernel]) {
    my ($name, $text) = @$item;
    my $path = File::Spec->catfile($output_dir, "$name.ASM");
    open my $fh, '>:raw', $path or die "create $path: $!\n";
    print {$fh} $text or die "write $path: $!\n";
    close $fh or die "close $path: $!\n";
}
