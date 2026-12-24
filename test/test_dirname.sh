#!/bin/sh
UTIL="dirname"
. "$(dirname "$0")/testlib.sh"

printf "\n[ Basic usage ]\n"
run_cmp "simple path"              /usr/bin/echo
run_cmp "no directory"             echo
run_cmp "trailing slash"           /usr/bin/
run_cmp "root"                     /
run_cmp "dot"                      .
run_cmp "dotdot"                   ..
run_cmp "nested path"              /a/b/c/d

printf "\n[ -z zero terminated ]\n"
run_cmp "-z multiple args"         -z /usr/bin/echo /usr/lib/x86_64

run_cmp "-z one"                  -z /a/b
run_cmp "no operand"
run_cmp "bad option"              -x

# Options, diagnostics and help as GNU (issue #10).
help_cmp
run_cmp "--help=x" --help=x
run_cmp "unknown long option" --bogus
run_cmp "unknown short option" -K
run_cmp "abbreviated --zero" --z a
run_cmp "option after operand" a/b --zero
run_cmp "-zz" -zz a
run_cmp "abbreviated --help with a value" --hel=x

print_summary
[ "$FAIL" -eq 0 ]
