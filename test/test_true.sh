#!/bin/sh
UTIL="true"
. "$(dirname "$0")/testlib.sh"

printf "\n[ Exit code ]\n"
run_test_exit "always exits 0"
run_test_exit "ignores arguments"    some args here

# Options, diagnostics and help as GNU (issue #10).
help_cmp
run_cmp "sole --help to /dev/null" x --help

print_summary
