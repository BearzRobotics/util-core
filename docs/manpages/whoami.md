# NAME

whoami - print the user name of the current effective user ID

# SYNOPSIS

    whoami
    whoami --help
    whoami --version

# DESCRIPTION

**whoami** prints the name of the account whose user ID is the process's effective user ID (EUID). It is equivalent to `id -un`. Use it to find out which user a script, `sudo`, `su`, `setuid` program or container is actually running as, or to check that you are `root`.

The EUID is looked up in /etc/passwd and, when it is not there, in the name service cache daemon (nscd). No NSS modules are loaded, so accounts that exist only in LDAP, NIS or SSSD are found only if nscd knows them. On Windows the name comes from the Windows API instead.

whoami(1) differs from logname(1): after `sudo whoami` the answer is `root`, while `logname` still reports the user who logged in. It also does not use the `USER` or `LOGNAME` variables, which can be set to anything.

# OPTIONS

--help
: Print usage and exit 0.

--version
: Print version and exit 0.

--
: Accepted and ignored.

Unique prefixes (`--ver`) work. No other options exist; in particular `-u`, `-n` and `--real` of id(1) are not available here.

# OPERANDS

None. An operand gives "extra operand".

# OUTPUT

The name and a newline on standard output; standard input is not read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Name printed. |
| 1 | The EUID has no name, invalid option, extra operand, or write failure. |

# ENVIRONMENT

USER, LOGNAME
: Not consulted.

# FILES

/etc/passwd
: Source of the name. nscd's socket is queried when the file has no entry.

# EXAMPLES

    $ whoami
    dakota

Refuse to run as root:

    if [ "$(whoami)" = root ]; then echo "do not run as root" >&2; exit 1; fi

Show the effect of a different effective user without needing privileges, using a user namespace:

    bwrap --ro-bind / / --unshare-user --uid 0 whoami      # prints root

# DIAGNOSTICS

whoami: cannot find name for user ID 4242
: The effective uid has no entry in /etc/passwd or nscd. Typical in containers started with `--user 4242` and in user namespaces (`bwrap --unshare-user --uid 4242 whoami`). Use `id -u` to get the number instead. Status 1.

whoami: extra operand 'a'
: Remove the operand. Status 1.

whoami: invalid option -- 'x'
: There are no short options. Status 1.

# TROUBLESHOOTING

"whoami says root but I did not use sudo."
: A setuid binary or `su` changed your effective uid. Compare `id -ru` (real) with `id -u`.

"whoami fails with 'cannot find name' for an LDAP user."
: No NSS support; start nscd or add the user to /etc/passwd locally.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/whoami --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "whoami invocation" (`info '(coreutils) whoami invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/whoami-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_whoami.sh`).

See docs/compatibility/whoami.md for details.

# LIMITATIONS

- /etc/passwd is consulted, then the name service cache daemon if one is running. Without one, users known only to LDAP or similar are not found.

# SEE ALSO

logname(1), id(1), users(1), docs/compatibility/whoami.md

# VERSION

This manual describes util-core 0.7.0.
