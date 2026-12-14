# NAME

hostid - print the numeric identifier of the current host in hexadecimal

# SYNOPSIS

    hostid
    hostid --help
    hostid --version

# DESCRIPTION

**hostid** prints a 32-bit host identifier as eight lowercase hexadecimal digits, for example `007f0101`. The number is a legacy "machine ID" that some licence managers and old network software used to tell machines apart. It is not a UUID, not a hardware serial number, and not unique: on most systems it is derived from the host's IPv4 address, so many hosts share one.

util-core determines the value without calling libc `gethostid()`, using the same two sources, in order:

```text
 /etc/hostid exists and has >= 4 bytes?
   |-- yes --> first 4 bytes, read as a little-endian 32-bit number
   `-- no  --> look up the kernel's nodename (uname) in /etc/hosts
                |-- found with a dotted IPv4 address a.b.c.d
                |      --> value = the address, 16-bit halves swapped
                `-- not found / not IPv4 / file unreadable --> 00000000
```

The `/etc/hosts` rule reproduces glibc: the address is stored in memory order (so 1.2.3.4 is 0x04030201 as a little-endian integer) and the two halves are exchanged, giving 02010403. A fixed identifier can be set by writing four bytes into /etc/hostid (some systems ship a `zgenhostid` tool for it).

# OPTIONS

--help
: Print usage and exit 0.

--version
: Print version and exit 0.

--
: Accepted, ignored.

Unique prefixes are accepted (`--he`). The first **--help** or **--version** encountered wins. There are no other options; **hostid** cannot set the identifier.

# OPERANDS

None. An operand is rejected as "extra operand".

# OUTPUT

One line on standard output: exactly eight lowercase hex digits, zero padded, then a newline. Standard input is not read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Identifier printed (a result of `00000000` is still success), or help/version printed. |
| 1 | Invalid option, extra operand or write failure. |

# ENVIRONMENT

No environment variable is consulted.

# FILES

/etc/hostid
: Optional. If at least 4 bytes can be read, they are the identifier (always interpreted as a little-endian number, whatever the host byte order).

/etc/hosts
: Fallback. Lines are split on spaces and tabs after removing `#` comments; the first line whose host names include the `uname` nodename and whose address is four decimal octets decides the value. IPv6 addresses and non-numeric first fields are skipped.

# EXAMPLES

    $ hostid
    007f0101

Here /etc/hostid does not exist and /etc/hosts maps this machine's nodename to 127.0.1.1, so 127.0.1.1 gives 0x007f0101.

Compare with a hosts entry (run in a sandbox with a different /etc/hosts containing `1.2.3.4 beavercreek`):

    $ hostid
    02010403

Use the value as a short machine tag:

    echo "backup-$(hostid)-$(date +%F)"

# DIAGNOSTICS

hostid: extra operand 'x'
: An operand was given; remove it. Status 1.

hostid: invalid option -- 'x' / unrecognized option '--x'
: Only **--help** and **--version** exist. Status 1.

There is no diagnostic for a missing /etc/hostid or an unmatched hostname; the answer is `00000000`.

# TROUBLESHOOTING

"hostid prints 00000000."
: Neither source gave a result. Check `ls -l /etc/hostid`, and that `grep "$(uname -n)" /etc/hosts` shows an IPv4 entry. Create a persistent value by writing four bytes to /etc/hostid as root (or with `zgenhostid` where installed).

"hostid is 007f0101 on every machine."
: 127.0.1.1 (Debian/Ubuntu's default hosts entry) maps to that value. The number is not unique; do not use it as a security or licensing identity.

"hostid changes when the machine's IP address changes."
: It follows the /etc/hosts entry. Create /etc/hostid to freeze it.

# DIFFERENCES FROM GNU

GNU hostid calls `gethostid()` in libc, which follows the same rules. This implementation reads the files directly and has no NSS or `sethostid` interaction.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/hostid --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "hostid invocation" (`info '(coreutils) hostid invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/hostid-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_hostid.sh`).

See docs/compatibility/hostid.md for details.

# LIMITATIONS

- Host names are resolved through /etc/hosts only, not DNS.

# SEE ALSO

arch(1), uname(1), whoami(1), docs/compatibility/hostid.md

# VERSION

This manual describes util-core 0.6.3.
