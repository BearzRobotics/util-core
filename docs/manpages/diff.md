# NAME

diff - compare files line by line

# SYNOPSIS

    diff [OPTION]... FILE1 FILE2
    diff [OPTION]... --from-file=FILE1 FILE...
    diff [OPTION]... --to-file=FILE2 FILE...
    diff --help | -v | --version

# DESCRIPTION

Compare FILE1 and FILE2 line by line and write the differences, by default in the traditional "normal" format. FILE may be `-` for standard input. If both operands are directories their entries are compared in name order; `-r` descends into subdirectories. If one operand is a directory, the file in it with the other operand's name is used.

The result is not always a minimal edit script: like GNU diff, lines that match nothing in the other file are set aside first, very large inputs use a cut-off, and runs of changes are moved to where they merge with their neighbours. The output agrees with GNU diff 3.12 hunk for hunk (see the compatibility record for the measured agreement).

# OPTIONS

Output style

--normal
: Normal format (the default): `3c3`, `<` for removed lines, `>` for added lines.

-c, -C NUM, --context[=NUM]
: Context format with NUM lines (default 3).

-u, -U NUM, --unified[=NUM]
: Unified format with NUM lines (default 3). A number alone (`-3`) sets the amount of context without choosing the format.

-e, --ed
: An ed script (hunks in reverse order). -f is the forward variant, -n the RCS format.

-y, --side-by-side
: Two columns. `-W NUM` sets the width (default 130), `--left-column` shows only the left column of common lines, `--suppress-common-lines` omits them, `--tabsize=NUM` sets tab stops.

-D NAME, --ifdef=NAME
: Merged output with `#ifdef NAME` around the differences. `--line-format`, `--old-line-format`, `--new-line-format`, `--unchanged-line-format` and the `--old-group-format`, `--new-group-format`, `--unchanged-group-format`, `--changed-group-format` options give full control of the output with `%<`, `%>`, `%=`, `%L`, `%l`, `%dn`-style numbers, `%(A=B?T:E)` and `%c'C'`.

-p, --show-c-function; -F RE, --show-function-line=RE
: Show the nearest preceding line that matches RE (default for -p: a line starting with a letter, `$` or `_`) after the hunk header.

--label LABEL
: Use LABEL instead of the file name and time in context and unified headers (twice for both files).

-t, --expand-tabs; -T, --initial-tab; --tabsize=NUM; --suppress-blank-empty
: Tab handling and blank-line suppression in the output.

-l, --paginate
: Pass each file's output through the page formatter, titled `diff OPTIONS FILE1 FILE2`, as GNU does with `pr -h`. The formatter is this project's own `pr` library, run in the same process; the page header carries the current time.

--color[=WHEN]; --palette=PALETTE
: Colour the output (`never`, `always`, `auto`). Default colours: added green, removed red, headers bold, hunk headers cyan; the palette uses the `ad`, `de`, `hd` and `ln` capabilities.

Comparison

-i, -E, -Z, -b, -w
: Ignore case, tab expansion, trailing white space, changes in the amount of white space, all white space.

-B, -I RE, --ignore-matching-lines=RE
: Ignore changes in which all lines are blank, or all match RE.

-a, --text; --strip-trailing-cr
: Treat files as text even if they contain NUL in their first 4096 bytes; strip a carriage return before each newline.

-d, --minimal; --speed-large-files; --horizon-lines=NUM
: Tuning of the comparison.

Reporting and directories

-q, --brief; -s, --report-identical-files
: Report only whether files differ; report when they are the same.

-r, --recursive; -N, --new-file; --unidirectional-new-file; --no-dereference
: Recurse into subdirectories; treat absent files as empty; treat absent first files as empty; compare symbolic links themselves.

-x PAT, --exclude=PAT; -X FILE, --exclude-from=FILE; -S FILE, --starting-file=FILE; --ignore-file-name-case; --no-ignore-file-name-case
: Select directory entries.

--from-file=FILE1, --to-file=FILE2
: Compare one file with every operand.

--json
: Print the comparison as JSON instead of text: for two files one object `{kind, old, new, equal, binary, hunks}` with the hunks as `{old_start, old_count, new_start, new_count, lines}` and each line as `{kind (context, removed or added), text, no_newline}`, with `-U` choosing the context; for directories an array of such objects plus `only_in`, `common_subdirectory`, `type_mismatch` and `symlinks_differ` entries. Refused with the style and layout options. Not in GNU diff.

--help, -v, --version
: Usage and version.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION REFERENCE

Every option as `diff --help` lists it, with its long names. Descriptions follow the built-in help.

--normal
: output a normal diff (the default)

-q, --brief
: report only when files differ

-s, --report-identical-files
: report when two files are the same

-c, -C NUM, --context[=NUM]
: output NUM (default 3) lines of copied context

-u, -U NUM, --unified[=NUM]
: output NUM (default 3) lines of unified context

-e, --ed
: output an ed script

-n, --rcs
: output an RCS format diff

-y, --side-by-side
: output in two columns

-W, --width=NUM
: output at most NUM (default 130) print columns

--left-column
: output only the left column of common lines

--suppress-common-lines
: do not output common lines

-p, --show-c-function
: show which C function each change is in

-F, --show-function-line=RE
: show the most recent line matching RE

--label LABEL
: use LABEL instead of file name and timestamp (can be repeated)

-t, --expand-tabs
: expand tabs to spaces in output

-T, --initial-tab
: make tabs line up by prepending a tab

--tabsize=NUM
: tab stops every NUM (default 8) print columns

--suppress-blank-empty
: suppress space or tab before empty output lines

-l, --paginate
: pass output through 'pr' to paginate it

-r, --recursive
: recursively compare any subdirectories found

--no-dereference
: don't follow symbolic links

-N, --new-file
: treat absent files as empty

--unidirectional-new-file
: treat absent first files as empty

--ignore-file-name-case
: ignore case when comparing file names

--no-ignore-file-name-case
: consider case when comparing file names

-x, --exclude=PAT
: exclude files that match PAT

-X, --exclude-from=FILE
: exclude files that match any pattern in FILE

-S, --starting-file=FILE
: start with FILE when comparing directories

--from-file=FILE1
: compare FILE1 to all operands; FILE1 can be a directory

--to-file=FILE2
: compare all operands to FILE2; FILE2 can be a directory

-i, --ignore-case
: ignore case differences in file contents

-E, --ignore-tab-expansion
: ignore changes due to tab expansion

-Z, --ignore-trailing-space
: ignore white space at line end

-b, --ignore-space-change
: ignore changes in the amount of white space

-w, --ignore-all-space
: ignore all white space

-B, --ignore-blank-lines
: ignore changes where lines are all blank

-I, --ignore-matching-lines=RE
: ignore changes where all lines match RE

-a, --text
: treat all files as text

--strip-trailing-cr
: strip trailing carriage return on input

-D, --ifdef=NAME
: output merged file with '#ifdef NAME' diffs

--GTYPE-group-format=GFMT
: format GTYPE input groups with GFMT

--line-format=LFMT
: format all input lines with LFMT

--LTYPE-line-format=LFMT
: format LTYPE input lines with LFMT LETTERs are as follows for new group, lower case for old group: F  first line number L  last line number N  number of lines = L-F+1 E  F-1 M  L+1

-d, --minimal
: try hard to find a smaller set of changes

--horizon-lines=NUM
: keep NUM lines of the common prefix and suffix

--speed-large-files
: assume large files and many scattered small changes

--color[=WHEN]
: color output; WHEN is 'never', 'always', or 'auto'; plain --color means --color='auto'

--palette=PALETTE
: the colors to use when --color is active; PALETTE is a colon-separated list of terminfo capabilities

--json
: print the comparison as JSON (not in GNU)

--help
: display this help and exit

-v, --version
: output version information and exit

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | No differences (or only ignored ones). |
| 1 | Differences found. |
| 2 | Trouble: unreadable file, invalid option, write error. |

# STANDARD STREAMS

The report goes to standard output; diagnostics go to standard error. For -e and -f a file that lacks a final newline is reported on standard error and given one, with status 2, as in GNU diff.

# DIFFERENCES FROM GNU

- `-l` pages the output with the built-in `pr`, not with a `pr` program found on the path.
- `--diff-program` does not exist; file name ordering is by bytes (C locale), not by the locale collation.
- Binary detection looks at the first 4096 bytes, as GNU does on the test system; files larger than 1 GiB are refused with a clear error rather than read.
- `--json` is an extension.

# SEE ALSO

cmp(1), diff3(1), sdiff(1), docs/compatibility/diff.md

# VERSION

This manual describes util-core 0.6.0.
