# NAME

chroot - run a command with a different root directory

# SYNOPSIS

    chroot [OPTION] NEWROOT [COMMAND [ARG]...]
    chroot OPTION

# DESCRIPTION

**chroot** changes the process's root directory to NEWROOT with chroot(2) and then runs COMMAND (default: an interactive shell). Inside, the path `/` names NEWROOT, so the command can only see files below it by name; everything must exist there, including the program itself, its shared libraries (`ldd`), `/dev` nodes, `/proc` if needed, and name-service files such as `/etc/passwd`. It is used to build and repair systems (a rescue shell on a mounted disk), to run builds in a clean tree, and as a very light isolation aid.

**chroot is not a security boundary.** A process with root privileges inside a chroot can usually escape it, and open file descriptors, mounts and other namespaces are not affected. Use containers, namespaces or virtual machines for isolation.

The program needs the privilege to call chroot(2): root, or a process with CAP_SYS_CHROOT. As an ordinary user it fails with `chroot: cannot change root directory to 'DIR': Operation not permitted` (status 125). After the root change **chroot** goes to `/` in the new tree (unless **--skip-chdir**), optionally changes the user, group and supplementary groups, then replaces itself with COMMAND, so the exit status is the command's.

# CONVENTIONS

NEWROOT is a directory path, taken in the old root. COMMAND and ARGs are looked up in the **new** root's PATH (the environment is passed along unchanged). Options must come before NEWROOT; after it everything belongs to COMMAND. `--` ends options.

# OPTIONS

--userspec=USER[:GROUP]
: Run COMMAND as USER and GROUP, by name or numeric id. `USER:` means USER's login group; `:GROUP` or `USER` alone leave the other unchanged (the user's login group is used when only a user is given and the user is known). A `.` separator (`USER.GROUP`) is accepted if no user with that whole name exists but produces `chroot: warning: '.' should be ':'`. A leading `+` forces a numeric id. Names are looked up in `/etc/passwd` and `/etc/group` (and the name service cache daemon, if the new root has one), inside the new root first and then in the files outside it. Failures: `invalid user`, `invalid group`, `no group specified for unknown uid: N: No such file or directory`.

--groups=G1[,G2,...]
: Set the supplementary groups (names or numeric ids). An empty list drops all of them. Without this option a known user receives the groups the group database lists for them. An unknown name: `invalid group 'x': No such file or directory`; a list with no usable item: `invalid group list 'x'`.

--skip-chdir
: Do not change the working directory to `/` after the root change. Only allowed when NEWROOT is `/` itself (`option --skip-chdir only permitted if NEWROOT is old '/'`); otherwise the working directory would point outside the new root.

--help, --version
: Print help or version on standard output and exit 0 (these two return 125 only if writing fails).

# OPERANDS

NEWROOT
: Required. A missing NEWROOT: `chroot: missing operand` + `Try 'chroot --help' for more information.` (125).

COMMAND [ARG]...
: The program to run. Without COMMAND, `$SHELL -i` is run (the value of `SHELL` if set and non-empty, else `/bin/sh -i`), looked up inside NEWROOT.

# ORDER OF OPERATIONS

    parse options ---------------------------------> usage error: 125
          |
    (read user/group databases outside, if --userspec/--groups)
          |
    chroot(NEWROOT)  -- needs CAP_SYS_CHROOT -------> failure: 125
          |
    chdir("/")       -- unless --skip-chdir -------> failure: 125
          |
    resolve user/group inside + outside ------------> failure: 125
          |
    setgroups, setgid, setuid
          |
    exec COMMAND (found via PATH in the new root) --> 127 not found
                                                      126 cannot run
                                                      else: COMMAND's status

# INPUT, OUTPUT AND STREAMS

The command inherits standard input, output and error and all other open descriptors. Diagnostics from **chroot** itself go to standard error with the prefix `chroot: `. After a successful exec **chroot** no longer exists; its process is the command.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 125 | **chroot** itself failed: usage error, chroot(2) or chdir failure, user/group lookup or setuid failure. |
| 126 | COMMAND was found but could not be run (permission denied, bad executable format, text busy). |
| 127 | COMMAND could not be found in the new root (`chroot: failed to run command 'x': No such file or directory`). |
| other | The exit status of COMMAND. |

# ENVIRONMENT

SHELL
: Command used when no COMMAND is given (`$SHELL -i`, else `/bin/sh -i`).

PATH
: Used to find COMMAND in the new root. The rest of the environment is passed on unchanged; `HOME`, `USER` and similar are not adjusted for `--userspec`.

# FILES

`NEWROOT/etc/passwd` and `NEWROOT/etc/group`, then `/etc/passwd` and `/etc/group` outside, for names given to **--userspec** and **--groups**. The new root needs the command, its libraries and loader, and whatever else it opens.

# EXAMPLES

Rescue shell in a mounted system (bind-mount `/dev`, `/proc`, `/sys` first):

    mount --bind /dev  /mnt/sys/dev
    mount -t proc proc /mnt/sys/proc
    chroot /mnt/sys /bin/bash

Run one command as an unprivileged user inside a build tree:

    chroot --userspec=builder:builders /srv/build /usr/bin/make all

Specify supplementary groups explicitly:

    chroot --userspec=1000:1000 --groups=10,20 /srv/jail /bin/id

Interactive default shell:

    chroot /srv/jail

Diagnostics as an ordinary user (nothing is changed):

    $ chroot root /bin/true
    chroot: cannot change root directory to 'root': Operation not permitted
    $ echo $?
    125

# TROUBLESHOOTING

`chroot: cannot change root directory to 'DIR': Operation not permitted`
: Not privileged. Run as root, with `sudo`, or inside a user namespace (`unshare --map-root-user`), where the new root must still be usable.

`chroot: cannot change root directory to 'DIR': No such file or directory` (or `Not a directory`)
: NEWROOT does not exist or is not a directory.

`chroot: failed to run command '/bin/bash': No such file or directory` (status 127)
: The program or its dynamic loader or libraries are missing inside NEWROOT. Check with `ls NEWROOT/bin/bash`, and `ldd /bin/bash` for what to copy. For a static binary only the binary is needed.

`chroot: failed to run command 'x': Permission denied` (126)
: Not executable, or a `noexec` mount.

`chroot: option --skip-chdir only permitted if NEWROOT is old '/'`
: Drop **--skip-chdir** or use `/`.

`chroot: invalid user` / `invalid group` / `no group specified for unknown uid: N: ...`
: The name is not in the passwd/group files of the new root or outside it. Use numeric ids or add the entries to NEWROOT/etc.

`chroot: warning: '.' should be ':'`
: Write `USER:GROUP`.

`chroot: failed to set user-ID: Operation not permitted` / `failed to set group-ID` / `failed to set supplemental groups`
: Dropping privileges failed; check privilege and that the ids exist.

`chroot: missing operand`
: Give NEWROOT.

A shell inside the chroot has no prompt or commands: its `/bin`, `/lib` or `/dev` are empty. `ldd` the shell and bind-mount or copy the pieces.

# CAVEATS

Open file descriptors and the previous working directory survive the call and can point outside (use **--skip-chdir** only with `/`). A chroot does not hide processes (`/proc`), the network, or other mounts that you bind in. Names are resolved in the new root, so a `--userspec` name that exists only outside is looked up outside as a fallback. The privileged paths were compared with GNU only inside a user namespace, not as the machine's real root; on the documentation machine only the unprivileged error paths were run.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/chroot --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "chroot invocation" (`info '(coreutils) chroot invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/chroot-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), chroot, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/chroot.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_chroot.sh`).

See docs/compatibility/chroot.md for details.

# LIMITATIONS

- Names are looked up in `/etc/passwd` and `/etc/group` (and the name service cache daemon, if the new root has one), inside the new root first and then in the files outside it.
- Needs CAP_SYS_CHROOT. Running commands and changing ids were compared with GNU in a user namespace (`unshare --map-auto --map-root-user`), not as the machine's real root.
- GNU installs `chroot` in /usr/sbin; the test harness uses that directory as the oracle.
- `--help` omits the "GNU coreutils online help" footer.


# SEE ALSO

env(1), nohup(1), unshare(1), mount(8), chroot(2), pivot_root(8), mknod(1), docs/compatibility/chroot.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
