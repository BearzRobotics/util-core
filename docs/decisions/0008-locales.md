# 0008: Locales

Status: part 1 done; part 2 waits for the maintainer. Date: 2026-12-07

## Part 1: characters (done)

`LC_ALL`, `LC_CTYPE` or `LANG` naming UTF-8 turns on character handling from
the Unicode tables in the binary. `grep`, `sed`, `find` and `tree` did this
already; `ls`, `stat`, `wc`, `expr` and `printf` do now. No other multibyte
encoding is supported.

## Part 2: what differs between languages (open)

Measured against GNU 9.7 in `en_US.UTF-8`:

| What | Commands | GNU | Here |
|------|----------|-----|------|
| collation | `sort`, `ls`, `join`, `comm` | `a A b B`, punctuation ignored at first | byte order |
| date formats | `date` (default output, `%c %x %X %r`), `ls -l` | `Wed Dec 31 07:00:00 PM EST 1969` | the C forms |
| digit grouping | `printf %'d`, `numfmt --grouping`, `ls`/`du` block sizes with `'` | `1,234,567` | none |

Names of days and months in other languages, and messages, differ as well.

The data is not in Unicode alone; it is what the system's C library was built
with. Choices:

1. Read glibc's compiled locales (`/usr/lib/locale/locale-archive`) ourselves.
   Same results as GNU on glibc systems and no C code; other systems stay as
   the C locale. Dates and grouping are plain tables of strings and small.
   Collation is a multi-level algorithm over a binary format that glibc does
   not document, and is much the larger piece.
2. Ship our own tables (CLDR). Works everywhere, makes every binary larger,
   and orders differently from GNU in places.
3. Leave it: byte order and C formats everywhere, as now.

Recommendation: choice 1 for dates and grouping; leave collation out until
something needs it. Byte order is predictable, and changing the default order
of `sort` and `ls` changes what existing scripts see.
