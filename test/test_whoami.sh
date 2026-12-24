#!/bin/sh
# whoami: differential tests against GNU whoami 9.7.
UTIL="whoami"
. "$(dirname "$0")/testlib.sh"
run_cmp "whoami"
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
