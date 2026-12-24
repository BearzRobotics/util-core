# 0008: Locales

Status: done, with collation left out. Date: 2026-12-07

## Part 1: characters (done)

`LC_ALL`, `LC_CTYPE` or `LANG` naming UTF-8 turns on character handling from
the Unicode tables in the binary. `grep`, `sed`, `find` and `tree` did this
already; `ls`, `stat`, `wc`, `expr` and `printf` do now. No other multibyte
encoding is supported.

## Part 2: what differs between languages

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

## Outcome

The maintainer took the recommendation. `src/localedata.zig` reads LC_TIME and
LC_NUMERIC from `$LOCPATH`, the locale archive or a locale directory, on Linux;
elsewhere, and for a locale that is not installed, the C forms apply.

- Names and date formats: `date`, `ls -l`, `find -ls` and `-printf %T`,
  `sort -M`.
- Digit grouping: the `'` flag of `printf`, `seq -f` and `numfmt` (and
  `--grouping`), and of a block size in `ls`, `du` and `df`.
- `sort -n`, `-h` and `-g` read the locale's decimal point and separator.

Not followed: collation (`sort`, `ls`, `join`, `comm` order by bytes); the
decimal comma anywhere but in `'` output and in `sort`; eras and alternative
digits (`%E`, `%O`); translated messages and the translated `ls` time layouts.
`%^` upper-cases non-ASCII letters, which GNU leaves alone. In `ls` columns a
separator of several bytes (as in fr_FR) is counted by bytes.

## Quoting follows the codeset (2026-12-24)

Messages stay English, but their quoting follows the locale's codeset, as
GNU's does: in a UTF-8 locale GNU's `quote()` puts ‘ and ’ around a string
(as do the `locale` and `clocale` quoting styles), and printable non-ASCII
characters of a name are written as they are. In the C locale the marks are
ASCII and other bytes are escaped. This needs no locale data. The programs
pass the locale down; a library caller keeps the C-locale form unless it sets
the `utf8` field of the options or quoting value it passes.
