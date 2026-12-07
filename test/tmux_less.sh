#!/bin/bash
# Screen comparison of less with GNU less in a private tmux server: the same
# keys, then the text rows (not the prompt row, whose wording differs).
# Usage: tmux_less.sh BIN_DIR [GNU_LESS]. Prints PASS/FAIL lines.
bin=$(cd "$1" && pwd)/less
gnu=${2:-/usr/bin/less}
tmp=$(mktemp -d)
T="tmux -L lesstest$$ -f /dev/null"
trap '$T kill-server 2>/dev/null; rm -rf "$tmp"' EXIT
cd "$tmp" || exit 1
# A session that stays keeps the server up between cases.
$T new-session -d -s keep 'sleep 1000'

{ echo "match on line 1"; for i in $(seq 2 60); do case $i in 3|5|20|41) echo "line $i match";; *) echo "line $i";; esac; done; } > f
for i in $(seq 1 20); do echo "second $i"; done > g
{ echo one; echo; echo; echo; echo two; printf 'tab\there\n'; echo "a very long line that goes well past the edge of a forty column window for sure 0123456789"; for i in $(seq 1 20); do echo "filler $i"; done; } > odd
{ printf 'N\bNA\bAM\bME\bE\n_\bu_\bn_\bd\nplain\n'; for i in $(seq 1 20); do echo "filler $i"; done; } > over

screen() { # BIN ENVIRONMENT ARGS KEY...
    local b=$1 e=$2 a=$3; shift 3
    $T kill-session -t t 2>/dev/null
    $T new-session -d -s t -x 40 -y 10 "cd $tmp && env -u LESSOPEN LC_ALL=C TERM=screen LESSHISTFILE=- $e $b $a; echo GONE; sleep 30"
    settle
    for k in "$@"; do
        case $k in
        Enter|Left|Right|Escape|C-n|C-r) $T send-keys -t t "$k" ;;
        *) $T send-keys -t t -l -- "$k" ;;
        esac
        settle
    done
    $T capture-pane -p -t t | head -9
}
settle() {
    local a= b i
    for i in $(seq 60); do
        sleep 0.15
        b=$($T capture-pane -p -t t)
        [ -n "$a" ] && [ "$a" = "$b" ] && break
        a=$b
    done
}
cmp_screen() { # DESCRIPTION ENVIRONMENT ARGS KEY...
    local d=$1; shift
    local want got
    want=$(screen "$gnu" "$@")
    got=$(screen "$bin" "$@")
    if [ "$want" = "$got" ]; then
        echo "PASS $d"
    else
        echo "FAIL $d"
        diff <(echo "$want") <(echo "$got") | head -12
    fi
}

N=LESS=
cmp_screen "first screen"            $N f
cmp_screen "page and back"           $N f ' ' ' ' b
cmp_screen "counted rows"            $N f 5 j 2 k
cmp_screen "counted page"            $N f '3 '
cmp_screen "half pages"              $N f d d u
cmp_screen "set the half page"       $N f 3d d
cmp_screen "z sets the page"         $N f 4z ' '
cmp_screen "Ng"                      $N f 17g
cmp_screen "NG"                      $N f 17G
cmp_screen "percent"                 $N f 50p
cmp_screen "percent sign"            $N f '30%'
cmp_screen "search"                  $N f /match Enter
cmp_screen "search again"            $N f /match Enter n n
cmp_screen "search back"             $N f 30g '?match' Enter
cmp_screen "search other way"        $N f /match Enter n n N
cmp_screen "counted search"          $N f /match Enter 2n
cmp_screen "regular expression"      $N f '/line (4|5)0' Enter
cmp_screen "anchors"                 $N f '/^line 2.$' Enter
cmp_screen "non-matching"            $N f '/' C-n 'match' Enter n n
cmp_screen "smart case"              $N "-i f" /MATCH Enter
cmp_screen "ignore case"             $N "-I f" /MATCH Enter n
cmp_screen "marks"                   $N f 10g ma G "'a"
cmp_screen "previous position"       $N f 10g G "''"
cmp_screen "numbers"                 $N "-N f" ' '
cmp_screen "chop"                    $N "-S odd"
cmp_screen "chop, sideways"          $N "-S odd" Right
cmp_screen "chop, there and back"    $N "-S odd" Right Right Left
cmp_screen "wrapped"                 $N odd
cmp_screen "squeeze"                 $N "-s odd"
cmp_screen "tabs"                    $N "-x4 odd"
cmp_screen "overstriking"            $N over
cmp_screen "next file"               $N "f g" ':n'
cmp_screen "previous file keeps place" $N "f g" 5j ':n' ':p'
cmp_screen "pattern option"          $N "-pline.41 f"
cmp_screen "+search"                 $N "+/match f"
cmp_screen "+G"                      $N "+G f"
cmp_screen "+line"                   $N "+25g f"
cmp_screen "LESS variable"           LESS=-N f ' '
cmp_screen "LESS without a dash"     LESS=NS odd
cmp_screen "target line"             $N "-j4 f" '/line 20' Enter
cmp_screen "target fraction"         $N "-j.5 f" '/line 20' Enter
cmp_screen "target for g"            $N "-j4 f" 30g
cmp_screen "status column"           $N "-J f" /match Enter
cmp_screen "window"                  $N "-z4 f" ' '
cmp_screen "negative window"         $N "-z-3 f" ' '
cmp_screen "no tildes"               $N "-~ g" G 20j
cmp_screen "header"                  $N "--header=2 f" ' '
cmp_screen "header, back to the top" $N "--header=2 f" ' ' g
cmp_screen "word wrap"               $N "--wordwrap odd"
cmp_screen "quit at end, second"     $N "-e g" G ' '
cmp_screen "quit at end, first"      $N "-E g" ' ' ' ' ' '
cmp_screen "quit with :q"            $N "-X g" ':q'
