# NAME

stdbuf - run a command with modified buffering of its standard streams

# SYNOPSIS

    stdbuf OPTION... COMMAND [ARG]...
    stdbuf --help
    stdbuf --version

# DESCRIPTION

Programs that use the C library's standard I/O ("stdio", `printf`, `fputs`, `FILE *`) buffer their output: when standard output is a terminal it is flushed at every newline (**line buffered**), but when it is a pipe or a file the library collects output into a block (typically 4 KiB or more) and writes it only when the block is full or the program exits (**fully buffered**). That is why `tail -f log | grep x | cut ...` appears to hang: `grep` is holding the data back until its buffer fills. **stdbuf** changes the buffer mode of the three standard streams of COMMAND (stdin, stdout, stderr) so that output appears promptly, or so that large blocks are used for throughput.

It works the way GNU stdbuf does and is only a wrapper that prepares the environment: it records your choices in the variables `_STDBUF_I`, `_STDBUF_O` and `_STDBUF_E` and adds the shared library `libstdbuf.so` to `LD_PRELOAD`. The dynamic loader then loads that library into COMMAND (which is started in place of stdbuf with `exec`), and the library calls `setvbuf` on the standard streams before COMMAND's `main` runs. util-core does not ship `libstdbuf.so`: it uses the one installed with GNU coreutils, looked up in this order:

    /usr/libexec/coreutils/libstdbuf.so
    /usr/lib/coreutils/libstdbuf.so
    /usr/local/libexec/coreutils/libstdbuf.so
    /usr/libexec/libstdbuf.so

```text
  stdbuf -oL cmd args
      |  _STDBUF_O=L
      |  LD_PRELOAD=[existing:]/usr/libexec/coreutils/libstdbuf.so
      v
  exec cmd  --> ld.so loads libstdbuf.so --> setvbuf(stdout, ..., line mode)
                                           --> cmd main() runs with the new mode
```

Because the mechanism is the dynamic loader, it has limits (see LIMITATIONS): it does **not** help programs that do not use C stdio (Zig, Go, Rust programs and util-core's own commands manage their buffers themselves), statically linked programs, setuid programs (the loader ignores LD_PRELOAD for them), programs that set their own buffering (`tee`, which flushes explicitly), or programs that use `read`/`write` directly (`cat`, `dd`).

# OPTIONS

At least one of **-i**, **-o**, **-e** is required.

-i MODE, --input=MODE
: Buffering of standard input. MODE `L` is rejected ("line buffering stdin is meaningless").

-o MODE, --output=MODE
: Buffering of standard output. The most common use.

-e MODE, --error=MODE
: Buffering of standard error (normally unbuffered already).

MODE is one of:

| MODE | Effect |
|---|---|
| `L` | line buffered: flushed at each newline. Invalid with **-i**. |
| `0` | unbuffered: every write goes straight through. |
| N | fully buffered with a buffer of N bytes. N is a decimal integer, optionally followed by a unit: `KB`=1000, `K`/`KiB`=1024, `MB`=10^6, `M`/`MiB`=2^20, and so on for `G T P E Z Y R Q`. |

N must be a plain non-negative decimal number: `0x10`, `-1`, `X` and an empty value are "invalid mode"; a value too large for 64 bits is "invalid mode ...: Value too large for defined data type". The result for each option is stored as a decimal byte count (`4K` becomes 4096; `10KB` becomes 10000; `1KiB` becomes 1024). Giving an option more than once: the last wins. Options can be attached (`-oL`) or separate (`-o L`), and long forms are `--output=L` or `--output L`. Option parsing stops at COMMAND, so its own options are left alone.

--help
: Print usage to standard output and exit 0.

--version
: Print version and exit 0.

# OPERANDS

COMMAND [ARG]...
: Required; found through PATH. Must be a program, not a shell function or built-in.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 125 | stdbuf itself failed: invalid option or mode, missing operand, no mode option given, `libstdbuf.so` not found. |
| 126 | COMMAND found but cannot be run. |
| 127 | COMMAND not found. |
| other | The exit status of COMMAND (stdbuf has been replaced by it). |

# ENVIRONMENT

_STDBUF_I, _STDBUF_O, _STDBUF_E
: Set for COMMAND by stdbuf (values `L` or a byte count). They are inherited by COMMAND's children, so the same buffering applies to every dynamically linked stdio program started below COMMAND.

LD_PRELOAD
: If already set, `:` and the path of libstdbuf.so are appended, otherwise it is set to the library path.

# EXAMPLES

Make a filter in a pipeline emit each line as it is produced. Without stdbuf, both lines arrive together after one second; with it, they arrive a second apart (times in seconds):

    $ (echo a; sleep 1; echo b) | tr a-z A-Z | while read l; do echo "$(date +%s.%N | cut -c8-13) $l"; done
    917.85 A
    917.86 B
    $ (echo a; sleep 1; echo b) | stdbuf -oL tr a-z A-Z | while read l; do echo "$(date +%s.%N | cut -c8-13) $l"; done
    917.87 A
    918.87 B

Follow a log through a filter chain:

    tail -f access.log | stdbuf -oL grep ' 404 ' | stdbuf -oL cut -d' ' -f1

Larger buffers for throughput, and see what stdbuf sets (with printenv from this package):

    $ stdbuf -i0 -o4K -e1M printenv _STDBUF_I _STDBUF_O _STDBUF_E
    0
    4096
    1048576
    $ stdbuf -oL printenv _STDBUF_O LD_PRELOAD
    L
    /usr/libexec/coreutils/libstdbuf.so

Unbuffered output of a script that prints progress:

    stdbuf -o0 -e0 ./slow-job > progress.log

# DIAGNOSTICS

stdbuf: you must specify a buffering mode option
: Neither **-i**, **-o** nor **-e** was given (`stdbuf cmd`). Status 125.

stdbuf: missing operand
: No COMMAND. Status 125.

stdbuf: line buffering stdin is meaningless
: `-iL`. Use `-i0` or a size. Status 125.

stdbuf: invalid mode '0x10'
: MODE is not `L`, `0` or a decimal size with an optional unit. With "Value too large for defined data type" after it, the number does not fit. Status 125.

stdbuf: failed to find libstdbuf.so
: None of the four locations has the library. Install GNU coreutils (its package includes `libstdbuf.so`, sometimes as a separate package such as `coreutils-stdbuf`) and retry. Status 125.

stdbuf: failed to run command 'nonexist': No such file or directory
: COMMAND is not in PATH. Status 127. A file that exists but is not executable gives `Permission denied`, status 126.

stdbuf: invalid option -- 'x'
: Only -i, -o, -e, --help and --version exist. Status 125.

# TROUBLESHOOTING

"stdbuf had no effect."
: The target program probably is not a dynamically linked C stdio program. Check `ldd $(command -v prog)` for libc, and recall that it will not work for static binaries, for programs written in Go/Rust/Zig/Java, or for `cat`, `dd`, `tee`, `sort` which do their own buffering. For Python use `python -u`; for awk use `fflush()` or `-W interactive`; for GNU grep use `--line-buffered`; for sed `-u`.

"It only works for the first command in a pipeline."
: The preload applies to COMMAND and to dynamically linked children it starts, not to other stages. Put stdbuf in front of each stage that buffers.

"Each stage must flush."
: The last stage buffers when its output goes to a file or pipe. Add `stdbuf -oL` to it as well.

"stdbuf -oL is rejected on my own program."
: Check that options come before COMMAND; everything after COMMAND is passed to it.

# SECURITY CONSIDERATIONS

The command is started with a modified `LD_PRELOAD`. Only run commands you would run anyway. The loader ignores LD_PRELOAD for setuid and setgid programs, so stdbuf is not a way to change those.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/stdbuf --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "stdbuf invocation" (`info '(coreutils) stdbuf invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/stdbuf-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), stdbuf, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/stdbuf.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_stdbuf.sh`).

See docs/compatibility/stdbuf.md for details.

# LIMITATIONS

- We do not ship libstdbuf.so: the one installed by GNU coreutils (/usr/libexec/coreutils/libstdbuf.so) is used and stdbuf fails with "failed to find libstdbuf.so" if absent.
- Like GNU, statically linked programs and programs that do not use C stdio are unaffected.
- An explicit buffering call in COMMAND overrides stdbuf, as the help text says for `tee`; setuid programs ignore LD_PRELOAD.
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

env(1), nohup(1), timeout(1), setvbuf(3), ld.so(8), docs/compatibility/stdbuf.md

# VERSION

This manual describes util-core 0.7.0.
