#!/bin/sh
# arch: differential tests against GNU arch 9.7.
UTIL="arch"
. "$(dirname "$0")/testlib.sh"
run_cmp "arch"
run_cmp "operand"           x
run_cmp "-x"                -x
run_cmp "--bogus"           --bogus
run_cmp "--"                --
# Options, diagnostics and help as GNU (issue #10).
help_cmp
run_cmp "--help=x" --help=x
run_cmp "unknown long option" --bogus
run_cmp "unknown short option" -K

print_summary
