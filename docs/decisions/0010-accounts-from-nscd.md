# 0010: Accounts outside the files come from the cache daemon

Status: accepted. Date: 2026-12-08. The same decision as util-unix 0012.

## Context

Names were read from `/etc/passwd` and `/etc/group` and nowhere else. Loading
NSS modules needs a dynamically linked glibc, which the static programs give up.
nscd, nsncd and unscd answer account questions on `/var/run/nscd/socket`, doing
the NSS work themselves.

## Decision

The files are read first, as before; what they do not hold is asked of the
daemon on that socket, if there is one (`src/nscd.zig`, Linux). A daemon that
is absent, does not answer within five seconds, or sends something that does
not parse counts as knowing nothing.

## Consequences

- LDAP, SSSD and similar accounts need one of those daemons running to be seen.
- For a name that is in the files, the files answer, where glibc would follow
  `nsswitch.conf` and the daemon's cache.
