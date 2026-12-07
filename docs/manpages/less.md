# NAME

less - page a file or a stream on the terminal

# SYNOPSIS

    less [OPTION]... [FILE]...
    less --help | --version

# DESCRIPTION

Show FILE (or standard input, or the name -) one screen at a time, with the keys of less(1). The input is read while it is shown: a pipe can be scrolled, searched and followed while it is still being written, and the process that feeds it is not stopped. When standard output is not a terminal, less copies its input like cat.

It is a small implementation, built into util-core so that paging works on every platform (Windows has no less) without a separate download; `cat` pages through the same code. Long lines wrap at the terminal width. With several files, one is shown at a time. Backspace overstriking, as in manual pages, is shown bold or underlined.

# OPTIONS

    -a, -A, --search-skip-screen  start a forward search after the screen
    -e, --quit-at-eof           quit the second time the end is reached
    -E, --QUIT-AT-EOF           quit the first time the end is reached
    -F, --quit-if-one-screen    quit at once if the text fits on one screen
    -g, --hilite-search         highlight only the line a search stopped at
    -G, --HILITE-SEARCH         do not highlight matches
    -i, --ignore-case           ignore case in searches unless the pattern has
                                capital letters
    -I, --IGNORE-CASE           ignore case in searches always
    -j, --jump-target=N         screen row for search results and jumps
                                (negative: from the bottom; .5: half way)
    -J, --status-column         mark matching and marked lines on the left
    -m, --long-prompt           show how far through the file
    -M, --LONG-PROMPT           show the name, lines and percentage
    -N, --LINE-NUMBERS          number the lines
    -o, --log-file=FILE         keep a copy of what is read from a pipe
    -O, --LOG-FILE=FILE         the same, overwriting FILE
    -p, --pattern=PATTERN       start at the first match
    -R, --RAW-CONTROL-CHARS     show colour escape sequences as colours (-r: same)
    -s, --squeeze-blank-lines   show runs of blank lines as one
    -S, --chop-long-lines       cut long lines at the screen edge instead of
                                wrapping them
    -U, --UNDERLINE-SPECIAL     show backspaces as ^H
    -w, -W, --hilite-unread     highlight the first new line after paging
    -x, --tabs=N                tab stops every N columns
    -X, --no-init               stay on the normal screen
    -z, --window=N              rows moved by a page (negative: all but N)
    -~, --tilde                 leave rows after the end empty
    -#, --shift=N               columns moved sideways
        --follow-name           when following, reopen a replaced file
        --header=N              keep the first N lines at the top
        --incsearch             search while the pattern is typed
        --mouse                 scroll with the mouse wheel
        --wheel-lines=N         rows for one step of the wheel
        --wordwrap              wrap at blanks
    -V, --version               output version information and exit
    -?, --help                  display this help and exit
    -b -B -c -C -d -D -f -h -k -K -L -n -P -q -Q -u -y --use-color
                                accepted for compatibility, no effect

`-R` passes colour escape sequences (`ESC [` digits, `;` or `:`, `m`) and OSC 8 hyperlinks; every other escape sequence is shown as `^[` and the text that follows. With or without it, the control characters U+0080 to U+009F are shown as `<U+009B>` and bytes that are not part of a UTF-8 character as `<9B>`; valid UTF-8 is passed in every locale. A file name in a message is shown the same way.

A `+COMMAND` argument, and the `LESS` variable (options with or without their dash, and `+commands`), are applied as in less(1).

# KEYS

    Keys (a number typed first gives a count or a line):
      space, f, ^F, ^V, PgDn      forward a screen (z: and set its size)
      b, ^B, PgUp                 backward a screen (w: and set its size)
      d, ^D / u, ^U               forward / backward half a screen
      j, e, ^E, ^N, Enter, Down   forward a row
      k, y, ^Y, ^P, Up            backward a row
      g, <, Home / G, >, End      first / last line, or line N
      p, %                        N percent of the way through
      Left, Right, ESC-( ESC-)    sideways (with -S)
      /PATTERN, ?PATTERN          search forward / backward for an extended
                                  regular expression; at the prompt, ^N or !
                                  finds lines without it and ^R takes it as text
      n, N                        repeat the search in the same / other direction
      ESC-u                       highlighting off and on
      mX, 'X, ''                  set a mark, go to it, go back
      :n, :p, :x, :f              next, previous, first file; position
      -S, -N, -i, -I              toggle that option
      F                           follow: show new data as it arrives
      ^X, ^C (while following)    stop following
      =, ^G                       show the position
      r, R, ^L                    redraw
      h                           one-line help
      q, Q, ZZ, :q, ^C            quit

A search does not wrap past the end of the file, and stays in the shown file.

# FOLLOWING

F goes to the end of the text and shows new data as it arrives, from a pipe or from a file that is still being written, such as a log. All the keys keep working. After scrolling back, the view stays where it is while data continues to be read; G, or scrolling to the end, makes it move with the data again. ^X or ^C stops following and q quits. When several files are given, the last one is followed. A file is followed through the descriptor opened at the start, unless `--follow-name` is given: then a replaced or truncated file is read again from its start, after the text already shown.

Unlike less(1), where no other command works until following is interrupted, scrolling, searching and quitting work while following.

# DIFFERENCES FROM GNU

- A file that cannot be read is reported, with status 1, where GNU less names a directory and exits 0.
- A file shorter than the screen is shown at the top.
- A negative `-j` counts from the bottom, as documented; GNU less 668 left such results at the top when tried.
- `-r` is the same as `-R`. `-P` prompts are ignored, and the prompts are worded differently.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | A file could not be opened, or a usage error. |

# ENVIRONMENT

`LESS`: options and `+commands` applied before those of the command line.

# STANDARD STREAMS

A hang-up, interrupt, quit or termination signal leaves the screen and restores the terminal modes before it ends the program; SIGTSTP does so before it stops it, and both are taken again when it goes on (not on Windows). The screen is drawn on the alternate screen of the terminal; the keys are read from the terminal itself (`/dev/tty`, or the console on Windows), so standard input may be a pipe.

# COMPATIBILITY

Reference: GNU less 668 (`less --version` on the development machine). Screens after the same keys are compared with it in tmux (test/tmux_less.sh). See docs/compatibility/less.md.

One deliberate difference: scrolling, searching and quitting work while following (see FOLLOWING).

# LIMITATIONS

- Tags (`-t`), editing (`v`), filtering (`&`), shell commands (`!`, `|`), lesskey files and `LESSOPEN` are not implemented.
- Widths count UTF-8 characters as one column; wide and combining characters are not handled.
- `--header` keeps lines, not columns.
- The text is kept in memory.
- Windows: console input and sizing are compile-checked only.

# SEE ALSO

cat(1), docs/compatibility/less.md

# VERSION

This manual describes util-core 0.4.0.
