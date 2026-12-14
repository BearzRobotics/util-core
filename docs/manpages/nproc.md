# NAME

nproc - print the number of processing units (CPUs, cores, threads) available

# SYNOPSIS

    nproc [--all] [--ignore=N]
    nproc --help
    nproc --version

# DESCRIPTION

**nproc** prints how many processing units (logical CPUs: cores or hardware threads) the current process may use. Build scripts use it to choose a parallelism level, for example `make -j"$(nproc)"`. The default answer is the number the process is allowed to run on, which can be smaller than the machine's size when the process is restricted with CPU affinity (`taskset`, `numactl`, cgroup cpusets in containers) or when OpenMP limits are set in the environment.

```text
 default                          --all
 ------------------------------   -----------------------------
 affinity mask of this process    count of cpuN directories in
   (sched_getaffinity)             /sys/devices/system/cpu
        |                              |
 OMP_NUM_THREADS (first number,        |   (OMP_* are NOT used)
   if > 0) replaces the count          |
        |                              |
 OMP_THREAD_LIMIT (if > 0 and          |
   smaller) lowers the count           |
        v                              v
              minus --ignore=N  (never less than 1)
                        |
                    printed + newline
```

The result is always at least 1.

# OPTIONS

--all
: Print the number of installed processors: the `cpuN` entries (cpu0, cpu1, ...) in /sys/devices/system/cpu, regardless of the affinity mask and the OpenMP variables. If /sys cannot be read, the affinity count is used, then 1. It counts processors the kernel lists, including offline ones that still have a directory.

--ignore=N
: Subtract N from the selected count, but never go below 1. N is a non-negative integer in decimal. The value may be given as `--ignore=N` or `--ignore N`. When repeated, the last one wins. Leave a core or two free for the interactive user: `make -j"$(nproc --ignore=2)"`.

--help
: Print usage and exit 0.

--version
: Print version and exit 0.

--
: Accepted and ignored.

Long options can be abbreviated if unambiguous (`--ign=1`, `--al`). Options and **--ignore** may be given in any order; **--all** and **--ignore** combine. There are no short options. Note that **--all=VALUE** is silently accepted and the value ignored.

# OPERANDS

None; any non-option word is "extra operand".

# OUTPUT

A decimal number and a newline on standard output. Nothing on standard input is read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid option, invalid number for **--ignore**, missing argument, extra operand, or write error. |

# ENVIRONMENT

OMP_NUM_THREADS
: Without **--all**: if the first comma-separated entry (spaces trimmed) is a positive integer, it replaces the affinity count, even if larger than it. Invalid or zero values are ignored.

OMP_THREAD_LIMIT
: Without **--all**: if a positive integer smaller than the current count, it becomes the count.

OMP_NUM_THREADS is applied first, then OMP_THREAD_LIMIT, then **--ignore**.

# EXAMPLES

    $ nproc
    12
    $ nproc --all
    12
    $ nproc --ignore=2
    10

Restricted by affinity (here run with `taskset -c 0,1`):

    $ taskset -c 0,1 nproc
    2
    $ taskset -c 0 nproc --all
    12

OpenMP variables override:

    $ OMP_NUM_THREADS=3 nproc
    3
    $ OMP_NUM_THREADS=3 nproc --all
    12
    $ OMP_NUM_THREADS=4,2 nproc
    4
    $ OMP_THREAD_LIMIT=2 nproc
    2

Never zero:

    $ nproc --ignore 1000
    1

Parallel build:

    make -j"$(nproc)"

# DIAGNOSTICS

nproc: invalid number: 'x'
: The argument of **--ignore** is not an unsigned decimal integer (negative numbers such as `-1` are rejected too). Status 1.

nproc: option '--ignore' requires an argument
: **--ignore** was last on the line without a value. Status 1.

nproc: extra operand 'x'
: There are no operands. Status 1.

nproc: invalid option -- 'a'
: There are no short options; use **--all**. Status 1.

# TROUBLESHOOTING

"nproc reports fewer CPUs than the machine has."
: The process has an affinity mask, a container cpuset, or OMP_NUM_THREADS / OMP_THREAD_LIMIT set. Use `--all` to see installed CPUs and `env | grep OMP_` to check variables. `taskset -p $$` shows the mask.

"nproc ignores my container CPU quota (cgroup cpu.max)."
: Only cpusets, which appear in the affinity mask, are honoured. A CFS quota ("--cpus=2") does not change the number; compute it from /sys/fs/cgroup/cpu.max if you need it.

"nproc --all prints more than I can use."
: It counts all installed processors, including those that are offline or off limits to your process.

# DIFFERENCES FROM GNU

Same options. GNU also reads OMP_NUM_THREADS and OMP_THREAD_LIMIT. Differences: **--all=VALUE** is accepted here and rejected by GNU.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/nproc --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "nproc invocation" (`info '(coreutils) nproc invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/nproc-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_nproc.sh`).

See docs/compatibility/nproc.md for details.

# LIMITATIONS

- `--all` counts directories under /sys/devices/system/cpu; GNU asks the C library for the configured processors, which gives the same answer on Linux.

# SEE ALSO

arch(1), taskset(1), make(1), docs/compatibility/nproc.md

# VERSION

This manual describes util-core 0.6.3.
