#!/bin/sh
# false: exit status and help text against GNU false.
UTIL="false"
. "$(dirname "$0")/testlib.sh"

run_test_exit "always exits 1"
run_test_exit "ignores arguments"    some args here
run_test_exit "--help still exits 1" --help
help_cmp

print_summary
