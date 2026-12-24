#!/bin/sh
# logname: differential tests against GNU logname 9.7. The result depends on
# the session (loginuid), so only the cases that agree here are compared.
UTIL="logname"
. "$(dirname "$0")/testlib.sh"
run_cmp "logname"
run_cmp "operand"           x
run_cmp "-x"                -x
run_cmp "--bogus"           --bogus
# Options, diagnostics and help as GNU (issue #10).
help_cmp
run_cmp "--help=x" --help=x
run_cmp "unknown long option" --bogus
run_cmp "unknown short option" -K

print_summary
