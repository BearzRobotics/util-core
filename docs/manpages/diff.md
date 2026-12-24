# NAME

diff - compare files line by line (show differences, make patches, compare directories)

# SYNOPSIS

    diff [OPTION]... FILE1 FILE2
    diff [OPTION]... --from-file=FILE1 FILE...
    diff [OPTION]... --to-file=FILE2 FILE...
    diff --json-in [OPTION]...
    diff --help | -v | --version

# DESCRIPTION

diff compares FILE1 and FILE2 line by line and writes the differences, by default in the traditional "normal" format. It is the tool for seeing what changed between two versions of a text file or a directory tree, for producing a patch (`-u`, `-c`, `-e`) that patch(1) or ed(1) can apply, and for checking in a script whether two files are the same (`-q`, or the exit status). For binary files and for finding the first differing byte use cmp(1); for merging three versions use diff3(1); for a two-column view use sdiff(1) or `diff -y`.

FILE may be `-` for standard input (named twice, it is read once and compared with itself). If both operands are directories their entries are compared in name order; `-r` descends into subdirectories. If one operand is a directory, the file in it with the other operand's name is used, so `diff notes.txt backup/` compares `notes.txt` with `backup/notes.txt`.

The result is not always a minimal edit script: like GNU diff, lines that match nothing in the other file are set aside first, very large inputs use a cut-off, and runs of changes are moved to where they merge with their neighbours. `-d` asks for a smaller result. The output agrees with GNU diff 3.12 hunk for hunk (see the compatibility record for the measured agreement).

```text
  FILE1 --+                       +--> normal / -c / -u / -e / -n / -y / -D
          +--> read, normalise ---+     (one style; conflicting styles = error)
  FILE2 --+    (-i -b -w -B -I      +--> --json   (hunks as JSON)
               --strip-trailing-cr) +--> -q / -s  (one line only)
                     |
                     +--> match lines, group changes into hunks
                          (-U / -C set the lines of context)
```

# CONVENTIONS

Line numbers start at 1. `--` ends option processing, so `diff -- -a -b` compares files called `-a` and `-b`. A lone `-` is standard input. Default widths and tab stops are 130 columns and 8; context is 3 lines. Case, white space and file name ordering: file names in directories are ordered by bytes (C locale), not by locale collation.

# OPTIONS

Output style

--normal
: Normal format (the default): `3c3`, `<` for removed lines, `>` for added lines. A line number range such as `4d3` means "delete line 4 of FILE1, which would have been after line 3 of FILE2".

-c, -C NUM, --context[=NUM]
: Context format with NUM lines (default 3). Lines of FILE1 are marked `-` (deleted), `!` (changed), FILE2 `+` (added), `!` (changed).

-u, -U NUM, --unified[=NUM]
: Unified format with NUM lines (default 3), the usual patch format. A number alone (`-3`) sets the amount of context without choosing the format. The header is `--- FILE1<TAB>TIME` and `+++ FILE2<TAB>TIME`.

-e, --ed
: An ed script (hunks in reverse order so that line numbers stay valid). -f (`--forward-ed`) is the forward variant, -n the RCS format.

-y, --side-by-side
: Two columns, `|` for changed lines, `<` only in FILE1, `>` only in FILE2. `-W NUM` sets the width (default 130), `--left-column` shows only the left column of common lines, `--suppress-common-lines` omits them, `--tabsize=NUM` sets tab stops.

-D NAME, --ifdef=NAME
: Merged output with `#ifdef NAME` around the differences. `--line-format`, `--old-line-format`, `--new-line-format`, `--unchanged-line-format` and the `--old-group-format`, `--new-group-format`, `--unchanged-group-format`, `--changed-group-format` options give full control of the output with `%<`, `%>`, `%=`, `%L`, `%l`, `%dn`-style numbers, `%(A=B?T:E)` and `%c'C'`. Use `--line-format` for all lines, a `--LTYPE-line-format` for old, new or unchanged lines and a `--GTYPE-group-format` for whole groups.

-p, --show-c-function; -F RE, --show-function-line=RE
: Show the nearest preceding line that matches RE (default for -p: a line starting with a letter, `$` or `_`) after the hunk header. Nothing is shown when no earlier line matches.

--label LABEL
: Use LABEL instead of the file name and time in context and unified headers (twice for both files, a third use is an error: `too many file label options`).

-t, --expand-tabs; -T, --initial-tab; --tabsize=NUM; --suppress-blank-empty
: Tab handling and blank-line suppression in the output. -T puts a tab after the `+`, `-` or space prefix so that tab stops of the content line up.

-l, --paginate
: Pass each file's output through the page formatter, titled `diff OPTIONS FILE1 FILE2`, as GNU does with `pr -h`. The formatter is this project's own `pr` library, run in the same process; the page header carries the current time.

--color[=WHEN]; --palette=PALETTE
: Colour the output (`never`, `always`, `auto`; `yes`/`force`, `no`/`none`, `tty`/`if-tty` are synonyms). Plain `--color` means `auto`, which colours only when standard output is a terminal. Default colours: added green, removed red, headers bold, hunk headers cyan. PALETTE is in the `LS_COLORS` syntax and takes `ad` (added), `de` (deleted), `hd` (header), `ln` (hunk line numbers), `lc` and `rc` (what goes before and after a colour's parameters, default ESC `[` and `m`), `rs` (the parameters that end a colour, default `0`) and `ec` (accepted, unused). It is read only when the output is coloured; a bad palette is reported and the output is then not coloured. Not combinable with --json.

Comparison

-i, -E, -Z, -b, -w
: Ignore case, tab expansion, trailing white space, changes in the amount of white space, all white space. The lines are still printed as they are in the files.

-B, -I RE, --ignore-matching-lines=RE
: Ignore changes in which all lines are blank, or all match RE. A hunk that also contains a line that is not ignored is still shown whole.

-a, --text; --strip-trailing-cr
: Treat files as text even if they contain NUL in their first 4096 bytes; strip a carriage return before each newline (so CR LF and LF files compare equal).

-d, --minimal; --speed-large-files; --horizon-lines=NUM
: Tuning of the comparison.

Reporting and directories

-q, --brief; -s, --report-identical-files
: Report only whether files differ (`Files A and B differ`); report when they are the same (`Files A and B are identical`).

-r, --recursive; -N, --new-file; --unidirectional-new-file; --no-dereference
: Recurse into subdirectories; treat absent files as empty (so added or removed files show as full additions or deletions); treat absent first files as empty; compare symbolic links themselves.

-x PAT, --exclude=PAT; -X FILE, --exclude-from=FILE; -S FILE, --starting-file=FILE; --ignore-file-name-case; --no-ignore-file-name-case
: Select directory entries. PAT is a shell glob matched against entry names (repeatable); FILE lists one pattern per line; -S begins the directory comparison at the first name not before FILE.

--from-file=FILE1, --to-file=FILE2
: Compare one file with every operand (`--from-file`: FILE1 against each operand; `--to-file`: each operand against FILE2).

--json
: Print the comparison as JSON instead of text: for two files one object `{kind, old, new, equal, binary, hunks}` with the hunks as `{old_start, old_count, new_start, new_count, lines}` and each line as `{kind (context, removed or added), text, no_newline}`, with `-U` (or `-C`) choosing the context; for directories an array of such objects plus `only_in`, `common_subdirectory`, `type_mismatch` and `symlinks_differ` entries. Refused with the other style and layout options (`-y`, `-e`, `-n`, `-D`, tabs and colour options): `option --json is incompatible with an output style`. `-u` and `-c` are accepted and only choose the amount of context. Not in GNU diff.

--help, -v, --version
: Usage (standard output, status 0) and version. Note that `-v` is version, not verbose.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

- Only one output style may be chosen: `-c`, `-u`, `-e`, `-f`, `-n`, `-y`, `-D`, or the format options. Two different ones give `conflicting output style options` (status 2). `-U NUM` and `-C NUM` select the unified and context styles. A bare `-NUM` only sets the context size for -c or -u and, alone, leaves the normal format.
- Ignore options combine: `-b`, `-w`, `-Z`, `-E`, `-i`, `-B`, `-I` all apply together (`-w` makes `-b` redundant). They change what is compared, not what is printed.
- `--label` replaces the whole header text (name and time) for context and unified styles; use it twice, FILE1 first.
- `-c` or `-C NUM` together with `-u` or `-U NUM` is a conflict, but `-U 2 -u` and `-C 1 -3` are fine: a number only sets the context size.
- `-x`, `-X` and `-I` may be given several times and accumulate.

# OPERANDS

FILE1, FILE2
: Files or directories. Both must exist unless `-N` (or `--unidirectional-new-file` for the first). `-` is standard input (read once when named twice). If one is a directory and the other a file, the file name is looked up in the directory. If you name a directory and a file that is not in it, `diff: d1/f1: No such file or directory`.

With `--from-file=FILE1`, every operand is compared with FILE1; with `--to-file=FILE2` every operand is compared with FILE2; then one or more operands are accepted.

# INPUT

Files are read whole into memory; a file larger than 1 GiB is refused with an error. A file that contains a NUL byte within its first 4096 bytes is binary: the report is `Binary files A and B differ` (or `Files A and B differ` with -q and -r) instead of a diff, unless `-a` is used. A last line without a final newline is reported with `\ No newline at end of file` in the normal, context and unified styles. Line terminator is LF; with `--strip-trailing-cr` a CR before it is dropped. Standard input is read to the end before comparing.

# OUTPUT

Standard output

The report in the chosen style, or the JSON text. With directories, one block per difference: `Only in d1: name`, `Common subdirectories: d1/sub and d2/sub` (not with -r), `File X is a regular file while file Y is a directory`, `Binary files X and Y differ`, and with -r each differing file is preceded by the line `diff -r X Y` (the options you gave, then the names) as GNU does. In `diff` lines and `---`/`+++`/`***` headers a name with a blank, a double quote, a control character or (outside a UTF-8 locale) a non-ASCII byte is written as a C string; in other messages it is quoted as for a shell when needed; a `--label` is shown as given. Inside directories, two device files are equal when their device numbers are (else `Character special files 'X' (M, N) and 'Y' (M, N) differ`), and a FIFO or socket equals only itself (`File X is a fifo while file Y is a fifo`). With `--no-dereference` a symbolic link and a file of another kind differ.

Standard error

Diagnostics, prefixed `diff:`. Output is written in blocks; if writing fails, `diff: write error: REASON` and status 2.

Timestamps in -c and -u headers use the modification time. The normal format has none. The time zone is taken from TZ (default: the system zone); the unified header shows `YYYY-MM-DD HH:MM:SS.NNNNNNNNN +ZZZZ`, the context header `Sun Dec 13 23:24:46 2026`.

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

When several pairs are compared (directories, `--from-file`) the status is the highest of the pairs, so one unreadable file makes the run 2 even though others differ. In scripts test `$? -le 1` to tell "worked" from "failed".

# ENVIRONMENT

TZ
: Time zone for the times in context and unified headers. `TZ=UTC diff -u a b` prints UTC times, which makes patches reproducible.

LC_ALL, LANG
: Not consulted. Directory entries are ordered by bytes (C locale), not by locale collation.

# FILES

Only the files named. diff never modifies them. The ed script produced by `-e` can be applied with `ed FILE1 < script` (add `w` and `q` lines if needed).

# EXAMPLES

Basic use

    $ printf 'alpha\nbeta\ngamma\ndelta\nepsilon\n' > f1
    $ printf 'alpha\nBETA\ngamma\nepsilon\nzeta\n' > f2
    $ diff f1 f2
    2c2
    < beta
    ---
    > BETA
    4d3
    < delta
    5a5
    > zeta

`2c2` means line 2 of f1 changed into line 2 of f2; `4d3` means line 4 of f1 was deleted (f2 is at line 3 there); `5a5` means f2's line 5 was appended after f1's line 5.

Unified diff for a patch

    $ diff -u f1 f2 > change.patch
    $ patch f1 < change.patch        # applies it

The first lines are `--- f1<TAB>TIME`, `+++ f2<TAB>TIME`, `@@ -1,5 +1,5 @@`. Use `--label` for neutral names: `diff -u --label a/f1 --label b/f1 f1 f2`.

Ignoring white space and case

    diff -ib old.txt new.txt
    diff -wB old.c new.c            # ignore all spaces and blank-line changes

Side by side

    $ diff -y -W 40 --suppress-common-lines f1 f2
    beta		   |	BETA
    delta		   <
    		   >	zeta

Comparing directories

    diff -rq dir1 dir2               # which files differ, one line each
    diff -ru dir1 dir2 > tree.patch  # a recursive unified patch
    diff -ruN old new                # also include added or removed files in full
    diff -r -x .git -x '*.o' src src.orig

Only in-script yes or no

    if diff -q a b >/dev/null; then echo same; else echo "differ or error"; fi

Preprocessor merge

    $ diff -D FOO f1 f2
    alpha
    #ifndef FOO
    beta
    #else /* FOO */
    BETA
    #endif /* FOO */
    ...

Custom line format

    $ diff --old-line-format='-%L' --new-line-format='+%L' --unchanged-line-format=' %L' f1 f2

Names that start with a dash, standard input

    diff -- -a -b
    producer | diff - expected.txt

JSON

    diff --json f1 f2
    ls --json a b | diff --json-in

A file with Windows line endings

    diff --strip-trailing-cr unix.txt dos.txt

# DIAGNOSTICS

diff: nope: No such file or directory
: A file or directory does not exist. Status 2. With `-N` a missing operand is treated as empty instead.

diff: missing operand after 'f1'
: Only one operand. Followed by `diff: Try 'diff --help' for more information.` Status 2.

diff: extra operand 'c'
: More than two operands without --from-file / --to-file. Status 2.

diff: conflicting output style options
: Two styles were chosen (for example `-u -c`). Pick one. Status 2.

diff: option --json is incompatible with an output style
: `--json` with `-y`, `-e`, `-n`, `-D` and similar. Status 2.

diff: too many file label options
: `--label` used more than twice. Status 2.

diff: invalid context length 'x', diff: invalid tabsize 'x', diff: unrecognized option '--colour=sometimes'
: A bad value or option. Status 2.

diff: option requires an argument -- 'x'
: The option needs a value (`-x PAT`, `-W NUM`, ...). Status 2.

diff: write error: No space left on device
: Output to a full or broken destination. Status 2; output so far may be incomplete.

Binary files A and B differ
: Not an error, a normal report with status 1. Use `-a` to force a text diff, or cmp(1).

# SECURITY CONSIDERATIONS

diff reads the named files and, with `-r`, everything below the directories; symbolic links in directories are followed unless `--no-dereference` is given. Do not run `diff -r` over untrusted trees expecting the links to stay inside them. The output reproduces file content, including terminal control characters; view untrusted diffs with `cat -v` or a pager that escapes them. `--diff-program` does not exist in diff, so no other program is run (`-l` uses the built-in page formatter).

# RESOURCE USAGE

Both files are read into memory (up to 1 GiB each) and the comparison needs additional tables proportional to the number of distinct lines, so memory use is a small multiple of the input size. Time is typically near-linear for files with few changes and grows with the size of the differing region; `--speed-large-files` and the built-in cut-off trade minimality for speed. `-d` can be slow on large, heavily changed files.

# SIGNALS

No handlers; SIGINT and SIGTERM end the process. diff only writes to standard output, so there is no partial file to clean up, but a redirected output file may be truncated.

# COMPATIBILITY

Standards

POSIX.1-2024 diff; GNU diffutils 3.12 options and output formats are matched (see docs/compatibility/diff.md for the measured agreement).

Stability guarantees

Text formats and exit statuses are stable. `--json` and `--json-in` are util-core extensions.

# LIMITATIONS

See also DIFFERENCES FROM GNU. `--diff-program` is not provided. The merged formats beyond `-D` are driven only by the format options listed above.

# TROUBLESHOOTING

"Binary files differ" for a text file

A NUL byte is in the first 4096 bytes (UTF-16 text, for example). Use `-a`, or convert the file first.

Every line differs

Line endings differ (CR LF against LF) or the file is re-indented. Try `--strip-trailing-cr`, `-b` or `-w`.

diff reports differences but `-i`/`-b` should hide them

The options hide only matching lines; a hunk that has any other change is shown in full. Combine `-B` for blank-line-only changes.

Status 1 in a script that uses `set -e`

Status 1 is "differences found", not failure. Use `diff ... || [ $? -eq 1 ]`.

Directory comparison lists unwanted files

Add `-x PATTERN` for names to skip (`-x '*.o' -x .git`) or `-X file`.

Different timestamps break reproducible patches

Use `--label` with fixed names, or `TZ=UTC` and equal modification times.

# STANDARD STREAMS

The report goes to standard output; diagnostics go to standard error. For -e and -f a file that lacks a final newline is reported on standard error and given one, with status 2, as in GNU diff.

# CAVEATS

`diff -r` without `-N` reports files that exist on only one side as `Only in DIR: NAME` and does not show their content. `-e` scripts delete and change from the end of the file upwards so that line numbers stay valid; do not reorder the hunks. `-l` output is paginated and is not suitable as a patch.

# DIFFERENCES FROM GNU

- `-l` pages the output with the built-in `pr`, not with a `pr` program found on the path.
- `--diff-program` does not exist; file name ordering is by bytes (C locale), not by the locale collation.
- Binary detection looks at the first 4096 bytes, as GNU does on the test system; files larger than 1 GiB are refused with a clear error rather than read.
- `--json` and `--json-in` are extensions.

# SEE ALSO

cmp(1), diff3(1), sdiff(1), patch(1), ed(1), pr(1), docs/compatibility/diff.md

# VERSION

This manual describes util-core 0.7.0.
