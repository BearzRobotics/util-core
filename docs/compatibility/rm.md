# rm: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU rm 9.7 in the C locale. Date: 2026-12-24

## Reference

GNU coreutils 9.7 (`/usr/bin/rm --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "rm invocation" (`info '(coreutils) rm invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/rm-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), rm, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/rm.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_rm.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Supported options

- `-f, --force`: Ignore nonexistent files and arguments, never prompt.
- `-i, -I, --interactive[=WHEN]`: Prompt before every removal (-i), once before removing more than three files or recursing (-I), or per WHEN (never, once, always).
- `-r, -R, --recursive`: Remove directories and their contents recursively.
- `-d, --dir`: Remove empty directories.
- `-v, --verbose`: Explain what is being done.
- `--one-file-system`: With -r, skip (and report) directories on a different device from the command-line argument; the parent is then kept and the exit status is 1.
- `--preserve-root[=all], --no-preserve-root`: Refuse to operate recursively on `/` (default). As in GNU, `/` is recognised by device and inode, so a bind mount of it, or a link to it with a trailing slash, is refused too, with or without /proc; if `/` cannot be examined nothing is removed. --no-preserve-root must be written in full. `=all` also skips a directory operand on another device than its parent.
- `--help, --version`: Print help or version and exit.

## Supported behaviour

- Prompts read answers from standard input and follow GNU's wording (`descend into [write-protected] directory`, `remove regular empty file`, `remove write-protected ...`, `attempt removal of inaccessible directory`), and are asked in the same cases as GNU 9.7: a differential matrix over directory modes, options and answers agrees.
- `---presume-input-tty` (hidden in GNU) is accepted.
- A directory whose contents could not all be removed (error, --one-file-system skip, or a declined `descend` or empty directory) is left in place without a further prompt; after a declined file the directory is still asked about and reports `Directory not empty`.
- Exit status 0 when everything requested was removed (or missing with -f), 1 otherwise.
- As GNU rm, a recursive removal works relative to the open directories: a directory is opened without following a symbolic link, checked to be the one that was examined, and its contents are examined and removed through that descriptor, so renaming things in the tree meanwhile cannot send rm outside it. Paths longer than PATH_MAX are removed. Unlike GNU, rm stops with `File name too long` below 10000 levels (4000 in a debug build) or 64 KiB of path. The same applies to the removal of the source by `mv` across file systems.

## Library

Library: module `util_core.rm` (`src/lib/rm.zig`); the executable only parses arguments and words the diagnostics.

## Extensions

None. Behaviour that is not GNU's is listed under "Known deviations and gaps".

## Known deviations and gaps

- File names in messages are quoted as in the C locale also in a UTF-8 locale.
- `rm --=x` says `unrecognized option`; GNU lists every option as ambiguous.

## Tests

`sh test/test_rm.sh`: about 270 differential cases using the file-tree comparison (run_tree) against GNU rm 9.7, covering plain/recursive/forced/verbose/interactive removal of files, symlinks, fifos, read-only entries and directories, prompt answer files, and `--one-file-system` over a tmpfs mounted in a user namespace (`unshare -rm`; skipped if unavailable).

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
