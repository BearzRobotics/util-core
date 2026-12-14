# NAME

arch - print the machine hardware name (same as uname -m)

# SYNOPSIS

    arch
    arch --help
    arch --version

# DESCRIPTION

**arch** prints the machine hardware name reported by the kernel, for example `x86_64`, `aarch64`, `riscv64` or `i686`. It is the value of the `machine` field returned by the `uname(2)` system call, the same text `uname -m` shows. Scripts use it to choose between architecture-specific downloads, builds and packages (CPU type, ISA, platform, processor architecture).

The name is what the running kernel and process personality report, not necessarily the hardware: a 32-bit userland running on a 64-bit kernel may report `x86_64`, and `setarch i386` changes the answer for child processes. Names are not normalised; Debian calls the same CPU `amd64` and Go calls it `amd64`, but arch prints `x86_64`.

# OPTIONS

--help
: Print usage to standard output and exit 0.

--version
: Print version information to standard output and exit 0.

--
: Accepted and ignored.

Unique prefixes of the long options are accepted (`--ver`, `--he`), as with getopt_long. Options are examined in order and the first of **--help** or **--version** found wins; it is acted on before later arguments are checked, so `arch --version foo` prints the version and succeeds. Any other option is an error.

# OPERANDS

None. Any operand is rejected with "extra operand".

# OUTPUT

Standard output receives the machine name followed by a newline. Nothing is written to standard input. There is no option to print anything else (GNU arch has none either).

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Name printed (or **--help** / **--version** printed). |
| 1 | Invalid option, extra operand, or standard output could not be written. |

# ENVIRONMENT

Locale variables are ignored. No other variable is consulted.

# EXAMPLES

    $ arch
    x86_64

Choose a download in a shell script:

    case $(arch) in
        x86_64)         suffix=linux-amd64 ;;
        aarch64|arm64)  suffix=linux-arm64 ;;
        *) echo "unsupported architecture: $(arch)" >&2; exit 1 ;;
    esac

# DIAGNOSTICS

arch: extra operand 'foo'
: Operands are not accepted. Remove `foo`. Status 1.

arch: invalid option -- 'x'
: Short options do not exist. Status 1.

arch: unrecognized option '--bogus'
: Only **--help** and **--version** exist. Status 1.

Each is followed by "Try 'arch --help' for more information."

# TROUBLESHOOTING

"arch reports x86_64 but my package manager says amd64."
: Naming differs between kernels, distributions and toolchains. Map the names yourself as in the example above.

"arch reports i686 on a 64-bit machine."
: The process runs under a 32-bit personality (for example inside `linux32` or `setarch i686`). Check `setarch --list` or run without the wrapper.

# DIFFERENCES FROM GNU

Behaviour matches GNU arch for the supported options. The error text for unknown options follows the getopt_long style used throughout util-core.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/arch --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "arch invocation" (`info '(coreutils) arch invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/arch-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_arch.sh`).

See docs/compatibility/arch.md for details.

# LIMITATIONS

- None known.

# SEE ALSO

nproc(1), hostid(1), whoami(1), docs/compatibility/arch.md

# VERSION

This manual describes util-core 0.6.3.
