# NAME

tree - list contents of directories in a tree-like format

# SYNOPSIS

    tree [OPTION]... [DIRECTORY]...
    tree --help | --version

# DESCRIPTION

List contents of directories in a tree-like format.

tree prints a directory and everything below it as an indented diagram, one entry per line, with branch lines that show which entries belong to which directory. A summary line counts the directories and files. It is the quickest way to get a map of a project, to paste a directory layout into a bug report or README, to check what a build produced, or to turn a directory into HTML, XML or JSON. This is a reimplementation of Steve Baker's `tree` 2.3.1 and follows its behaviour.

With no operand tree lists the current directory (`.`). Each operand is a start directory and gets its own tree and, at the end, one report line for all of them.

```text
$ tree src
src
|-- lib                      <- "|--" entry with later siblings
|   |-- util.c               <- "|   " continues the parent's branch line
|   `-- util.h               <- "`--" last entry of a directory
`-- main.c

2 directories, 3 files       <- report; the start directory counts as one
```

In a UTF-8 locale the branch lines are drawn with box-drawing characters; otherwise, or with `--charset=ascii`, with `|`, `-` and `` ` ``. Names are listed in name order (bytewise, directories and files mixed) unless a sort option is given; hidden entries (names starting with `.`) are left out unless **-a**; symbolic links are shown as `name -> target` and are not followed unless **-l**.

## Processing pipeline

```text
 start dirs --> read entries --> -a/-I/-P/--gitignore filter --> sort -->
 --> per-entry info (-p -u -g -s -D -i ...) -->
 --> draw (text | -X | -J | -H) --> stdout or -o FILE
      |
      +--> -L depth, --filelimit, -x, --prune cut the walk and the output
```

Filters apply while walking, so an ignored directory is never opened. `--prune` and `-P` are applied after reading, to decide what is shown.

# OPTIONS

-a, -d, -l, -f, -x, -L LEVEL
: All files, directories only, follow symlinks, full path prefix, stay on one file system, depth limit.

-P PATTERN, -I PATTERN, --ignore-case, --matchdirs, --prune, --filelimit N
: Pattern include/exclude, case-insensitive matching, match directory names, drop empty directories, do not open large directories.

-p, -u, -g, -s, -h, --si, --du, -D, --timefmt FMT, -F, --inodes, --device
: Per-entry information and classification characters.

-v, -t, -c, -U, -r, --sort=KEY, --dirsfirst, --filesfirst
: Sorting (name, version, size, mtime, ctime, none).

-q, -N, -Q
: Replace unprintable characters, print raw, or quote names.

-i, -A, -S, -n, -C, --charset=NAME, --noreport
: Indentation, line-drawing character sets, colours (LS_COLORS), report line.

-X, -J
: XML and JSON output.

-o FILE
: Write the listing to FILE.

--version, --help
: Print version or the option summary.

--help, --version
: Print help or version and exit.

--json
: Same as `-J`.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION DETAILS

## What is listed

-a
: Show hidden entries (names starting with `.`). `.` and `..` themselves are never shown. `.git` is shown too, so combine with `-I .git` or **--gitignore** for source trees.

-d
: Directories only. The report then says `N directories`.

-l
: Follow symbolic links that point to directories, as if they were directories. A link back to an ancestor is shown as `loop -> .  [recursive, not followed]`.

-f
: Print the whole path of each entry (`src/lib/util.c`) instead of the base name; usually combined with **-i** to produce a flat list of paths.

-x
: Do not cross into another file system (mount points).

-L LEVEL
: Maximum depth, counting the start directory as level 1. LEVEL must be at least 1: `tree: Invalid level, must be greater than 0.` (status 1).

-P PATTERN, -I PATTERN
: Show only files matching a shell glob (`-P`), or hide entries that match (`-I`). Patterns are matched against the base name, `|` separates alternatives (`-I 'lib|docs'`), and `*`, `?`, `[...]` and `\` work as in the shell. `-P` is applied to files; directories are always descended, and a directory with no matching files below is still listed unless **--prune**. **--matchdirs** applies the pattern to directory names too. **--ignore-case** ignores case. Repeating `-P`/`-I` adds patterns.

--prune
: Remove directories that have nothing to show (empty, or no entry survived the filters). With `-P '*.c' --prune` only directories that contain a C file remain.

--filelimit N
: Do not open a directory with more than N entries; it is shown as `NAME  [N entries exceeds filelimit, not opening dir]`.

--gitignore, --gitfile=FILE
: Hide what `.gitignore` files (from the start directory up to the repository top), `.git/info/exclude` and FILE say to ignore, applying git's rules: anchored patterns, `**`, negation `!`. `.git` itself is hidden only if `-a` is not given.

--info, --infofile=FILE
: Print comments from `.info` files beside matching entries.

## Per-entry information (each in square brackets before the name)

-p
: Permissions, `drwxrwxr-x`.

-u, -g
: Owner and group names (numbers if no name is known); -s, -h, --si
: Size in bytes; human-readable with 1024 units (`2.9K`); with 1000 units.

--du
: Directory size is the sum of everything below (with **-s**); the report adds `N bytes used in ...`.

-D, --timefmt=FORMAT
: Modification time (or status change with **-c**); the default is `Mon DD HH:MM` or with year for old files. `--timefmt` takes a strftime format (`'%Y-%m-%d'`) and implies **-D**.

-F
: Append an indicator: `/` directory, `*` executable, `@` link, `=` socket, `|` FIFO, `>` door.

--inodes, --device
: Inode number; device number.

--metafirst
: Put the information before the branch lines.

-Q, -q, -N
: Quote names with double quotes; replace non-printable characters with `?` (the default when output is a terminal); print them as they are.

## Order

-v, -t, -c, -U, -r, --sort=KEY, --dirsfirst, --filesfirst
: Default `name`. `-v` and `--sort=version` natural order, `-t`/`mtime`, `-c`/`ctime`, `size` (largest first; `-r` gives smallest first), `-U`/`none` directory order. **-r** reverses. `--dirsfirst` and `--filesfirst` group within each directory. `-U` disables both.

## Appearance and formats

-i
: No indentation lines; names are indented with spaces only.

-A, -S, --charset=NAME
: ANSI line-drawing, CP437 console graphics, or a named character set (`ascii`, `UTF-8`, ...) for the lines.

-C, -n
: Colour always, colour never; the last one wins. Without either, colour needs an interactive terminal. See ENVIRONMENT.

--noreport
: No report line.

-o FILE
: Write the listing to FILE instead of standard output (created or truncated; if FILE is inside the tree being listed it will appear in the listing, as `out.txt` did here).

-J, --json, -X
: JSON (see below) or XML. These replace the text drawing.

-H BASE, -T TITLE, --nolinks, --hintro=FILE, --houtro=FILE
: HTML page; see the section on HTML.

--fromfile, --fromtabfile, --fflinks
: Draw a tree from lists of paths (`.` means standard input) instead of reading directories. Handy to display the output of `find`, `tar tf` or `git ls-files`.

-R, --condense, --compress, --hyperlink, --opt-toggle
: See below; **-R** is not implemented (tree 2.3.1 writes a `00Tree.html` into directories for it): it is reported on standard error and the listing is made as without it.

--condense
: A directory that holds only one listed entry, itself a directory, shares a line with it (`a/b/c`); the fields are those of the first.

--compress=N
: Narrower indentation: 2 and 3 take three and two columns, 4 and more none; a negative N also drops the blank before the name. XML and JSON indentation narrows with it.

--hyperlink, --scheme=S, --authority=H
: Wrap each name in an OSC 8 terminal link `S` `H` `:` absolute path. S without a `:` is ignored (`file://`); H is the host name by default. Controls, non-ASCII bytes, `%` and `!#$&'()*+,:;=?@[]` in the path are percent-encoded.

--acl
: Show the permissions, followed by `+` when the entry has a POSIX access control list, else a blank.

--selinux
: Not implemented: said on standard error; no label is shown.

--opt-toggle
: A switch given again after this turns it off.

--
: End of options.

# OPERANDS

DIRECTORY
: One or more start directories (or files). A missing or unreadable one is shown as `NAME  [error opening dir]` and the exit status is 2; the report still counts it as nothing. With **--fromfile** the operands are list files. `-` is not standard input here; use `.` with **--fromfile**.

# INPUT

Reads directory entries and file metadata. With **--fromfile**/**--fromtabfile** it reads text lists: one path per line (`a/b/c.txt`); with tab files a nested tree where each extra leading tab is one level deeper.

# OUTPUT

Standard output
: The tree (or HTML, XML, JSON), then a blank line and the report, unless **--noreport** (not for JSON/XML/HTML, where the report is part of the format).

Standard error
: Option errors and the usage text (`tree: Invalid argument `--bogus'.`).

JSON (**-J**, **--json**)
: One array. Directories are `{"type":"directory","name":"src","contents":[...]}`, files `{"type":"file","name":"main.c"}`, links `{"type":"link","name":..., "target":...}`; the last element is `{"type":"report","directories":2,"files":1}`. Extra fields (`mode`, `prot`, `user`, `group`, `size`, `time`, `inode`, `dev`) appear when the matching option is on.

XML (**-X**)
: `<tree>` root with `<directory name="...">`, `<file name="...">`, `<link name="..." target="...">` and a final `<report><directories>..</directories><files>..</files></report>`.

# EXAMPLES

All run in a scratch project.

The project layout:

    tree
    .
    |-- docs
    |   |-- README.md
    |   `-- big.dat
    |-- empty
    |-- lnk -> src/main.c
    `-- src
        |-- lib
        |   |-- util.c
        |   `-- util.h
        `-- main.c

    5 directories, 6 files

Two levels deep, with hidden files:

    tree -a -L 2

Directories only:

    tree -d

Only C files, with the directories that hold them:

    tree -P '*.c' --prune

Leave out directories by name:

    tree -I 'lib|docs'

Sizes and permissions, directories first:

    tree -sh -p --dirsfirst src docs

A flat list of paths, handy for scripts:

    tree -f -i --noreport src

Respect the repository's `.gitignore`:

    tree --gitignore -a -I .git

Save, as ASCII, to a file for a README:

    tree --charset=ascii -o layout.txt src

Machine-readable:

    tree -J -L 1 src
    tree -X -L 1 src
    tree -J | jq '.[0].contents | length'

Draw a tree from a list of paths:

    git ls-files | tree --fromfile .

# DIAGNOSTICS

tree: Invalid argument `--bogus'.
: Unknown option; the usage text follows on standard error. Status 1.

tree: Invalid level, must be greater than 0.
: **-L** needs 1 or more.

NAME  [error opening dir]
: The directory cannot be opened (missing, or no permission). This line appears in the listing (standard output) and the status is 2. Check with `ls -ld NAME`.

NAME  [N entries exceeds filelimit, not opening dir]
: **--filelimit** stopped the descent.

tree: write error: REASON
: The output could not be written (full disk, closed pipe); status 1.

# TROUBLESHOOTING

Branch lines look like `|--` instead of lines
: The locale is not UTF-8. Set LANG or LC_ALL to a UTF-8 locale (the locale variables only select the character set; `--charset=UTF-8` forces it).

Names appear as `?`
: **-q** is on because output is a terminal and the name has non-printable characters. Use **-N** to print them raw, or **-Q** to quote.

Colours do not appear
: Colour needs a terminal, a TERM, and a colour table; add **-C** to force it. NO_COLOR turns it off.

The count seems one too high
: The start directory is counted: `tree src` with one sub-directory reports `2 directories`.

Huge output
: Use **-L**, **--filelimit**, **-I** or **--gitignore**, or `-d`.

# SECURITY CONSIDERATIONS

Names are untrusted: with **-N** a name containing escape sequences is printed raw. The default replaces them with `?` on a terminal. HTML output escapes names; check the output before publishing a tree of private files, because names may reveal confidential structure.

# OPTION REFERENCE

Every option as `tree --help` lists it, with its long names. Descriptions follow the built-in help.

------- Listing options -------
: See OPTIONS.

-a
: All files are listed.

-d
: List directories only.

-l
: Follow symbolic links like directories.

-f
: Print the full path prefix for each file.

-x
: Stay on current filesystem only.

-L level
: Descend only level directories deep.

-R
: Rerun tree when max dir level reached.

-P pattern
: List only those files that match the pattern given.

-I pattern
: Do not list files that match the given pattern.

--gitignore
: Filter by using .gitignore files.

--gitfile X
: Explicitly read a gitignore file.

--ignore-case Ignore case when pattern matching.
: See OPTIONS.

--matchdirs
: Include directory names in -P pattern matching.

--metafirst
: Print meta-data at the beginning of each line.

--prune
: Prune empty directories from the output.

--info
: Print information about files found in .info files.

--infofile X
: Explicitly read info file.

--noreport
: Turn off file/directory count at end of tree listing.

--charset X
: Use charset X for terminal/HTML and indentation line output.

--filelimit # Do not descend dirs with more than # files in them.
: See OPTIONS.

--condense
: Condense directory singletons to a single line of output.

-o filename
: Output to file instead of stdout.

------- File options -------
: See OPTIONS.

-q
: Print non-printable characters as '?'.

-N
: Print non-printable characters as is.

-Q
: Quote filenames with double quotes.

-p
: Print the protections for each file.

-u
: Displays file owner or UID number.

-g
: Displays file group owner or GID number.

-s
: Print the size in bytes of each file.

-h
: Print the size in a more human readable way.

--si
: Like -h, but use in SI units (powers of 1000).

--du
: Compute size of directories by their contents.

-D
: Print the date of last modification or (-c) status change.

--timefmt fmt Print and format time according to the format fmt.
: See OPTIONS.

-F
: Appends '/', '=', '*', '@', '|' or '>' as per ls -F.

--inodes
: Print inode number of each file.

--device
: Print device ID number to which each file belongs.

--acl
: Print permissions with a + if an ACL is present.

--selinux
: Print the selinux security label if present.

------- Sorting options -------
: See OPTIONS.

-v
: Sort files alphanumerically by version.

-t
: Sort files by last modification time.

-c
: Sort files by last status change time.

-U
: Leave files unsorted.

-r
: Reverse the order of the sort.

--dirsfirst
: List directories before files (-U disables).

--filesfirst
: List files before directories (-U disables).

--sort X
: Select sort: name,version,size,mtime,ctime,none.

------- Graphics options -------
: See OPTIONS.

-i
: Don't print indentation lines.

-A
: Print ANSI lines graphic indentation lines.

-S
: Print with CP437 (console) graphics indentation lines.

-n
: Turn colorization off always (-C overrides).

-C
: Turn colorization on always.

--compress #
: Compress indentation lines.

------- XML/HTML/JSON/HYPERLINK options -------
: See OPTIONS.

-X
: Prints out an XML representation of the tree.

-J
: Prints out an JSON representation of the tree.

--json
: Same as -J (not in GNU)

-H baseHREF
: Prints out HTML format with baseHREF as top directory.

-T string
: Replace the default HTML title and H1 header with string.

--nolinks
: Turn off hyperlinks in HTML output.

--hintro X
: Use file X as the HTML intro.

--houtro X
: Use file X as the HTML outro.

--hyperlink
: Turn on OSC 8 terminal hyperlinks.

--scheme X
: Set OSC 8 hyperlink scheme, default file://

--authority X Set OSC 8 hyperlink authority/hostname.
: See OPTIONS.

------- Input options -------
: See OPTIONS.

--fromfile
: Reads paths from files (.=stdin)

--fromtabfile Reads trees from tab indented files (.=stdin)
: See OPTIONS.

--fflinks
: Process link information when using --fromfile.

------- Miscellaneous options -------
: See OPTIONS.

--opt-toggle
: Enable option toggling.

--version
: Print version and exit.

--help
: Print usage and this help message and exit.

--
: Options processing terminator.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid option or argument. |
| 2 | A directory could not be opened. |


# HTML, LISTINGS, IGNORE FILES AND COMMENTS

-H BASE
: Write an HTML page; each link is BASE followed by the path. A BASE starting with `-` drops the start directory from the links. `-T TITLE`, `--nolinks`, `--hintro=FILE` and `--houtro=FILE` change the page; `-C` adds colour classes.

--fromfile, --fromtabfile
: Draw the tree listed in each operand (`.` is standard input), one path a line or nested with tabs. With `--fflinks`, `name -> target` is a link.

--gitignore, --gitfile=FILE
: Leave out what `.gitignore` files, `.git/info/exclude` and FILE ignore, from the start directory up to the top of its repository.

--info, --infofile=FILE
: Show the comments of `.info` files: patterns one to a line, followed by a tab-indented comment. A start directory without one takes the nearest above it.

# ENVIRONMENT

LC_ALL, LC_CTYPE, LANG
: A UTF-8 locale selects box-drawing characters and decides which characters of a name are printable.

TZ
: The time zone of dates.

TERM
: Without it nothing is coloured, even with `-C`.

TREE_COLORS, LS_COLORS
: The colour table; the first that is set is used. When it is empty and colour is wanted, tree's built-in table is used.

NO_COLOR, CLICOLOR, CLICOLOR_FORCE
: Without `-C`, a non-empty NO_COLOR turns colour off. Colour otherwise needs a table (CLICOLOR provides the built-in one) and a terminal (CLICOLOR_FORCE does without).

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: tree 2.3.1 by Steve Baker, Thomas Moore, Francesc Rocher, Florian Sesser and Kyosuke Tokoro (`/usr/bin/tree --version` on the development machine). tree has no specification beyond its manual page; the behaviour was taken from the installed binary and checked with differential tests (`sh test/test_tree.sh`).

A modification time whose year is too large for a calendar date (a file system can hold such a time) is shown as a number of seconds since the Epoch; tree 2.3.1 crashes on it.

See docs/compatibility/tree.md for details.

# LIMITATIONS

- User and group names come from `/etc/passwd` and `/etc/group`, then from the name service cache daemon (nscd, nsncd or unscd) if one is running; no NSS module is loaded. tree asks the C library, which knows more sources. With no such daemon, for accounts that exist only in LDAP, SSSD, systemd-homed or as systemd dynamic users, `-u` and `-g` print numbers.
- Output that cannot be written (a full disk, with or without `-o`) is reported as `tree: write error: ...` with status 1; tree 2.3.1 is silent and exits 0.
- `-H` links encode `"`, `<`, `>`, `%` and non-ASCII bytes as well, where tree 2.3.1 lets a name end the attribute and writes bytes as `%FFFFFFC3`. With `-f`, links are not doubled.
- `--gitignore` applies the patterns as git does (anchored patterns, `**`, negation); tree 2.3.1 does not apply some of them.
- `--fromfile`: a listed name with something below it is always a directory (tree sometimes calls it a file in `-J`, `-X` and `-F`); `-P` and `--prune` on tab files differ in corner cases.
- Not implemented: `-R` and `--selinux`; each is said on standard error.
- `--hyperlink` encodes `%` and non-ASCII bytes correctly (tree 2.3.1 leaves `%` and writes `%FFFFFFC3`), and below a followed link names the path through the link, where tree substitutes the link's text.
- `--condense` with `--filelimit` applies the limit to the last directory of the line; tree 2.3.1 then reports `error opening dir`.
- The multi-root JSON/XML output reproduces tree's separators only for the cases covered by the tests; a symbolic link to the start directory in -J output lacks tree's empty `contents` array.
- --charset names other than UTF-8 and ASCII only change the last connector (`&middot;--`) like tree does.

# SEE ALSO

ls(1), find(1), du(1), dircolors(1), git-ls-files(1), docs/compatibility/tree.md

# VERSION

This manual describes util-core 0.6.3.

