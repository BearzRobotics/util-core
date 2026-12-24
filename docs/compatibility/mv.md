# mv: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU mv 9.7 in the C locale. Date: 2026-11-07

## Reference

GNU coreutils 9.7 (`/usr/bin/mv --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "mv invocation" (`info '(coreutils) mv invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mv-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mv, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mv.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_mv.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Supported options

- `-b, --backup[=CONTROL], -S, --suffix`: Backups.
- `-f, -i, -n, -u, --update[=WHEN]`: Overwrite policy.
- `-t, -T, --strip-trailing-slashes, -v, --debug`: Destination handling and verbosity.
- `--no-copy`: Fail instead of copying across file systems.
- `--help, --version`: Print help or version and exit.

## Supported behaviour

- `rename(2)` is tried first (RENAME_NOREPLACE); when the destination exists or the move crosses file systems the shared copy engine of cp copies the tree with attributes preserved and removes the source (`removed 'x'` is shown with -v).

## Library

Library: module `util_core.mv` (`src/lib/mv.zig`) over the shared copy engine `src/copy.zig`; the executable only parses arguments and words usage errors. The engine reports GNU-worded diagnostics as text events (it knows the control flow that selects the message); the wrapper routes them.

## Extensions

None. Behaviour that is not GNU's is listed under "Known deviations and gaps".

## Known deviations and gaps

- `--exchange` needs Linux and a file system that supports it (renameat2).\n- A failed `--exchange` says why (`No such file or directory`, or `one is inside the other`); GNU 9.7 prints `Unknown error -1` or `Operation not supported`.
- Messages are English; quoting follows the locale's codeset (‘ ’ and printable non-ASCII names in a UTF-8 locale).
- The copy made when moving between file systems walks the source and the destination through open directories (see docs/compatibility/cp.md).
- POSIX ACLs travel with the mode (`-p`, `-a`, `--preserve=mode`, and mv between file systems): the source's access ACL and a directory's default ACL are copied, as in GNU. If the destination cannot store them the copy is reported (`preserving permissions for ...`) and, unlike GNU 9.7, which leaves the ACL mask as the owning group's permission, the group and other bits are narrowed so that nobody gains access. Extended attributes (`user.*`, and `security.*` and `trusted.*` where the caller may set them) are copied by `-a`, `--preserve=xattr` and `mv` between file systems, on files and directories; a file system without them, or an attribute the caller may not set outside `user.*`, is skipped without a word, and any other failure is reported (`preserving extended attributes for ...`). SELinux contexts are not copied separately (`--preserve=context` fails as on a kernel without SELinux; `-Z` and `--context` are accepted and ignored). ACLs and extended attributes are handled on Linux only.

- Between file systems, mv keeps the source when it cannot give the copy its mode, times, ACLs or extended attributes for a reason other than missing rights or support (an I/O error, say). GNU 9.7 prints the error and removes the source.

## Tests

`sh test/test_mv.sh`: about 430 cases, mostly differential, against GNU mv 9.7 (C locale), comparing the tree, checksums, link counts and which names are one file. Moves across file systems are tested between the temporary directory and `/dev/shm` (successful, partly failing and `--no-copy` moves; both sides are compared, with owners and the times set by the setup); they are skipped, and reported as skipped, when the two are one file system. Device nodes need privilege and are not tested.

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
