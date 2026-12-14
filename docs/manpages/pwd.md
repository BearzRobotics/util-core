# NAME

pwd - print the name of the current working directory

# SYNOPSIS

    pwd [-L | -P]
    pwd --help
    pwd --version

# DESCRIPTION

**pwd** prints the absolute path of the directory the process is currently in. The question is harder than it looks when symbolic links are involved. After `cd link` where `link` points to `real`, the shell remembers two answers: the logical one (`.../link`, the path you typed) and the physical one (`.../real`, what the kernel resolved). **pwd** can print either.

* **-P** (physical): ask the kernel for the real directory. No component of the result is a symlink. This is the default.
* **-L** (logical): use the value of the environment variable `PWD` (kept up to date by the shell on every `cd`) provided it is still a correct name for the current directory; otherwise silently fall back to the physical path.

```text
                  +-- -L and PWD set? --no--+
 start --> mode?--+                          +--> kernel path (physical)
                  |  yes                     |
                  v                          |
        PWD absolute, no "." / ".." parts,   |
        and resolves to the same directory?--no
                  |yes
                  v
            print $PWD (may contain symlinks)
```

Most shells have a built-in `pwd` that uses their own idea of the current directory; this program is used when you run it by path, from `env`, `xargs`, `find -exec`, `nohup`, `timeout`, or in a makefile's recipe shell without the built-in.

# OPTIONS

-L, --logical
: Use `$PWD` if valid, as described above. "Valid" means: the value is absolute (starts with `/`), contains no `.` or `..` component, and resolving it gives the same directory as the kernel's answer. A relative, stale, nonexistent, or wrong `PWD` is ignored without a message.

-P, --physical
: Print the kernel's path with all symbolic links resolved. This is the default.

--help
: Print usage to standard output and exit 0.

--version
: Print version information and exit 0.

--
: End of options. Everything after it counts as an operand.

Short options can be combined (`-LP`). If both **-L** and **-P** appear, the last one wins (`pwd -L -P` is physical). The environment variable POSIXLY_CORRECT, when set to any value, makes **-L** the default; an explicit **-P** still overrides it. Long options can be abbreviated if unambiguous (`--phys`).

# OPERANDS

None are used. Non-option arguments are ignored with the warning `pwd: ignoring non-option arguments` and the command still succeeds with status 0.

# OUTPUT

The path and a newline on standard output; nothing is read from standard input. The path is printed byte for byte, not quoted, so names containing newlines or control characters produce confusing output; use `printf '%q\n' "$(pwd)"` in bash when that matters. The warning for operands goes to standard error.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Path printed. |
| 1 | Invalid option, current directory cannot be determined (for example it was removed), or write failure. |

# ENVIRONMENT

PWD
: Consulted only with **-L** (or POSIXLY_CORRECT). Never modified.

POSIXLY_CORRECT
: If set (any value, even empty), the default mode is logical instead of physical.

# EXAMPLES

Physical vs logical, using a symlink:

    $ mkdir real; ln -s real link; cd link
    $ pwd -L
    /work/link
    $ pwd -P
    /work/real
    $ pwd
    /work/real                # default is physical for this program

Behave as POSIX shells do:

    $ POSIXLY_CORRECT=1 pwd
    /work/link

A stale or wrong PWD is ignored:

    $ PWD=/nonexistent pwd -L
    /work/real

Safe use in scripts, in case the path has spaces:

    here=$(pwd -P)
    cd "$here/subdir"

# DIAGNOSTICS

pwd: cannot get current directory: CurrentDirUnlinked
: The directory the process is in has been deleted (`rmdir` from another shell). Status 1. `cd` to a directory that exists, or `cd "$OLDPWD"`. The text after the colon is an internal error name rather than an operating system message; other possible names describe permission or path-length failures.

pwd: ignoring non-option arguments
: You passed words that are not options. They are discarded; the exit status stays 0. Remove them.

pwd: invalid option -- 'x'
: Only -L and -P exist. Status 1.

# TROUBLESHOOTING

"pwd prints a different path from my prompt."
: The prompt shows the logical path (the shell's `pwd` built-in uses -L). Run `pwd -L`, or the built-in with `builtin pwd`.

"pwd -L printed the physical path."
: `PWD` is not exported to the program, it is relative, contains `.` or `..`, or no longer matches the real directory. Check with `printenv PWD`.

"Very long paths."
: The result must fit in the system path limit (PATH_MAX, typically 4096 bytes); deeper directories fail.

# DIFFERENCES FROM GNU

The default is physical unless POSIXLY_CORRECT is set, like GNU. The text of the error for a deleted directory differs from GNU's ("cannot access parent directories").

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/pwd --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "pwd invocation" (`info '(coreutils) pwd invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/pwd-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), pwd, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/pwd.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_pwd.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/pwd.md for details.

# LIMITATIONS

- Default is -P as in the GNU manual; POSIX.1-2024 says the default is -L. With POSIXLY_CORRECT set we default to -L.
- Extra operands print `pwd: ignoring non-option arguments` and are otherwise ignored (as GNU).
- --help text is shorter than GNU's; error messages use ASCII quotes (GNU uses curly quotes in UTF-8 locales).
- $PWD validity is checked by comparing resolved paths, GNU compares device/inode; they differ only if two distinct directories resolve identically.
- Paths longer than PATH_MAX are not handled.

# SEE ALSO

realpath(1), readlink(1), cd(1), env(1), docs/compatibility/pwd.md

# VERSION

This manual describes util-core 0.6.3.
