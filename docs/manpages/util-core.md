# NAME

util-core - multicall binary for the util-core command set (one executable, many commands)

# SYNOPSIS

    util-core COMMAND [ARGUMENT]...
    util-core --list
    util-core --help
    util-core --version
    COMMAND [ARGUMENT]...        (through a link or copy named after the command)

# DESCRIPTION

`util-core` contains every util-core command in one executable. It runs the command named by its first operand, or by the name it was invoked as: a link or copy named `ls` runs `ls`.

The commands behave exactly as the standalone executables built with `zig build -Dmode=standalone`; both are the same code behind the same library (`util_core`). Each command has its own page, for example `ls(1)`.

This is the BusyBox-style "multicall" layout: it saves disk space and makes installation one file, and the same binary can be linked under every command name. The dispatch rule is:

```text
 argv[0]: basename, ".exe" removed ("/" and backslash separate)
      |
      |-- is a command name (ls, wc, [, ...)? --> run it with argv[1..]
      |
      `-- otherwise (util-core itself):
            no argument or "--help" ... usage; --help: stdout, status 0;
                                        no argument: stderr, status 2
            "--list" .................. command names, one per line, status 0
            "--version" ............... version text, status 0
            first argument is a command name ... run it with the rest
            anything else ............. "unknown command", status 127
```

When run as a command name the program does **not** accept `--list`; all arguments belong to that command. When started as `util-core COMMAND ...` the first argument selects the command, and the command sees its own name (`wc`, not `util-core`) in diagnostics. The commands in the binary depend on the build (`-Dcommands=...`); `--list` shows exactly what this binary contains (in the default build 106 names, including `[`).

# OPTIONS

`--list`
: Print the names of the commands this binary contains, one per line, to standard output. Only recognised as the first argument of a binary invoked as `util-core`.

`--help`
: Print a short usage message to standard output and exit with status 0. (Called with no argument at all, the usage goes to standard error and the status is 2.)

`--version`
: Print the version, copyright, licence and build line (Zig version, target, optimisation mode) and exit 0. Commands have their own `--version`.

Everything after the command name is passed to the command unchanged, so options like `-l` or `--help` after `ls` are the command's options.

# EXIT STATUS

| Status | Meaning |
|---|---|
| the command's | The command's own exit status. |
| 127 | `COMMAND` is not one of the enabled commands (the shell's "command not found" status). |
| 2 | No command was given. Usage is written to standard error. |
| 0 | `--help`, `--version`, `--list`. |

Individual commands define their own statuses (see their pages): for example `timeout`, `nice`, `nohup`, `env` use 124 to 127 as documented there, `diff` and `grep` use 0, 1, 2.

# EXAMPLES

Run a command through the multicall binary:

    util-core wc -l file

Install links so the commands can be used by name:

    for c in $(util-core --list); do ln -s util-core "$c"; done

# OUTPUT

`--list`, `--help` and `--version` write to standard output. Diagnostics (`util-core: unknown command 'nonexist'`) go to standard error. Standard input is only used by the selected command.

# ENVIRONMENT

The multicall wrapper reads no environment variables itself. Each command reads its own (see the command pages): for example LC_ALL, TZ, NO_COLOR, PATH, POSIXLY_CORRECT.

# EXAMPLES (VERIFIED)

    $ util-core --list | wc -l
    106
    $ util-core wc -l /etc/hostname
    1 /etc/hostname
    $ util-core true; echo $?
    0
    $ util-core nonexist; echo $?
    util-core: unknown command 'nonexist'
    127
    $ util-core; echo $?          # usage on stderr
    2

A link named after a command works without the prefix (a copy works too):

    $ ln -s /path/to/util-core wc
    $ echo "a b c" | ./wc -w
    3
    $ ln -s /path/to/util-core '['     # the test command's alternate name
    $ ./'[' 1 -eq 1 ']'; echo $?
    0

# DIAGNOSTICS

util-core: unknown command 'NAME'
: The first argument is not in this binary. Run `util-core --list`. A command may be missing because the binary was built with `-Dcommands=...`, or the name is mistyped, or it is an option meant for the command (`util-core -x` is "unknown command '-x'"; the command name must come first). Status 127.

Usage: util-core <command> [arguments...]
: Printed with no arguments (status 2, stderr) or with **--help** (status 0, stdout).

# TROUBLESHOOTING

"A command fails with 'unknown command' after I created the link."
: The link name must match a command exactly (case-sensitive). Links to links work if the final name is the command; the basename of the path that was executed is what counts, not the target of the link.

"Which implementation is `ls` running?"
: `type -a ls` shows every `ls` in PATH. `util-core --version` or `ls --version` shows the util-core banner.

"Disk usage of the install."
: The multicall binary is a single file; individual standalone builds are one executable per command. Compare with `ls -l`.

# BUILDING

`zig build -Dmode=multicall` builds only this binary, `-Dmode=standalone` only the per-command executables, and `-Dmode=all` (the default) both. `-Dcommands=a,b,c` limits the commands included.

# SEE ALSO

The page of each command (ls(1), cp(1), grep(1), ...); util-core-library(3) for the Zig library; `docs/decisions/0004-library-first-architecture.md` for the library layout.

# VERSION

This manual describes util-core 0.7.0.
