# SPDX-License-Identifier: GPL-3.0-or-later
# Run by test_nscd.sh inside the sandbox, as a user only the daemon knows,
# once with the system's programs and once with ours: PROGS is the directory
# that holds them.
export LC_ALL=C
mkdir /tmp/d && : > /tmp/d/f && cd /tmp/d || exit 1
run() {
    echo "\$ $*"
    prog=$1; shift
    "$PROGS/$prog" "$@" 2>&1 | sed "s#$PROGS/##g"
    echo
}
run whoami
run ls -ld f
run ls -l --time-style=+ f
run stat -c '%U:%G %u:%g' f
run find f -printf '%u:%g\n'
run find f -user remote
run find f -group netgrp
run find f -group extra
run find f -nouser
run find f -nogroup
run find f -user nosuch
