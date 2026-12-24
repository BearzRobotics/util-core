# date: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU date 9.7 in the C locale. Date: 2026-11-07

## Reference

GNU coreutils 9.7 (`/usr/bin/date --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "date invocation" (`info '(coreutils) date invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/date-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), date, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/date.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_date.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Library

Module `util_core.date` (`src/lib/date.zig`); the executable `src/commands/date.zig` is a thin wrapper that parses arguments and words the diagnostics (decision 0004).

## Supported options

- `-d, --date=STRING`: Display the time described by STRING (GNU date input formats, TZ="..." prefix, @EPOCH).
- `-f, --file=DATEFILE`: Like -d for every line.
- `-r, --reference=FILE`: Display FILE's modification time.
- `-u, --utc, --universal`: Use UTC.
- `--debug`: GNU's trace of the parsing, on standard error.
- `-I[FMT], --iso-8601, -R/--rfc-email, --rfc-3339=FMT`: Standard output formats.
- `--resolution`: Print the clock resolution (1 ns).
- `-s, --set=STRING / MMDDhhmm[[CC]YY][.ss]`: Set the clock (clock_settime; needs privilege).
- `+FORMAT`: strftime conversions with the GNU flags, widths, %N, %:z, %q.
- `--help, --version`: Print help or version and exit.
- `--json` (extension, not in GNU): one JSON object per date (one per line with `-f`) with `epoch`, `nsec`, `iso8601`, `year`, `month`, `day`, `hour`, `minute`, `second`, `weekday` (name), `weekday_number` (ISO: Monday 1, Sunday 7), `day_of_year` (1-based), `utc_offset` (seconds east of UTC), `zone` and `dst`. `-d`, `-f`, `-r` and `-u` and the TZ variable apply. Cannot be combined with a format (`+FORMAT`, `-I`, `-R`, `--rfc-3339`), `-s` or `--resolution`. Listed in `--help` as a non-GNU line. Rules: `docs/decisions/0003-json-output.md`.

## Supported behaviour

- The input formats of the manual's "Date input formats" (dates, times, zones, relative items, weekdays, ordinals, `ago`) are read as GNU reads them, including quirks (e.g. `12:34:56 +1 month` takes +1 as a zone offset) and mktime-based validation of nonexistent local times.
- Zones: TZ unset = /etc/localtime, empty = UTC, names from /usr/share/zoneinfo (TZif v1-4 plus the POSIX rule footer), or a POSIX TZ string.

## Extensions

Per decision 0005 every departure from GNU is listed here.

- `--json`: one JSON object per date. A long option GNU does not define, so it never changes the meaning of a GNU option; it is rejected (with a message) when combined with options that would define text layout or units, and is listed in `--help` as a non-GNU line. Off unless given; the default output is byte-for-byte GNU. Library callers get it through the `json` field of the options, default false. Covered by `test/test_date_json.sh` (which also checks the GNU path through `test/test_date.sh`). Rules: `docs/decisions/0003-json-output.md`.

## Known deviations and gaps

- The `--debug` trace (written from observation of the binary) matches GNU for every construct the tests cover. It differs where GNU names a line of its own source (`error: parse-datetime.y:N`, for a relative count too large to apply); in where `parsing failed, stopped at` begins, or what is listed before it, for some strings that are not dates (about 1 in 500 random ones); in the ASCII quotes around the output format in UTF-8 locales; and, for years of many digits far beyond 2^31 seconds, in daylight time, which this build applies to any year while GNU's stops.
- Leap seconds are not modelled.
- Date strings that still differ from GNU: a relative step that lands in the whole day a zone skipped (Pacific/Apia, `2011-12-31 12:00 yesterday`) gives the day after GNU's; enormous minute counts near a clock change can differ by the hour.
- A TZ rule string with a zone name over 12 characters is cut to 12; one with an unfinished `M` date (`ABC1DEF,M3`) has no daylight time here.

## Tests

`sh test/test_date.sh`: 4420 differential cases against GNU date 9.7 in the C locale. Includes 1200 seeded random date strings in two zones and DST-boundary cases in three zones.

`sh test/test_date_json.sh`: 502 checks of `--json` against GNU date, field by field, for eight instants in five zones (UTC, New York, Kolkata, Adelaide, London), the UTC offset in seconds, DST, nanoseconds, `-u`, `-f`, `-r` and the refused combinations.

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.

## Locale

- Names and formats follow `LC_TIME` (Linux); `-R` stays English. Eras and alternative digits (`%E`, `%O`) are not followed, and `%^` upper-cases non-ASCII letters.
