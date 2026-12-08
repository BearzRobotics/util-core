# chroot: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU chroot 9.7 in the C locale. Date: 2026-11-07

## Reference

GNU coreutils 9.7 (`/usr/bin/chroot --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "chroot invocation" (`info '(coreutils) chroot invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/chroot-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), chroot, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/chroot.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_chroot.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Supported options

- `--skip-chdir`: Do not change directory to / (only allowed when NEWROOT is /).
- `--userspec=USER[:GROUP]`, `--groups=G,...`: as GNU 9.7, including `USER:` (login group), `+N`, and `.` for `:` with a warning.
- `--help, --version`: Print help or version and exit.

## Supported behaviour

- chroot(2), then chdir("/"), then exec COMMAND (default `$SHELL -i`).

## Library

Module `util_core.chroot` (src/lib/chroot.zig); `src/commands/chroot.zig` is the argument parser and diagnostics wrapper (decision 0004); the process-wide actions (descriptor, signal, niceness, chroot, chdir changes and the exec) stay in the wrapper.

## Extensions

None. Output, diagnostics and exit status follow GNU (decision 0005).

## Known deviations and gaps

- Names are looked up in `/etc/passwd` and `/etc/group` (and the name service cache daemon, if the new root has one), inside the new root first and then in the files outside it.
- Needs CAP_SYS_CHROOT. Running commands and changing ids were compared with GNU in a user namespace (`unshare --map-auto --map-root-user`), not as the machine's real root.
- GNU installs `chroot` in /usr/sbin; the test harness uses that directory as the oracle.
- `--help` omits the "GNU coreutils online help" footer.

## Tests

`sh test/test_chroot.sh`: 12 differential cases against GNU chroot 9.7 in the C locale. 

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
