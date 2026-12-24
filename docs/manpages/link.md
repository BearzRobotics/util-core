# NAME

link - create a hard link by calling link(2)

# SYNOPSIS

    link FILE1 FILE2
    link --help | --version

# DESCRIPTION

**link** is the bare system-call interface to link(2): it makes FILE2 a second name (hard link) for the existing FILE1, with exactly two operands and no options. It does nothing else: no directory-target logic (`link a dir` does not create `dir/a`), no replacement of an existing FILE2, no backup, no verbose output. For those use ln(1), which is the everyday tool.

FILE1 is not followed if it is a symbolic link: the new name refers to the symbolic link itself, not to what it points to. Both names then share one inode (same data, mode, owner, timestamps) and the link count goes up by one. Hard links cannot cross file systems and cannot name directories.

# CONVENTIONS

Order is existing name first, new name second. **--** ends option processing. `-` is an ordinary file name.

# OPTIONS

--help
: Print usage on standard output and exit 0.

--version
: Print the version on standard output and exit 0.

No other options exist. Any other option beginning with a dash fails with `link: invalid option -- 'x'` or `link: unrecognized option '--foo'` and status 1; use `--` before a file name that starts with a dash.

# OPERANDS

FILE1
: Existing file (any type except directory). Relative paths are taken from the current directory.

FILE2
: New name. Its directory must exist and be writable. It must not exist.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The link was created. |
| 1 | Wrong number of operands, bad option, or link(2) failed. |

# ENVIRONMENT

None. Locale variables are ignored; messages are English.

# STANDARD STREAMS

Nothing is written to standard output on success. Diagnostics go to standard error, prefixed `link: `. Standard input is not read.

# EXAMPLES

    $ link a b          # b is now a second name for a
    $ ls -li a b        # same inode number, link count 2

Fail because the name is taken (nothing is overwritten):

    $ link a b
    link: cannot create link 'b' to 'a': File exists

Link a file whose name starts with a dash:

    link -- -x y

Link a symbolic link itself (not its target):

    ln -s a sl; link sl hsl      # hsl is a hard link to the symlink sl

# TROUBLESHOOTING

`link: missing operand` / `link: missing operand after 'a'` / `link: extra operand 'c'`
: Exactly two operands are required. Each is followed by `Try 'link --help' for more information.`

`link: cannot create link 'z' to 'nope': No such file or directory`
: FILE1 does not exist, or the directory part of FILE2 does not exist. Check both with `ls -ld`.

`link: cannot create link 'b' to 'a': File exists`
: FILE2 is taken. **link** never replaces. Remove it first, or use `ln -f`.

`link: cannot create link 'dd' to 'd': Operation not permitted`
: FILE1 is a directory; hard links to directories are not allowed.

`link: cannot create link 'd/y' to 'a': Permission denied`
: No write permission on the destination directory (`ls -ld d`; `chmod u+w d`).

`link: cannot create link 'x' to 'y': Invalid cross-device link`
: The two names are on different file systems. Use `ln -s` or `cp`.

`link: invalid option -- 'x'`
: **link** takes no options. Did you mean ln(1)?

# CAVEATS

Because there is no option for it, **link** cannot make symbolic links or replace anything; and unlike ln(1) it never treats FILE2 as a directory to link into.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/link --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "link invocation" (`info '(coreutils) link invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/link-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), link, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/link.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_link.sh`).

See docs/compatibility/link.md for details.

# LIMITATIONS

- Error wording comes from the Zig error set, so rare errno values may print their Zig name.


# SEE ALSO

ln(1), unlink(1), cp(1), link(2), docs/compatibility/link.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
