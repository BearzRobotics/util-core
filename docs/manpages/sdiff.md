# NAME

sdiff - side-by-side merge of file differences

# SYNOPSIS

    sdiff [OPTION]... FILE1 FILE2
    sdiff -o OUTFILE [OPTION]... FILE1 FILE2
    sdiff --help | -v | --version

# DESCRIPTION

Show FILE1 and FILE2 in two columns: common lines on both sides, changed lines with `|`, lines only in the first file with `<`, lines only in the second with `>`. Identical files are shown in full. With -o the differences are resolved interactively into OUTFILE.

At each group of differences sdiff prints `%` and reads a command from standard input: `l` (or `1`) use the left lines, `r` (or `2`) the right, `el`, `er`, `eb`, `ed`, `e` edit the left, the right, both, both with headers, or a blank version in `$EDITOR` (default `ed`) and use the result, `s` stop showing common lines, `v` show them again, `q` quit (status 2). Anything else prints a summary of the commands. End of input also quits with status 2. Common lines are copied to OUTFILE as they pass.

# OPTIONS

-o FILE, --output=FILE
: Merge interactively into FILE.

-w NUM, --width=NUM
: Output at most NUM columns (default 130).

-l, --left-column; -s, --suppress-common-lines
: Show only the left column of common lines; omit them.

-t, --expand-tabs; --tabsize=NUM
: Expand tabs; tab stops every NUM columns.

-i, -E, -Z, -b, -W, -B, -I RE
: Ignore case, tab expansion, trailing white space, changes in the amount of white space, all white space (-W), blank lines, lines matching RE.

-a, --text; --strip-trailing-cr; -d; -H
: Treat files as text; strip carriage returns; try harder for a smaller set of changes; assume large files.

--diff-program=PROGRAM
: Run PROGRAM instead of the built-in comparison. Without `-o` it is run with the translated options and `-y -- FILE1 FILE2` in place of sdiff and its status is returned; with `-o` it is run with `--sdiff-merge-assist` and its output drives the interactive merge. The default `diff` stays in process.

--json
: The aligned rows as one JSON object: `files` and `rows`, each row with `marker` (`equal`, `changed`, `left_only`, `right_only`), `left_line`, `left`, `right_line`, `right`. Refused with -o and the layout options. Not in GNU sdiff.

--help, -v, --version
: Usage and version.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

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

# DIFFERENCES FROM GNU

- The comparison is built in unless `--diff-program` names another program.
- The headers written by the `ed` command (`--- FILE N` or `--- FILE N,M`, none for an empty range) and all other prompt behaviour were verified against GNU with scripted sessions over single-line, multi-line and empty ranges.
- `--json` is an extension.

# SEE ALSO

diff(1), diff3(1), docs/compatibility/sdiff.md

# VERSION

This manual describes util-core 0.6.2.
