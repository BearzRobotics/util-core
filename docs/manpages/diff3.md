# NAME

diff3 - compare three files line by line (three-way merge, merge conflicts)

# SYNOPSIS

    diff3 [OPTION]... MYFILE OLDFILE YOURFILE
    diff3 --json-in [OPTION]...
    diff3 --help | -v | --version

# DESCRIPTION

diff3 compares MYFILE and YOURFILE, both derived from a common ancestor OLDFILE, and reports where they differ. It is the classic three-way merge tool: you edited one copy (MYFILE), someone else edited another (YOURFILE), and both started from OLDFILE. diff3 shows which changes are yours, which are theirs, and which collide (a merge conflict), and can write an ed script or a merged file with conflict markers.

The differences between OLDFILE and each of the others are computed and blocks that touch in OLDFILE are combined. Each block is one of:

| Marker | Meaning |
|---|---|
| `====1` | Only MYFILE differs (OLDFILE and YOURFILE agree). |
| `====2` | Only OLDFILE differs (MYFILE and YOURFILE agree with each other). |
| `====3` | Only YOURFILE differs. |
| `====` | All three differ: a conflict (overlap). |

A FILE of `-` is standard input. It may be named twice if neither is the common file (OLDFILE with `-m` and ed scripts, else YOURFILE); the later one gets the input and the other is empty.

The default report lists each block with the line range in every file (`1:2c`, `3:6a`, ...) and the text, indented by two spaces. In `N:Xc` the number is the file (1 = MYFILE, 2 = OLDFILE, 3 = YOURFILE), X the line or range, `c` means the lines changed, `a` that text was added after line X (an empty range). The ed and merge options turn the result into an ed script or the merged file.

```text
  OLDFILE ---diff---> MYFILE   --+
     |                           +--> combine overlapping changes --> blocks
     +-------diff---> YOURFILE --+      ====1 ====2 ====3 ====
                                              |
          default report <--------------------+--> -e/-E/-3/-x/-A  ed script
                                              +--> -m             merged file
                                              +--> --json         JSON
```

# CONVENTIONS

The order of the operands matters: MYFILE, OLDFILE (the common ancestor, in the middle), YOURFILE. File numbers in the report are in that same order. `-` is standard input (see SYNOPSIS for naming it twice).

# OPTIONS

-e, --ed
: An ed script that incorporates into MYFILE the changes from OLDFILE to YOURFILE; overlapping changes take YOURFILE's text. Changes already in MYFILE are not repeated, so the script is empty when YOURFILE has nothing new.

-E, --show-overlap
: Like -e, but bracket the conflicts with `<<<<<<<`, `=======` and `>>>>>>>` lines (named after MYFILE and YOURFILE).

-3, --easy-only
: Like -e, but only the non-overlapping changes. Prints nothing if every difference is a conflict.

-x, --overlap-only; -X
: Like -e, but only the overlapping changes. -X is accepted as the same.

-A, --show-all
: Like -E, and also the text of OLDFILE (`|||||||`); changes that only OLDFILE lacks are bracketed too.

-m, --merge
: Write the merged file itself, in the style of -A when no other option is given. Cannot be combined with -i. `-m -e` writes the merged file with YOURFILE's text taken at conflicts and no markers (status 0).

-i
: Append `w` and `q` to an ed script so that `ed FILE < script` saves and quits.

-T, --initial-tab
: Use a tab instead of two spaces before the text in the default report.

-L LABEL, --label=LABEL
: Names for the conflict markers; all three or none (`-L me -L base -L you`). Fewer than three is `incompatible options`.

-a, --text; --strip-trailing-cr
: Treat files as text; strip a carriage return before each newline.

--diff-program=PROGRAM
: Run PROGRAM instead of the built-in comparison. It is called as GNU diff3 calls it (`PROGRAM [-a] [--strip-trailing-cr] --horizon-lines=100 ---no-directory -- OLDFILE OTHER`) and must print a normal-format diff; the text of the lines still comes from the files. A program that cannot be run gives `subsidiary program 'X' not found` (or `could not be invoked`, `failed (exit status N)`) and status 2. The default `diff` stays in process.

--json
: One JSON object: `files`, `conflicts` and `blocks`, each with a `kind` (`unchanged`, `only-first`, `only-second`, `only-third`, `overlap`) and, for the three files, `start`, `count` and the `lines` (under `sides`). Refused with the other output options. Not in GNU diff3.

--help, -v, --version
: Usage and version, standard output, status 0.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

- `-e`, `-E`, `-3`, `-x`, `-A` pick the kind of ed script; `-m` turns the chosen kind into a merged file instead of a script. `-m` alone behaves like `-A`.
- `-i` only makes sense with an ed script, so `-m -i` is refused (`incompatible options`, status 2). Also `-L` without all three labels.
- `--json` stands alone.
- `-T` and the report layout apply only to the default report.

# OPERANDS

MYFILE
: Your version. Line ranges labelled 1.

OLDFILE
: The common ancestor. Labelled 2.

YOURFILE
: The other version. Labelled 3.

Exactly three operands are required (`diff3: missing operand after 'o'` otherwise).

# INPUT

Three text files. A binary input is reported as `diff failed: Binary files ... differ`; `-a` treats the files as text. Standard input may be used for one operand.

# OUTPUT

Standard output

The default report, the ed script, the merged file, or the JSON object. The report with -e style options lists the hunks in reverse order so line numbers stay valid when run through ed.

Standard error

Diagnostics. Failures of the comparison are reported by the built-in comparison with a `diff:` prefix, followed by `diff3: subsidiary program 'diff' failed (exit status 2)`.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success (the default report and non-bracketing ed scripts always exit 0, whether or not there were differences). |
| 1 | The ed script or merge contains conflict markers. |
| 2 | Trouble. |

So in a merge script `diff3 -m mine old yours > merged` returns 1 when you must resolve conflicts by hand, 0 when the merge is clean, and 2 when something failed.

# ENVIRONMENT

PATH
: Used only with `--diff-program` to look up PROGRAM (default `/usr/local/bin:/bin/:/usr/bin` if PATH is unset). Locale variables are not consulted.

# FILES

The three input files, read only. The ed script is meant to be applied to MYFILE with ed(1); diff3 itself never modifies a file.

# EXAMPLES

Basic report

    $ printf 'a\nb\nc\nd\ne\n' > o
    $ printf 'a\nB\nc\nd\ne\n' > m2      # I changed line 2
    $ printf 'a\nb\nc\nD\ne\n' > y4      # they changed line 4
    $ diff3 m2 o y4
    ====1
    1:2c
      B
    2:2c
    3:2c
      b
    ====3
    1:4c
    2:4c
      d
    3:4c
      D

Merge two edits to different lines

    $ diff3 -m m2 o y4
    a
    B
    c
    D
    e

No conflict, so the status is 0 and both changes are present.

Apply their changes to my file with ed

    cp m2 merged.txt
    diff3 -e -i m2 o y4 | ed -s merged.txt

(the `-i` appends `w` and `q`).

A conflict

    $ printf 'a\nX\nc\nd\ne\n' > y2
    $ printf 'a\nB\nc\nd\ne\nmine\n' > m
    $ diff3 -m m o y2
    a
    <<<<<<< m
    B
    ||||||| o
    b
    =======
    X
    >>>>>>> y2
    c
    d
    e
    mine
    $ echo $?
    1

Use `-L me -L base -L you` to name the markers. Delete the markers, keep the right text, and save.

Take only the safe part of the merge

    diff3 -3 mine old yours      # ed script of non-overlapping changes only
    diff3 -x mine old yours      # only the conflicting parts

Standard input

    git show HEAD:file | diff3 mine.txt - theirs.txt

JSON

    $ diff3 --json m o y2
    {"files":["m","o","y2"],"conflicts":1,"blocks":[{"kind":"unchanged",...},{"kind":"overlap",...}]}

Name the files from another command

    ls --json m o y2 | diff3 --json-in -m

# DIAGNOSTICS

diff3: missing operand after 'o'
: Fewer than three files. Status 2.

diff3: incompatible options
: Combinations such as `-m -i`, `-L` without three labels, or `-` for more than one file. Status 2.

diff: nope: No such file or directory, then diff3: subsidiary program 'diff' failed (exit status 2)
: One of the three files cannot be read. Status 2. The first line is from the built-in comparison.

diff3: subsidiary program 'X' not found
: `--diff-program` names a program that cannot be found on PATH. Also `could not be invoked` and `failed (exit status N)`. Status 2.

diff3: unrecognized option '--x'
: A bad option, followed by `Try 'diff3 --help' for more information.` Status 2.

# SECURITY CONSIDERATIONS

`--diff-program` runs a program of your choosing with the file names as arguments; do not set it from untrusted input. File content appears in the output, including control characters.

# RESOURCE USAGE

The files are read into memory and compared twice (OLDFILE with each). Memory and time are a small multiple of those of diff(1) for the same files.

# COMPATIBILITY

Standards

GNU diffutils 3.12 diff3 output formats; diff3 is not in POSIX.

Stability guarantees

Text formats and exit statuses are stable; `--json` and `--json-in` are extensions.

# TROUBLESHOOTING

The merge has `<<<<<<<` markers

Exit status 1 says conflicts remain. Search the file for `<<<<<<<`, decide, and remove the marker lines. `-A` style (the default for -m) also shows the ancestor between `|||||||` and `=======`.

diff3 -e produced an empty script

There is nothing from YOURFILE to add to MYFILE (all its changes are already in MYFILE or it is the same as OLDFILE).

Operands in the wrong order

The ancestor goes in the middle. If the ancestor is not in the middle, the blocks no longer describe who changed what.

# CAVEATS

The ed script edits MYFILE in place when you run ed; keep a copy. With -E and -A the script only inserts markers around the conflicts; it does not resolve them.

# DIFFERENCES FROM GNU

- The three-way blocks and the ed and merge forms were reproduced by observing GNU diff3 3.12; the agreement on generated inputs is in the compatibility record.
- With `--diff-program` the line text is taken from the files, not from the program's output, so a program whose output contradicts the files can give different text than GNU's; a binary input is reported as `diff failed: Binary files ... differ` naming MYFILE and YOURFILE.
- With `-m`, MYFILE may be `-`; GNU diff3 3.12 fails there (`failed to reopen '-'`).
- `--json` and `--json-in` are extensions.

# SEE ALSO

diff(1), sdiff(1), cmp(1), ed(1), patch(1), docs/compatibility/diff3.md

# VERSION

This manual describes util-core 0.6.3.
