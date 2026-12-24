# NAME

date - print or set the system date and time

# SYNOPSIS

    date [OPTION]... [+FORMAT]
    date [-u | --utc | --universal] [MMDDhhmm[[CC]YY][.ss]]
    date -s STRING | --set=STRING
    date --help
    date --version

# DESCRIPTION

**date** has two jobs: to print a point in time in a format you choose, and to set the system clock. With no arguments it prints the current local date and time. With **-d** it prints some other time that you describe in words or numbers (`tomorrow`, `2024-02-29 13:45`, `@1700000000`, `next friday`, `3 weeks ago`), which makes it the standard tool for date arithmetic and for converting between time zones and between epoch seconds ("Unix time", "timestamp") and calendar dates. **+FORMAT** selects the layout (for example `+%Y-%m-%d`), and **-I**, **-R**, and **--rfc-3339** choose well-known standard layouts (ISO 8601, RFC 5322 e-mail dates, RFC 3339).

Setting the clock (**-s**, or the positional `MMDDhhmm` form) requires privilege (the capability CAP_SYS_TIME, normally root). It changes the realtime clock of the running system through `clock_settime`; it does not touch the hardware clock (use hwclock(8)) and does not talk to NTP servers.

```text
 time source:  -d STRING | -f FILE | -r FILE | --resolution | MMDDhhmm (sets)
               | nothing = now
                         |
                         v
                      instant
                         |
 zone: -u = UTC; else TZ; else /etc/localtime
                         |
                         v
                   broken-down local time
                         |
 layout: +FORMAT | -I | -R | --rfc-3339 | locale default | --json
                         |
                         v
                      stdout
```

# OPTIONS

## Choosing the time to show

-d STRING, --date=STRING
: Show the time described by STRING instead of the current time. Accepts the GNU "date input formats": calendar dates (`2024-02-29`, `29 Feb 2024`, `02/29/2024` month first, `Feb 29`), times (`13:45`, `1:45pm`, `13:45:10.5`, `noon`, `midnight`), numeric zones (`+0100`, `-05:00`) and zone names/abbreviations (`UTC`, `EST`, `PST`, `Z`), `@SECONDS` (epoch, fractions and negative values allowed), relative items (`+1 day`, `2 hours ago`, `next month`, `last friday`, `yesterday`, `tomorrow`, `now`), and ordinals (`first monday`). A leading `TZ="Zone/Name"` makes the rest be read in that zone (`TZ="America/New_York" 2024-07-04 09:00`). Relative months and years are calendar-based: `2024-01-31 +1 month` is `2024-03-02` (February 31 normalised). Quirks follow GNU: `12:00 -90 minutes` reads `-90` as a zone offset and fails; write `90 minutes ago`. A string with several words must be quoted as one argument. An empty string means midnight today.

-f DATEFILE, --file=DATEFILE
: Like **-d** for every line of DATEFILE (`-f -` reads standard input). One output line per input line; a line that is not a valid date prints `date: invalid date 'LINE'` on standard error, processing continues, and the final status is 1. Output printed before an error is flushed first so the streams stay in order.

-r FILE, --reference=FILE
: Show the last modification time of FILE (with nanoseconds). If FILE cannot be examined: `date: FILE: No such file or directory`, status 1.

--resolution
: Print the resolution of the clock, always `0.000000001` (1 ns). It is one of the date-selecting options and cannot be mixed with **-d**, **-f**, **-r**.

-u, --utc, --universal, --uct
: Use Coordinated Universal Time: for printing, ignore TZ and /etc/localtime; for setting, interpret the new time as UTC.

--debug
: Explain on standard error, as GNU date does, how each date string was read and resolved: one line for each item found (`date: parsed date part: ...`), the zone the string was read in, the values taken from the current time, each step of a relative item, the result (`date: final: ...`), and, before each date printed, the output format. For a string that is not a date the trace says where reading stopped (`unknown word`, `parsing failed`), which kind of part was given twice, or which fields had to move for the time to exist. Warnings mark readings that are easy to get wrong, such as a relative month from a day other than the 15th. The trace does not change the output or the exit status, and there is none for **-r**, **--resolution** or the `MMDDhhmm` operand. With `--json` the output format line is left out. The text is always English.

**-d**, **-f**, **-r** and **--resolution** are mutually exclusive: "the options to specify dates for printing are mutually exclusive". None of them can be combined with **-s**: "the options to print and set the time may not be used together".

## Choosing the layout

+FORMAT
: The only positional argument allowed together with a date option. Starts with `+`, then text and `%` conversions (see FORMAT). Output is followed by a newline.

-I[FMT], --iso-8601[=FMT]
: ISO 8601. FMT is `date` (default, `2024-03-10`), `hours` (`2024-03-10T12+00:00`), `minutes`, `seconds` (`2024-03-10T12:00:05+00:00`) or `ns` (`2024-03-10T12:00:05,123456789+00:00`, note the comma). FMT may be abbreviated to a unique prefix. The value must be attached: `-Iseconds`, not `-I seconds` (that would be an operand).

-R, --rfc-email, --rfc-822, --rfc-2822
: RFC 5322 e-mail date: `Sun, 10 Mar 2024 12:00:00 +0000`. Day and month names are always English, whatever the locale.

--rfc-3339=FMT
: RFC 3339. FMT is `date`, `seconds` (`2024-03-10 12:00:05+00:00`) or `ns` (`2024-03-10 12:00:05.500000000+00:00`). Note the space instead of `T`.

--json
: Print one JSON object per date (one line each, also with **-f**). Not in GNU date. Fields: `epoch` (integer seconds), `nsec`, `iso8601`, `year`, `month`, `day`, `hour`, `minute`, `second`, `weekday` (name), `weekday_number` (ISO, Monday = 1 .. Sunday = 7), `day_of_year` (1-based), `utc_offset` (seconds east of UTC), `zone` (abbreviation) and `dst` (boolean). **-d**, **-f**, **-r**, **-u** and TZ apply. Cannot be combined with a format (+FORMAT, **-I**, **-R**, **--rfc-3339**), **-s** or **--resolution**.

Only one layout option may be given: `date -I -R` fails with "multiple output formats specified" (also `-I +%F`).

## Setting the clock

-s STRING, --set=STRING
: Set the system clock to the time described by STRING (parsed like **-d**, relative to now) and then print the new time. Needs privilege; otherwise `date: cannot set date: Operation not permitted` is printed, the time is still shown, and the status is 1.

MMDDhhmm[[CC]YY][.ss]
: Positional form (POSIX): month, day, hour, minute, optional century/year, optional seconds, set as local time (UTC with **-u**). It is recognised only when no date option and no `+FORMAT` is present. Example: `date 031012002024.30` is 2024-03-10 12:00:30.

**Warning:** setting the clock can break cron jobs, certificates, Kerberos, log ordering, make timestamps, and file systems' time logic; a time that jumps backwards is particularly harmful. Prefer an NTP client (chrony, systemd-timesyncd). A syntactically valid but unintended STRING (for example the single letter `x`, which is a zone name) is accepted as a date and would set the clock when run as root.

--help
: Print usage and the full list of conversions to standard output; exit 0.

--version
: Print version; exit 0.

Short options can be bundled; the optional argument of **-I** must be attached. Long options accept unique prefixes (`--da=@5`). An invalid argument of **-I** or **--rfc-3339** prints the list of valid arguments.

# FORMAT

`+FORMAT` is printed with these conversions. Anything else is copied; an unknown conversion such as `%Q` is printed as is. A trailing lone `%` is printed as `%`.

| Conv. | Meaning | Conv. | Meaning |
|---|---|---|---|
| `%%` | literal percent | `%a` `%A` | abbreviated / full weekday name |
| `%b` `%h` | abbreviated month | `%B` | full month name |
| `%c` | locale date and time | `%C` | century (20) |
| `%d` | day of month 01..31 | `%D` | `%m/%d/%y` |
| `%e` | day, space padded | `%F` | `%Y-%m-%d` |
| `%g` `%G` | ISO-week year (2 digits / full) | `%H` | hour 00..23 |
| `%I` | hour 01..12 | `%j` | day of year 001..366 |
| `%k` | hour space padded 0..23 | `%l` | hour space padded 1..12 |
| `%m` | month 01..12 | `%M` | minute 00..59 |
| `%n` `%t` | newline, tab | `%N` | nanoseconds 000000000..999999999 |
| `%p` `%P` | AM/PM, am/pm | `%q` | quarter 1..4 |
| `%r` | 12-hour clock time | `%R` | `%H:%M` |
| `%s` | seconds since 1970-01-01 UTC | `%S` | second 00..60 |
| `%T` | `%H:%M:%S` | `%u` | weekday 1..7, Monday = 1 |
| `%U` | week of year, Sunday first | `%V` | ISO week number 01..53 |
| `%w` | weekday 0..6, Sunday = 0 | `%W` | week of year, Monday first |
| `%x` `%X` | locale date, locale time | `%y` `%Y` | 2-digit year, year |
| `%z` | `+hhmm` | `%:z` `%::z` `%:::z` | `+hh:mm`, `+hh:mm:ss`, shortest (`+05:30`, `-04`) |
| `%Z` | zone abbreviation (EDT) | | |

Flags after `%`: `-` no padding, `_` pad with spaces, `0` pad with zeros, `+` zero pad and put `+` before years with more than 4 digits, `^` upper case, `#` opposite case. An optional width follows (`%10Y`, `%3N` gives the first three digits of the nanoseconds, `%010N`). `E` and `O` modifiers are accepted but locale alternative eras and digits are not applied.

Names and the `%c %x %X %r %p` layouts follow LC_TIME (via LC_ALL, LC_TIME, LANG): in an en_US.UTF-8 locale the default output uses a 12-hour clock (`Thu Jan  1 12:00:00 AM UTC 1970`) while in the C locale it is `Thu Jan  1 00:00:00 UTC 1970`.

# OPERANDS

[+FORMAT]
: At most one operand. Without a date option, an operand not starting with `+` is a positional time to **set** (see above); if it cannot be parsed, `date: invalid date 'X'`. With a date option or **-s**, a non-`+` operand is rejected with "the argument 'X' lacks a leading '+'". More than one operand: "extra operand".

# INPUT

Standard input is not read unless **-f -** is used. DATEFILE lines are separated by newlines; a final line without a newline is processed. Files are read in 64 KiB blocks; there is no limit on the number of lines.

# OUTPUT

One line per date on standard output. The formatted text is built per date and written through an 8 KiB buffer; with **-f**, the buffer is flushed after each batch so that diagnostics on standard error stay in order with results. Nothing else is printed. Output is in the zone chosen by **-u** / TZ. Years beyond 9999 are printed with a leading plus sign by `%F` (`date -u -d @253402300800 +%F` gives `+10000-01-01`).

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid date or option, mutually exclusive options, unreadable reference or DATEFILE, failure to set the clock (even though the time is then printed), invalid line in **-f** (other lines are still printed), or write error. |

# ENVIRONMENT

TZ
: Zone for input and output. Unset: the system zone from /etc/localtime. Empty: the zone Universal (UTC). A name such as `Asia/Tokyo` is read from /usr/share/zoneinfo (TZif versions 1 to 4, including the POSIX rule footer), or a POSIX string such as `EST5EDT`. An unusable value keeps what can be read, as in glibc: `Bad/Zone` is UTC under the name `Bad`; with fewer than three letters the name is empty. **-u** overrides TZ. A `TZ="..."` prefix in a **-d** string overrides it for that string.

LC_ALL, LC_TIME, LANG
: Select month/day names, AM/PM and default layouts (in that order of precedence). `-R` always uses English names.

# FILES

/etc/localtime
: System zone, used when TZ is unset.

/usr/share/zoneinfo/
: Zone database used for `TZ=Region/City`.

# EXAMPLES

Current time, several layouts:

    $ date
    Mon Dec 14 11:00:00 AM UTC 2026
    $ date +%F
    2026-12-14
    $ date '+%Y-%m-%d %H:%M:%S'
    $ date -u +%Y%m%dT%H%M%SZ

Epoch conversions:

    $ date -d @1700000000 -u
    Tue Nov 14 10:13:20 PM UTC 2023
    $ date -d '2024-02-29 13:45:10' +%s
    1709214310
    $ date +%s%N                 # nanoseconds since the epoch

Relative dates (output depends on today):

    date -d 'tomorrow' +%F
    date -d 'last friday' +%F
    date -d '2024-01-31 +1 month' +%F        # 2024-03-02
    date -d '2024-06-15 12:00 90 minutes ago' '+%F %R'

Standard formats:

    $ date -d '2024-03-10 12:00:05' -Iseconds
    2024-03-10T12:00:05+00:00
    $ date -d '2024-03-10 12:00' -R
    Sun, 10 Mar 2024 12:00:00 +0000
    $ date -d '2024-03-10 12:00:05.5' --rfc-3339=ns
    2024-03-10 12:00:05.500000000+00:00

Time zones: show 9:00 on a given day in New York as UTC, or the local time in Tokyo:

    $ date -u -d 'TZ="America/New_York" 2024-07-04 09:00' '+%F %T %Z'
    2024-07-04 13:00:00 UTC
    $ TZ=Asia/Tokyo date -d @0 '+%F %T %Z'
    1970-01-01 09:00:00 JST

Padding and case flags:

    $ date -u -d @0 '+%-d|%_d|%^a|%#b|%10Y|%3N|%+4Y'
    1| 1|THU|JAN|0000001970|000|1970

ISO week date (year boundary):

    $ date -d 2024-12-30 +%G-W%V-%u
    2025-W01-1

A file's modification time, and a list of dates:

    date -r /etc/hostname '+%F %T'
    printf '2024-01-01\n@86400\n' | date -f - +%F

JSON for a script:

    $ date -d @0 -u --json
    {"epoch":0,"nsec":0,"iso8601":"1970-01-01T00:00:00+00:00","year":1970,"month":1,"day":1,"hour":0,"minute":0,"second":0,"weekday":"Thursday","weekday_number":4,"day_of_year":1,"utc_offset":0,"zone":"UTC","dst":false}

Setting the clock (privileged; changes the whole system):

    sudo date -s '2024-03-10 12:00:00'
    sudo date 031012002024.00

Days between two dates (arithmetic on epoch seconds):

    echo $(( ($(date -d 2025-01-01 +%s) - $(date -d 2024-01-01 +%s)) / 86400 ))

# DIAGNOSTICS

date: invalid date 'garbage'
: STRING is not a recognised date, or it names a time that does not exist (for example `Feb 30`, `31/12/2023` since months come first, or a wall-clock time skipped by a DST change such as `2024-03-10 02:30` in America/New_York). Use ISO order `YYYY-MM-DD`, quote the string, and check the zone. Status 1.

date: the argument 'x' lacks a leading '+';
: A word without `+` was given next to **-d**, **-s** etc. Quote date words as one argument to **-d**. Status 1.

date: extra operand 'y'
: More than one operand, usually an unquoted multi-word date string. Quote it.

date: the options to specify dates for printing are mutually exclusive
: Two of -d, -f, -r, --resolution. Status 1.

date: the options to print and set the time may not be used together
: **-s** with one of the above.

date: multiple output formats specified
: More than one of +FORMAT, -I, -R, --rfc-3339. Status 1.

date: invalid argument 'bad' for '--iso-8601'
: Followed by "Valid arguments are:" and the list. Same text for **--rfc-3339**.

date: --json cannot be combined with a format (+FORMAT, -I, -R, --rfc-3339), -s or --resolution
: Drop one.

date: nofile: No such file or directory
: **-r** or **-f** file missing or unreadable. Status 1.

date: cannot set date: Operation not permitted
: Not privileged. Run as root, or do not set. Status 1; the time that would have been set is still printed.

# TROUBLESHOOTING

"Wrong hour or zone abbreviation."
: Check `echo $TZ` and `ls -l /etc/localtime`; run with `TZ=UTC date` to compare. An unknown TZ name silently gives UTC, under the leading letters of the name.

"date -d '12:00 -2 hours' fails."
: `-2` is read as a zone. Write `2 hours ago` or `12:00 UTC -2 hours`.

"%s shows a different time than I expected."
: `%s` is UTC-based seconds; the zone only changes the broken-down fields.

"Month and day swapped."
: Slash dates are month/day/year; use ISO dates.

"Daylight saving time gap."
: A wall time inside the spring-forward gap does not exist and is reported as invalid; pick a valid time or specify the offset (`02:30 -0500`).

# COMPATIBILITY NOTES

Output and input parsing are checked against GNU date 9.7 in the C locale (4420 differential cases). `--json` is an extension.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/date --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "date invocation" (`info '(coreutils) date invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/date-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), date, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/date.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_date.sh`).

See docs/compatibility/date.md for details.

# LIMITATIONS

- The `--debug` trace differs from GNU's where GNU names a line of its own source (`error: parse-datetime.y:N`, for a relative count too large to apply; ours says `adding relative date resulted in an invalid date`), in where `parsing failed, stopped at` begins for some strings that are not dates, and in the ASCII quotes around the output format in UTF-8 locales.
- Leap seconds are not modelled.
- Date strings that still differ from GNU: a relative step that lands in the whole day a zone skipped (Pacific/Apia, `2011-12-31 12:00 yesterday`) gives the day after GNU's; enormous minute counts near a clock change can differ by the hour.
- A TZ rule string with a zone name over 12 characters is cut to 12; one with an unfinished `M` date (`ABC1DEF,M3`) has no daylight time here.

# SEE ALSO

strftime(3), hwclock(8), cal(1), touch(1), stat(1), timeout(1), sleep(1), docs/compatibility/date.md

# VERSION

This manual describes util-core 0.6.3.
