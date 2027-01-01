use strict;
use warnings;
use Digest::SHA qw(sha256_hex);
use FindBin;
chdir "$FindBin::Bin/.." or die $!;
my $dir = shift // die "perl audit/verify.pl /absolute/v1.25/source [--write]\n";
my $write = (@ARGV == 1 && $ARGV[0] eq '--write');
die "bad arguments\n" if $dir !~ m{^/} || (@ARGV && !$write);
sub read_raw {
    open my $in, '<:raw', $_[0] or die "$_[0]: $!\n";
    local $/;
    return scalar <$in>;
}
sub rows { split /\n/, read_raw($_[0]) }
sub line { join("\t", @_)."\n" }
my (%src,%port,%fn,%area,%gap,%tests,%input,%total,%entries,%names);
my @files = qw(STDDOS MSDOS IO COMMAND TRANS ASM HEX2BIN);
opendir my $dh, $dir or die $!;
my @found = sort grep {!/^\./} readdir $dh;
die "unexpected release files: @found\n" unless join(',',@found) eq join(',',sort map {"$_.ASM"} @files);
my $manifest = line(qw(source sha256 bytes records definitions IFs open_ranges));
my $ledger = line(qw(source first last definition kind condition detail area gap guest_candidates nearby_tests));
my $tables = line(qw(source line family spelling reference_route guest_lookup gap));
my $inputs = line(qw(sha256 path));
open my $ls, '-|', 'git','ls-files','--','*.and','*.asm','*.sh','*.pl' or die $!;
while (<$ls>) {
    chomp;
    next if m{^audit/};
    my $path = $_;
    my $raw = read_raw($path);
    $inputs .= line(sha256_hex($raw), $path);
    $input{$path} = [undef,split /\n/,$raw];
    my $host = 0;
    for my $n (1..$#{$input{$path}}) {
        my $s = $input{$path}[$n];
        $host = 1 if $s =~ m{^// HOSTED-BEGIN};
        $host = 0 if $s =~ m{^// HOSTED-END};
        $fn{$path}{$1} = $n if !$host && $s =~ /^fn (\w+)\(/;
    }
}
close $ls or die 'git ls-files';
sub check_tests {
    for (split /,/,shift) {
        next if $_ eq '-';
        die "unknown test $_\n" unless exists $input{"tools/test-$_.sh"};
        $tests{$_}++;
    }
}
my $file;
for (rows('audit/areas.txt')) {
    next if /^#/;
    if (/^\[(\w+) (\S+)\]$/) { $file=$1; $port{$file}=$2; next }
    my ($n,$id,$func,$test,$goal)=split / /,$_,5;
    die "bad area $_" unless $goal && $id =~ /^[A-Z]\d\d$/ && !$area{$file}{$n};
    check_tests($test);
    my $p=$port{$file};
    my @anchors;
    for my $f (split /,/,$func) {
        next if $f eq '-';
        # unit/name is a function in another source file beside the mapped one.
        my ($path,$name)=($p,$f);
        if ($f =~ m{^(\w+)/(\w+)$}) {
            ($path,$name)=("$1.and",$2);
            $path=$1.$path if $p =~ m{^(.*/)};
        }
        my $pos=$fn{$path}{$name} or die "unknown guest function $path $name";
        push @anchors,"$f:$pos";
    }
    $area{$file}{$n}=[$id, @anchors ? join(',',@anchors) : '-', $test];
    $gap{$id}=0;
}
# Keep the literal values in tables. A semicolon in a quoted delimiter is data.
sub clean {
    my $s=shift;
    $s =~ s/("[^"]*"|'[^']*')|;.*/defined $1 ? $1 : ''/ge;
    $s =~ s/^\s+|\s+$//g;
    $s =~ s/\t+/ /g;
    return $s;
}
for my $f (@files) {
    my $raw=read_raw("$dir/$f.ASM");
    my @s=('',split /\n/,$raw,-1);
    die "unexpected EOF $f" unless $s[-1] eq "\x1a";
    $src{$f}=\@s;
    my ($defs,$ifs,$blocks,$last,$start)=(0,0,0,0,0);
    my (@cond,@prev);
    my $emit=sub {
        return unless @prev;
        my ($first,$end,$name,$kind,$guard,$op,$key)=@prev;
        die "hole/overlap $f:$first" unless $first==$last+1 && $first<=$end;
        my ($id,$func,$test)=@{$area{$f}{$key}};
        $ledger .= line("$f.ASM",$first,$end,$name,$kind,$guard,$op,$key,$id,$func,$test);
        $last=$end; $blocks++; $gap{$id}++; $total{ranges}++;
    };
    for my $n (1..$#s) {
        $start=$n if $area{$f}{$n};
        die "no area $f:$n" unless $start;
        my $code=clean($s[$n]);
        my $name='-';
        if ($code =~ s/^([\w.\$?\@]+):\s*// ||
            ($s[$n] =~ /^\S/ && $code =~ s/^([\w.\$?\@]+)\s+(?=(?:EQU|DB|DW|DM|DD|DS|STRUC|SEGMENT|GROUP|LABEL|PROC)(?=\s|$)|=)//i)) {
            $name=$1; $defs++; $names{$f}{$name}++; $total{definitions}++;
        } elsif ($s[$n] =~ /^[A-Za-z]/ && $code !~ /^\w+\s+(?:ENDS|ENDP)\b|^ASSUME\b/) {
            die "unclassified definition? $f:$n $code\n";
        }
        my ($op)=split /\s+/,$code;
        $op //= '';
        my $guard=join('&',@cond) || '-';
        my $kind = $code eq "\x1a" ? 'EOF' : !$op ? ($name ne '-' ? 'label' : $s[$n] =~ /;/ ? 'note' : 'blank') :
            $op =~ /^(IF|ELSE|ENDIF)$/ ? 'switch' : $op =~ /^(DB|DM|DW|DD|DS)$/ ? 'data' :
            $op =~ /^(EQU|=|STRUC|SEGMENT|GROUP|LABEL|PAGE|TITLE|ORG|INCLUDE|ASSUME|EVEN|ALIGN|PUT|END|PROC|ENDP)$/ || $code =~ /^\w+\s+(?:ENDS|ENDP)\b/ ? 'directive' :
            $op =~ /^(J\w+|LOOP\w*|RET\w*|IRET|INT|CALL)$/ ? 'edge' : 'code';
        if ($op eq 'IF') {push @cond, substr($code,3); $ifs++; $total{IFs}++}
        if ($op eq 'ELSE') {die unless @cond; $cond[-1]="!($cond[-1])"}
        if ($op eq 'ENDIF') {die unless @cond; pop @cond}
        my $detail=$kind eq 'code' ? $op : $kind =~ /^(EOF|label|note|blank)$/ ? '-' : $code;
        if (@prev && $name eq '-' && $prev[3] eq $kind && $prev[6]==$start && $kind =~ /^(code|note|blank)$/) {
            $prev[1]=$n;
            $prev[5].=",$detail" if $kind eq 'code';
        } else {
            $emit->();
            @prev=($n,$n,$name,$kind,$guard,$detail,$start);
        }
        $total{records}++;
    }
    $emit->();
    die "range error $f" if @cond || $last!=$#s || grep {$_<1 || $_>$last} keys %{$area{$f}};
    $manifest .= line("$f.ASM",sha256_hex($raw),length($raw),$#s,$defs,$ifs,$blocks);
}
my $ah=0;
for (rows('audit/services.txt')) {
    next if /^#/;
    my ($num,$target,$at,$id,$test,$goal)=split / /,$_,6;
    my $n=349+$ah+($ah>=37);
    die "service $_" unless $goal && $num eq sprintf('%02X',$ah) && $src{MSDOS}[$n] =~ /DW\s+\Q$target\E\b/ && $names{MSDOS}{$target} && exists $gap{$id};
    my $branch=$input{'src/main.and'}[$at];
    die "branch $_" unless $num =~ /^(?:18|1D|1E|20)$/ ? $branch =~ /^\s*0$/ : $branch =~ /fn_num == (?:0x0*\Q$num\E|$ah)\b/i;
    check_tests($test);
    $tables .= line('MSDOS.ASM',$n,'INT21',$num,$target,"dispatch21:$at",$id);
    $ah++;
}
die 'service count' unless $ah==47;
sub table {
    my ($f,$n,$family,$spell,$route,$func,$id)=@_;
    my $at=$func eq '-' ? '-' : $fn{$port{$f}}{$func} or die $func;
    $tables .= line("$f.ASM",$n,$family,$spell,$route,$at eq '-' ? '-' : "$func:$at",$id);
}
my @cmd=qw(do_dir do_file_op do_file_op do_file_op do_file_op do_type prompt_loop do_copy do_pause do_clock do_clock);
for my $i (0..$#cmd) {
    my $n=181+2*$i;
    my ($word)=$src{COMMAND}[$n] =~ /"(\w+)"/ or die $n;
    my ($route)=$src{COMMAND}[$n+1] =~ /TRANGROUP:(\w+)/ or die $n;
    table('COMMAND',$n,'COMTAB',$word,$route,$cmd[$i],$i==7?'C04':$i>=9?'C05':'C02');
}
my @io=qw(main bios_stat bios_in bios_out bios_print aux_in aux_out disk_read_lba disk_write_lba load_fat set_date_work set_time_work dos_time dispatch21 phydrv);
for my $i (0..$#io) {
    my $n=112+$i;
    my ($route)=$src{IO}[$n] =~ /JMP\s+(\w+)/ or die $n;
    table('IO',$n,'PC-adaptation',3*$i,$route,$io[$i],$i==0||$i==14?'I01':$i<=6||$i==13?'I02':$i<=9?'I03':'K08');
}
# Read source-level token comparisons, never an executable. A lookup hit says nothing about emission.
my %lookup;
my ($table_line,$table_size,@packed)=(0,0);
for my $n (1..$#{$input{$port{ASM}}}) {
    my $s=$input{$port{ASM}}[$n];
    if ($s =~ /^static mut MNEMONIC_TABLE: \[u8; (\d+)\] = \[/) { ($table_line,$table_size)=($n,$1); next }
    next unless $table_line;
    last if $s =~ /^\]/;
    push @packed,$s =~ /(\d+)/g;
}
die 'mnemonic table size' unless $table_line && @packed==$table_size;
my ($pos,$word,$records)=(0,'',0);
while ($pos<@packed) {
    my $header=$packed[$pos]|($packed[$pos+1]<<8);
    $pos+=2;
    my ($id,$len,$prefix)=($header&511,($header>>9)&15,$header>>13);
    die "mnemonic record $records" if $prefix>$len || $prefix>length $word;
    $word=substr($word,0,$prefix);
    for my $k (0..$len-$prefix-1) {
        my ($byte,$shift)=($pos+int($k*5/8),($k*5)%8);
        my $bits=$packed[$byte]|(($packed[$byte+1]//0)<<8);
        my $code=($bits>>$shift)&31;
        $word.=substr('ABCDEFGHIJKLMNOPQRSTUVWXYZ120',$code,1);
    }
    $pos+=int((($len-$prefix)*5+7)/8);
    die "duplicate mnemonic $word" if $lookup{ASM}{$word};
    $lookup{ASM}{$word}="mnemonic_id:$table_line=$id";
    $records++;
}
die 'mnemonic count' unless $records==313;
my $end_if_start=0;
for my $n (344..409,503..508) {
    my $s=$input{$port{TRANS}}[$n];
    while ($s =~ /word_is\(a, b, 0x([A-F0-9]+), (\d+)\)/g) {
        my $word=pack('H*',$1);
        next unless length($word)==$2;
        $lookup{TRANS}{$word}=($n<500?'find_opcode':'is_directive').":$n";
    }
    $end_if_start=1 if $s =~ /b - a == 5.*upper\(inb\(a\)\) == 69/;
    if ($end_if_start && $s =~ /upper\(inb\(a \+ 4\)\) == 70/) {
        $lookup{TRANS}{'ENDIF'}="is_directive:$n";
    }
}
for my $f (qw(TRANS ASM)) {
    my ($prefix,$left)=('',0);
    for my $n ($f eq 'ASM' ? (2983..3720) : (925..1094)) {
        my $s=clean($src{$f}[$n]);
        my $ndp=$f eq 'ASM' && $n>=3523;
        my $family=$f eq 'TRANS'?'Z80':$ndp?'8087':'8086';
        if ($s =~ /^(\w+):/) {
            my $label=$1;
            die "short table $n ($left)" if $left;
            $prefix=$ndp ? ($label eq 'XM1'?'F2':'F'.substr($label,-1)) : substr($label,0,1);
            if ($f eq 'ASM') { ($left)=clean($src{$f}[$n+1]) =~ /^DB\s+(\d+)$/ or die "count $n" }
        }
        next unless $s =~ /^(?:DM|DB)\s+['"](\w+)['"]/;
        my $word=$prefix.uc($1);
        $left-- if $f eq 'ASM';
        my $route=clean($src{$f}[$n+1]);
        $route.=';'.clean($src{$f}[$n+2]) if $family eq '8086';
        my $hit=$lookup{$f}{$word} // '-';
        $hit="intentional rejection: $hit" if $word eq 'FOP';
        my $id=$ndp?'A04':$f eq 'TRANS'?'T02':$word =~ /^(DB|DW|DM|DS|ORG|PUT|IF|ENDIF|END|ALIGN|EQU)$/?'A02':'A03';
        $tables .= line("$f.ASM",$n,$family,$word,$route,$hit,$id);
        $entries{$family}++;
        $total{"${family}_miss"}++ if $hit eq '-';
        $total{"${family}_hit"}++ if $hit ne '-' && $hit !~ /^intentional rejection:/;
        $total{"${family}_rejected"}++ if $hit =~ /^intentional rejection:/;
    }
    die "short final table" if $left;
}
for my $id (sort keys %gap) {
    die "unused $id" unless $gap{$id};
    for my $doc (qw(gaps.md plan.md)) {
        die "missing $id in $doc" unless read_raw("audit/$doc") =~ /^\| $id \|/m;
    }
}
for my $doc (qw(README.md audit/README.md audit/gaps.md audit/plan.md)) {
    my $text=read_raw($doc);
    my $base=$doc =~ m{/} ? 'audit' : '.';
    while ($text =~ /\]\(([^)# ]+)(?:#[^)]*)?\)/g) {
        my $path=$1;
        next if $path =~ m{^https?://} || $write;
        die "broken $doc link: $path" unless -e "$base/$path";
    }
}
my %out=('ledger.tsv'=>$ledger,'tables.tsv'=>$tables,'sources.tsv'=>$manifest,'inputs.tsv'=>$inputs);
for my $name (sort keys %out) {
    my $path="audit/$name";
    if ($write) {
        open my $fh,'>:raw',$path or die $!;
        print $fh $out{$name}; close $fh or die $!;
    } else { die "drift: $path\n" unless read_raw($path) eq $out{$name} }
}
print $manifest;
print join(' ',map {"$_=$total{$_}"} sort keys %total),"\n";
print "open: ",join(' ',map {"$_=$gap{$_}"} sort keys %gap),"\n";
print "INT21=$ah COMTAB=11 IO=15 ",join(' ',map {"$_=$entries{$_}"} sort keys %entries)," nearby scripts=",scalar(keys %tests),"\n";
