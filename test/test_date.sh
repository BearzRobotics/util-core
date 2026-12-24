#!/bin/sh
# date: differential tests against GNU date 9.7 (C locale). References: GNU
# manual "date invocation" and "Date input formats"; POSIX.1-2024 date.
# Strings that depend on the current time are compared through formats that do
# not change within a second (%F), or are anchored with an explicit time.
UTIL="date"
. "$(dirname "$0")/testlib.sh"
help_cmp
W="$(mktemp -d)"; cd "$W"
TZS="UTC America/New_York Europe/London Asia/Kolkata Australia/Sydney"
E1=1700000000; E2=951782400; E3=1709164800; E4=0; E5=-86400; E6=2147483647; E7=1234567890; E8=4102444800

printf "\n[ Output formats ]\n"
for tzv in $TZS; do
    for e in $E1 $E2 $E3 $E4 $E5 $E6 $E7 $E8; do
        TZ=$tzv run_cmp "default @$e $tzv" -d @$e
        TZ=$tzv run_cmp "-R @$e $tzv" -d @$e -R
        TZ=$tzv run_cmp "-I @$e $tzv" -d @$e -I
        TZ=$tzv run_cmp "-Iseconds @$e $tzv" -d @$e -Iseconds
        TZ=$tzv run_cmp "-Ihours @$e $tzv" -d @$e -Ihours
        TZ=$tzv run_cmp "-Iminutes @$e $tzv" -d @$e -Iminutes
        TZ=$tzv run_cmp "-Ins @$e $tzv" -d @$e -Ins
        TZ=$tzv run_cmp "--rfc-3339=seconds @$e $tzv" -d @$e --rfc-3339=seconds
    done
done
for f in %a %A %b %B %c %C %d %D %e %F %g %G %h %H %I %j %k %l %m %M %n %N %p %P %r %R %s %S %t %T %u %U %V %w %W %x %X %y %Y %z %:z %::z %:::z %Z %% %q %E %Ey %Od %_d %-d %0e %^a %#a %^B %#B %#p %^p %10Y %-10Y %_10d %010e %5N %3N %-N %:z %10z %_10z %-z %_H %-H %-m %_m %^Z %#Z %+4Y %+Y '%Y-%m-%d %H:%M:%S' '%s.%N' 'a%%b' '%' '%5' '%Q'; do
    for e in $E1 $E2; do
        run_cmp "fmt $f @$e" -d @$e "+$f"
        TZ=Asia/Kolkata run_cmp "fmt $f @$e IST" -d @$e "+$f"
        TZ=America/New_York run_cmp "fmt $f @$e NY" -d @$e "+$f"
    done
done
# %z with its flags and widths, in zones named here: the machine's own would
# decide what the cases above cover. <-00> is an unknown offset, printed "-".
for tzv in UTC0 '<-00>0' EST5 Asia/Kolkata XXX0:30 XXX-0:00:30; do
    for f in %z %-z %_z %0z %+z %_+z %+_z %1z %7z %-10z %_10z %010z %:z %-:z %_:z %_8::z %-::z %_:::z %:::z %6:::z; do
        TZ=$tzv run_cmp "zone $f $tzv" -d @0 "+$f|"
    done
done
run_cmp "-u"                  -u -d @$E1
run_cmp "--utc"               --utc -d @$E1
run_cmp "--universal"         --universal -d @$E1
TZ=America/New_York run_cmp "-u overrides TZ" -u -d @$E1
run_cmp "--resolution"        --resolution
run_cmp "-R both"             -R -I
run_cmp "-I bad"              -I bad -d @0
run_cmp "-I ambiguous"        -Ih -d @0
run_cmp "--rfc-3339 hours"    --rfc-3339=hours -d @0
run_cmp "--rfc-3339 bad"      --rfc-3339=x -d @0
run_cmp "--iso-8601=date"     --iso-8601=date -d @0
run_cmp "--rfc-email"         --rfc-email -d @0
run_cmp "--rfc-2822"          --rfc-2822 -d @0
run_cmp "multiple formats"    +%s +%Y -d @0
run_cmp "format and -R"       -R +%s -d @0

printf "\n[ -d inputs ]\n"
D1="2024-02-29 12:34:56"
for s in '2024-02-29' '2024-02-30' '2023-02-29' '2024-13-01' '2024-00-10' '1999-12-31 23:59:59' '2024-02-29 12:34' '2024-02-29T12:34:56' '2024-02-29T12:34:56Z' '2024-02-29T12:34:56+05:30' '2024-02-29 12:34:56.789' '2024-02-29 12:34:56,789' '2024-02-29 12:34:56.123456789012' '12:34' '12:34:56' '1:2' '1:02:03' '23:59:60' '24:00' '25:00' '12am' '12pm' '1am' '11pm' '12:30am' '12:30 pm' '0pm' '13pm' '3 pm' '3 P.M.' 'noon' 'midnight' '20240229' '2024-2-9' '2024/02/29' '02/29/2024' '2/29/24' '2/29' '02/29' '29 feb 2024' 'feb 29 2024' 'Feb 29, 2024' 'feb 29' 'February 29 2024 5pm' '29-feb-2024' '29 Feb' 'Thu Feb 29 2024' 'Thursday' 'thu' 'next thu' 'last thu' 'this thu' 'thu next' 'tomorrow 5pm' 'yesterday noon' 'next friday 9am' 'monday next week' '@0' '@-1' '@1.5' '@-1.5' '@1700000000' '@99999999999' '@' '@x' '@ 5' 'UTC' '12:00 UTC' '12:00 GMT' '12:00 EST' '12:00 EDT' '12:00 PST' '12:00 CET' '12:00 CEST' '12:00 JST' '12:00 IST' '12:00 Z' '12:00 A' '12:00 M' '12:00 N' '12:00 Y' '12:00 +0100' '12:00 -0500' '12:00 +01:00' '12:00 -05:30' '12:00 +1' '12:00 -12' '12:00 +24' '12:00 +25' '12:00 UTC+3' '12:00 UTC-3' '12:00 EST5' '12:00 +0530 +1 day' 'TZ="America/New_York" 12:00' 'TZ="Asia/Tokyo" 2024-01-01 00:00' 'TZ="UTC" next friday' 'TZ="Invalid/Zone" 12:00' '(comment) 12:00' '12:00 (comment (nested)) tomorrow' '' ' ' 'garbage' '12:00 garbage' '2024 02 29' '2024-02-29 2024-03-01' '12:00 13:00' 'Jan Feb' '1 2 3' '1 2' '99' '1999' '123456' '20240229T123456' '2024-02-29 +1 day' '2024-02-29 12:00 +1 day' '2024-02-29 12:00 -1 month' '2024-01-31 +1 month' '2024-03-31 -1 month' '2024-02-29 +1 year' '2024-02-29 -1 year' '2024-12-31 23:59:59 +1 sec' '2024-01-01 00:00:00 -1 sec' '2024-02-29 12:00 +36 hours' '2024-02-29 12:00 next monday' '2024-02-29 12:00 monday' '2024-02-29 3rd monday' '2024-02-29 second monday' '2024-02-29 1 monday' '2024-02-29 2 monday' '2024-02-29 -1 monday' '2024-02-29 last monday' '2024-02-29 12:00 last day' '2024-02-29 next day' '2024-02-29 this day' '2024-02-29 12:00 saturday ago' '2024-02-29 +1 week ago' '2024-02-29 1 fortnight ago' '2024-02-29 12:00 UTC +1 day' '2024-02-29 12:00 EST +1 day' '2024-02-29 12:00 +1 hour UTC' '5 days ago 2024-02-29' '2024-02-29 5 days ago' '3pm 2024-02-29' '2024-02-29 3pm' '2024-02-29 10:00 3pm' '2024-02-29 25:00' '2024-02-29 12:60' '2024-02-29 12:30:61' '0000-01-01' '9999-12-31' '10000-01-01' '-0001-01-01' '1969-12-31 23:59:59' '1970-01-01 00:00:00 UTC' '1900-01-01' '2038-01-19 03:14:08 UTC' '2100-02-29' '2000-02-29' '1900-02-29' '3 jan' '3 january 2024 10:11' 'sept 3' 'sep 3' 'Sept. 3' 'Sep. 3 2024' 'may 5' 'MAY 5 2020' 'aug' 'dec 25 12:00' 'Dec 25 12:00 2024'; do
    for tzv in UTC America/New_York; do
        TZ=$tzv run_cmp "-d '$s' $tzv" -d "$s" '+%s.%N %F %T %Z'
    done
done

printf "\n[ DST boundaries ]\n"
for s in '2024-03-10 01:59:59' '2024-03-10 02:00:00' '2024-03-10 02:30:00' '2024-03-10 03:00:00' '2024-11-03 00:59:59' '2024-11-03 01:00:00' '2024-11-03 01:30:00' '2024-11-03 01:30:00 EDT' '2024-11-03 01:30:00 EST' '2024-11-03 02:00:00' '2024-03-09 02:30 +1 day' '2024-03-10 12:00 -1 day' '2024-11-02 01:30 +1 day' '2024-03-10 00:00 +24 hours' '2024-03-10 00:00 +1 day' '2024-03-10 12:00 EDT' '2024-03-10 12:00 EST' '2024-07-01 12:00 EST' '2024-01-01 12:00 EDT' '2024-07-01 12:00 DST' '2024-01-01 12:00 DST'; do
    for tzv in America/New_York Europe/London Australia/Sydney; do
        TZ=$tzv run_cmp "dst '$s' $tzv" -d "$s" '+%s %F %T %Z %z'
    done
done

printf "\n[ Current time and relative anchors ]\n"
for s in now today tomorrow yesterday 'next week' 'last week' 'next month' 'last month' 'next year' 'last year' 'next friday' 'last monday' 'friday' '3 days ago' '3 days' '-3 days' '+3 days' '3 weeks' '2 fortnights' '1 year ago' '3 months ago' '1 hour' '90 minutes' '30 sec' '1 sec ago' '1 min' '1.5 seconds' '-1.5 seconds' '+2.25 sec' '2 days 3 hours' '2 days 3 hours ago' '1 day 1 day' '+1 week' '1 fortnight' 'this friday' 'sunday' '2 days'; do
    run_cmp "date-only '$s'" -d "$s" +%F
    TZ=Asia/Kolkata run_cmp "date-only '$s' IST" -d "$s" +%F
done
for s in 'tomorrow noon' 'today 15:00' 'yesterday 3pm' 'next friday 12:00' 'monday 00:00' 'noon' 'midnight' '12:00' '1am' '23:59:59'; do
    run_cmp "time '$s'" -d "$s" '+%F %T'
done

printf "\n[ -f ]\n"
printf '2024-01-01\n2024-02-29 12:00\n@5\nnonsense\n\n2024-05-05 +1 day\n' > dates
run_cmp "-f file"             -f dates '+%s'
run_cmp "-f file TZ"          -f dates '+%s %Z'
TZ=Asia/Kolkata run_cmp "-f file IST" -f dates '+%F %T'
CMP_STDIN=dates run_cmp "-f -"       -f - '+%s'
run_cmp "-f missing"          -f nofile
run_cmp "-f and -d"           -f dates -d @0
run_cmp "-f empty"            -f /dev/null

printf "\n[ -r and mutually exclusive options ]\n"
printf x > ref; touch -d @1000000000 ref
run_cmp "-r"                  -r ref '+%s'
run_cmp "-r default fmt"      -r ref
TZ=America/New_York run_cmp "-r NY" -r ref
run_cmp "-r missing"          -r nofile
run_cmp "-r and -d"           -r ref -d @0
run_cmp "-d and -d"           -d @1 -d @2 '+%s'
run_cmp "--resolution and -d" --resolution -d @0
run_cmp "-s and -d"           -s '2000-01-01' -d @0

printf "\n[ Setting the clock and operands ]\n"
run_cmp "-s without privilege"  -s '2030-01-01 00:00:00' '+%Y'
run_cmp "-s invalid"            -s garbage
run_cmp "posix 010112002030"    010112002030 '+%s'
run_cmp "posix MMDDhhmm"        01011200 '+%m%d%H%M'
run_cmp "posix with year"       0101120030 '+%Y'
run_cmp "posix with ss"         010112002030.45 '+%S'
run_cmp "posix bad"             13011200
run_cmp "posix bad day"         02301200
run_cmp "posix short"           0101
run_cmp "operand no plus -d"    -d @0 abc
run_cmp "extra operand"         +%Y +%m
run_cmp "format plus only"      +
run_cmp "empty format"          -d @0 +
run_cmp "bad option"            -x
run_cmp "long abbrev"           --ut -d @0
run_cmp "ambiguous"             --r -d @0
run_cmp "-d needs arg"          -d
run_cmp "--date="               --date=@5 +%s
run_cmp "--date @arg"           --date @5 +%s

printf "\n[ Random date strings ]\n"
LC_ALL=C awk 'BEGIN{srand(101);
 n_d=split("2024-02-29|2023-12-31|2000-01-01|1999-07-04|2038-01-19|2024/03/10|03/10/2024|Mar 10 2024|10 March 2024|20240310|1970-01-01|2024-11-03|2024-03-31|2025-01-31", D, "|");
 n_t=split("12:00|00:00:00|23:59:59|1:30|7pm|11:30 am|12:15:20.5|noon|00:30|02:30|01:30", T, "|");
 n_z=split("UTC|EST|EDT|+0100|-0530|Z|CET|PST|+01:00|UTC+2", Z, "|");
 n_r=split("+1 day|-1 day|1 week ago|2 months|3 years ago|36 hours|90 min|1 fortnight|next monday|last friday|this sunday|tomorrow|yesterday|5 days|+1 month|-1 year|2 weeks ago|1 sec", R, "|");
 for(i=0;i<1200;i++){ s=""; if(rand()<0.85) s=s D[1+int(rand()*n_d)]; if(rand()<0.6) s=s " " T[1+int(rand()*n_t)]; if(rand()<0.25) s=s " " Z[1+int(rand()*n_z)]; k=int(rand()*3); for(j=0;j<k;j++) s=s " " R[1+int(rand()*n_r)]; if (s !~ /[0-9]{4}|[0-9]:[0-9]/) s="2024-02-29 " s; sub(/^ /,"",s); print s }}' > rnd
while IFS= read -r line; do
    run_cmp "rnd '$line' UTC" -u -d "$line" '+%s.%N'
    TZ=America/New_York run_cmp "rnd '$line' NY" -d "$line" '+%s %F %T %Z'
done < rnd

# Input is worked through as it arrives, in little memory.
n=$(yes '@0' | (ulimit -v 200000; LC_ALL=C timeout 60 "$BIN_DIR/date" -u -f - 2>&1) | head -n 200000 | cksum)
g=$(yes '@0' | LC_ALL=C timeout 60 "${GNU_BIN:-/usr/bin}/date" -u -f - 2>&1 | head -n 200000 | cksum)
if [ "$n" = "$g" ]; then PASS=$((PASS + 1)); echo "PASS endless input"; else FAIL=$((FAIL + 1)); echo "FAIL endless input: GNU $g, ours $n"; fi
first=$( (echo '@0'; sleep 3) | timeout 2 "$BIN_DIR/date" -u -f - 2>/dev/null | head -n 1)
if [ -n "$first" ]; then PASS=$((PASS + 1)); echo "PASS a line is answered before the input ends"; else FAIL=$((FAIL + 1)); echo "FAIL no output before the end of input"; fi

# TZ numbers beyond any clock are limited, as in glibc; they used to crash.
for z in AAA99999999999 AAA999999 AAA25 AAA-25 AAA1:99 AAA1:00:99 AAA0BBB,J1/167,J200; do
    n=$(TZ=$z "$BIN_DIR/date" -d @15000000 '+%F %T %z %Z' 2>&1)
    g=$(TZ=$z LC_ALL=C "${GNU_BIN:-/usr/bin}/date" -d @15000000 '+%F %T %z %Z' 2>&1)
    if [ "$n" = "$g" ]; then PASS=$((PASS + 1)); echo "PASS TZ=$z"; else FAIL=$((FAIL + 1)); echo "FAIL TZ=$z: GNU $g, ours $n"; fi
done
for z in AAA0BBB,J99999,J1 AAA0BBB,M300.1.1,M1.1.1; do
    if TZ=$z "$BIN_DIR/date" -d @0 >/dev/null 2>&1; then PASS=$((PASS + 1)); echo "PASS TZ=$z"; else FAIL=$((FAIL + 1)); echo "FAIL TZ=$z"; fi
done
# A zone file has to be one: TZ, also in a date string, may name anything.
mkfifo "$TEST_TMP/tzfifo"
for z in /dev/zero "$TEST_TMP/tzfifo" /proc/self/mem; do
    n=$( (ulimit -v 500000; TZ=$z timeout 5 "$BIN_DIR/date" -d @0 +%s 2>&1) )
    m=$( (ulimit -v 500000; timeout 5 "$BIN_DIR/date" -u -d "TZ=\"$z\" 1970-01-01" +%s 2>&1) )
    if [ "$n,$m" = "0,0" ]; then PASS=$((PASS + 1)); echo "PASS zone file $z"; else FAIL=$((FAIL + 1)); echo "FAIL zone file $z: $n, $m"; fi
done
# Numbers no calendar can hold: refused as invalid, where these used to crash.
for d in '99999999999999999-01-01' '9999999999999999 years' '12:00 +1:9223372036854775807' \
    'jun -9223372036854775808 -1' '2000-01-01 9223372036854775807 months' '-9223372036854775808.5 seconds' \
    '2147485548-01-01' '2000-01-01 2147483648 days' '9223372036854775807 monday' '@-9223372036854775808.5'; do
    run_cmp "huge: $d" -u -d "$d"
done
# Field widths past any number used to overflow (MISC-026). With - they do not
# show; otherwise the field needs gigabytes, which under a memory limit must be
# said and not be a crash.
N=99999999999999999999
for f in "%-${N}d|" "%-${N}Y|" "%-${N}a|" "%-${N}z|" "%100000Y|" "%100000a|" "%100000N|" "%100000z|"; do
    TZ=UTC0 run_cmp "huge width $f" -d @0 "+$f"
done
for f in "%${N}Y" "%${N}a" "%${N}N" "%${N}z" "%${N}F" "%2147483648Y"; do
    out=$( (ulimit -v 300000; TZ=UTC0 timeout 20 "$BIN_DIR/date" -d @0 "+$f" 2>&1 >/dev/null); echo "status $?" )
    if [ "$out" = "date: memory exhausted
status 1" ]; then PASS=$((PASS + 1)); echo "PASS out of memory $f"
    else FAIL=$((FAIL + 1)); echo "FAIL out of memory $f: $out"; fi
done

# Flags, widths and modifiers as GNU has them (MISC-034).
for f in '%P%^P%#P' '%-5N' '%_5N' '%-2N' '%12N' '%+12F' '%12F' '%_12F' '%-F' '%^14F' '%4:q' '%10:q' '%::::z' '%5:Y' '%OF' '%5%' '%-%' \
    '%+e' '%+3y' '%+3C' '%+5a' '%#a' '%^#p' '%#Z' '%-D' '%_D' '%12D' '%-12T' '%_30R' '%5n|' '%05t|' '%1H' '%_+d' '%+_d' \
    '%3Oy' '%20Oz' '%25OG' '%+20Ey' '%24EC' '%+19Og' '%14Od' '%#15Eb' '%Ec' '%Ex' '%5Q'; do
    for when in '2024-03-05 04:05:06.007008009' '@0' '1899-01-02' '0005-06-07' '12345-01-02'; do
        TZ=EST5 run_cmp "format $f $when" -d "$when" "+$f|"
    done
done
for f in '%Y' '%C' '%y' '%G' '%g' '%F' '%c' '%x' '%D' '%+6Y' '%_6Y' '%10F'; do
    for when in '@-62198755200' '@-100000000000'; do TZ=UTC0 run_cmp "before year 0, $f $when" -d "$when" "+$f"; done
done

# names and formats of the locale, from locales built for the purpose
if make_locales de_DE fr_FR en_US; then
    for l in de_DE fr_FR en_US; do
        for t in 0 1234567890; do
            CMP_LOCALE=$l.UTF-8 run_cmp "$l default @$t" -u -d @$t
            CMP_LOCALE=$l.UTF-8 run_cmp "$l names @$t" -u -d @$t '+%a|%A|%b|%B|%c|%x|%X|%r|%p|%P|%^a|%#p'
            CMP_LOCALE=$l.UTF-8 run_cmp "$l -R @$t" -u -d @$t -R
        done
    done
    drop_locales
fi

# Years struct tm cannot hold, -f on a directory, unusual TZ values (issue #10).
for t in @9223372036854775807 @-9223372036854775808 @67768036191676800; do TZ=UTC0 run_cmp "out of range $t" -d "$t"; TZ=UTC0 run_cmp "out of range $t +%s" -d "$t" +%s; done
printf '@0\n@67768036191676800\n@1\n' > "$TEST_TMP/range"; TZ=UTC0 run_cmp "out of range in -f" -f "$TEST_TMP/range"
run_cmp "-f directory" -f /
run_cmp "-f missing" -f /nonexist
for z in '' ABC 'ABC ' AB3 ABC3XY 'ABC3junk!' 'ABC+' 'ABC3DEF!' ABC3DEF4x 'ABC1DEF,J0,J1' '<ab>3' '<>3' '<+05>-5' abc/def 123 'ABC 3' ABC3: ABC3::5 Universal Zulu Bad/Zone ../zoneinfo/Asia/Tokyo Asia/../Asia/Tokyo /nonexist; do
    TZ="$z" run_cmp "TZ='$z' January" -d @0 '+%F %T %Z %z'
    TZ="$z" run_cmp "TZ='$z' July" -d '2024-07-01 12:00' '+%F %T %Z %z'
done

# Date strings GNU reads differently than we did.
for d in '2 jan +99' '2 jan +5' '2 jan +99999' '1 jan +2147483647' 'seconds 1 jan +2147483647' '1 jan +2147485548' '2020-01-01T' '2020-01-01 T' '2020-01-01T+1 day' '2020-01-01T tomorrow' 'jan 1 2020 T' '2147485547-12-31 1 day' '2147485547-12-31 1 month' '2147485547-11-30 1 day'; do
    TZ=UTC0 run_cmp "$d" -d "$d" '+%F %T %Z'
done
TZ=XYZ0 run_cmp "XYZ DST" -d 'XYZ DST' '+%F %T %Z'

# Before 1970 a rule string's changes are those of 1970, as glibc.
for z in EST5EDT,M3.2.0,M11.1.0 '<+10>-10<+11>,M10.1.0,M4.1.0/3'; do
    for d in 1836-11-05 1960-01-01 1960-07-01 1969-12-31 1970-01-02 1970-07-01 1971-07-01; do TZ="$z" run_cmp "TZ=$z $d" -d "$d 12:00" '+%F %T %Z %z'; done
done

printf "\n[ --debug ]\n"
# The trace and the result together. Where a string starts from the current
# time, clock readings are blanked.
debug_of() { # program zone string
    LC_ALL=C TZ="$2" "$1" --debug -d "$3" 2>&1 | sed '/using current time/,$ {
        s/[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/T/g
        s/-\{0,1\}[0-9]\{9,\}\(\.[0-9]*\)\{0,1\}/E/g
    }'
}
debug_cmp() { # zone string
    expected=$(debug_of "${GNU_BIN:-/usr/bin}/date" "$1" "$2")
    actual=$(debug_of "$BIN_DIR/date" "$1" "$2")
    if [ "$expected" = "$actual" ]; then
        PASS=$((PASS + 1))
    else
        FAIL=$((FAIL + 1))
        printf "FAIL --debug -d '%s' TZ=%s\n     GNU : %s\n     OURS: %s\n" "$2" "$1" "$expected" "$actual"
    fi
}
for s in '' ' ' now tomorrow '1 day ago' '2024-02-29' '2024-02-29 12:34:56.789' 12:00 '12:00 +0100' '12+01' @1234567890.5 '@ 5' '@1 2' @x \
    foo 'hello world' '% 12:00' '12:00 foo' '2024-01-01 foo' 'foo.' 'A.M.x' '1) ' '99999999999999999999 days' \
    'next monday' monday '13 monday' '2 tuesday' '0 monday' 'last friday ago' '12:00 monday' 'Thu, 29 Feb 2024 07:00:00 -0500' \
    '29 feb' 'feb 29 2024' 2/29/24 11/14 2022/11/14 1/2/3 14-nov-2022 'nov 14, 2022' 'march 2024' '1 jan 99' '14 march +99' '14 march +0100' 'jan -2 +1' \
    1200 '20240229 1200' 99999 123456 5 '10 pm' '12:34:56 am' 13pm 0am 24:00 25:00 12:61 12:00:60 2024-13-01 '2024-02-30 UTC' '99-02-30' \
    UTC EDT 'EST DST' J T 'T+3 hours' 'T 3 hours' 'T-2' 'x y' 'UTC+05:30' 'CET-1' '12:00 -00:30' \
    2024-01-01T 2024-01-01T10pm '2024-01-01T10:00pm' 2024-01-01T10+02 2024-01-01T10:00Z '2024-01-01T10:00 +1 day' \
    '12:00 13:00 14:00' '2024-01-01 12:00 13:00 2024-01-01 UTC UTC monday monday' 'J J' 'J T' '1+0100 T' '1200 2024 +1 Z' 'UTC 12:00+01' \
    '1.5 sec ago' '-1.25 seconds' '1.5 sec 1.75 sec' '5 min 5 mins' '1 day -1 day' '1 week 1 fortnight' '1.5 day' '1.5 year nextmonth' \
    '12 +1 day' '20240101 +1 day' '1 +1 week 14:00 15:00' '14:00 1 +1 week' 'EST +1 day' 'EST +1 day ago' 'EDT +1' \
    '2024-01-31 next month' '2024-01-31 13 months' '2024-02-29 1 year 1 hour' '2024-01-31 1 month 20 days' 'monday 2024-01-31 1 month' \
    'monday 1 week' 'next tuesday jan 5' '2024-01-01 -1 day' '2024-01-01 100000000 days' 99999999999-01-01 '9223372036854775807 sec' \
    'TZ="EST5" 12:00' 'TZ="Europe/London" 2024-07-01' 'TZ="UTC0" 12:00 next week' '12:00 (a(b)c) UTC'; do
    debug_cmp UTC0 "$s"
done
for s in 12:00 '12:00 EST' '2024-07-01 12:00 EST' '2024-07-01 EDT' '2024-01-01 EDT' EDT 'EST DST' 'EST EDT' 'UTC EST' \
    '2024-03-10 02:30' '2024-03-10 02:30 EDT' '2024-03-09 02:30 +1 day' '2024-03-10 01:30 1 hour' '2024-03-09 1 day' \
    '2024-01-01 EST 6 months' '2024-07-01 EDT 6 months' '2024-03-10 00:00 EST 3 hours' '2024-01-01 UTC 4000 hours' \
    'min T3/10/2024 tue' 1800-01-01 '2024-11-03 01:30'; do
    debug_cmp America/New_York "$s"
done
debug_cmp '' 12:00
debug_cmp Asia/Kolkata '2024-02-29 12:00'
debug_cmp America/Santiago '2024-09-07 1 day'
for tzv in UTC0 America/New_York; do
    TZ=$tzv run_cmp "--debug alone $tzv" --debug +%F
    TZ=$tzv run_cmp "--debug -u $tzv" --debug -u -d '2024-07-01 12:00'
    TZ=$tzv run_cmp "--debug -R $tzv" --debug -R -d @0
    TZ=$tzv run_cmp "--debug -r $tzv" --debug -r "$0" +%F
    TZ=$tzv run_cmp "--debug --resolution $tzv" --debug --resolution
done
printf '2024-01-01\nfoo\n12:00 2024-01-01\n\nago 1\n1 foo\nTZ="EST5" 3\n@3\n' > debug.txt
TZ=UTC0 run_cmp "--debug -f" --debug -f debug.txt
for s in 'jan -2 +1' '2 jan -5' 2024-01-01T10pm '2024-01-01T10 am'; do
    TZ=UTC0 run_cmp "-d '$s'" -d "$s" '+%F %T %Z'
done

print_summary
[ "$FAIL" -eq 0 ]
