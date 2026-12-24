#!/bin/sh
# hostid: differential tests against GNU hostid 9.7.
UTIL="hostid"
. "$(dirname "$0")/testlib.sh"
run_cmp "hostid"
run_cmp "operand"           x
run_cmp "-x"                -x
run_cmp "--bogus"           --bogus
# Options, diagnostics and help as GNU (issue #10).
help_cmp
run_cmp "--help=x" --help=x
run_cmp "unknown long option" --bogus
run_cmp "unknown short option" -K

print_summary
