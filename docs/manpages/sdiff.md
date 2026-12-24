# NAME

sdiff - side-by-side comparison and interactive merge of two files

# SYNOPSIS

    sdiff [OPTION]... FILE1 FILE2
    sdiff -o OUTFILE [OPTION]... FILE1 FILE2
    sdiff --json-in [OPTION]...
    sdiff --help | -v | --version

# DESCRIPTION

sdiff shows FILE1 and FILE2 in two columns so that you can see at a glance what changed, and can also merge them interactively into a third file. In the listing, common lines appear on both sides, changed lines are joined by `|`, lines only in the first file are marked `<`, and lines only in the second `>`. Identical files are shown in full (unless `-s`, which hides common lines). It is equivalent to `diff -y` for display, with the addition of the interactive merge.

With `-o OUTFILE` the differences are resolved interactively into OUTFILE: you choose, group by group, the left text, the right text, or an edited version.

```text
  FILE1                          FILE2
  alpha                          alpha          common line
  beta                  |        BETA           changed line
  delta                 <                       only in FILE1
                        >        zeta           only in FILE2

  columns:  | left text | marker (width/2 position) | right text |
```

At each group of differences sdiff prints `%` (without a newline) and reads a command from standard input: `l` (or `1`) use the left lines, `r` (or `2`) the right, `el` (`e1`), `er` (`e2`), `eb`, `ed`, `e` edit the left, the right, both, both with headers, or a blank version in `$EDITOR` (default `ed`) and use the result, `s` stop showing common lines (silent), `v` show them again (verbose), `q` quit (status 2). Anything else prints a summary of the commands. End of input also quits with status 2. Common lines are copied to OUTFILE as they pass.

# CONVENTIONS

FILE1 is the left column and FILE2 the right. A `-` means standard input; named twice (without `-o`) it is read once and compared with itself. Width means print columns, default 130 (each side gets about half minus the marker column). Tab stops every 8 columns, so the columns line up with TAB characters; `-t` expands tabs to spaces.

# OPTIONS

-o FILE, --output=FILE
: Merge interactively into FILE. FILE is created or truncated at the start. If it cannot be created, `sdiff: FILE: REASON` and status 2 (nothing is read).

-w NUM, --width=NUM
: Output at most NUM columns (default 130). Very small values produce a squeezed layout (`-w 5` shows only the markers). A non-numeric value is `diff: invalid width 'x'`.

-l, --left-column; -s, --suppress-common-lines
: Show only the left column of common lines (the right text of common lines is replaced by `(` in the marker column); or omit common lines altogether.

-t, --expand-tabs; --tabsize=NUM
: Expand tabs to spaces in the output; tab stops every NUM columns (default 8).

-i, -E, -Z, -b, -W, -B, -I RE
: Ignore case, tab expansion, trailing white space, changes in the amount of white space, all white space (-W; note that -w is the width), blank lines, lines matching RE.

-a, --text; --strip-trailing-cr; -d; -H
: Treat files as text; strip carriage returns; try harder for a smaller set of changes (`--minimal`); assume large files (`--speed-large-files`).

--diff-program=PROGRAM
: Run PROGRAM instead of the built-in comparison. Without `-o` it is run with the translated options and `-y -- FILE1 FILE2` in place of sdiff and its status is returned; with `-o` it is run with `--sdiff-merge-assist` and its output drives the interactive merge. The default `diff` stays in process. A program that cannot be run gives `sdiff: PROGRAM: No such file or directory` and status 2.

--json
: The aligned rows as one JSON object: `files` and `rows`, each row with `marker` (`equal`, `changed`, `left_only`, `right_only`), `left_line`, `left`, `right_line`, `right`. Refused with -o, -l, -s and -t: `option --json is incompatible with text layout options and -o`. Not in GNU sdiff.

--help, -v, --version
: Usage and version to standard output, status 0.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Interactive commands (with -o)

l, 1
: Use the left lines of this group.

r, 2
: Use the right lines.

el, e1; er, e2
: Open the left (or right) lines in `$EDITOR`; the saved text is used.

eb
: Edit both versions together (left then right) and use the result. `ed` does the same with a `--- FILE N` header line before each version (`--- FILE N,M` for a range, none for an empty range) so you can tell them apart.

e
: Discard both versions and edit a new, blank one.

s, v
: Stop (`s`, silent) or resume (`v`, verbose) showing common lines.

q
: Quit. The output file keeps what was already merged. Status 2.

(anything else)
: Prints the command summary and asks again.

Option interactions and precedence

- With `-o` the prompt reads its commands from standard input, so a `-` operand would compete with it for standard input; give both files by name.
- `--json` refuses `-o`, `-l`, `-s` and `-t`; the comparison-ignore options still apply.
- `-w` is width but `-W` is "ignore all white space", unlike diff(1) where it is the other way round.
- `-i`, `-E`, `-Z`, `-b`, `-W` and `-B` change only what counts as a difference; the text printed is the original.

# OPERANDS

FILE1, FILE2
: The two files. Both required. `-` is standard input for one of them.

# INPUT

Files are compared line by line (`-a` treats them as text). The merge prompt reads one command per line from standard input; end of input quits. Unknown commands just reprint the command summary.

# OUTPUT

Standard output

The two-column listing and, with -o, the `%` prompts. The prompt is written without a trailing newline, so scripted sessions show `%` joined to the next group.

Standard error

Diagnostics; the messages from the built-in comparison carry the prefix `diff:`.

OUTFILE

Receives the merged result: common lines as they pass (also while hidden by `s`), and your choice for each group of differences.

# OPTION REFERENCE

Every option as `sdiff --help` lists it, with its long names. Descriptions follow the built-in help.

-o, --output=FILE
: operate interactively, sending output to FILE

-i, --ignore-case
: consider upper- and lower-case to be the same

-E, --ignore-tab-expansion
: ignore changes due to tab expansion

-Z, --ignore-trailing-space
: ignore white space at line end

-b, --ignore-space-change
: ignore changes in the amount of white space

-W, --ignore-all-space
: ignore all white space

-B, --ignore-blank-lines
: ignore changes whose lines are all blank

-I, --ignore-matching-lines=RE
: ignore changes all whose lines match RE

--strip-trailing-cr
: strip trailing carriage return on input

-a, --text
: treat all files as text

-w, --width=NUM
: output at most NUM (default 130) print columns

-l, --left-column
: output only the left column of common lines

-s, --suppress-common-lines
: do not output common lines

-t, --expand-tabs
: expand tabs to spaces in output

--tabsize=NUM
: tab stops at every NUM (default 8) print columns

-d, --minimal
: try hard to find a smaller set of changes

-H, --speed-large-files
: assume large files, many scattered small changes

--diff-program=PROGRAM
: use PROGRAM to compare files

--json
: print the aligned rows as JSON (not in GNU)

--help
: display this help and exit

-v, --version
: output version information and exit

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The inputs are the same. |
| 1 | They differ (also after an interactive merge that ran to the end). |
| 2 | Trouble, or the merge was quit early. |

# ENVIRONMENT

EDITOR
: Program started by the `e...` commands with the path of a temporary file (default `ed`). If it exits with a nonzero status its diagnostic is printed.

TMPDIR
: Directory for the temporary file made for the editor (default /tmp). The file is named `sdiff.XXXXXXXXXX` and is removed afterwards.

PATH
: Used to find `--diff-program` and `$EDITOR`.

# FILES

OUTFILE (created or truncated), temporary files `$TMPDIR/sdiff.XXXXXXXXXX` while an editor runs. The inputs are never changed.

# EXAMPLES

Look at differences side by side

    $ printf 'alpha\nbeta\ngamma\ndelta\nepsilon\n' > f1
    $ printf 'alpha\nBETA\ngamma\nepsilon\nzeta\n' > f2
    $ sdiff -w 50 f1 f2
    alpha		alpha
    beta		      |	BETA
    gamma		gamma
    delta		      <
    epsilon		epsilon
    		      >	zeta

Only the differences

    $ sdiff -s -w 50 f1 f2
    beta		      |	BETA
    delta		      <
    		      >	zeta

Merge interactively (take the left for the first group and the right for the rest)

    sdiff -o merged.txt f1 f2
    % l
    % r
    % r

Scripted merge: always take the right side

    printf 'r\nr\nr\n' | sdiff -o merged.txt f1 f2

(This relies on knowing the number of groups; if input ends early sdiff quits with status 2 and the output file holds only what was decided so far.)

Edit a group by hand

    EDITOR=nano sdiff -o merged.txt f1 f2
    % el

Ignore case and white space

    sdiff -i -b old new

JSON

    sdiff --json f1 f2

Files named by another command

    ls --json f1 f2 | sdiff --json-in -s

# DIAGNOSTICS

sdiff: missing operand after 'f1'
: Only one file. Followed by `Try 'sdiff --help' for more information.` Status 2.

diff: nope: No such file or directory
: A file cannot be read; the message comes from the built-in comparison and so has the prefix `diff:`. Status 2.

sdiff: both files cannot be standard input
: `sdiff - -`. Status 2.

sdiff: FILE: No such file or directory
: `-o` names an output file in a directory that does not exist, or `--diff-program` cannot be found. Status 2.

sdiff: option --json is incompatible with text layout options and -o
: Choose one. Status 2.

diff: invalid width 'x'
: A bad `-w` value (the message names diff and, with its "Try" line, diff's help; the status is 2).

sdiff: option requires an argument -- 'o'
: `-o` with no file. Status 2.

# SECURITY CONSIDERATIONS

`--diff-program` and `$EDITOR` are run with the user's privileges; do not take them from untrusted input. Temporary files for the editor are created in `$TMPDIR` readable only by their owner and deleted afterwards. File content is shown unfiltered, so terminal control characters in the files reach your terminal.

# RESOURCE USAGE

Both files are read into memory, as for diff(1); files larger than 1 GiB are refused. Output size is proportional to the files.

# SIGNALS

While an editor runs, SIGINT is left to the editor and does not end sdiff; other termination signals wait until the temporary copy is removed.

# COMPATIBILITY

Standards

GNU diffutils 3.12 sdiff; not in POSIX.

Stability guarantees

Layout and exit statuses are stable; `--json` and `--json-in` are extensions.

# TROUBLESHOOTING

The columns do not line up

The layout uses TAB characters; use `-t` (and `--tabsize`) or a narrower `-w` when your terminal is narrower than 130 columns.

The merge stopped with status 2

You typed `q` or input ended. Rerun and complete every group; the output file holds only what was decided up to then.

Nothing is shown for identical files with `-s`

That is intended: `-s` hides common lines. The status 0 tells you they are the same.

The prompt shows `%` stuck to the next line

The prompt has no newline; with a terminal your typing and Enter move to the next line.

# CAVEATS

OUTFILE is truncated as soon as the merge starts, even if you quit immediately. Do not give one of the input files as OUTFILE.

# DIFFERENCES FROM GNU

- The comparison is built in unless `--diff-program` names another program.
- The headers written by the `ed` command (`--- FILE N` or `--- FILE N,M`, none for an empty range) and all other prompt behaviour were verified against GNU with scripted sessions over single-line, multi-line and empty ranges.
- `--json` and `--json-in` are extensions.

# SEE ALSO

diff(1), diff3(1), cmp(1), ed(1), docs/compatibility/sdiff.md

# VERSION

This manual describes util-core 0.6.3.
