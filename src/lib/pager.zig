// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The model of a `less`-style pager: a text that can still grow, the
//! scroll position, line wrapping, search, and drawing a frame. It serves the
//! `less` command and the paging of `cat`, so a long file scrolls on every
//! platform without a separate download.
//!
//! Decision 0004: this module is logic only. It never reads a terminal, never
//! spawns a thread and never writes anywhere but the writer it is given.
//! `src/pager_ui.zig` puts the terminal in raw mode, feeds bytes to the
//! `KeyParser`, calls `append` as data arrives and `render` after each change.
//!
//! The text is appended while the user scrolls (`append`), so a pipe can be
//! read and paged at the same time. Lines are wrapped to the terminal width
//! (or chopped with `Options.chop`), tabs expand, escape sequences of colour
//! (`raw`) cost no width, and backspace overstriking (as in manual pages) is
//! shown bold or underlined. Several files can be held (`addFile`); one of
//! them is shown at a time.
//!
//! Keys, most of them taking a number typed before them as in less:
//! space f ^F ^V PgDn page down (z: and set the page); b ^B PgUp (w) page up;
//! d ^D / u ^U half page; j e ^E ^N Enter Down / k y ^Y ^P Up rows;
//! g < Home first line; G > End last; p % percent; Left Right ESC-( ESC-)
//! sideways; { } ( ) [ ] ESC-^F ESC-^B matching brackets; / ? search for an extended regular expression (at the prompt ^N
//! or ! non-matching lines, ^R plain text); n N repeat; ESC-u highlighting
//! off and on; m ' marks; :n :p :x :f files; - toggle -S -N -i -I; F follow
//! (^X ^C end it); = ^G position; r R ^L redraw; h help line; q Q ZZ :q quit.

const std = @import("std");
const unicode = @import("../unicode.zig");
const quote = @import("../quote.zig");
const posixre = @import("../posixre.zig");
const Io = std.Io;

pub const Key = union(enum) {
    char: u8,
    up,
    down,
    page_up,
    page_down,
    half_up,
    half_down,
    home,
    end,
    enter,
    escape,
    backspace,
    redraw,
    interrupt,
    left,
    right,
    wheel_up,
    wheel_down,
    /// ESC followed by another key.
    meta: u8,
};

/// Turns terminal bytes into keys, understanding the common escape sequences
/// (`ESC [ A`, `ESC O A`, `ESC [ 5 ~`, ...).
pub const KeyParser = struct {
    state: enum { ground, esc, csi, mouse } = .ground,
    num: u16 = 0,
    /// The button of a mouse report.
    button: ?u16 = null,

    pub fn feed(p: *KeyParser, b: u8) ?Key {
        switch (p.state) {
            .ground => switch (b) {
                0x1b => {
                    p.state = .esc;
                    return null;
                },
                0x03 => return .interrupt,
                0x02 => return .page_up,
                0x16 => return .page_down,
                0x04 => return .half_down,
                0x06 => return .page_down,
                0x0c => return .redraw,
                0x0e => return .down,
                0x10 => return .up,
                0x15 => return .half_up,
                0x0a, 0x0d => return .enter,
                0x08, 0x7f => return .backspace,
                else => return .{ .char = b },
            },
            .esc => {
                if (b == '[' or b == 'O') {
                    p.state = .csi;
                    p.num = 0;
                    return null;
                }
                p.state = .ground;
                return if (b == 0x1b) .escape else .{ .meta = b };
            },
            .mouse => {
                // ESC [ < button ; column ; row M
                if (b >= '0' and b <= '9') {
                    p.num = p.num *| 10 +| (b - '0');
                    return null;
                }
                if (p.button == null) p.button = p.num;
                p.num = 0;
                if (b == ';') return null;
                p.state = .ground;
                return switch (p.button.?) {
                    64 => .wheel_up,
                    65 => .wheel_down,
                    else => null,
                };
            },
            .csi => {
                if (b == '<') {
                    p.state = .mouse;
                    p.num = 0;
                    p.button = null;
                    return null;
                }
                if (b >= '0' and b <= '9') {
                    p.num = p.num *| 10 +| (b - '0');
                    return null;
                }
                if (b == ';') {
                    p.num = 0;
                    return null;
                }
                p.state = .ground;
                return switch (b) {
                    'A' => .up,
                    'B' => .down,
                    'C' => .right,
                    'D' => .left,
                    'H' => .home,
                    'F' => .end,
                    '~' => switch (p.num) {
                        1, 7 => .home,
                        4, 8 => .end,
                        5 => .page_up,
                        6 => .page_down,
                        else => null,
                    },
                    else => null,
                };
            },
        }
    }
};

pub const Action = enum { none, redraw, quit };

pub const Case = enum { sensitive, smart, ignore };

pub const Highlight = enum { all, last, none };

pub const Prompt = enum { short, medium, long };

/// Prompt strings (less -P), in the language of less(1) PROMPTS; null for
/// the one of less. The text is borrowed: it must outlive the pager.
pub const Prompts = struct {
    short: ?[]const u8 = null,
    medium: ?[]const u8 = null,
    long: ?[]const u8 = null,
    /// What = shows.
    equals: ?[]const u8 = null,
    /// While waiting for more data in follow mode.
    waiting: ?[]const u8 = null,

    const default_short = "?n?f%f .?m(%T %i of %m) ..?e(END) ?x- Next\\: %x..%t";
    const default_medium = "?n?f%f .?m(%T %i of %m) ..?e(END) ?x- Next\\: %x.:?pB%pB\\%:byte %bB?s/%s...%t";
    const default_long = "?f%f .?n?m(%T %i of %m) ..?ltlines %lt-%lb?L/%L. :byte %bB?s/%s. .?e(END) ?x- Next\\: %x.:?pB%pB\\%..%t";
    const default_equals = "?f%f .?m(%T %i of %m) .?ltlines %lt-%lb?L/%L. .byte %bB?s/%s. ?e(END) :?pB%pB\\%..%t";
};

/// What the % items of a prompt string stand for, where the caller of
/// `Pager.expandPrompt` knows better than the pager: %E, and names escaped
/// for a shell. Null for what the pager has.
pub const PromptValues = struct {
    editor: []const u8 = "vi",
    /// %f.
    name: ?[]const u8 = null,
    /// %F.
    base: ?[]const u8 = null,
    /// %g.
    quoted: ?[]const u8 = null,
    /// %x.
    next: ?[]const u8 = null,
};

/// Whether reaching the end quits: no, the second time (less -e), at once (-E).
pub const QuitAtEnd = enum { no, second, first };

pub const Options = struct {
    /// Cut long lines at the terminal edge instead of wrapping (less -S).
    chop: bool = false,
    /// Pass colour escape sequences through (less -R); otherwise control
    /// characters are shown as ^X.
    raw: bool = false,
    /// Number the lines (less -N).
    numbers: bool = false,
    /// less -i is `smart`, -I `ignore`.
    case: Case = .sensitive,
    /// less -x.
    tab_width: usize = 8,
    /// Show runs of blank lines as one (less -s).
    squeeze: bool = false,
    /// Show backspaces as ^H instead of overstriking (less -U).
    show_backspaces: bool = false,
    /// Which search matches are highlighted (less -g, -G).
    highlight: Highlight = .all,
    /// A column on the left marking matching and marked lines (less -J).
    status_column: bool = false,
    /// Leave the rows after the end empty instead of showing ~ (less -~).
    no_tilde: bool = false,
    /// The screen row where a search result is put (less -j): from the top
    /// when positive, from the bottom when negative.
    target_line: isize = 1,
    /// Or that far down the screen, 0 to 1 (less -j.5).
    target_fraction: f32 = 0,
    quit_at_end: QuitAtEnd = .no,
    prompt: Prompt = .short,
    prompts: Prompts = .{},
    /// Highlight the first line not seen before after paging forward (-W).
    show_unread: bool = false,
    /// Rows moved by the page keys (less -z); 0 for the whole screen.
    window: usize = 0,
    /// Start a forward search after the screen (less -a).
    search_skips_screen: bool = false,
    /// Wrap lines at a blank where there is one (less --wordwrap).
    word_wrap: bool = false,
    /// This many first lines stay at the top (less --header).
    header: usize = 0,
    /// Search as the pattern is typed (less --incsearch).
    incremental: bool = false,
    /// Rows moved by one step of the mouse wheel.
    wheel_lines: usize = 1,
    /// Columns moved sideways; 0 for half the screen (less -#).
    shift_columns: usize = 0,
    /// For the caller that runs the terminal: ask for mouse reports, and stay
    /// off the alternate screen.
    mouse: bool = false,
    keep_screen: bool = false,
    /// Take the keys for what only the caller can do, because it opens or
    /// writes files or runs programs: `v`, `!`, `#`, `|`, `:t`, `t`, `T`,
    /// `:e`, `E`, `^X^V` and `s`. They then set
    /// `Pager.request`. Off, so that a program that shows text never gains a
    /// way to run another unless it asks for one.
    host_commands: bool = false,
};

/// What a key asked of the caller (only with `Options.host_commands`). The
/// text is valid until the next key.
pub const Request = union(enum) {
    /// v: edit the shown file.
    edit,
    /// ! and #: run a shell command. An empty one asks for a shell. With
    /// `prompt_style` (#) it is expanded as a prompt string is.
    shell: struct { command: []const u8, prompt_style: bool },
    /// |: give lines `from` up to and including `to` of the shown file (see
    /// `linesBytes`) to a shell command.
    pipe: struct { command: []const u8, from: usize, to: usize },
    /// :t: go to this tag.
    tag: []const u8,
    /// t and T: so many tags on, or back.
    tag_step: isize,
    /// :e: the line typed; `insertFile` shows what it names.
    examine: []const u8,
    /// Tab while typing that line: complete `input`.
    complete,
    /// s: keep a copy of the input in this file.
    save: []const u8,
    /// The key that answered a question put with `ask`.
    answer: u8,
};

/// What the line being typed at the bottom is for.
const Input = enum { search, filter, shell, pshell, mark, pipe, tag, examine, save, answer, brackets };

/// One & pattern.
const Filter = struct {
    pattern: []u8,
    /// Null for a plain text one.
    compiled: ?posixre.Compiled,
    finder: ?posixre.Finder = null,
    invert: bool,
    ignore_case: bool,
};

const number_cols = 8; // "%7d "
const status_cols = 2;

const Pos = struct { line: usize, sub: usize };

const Mark = struct { file: usize, line: usize, sub: usize };

const FileSpan = struct {
    name: []const u8,
    /// Its first line, counted over all the files.
    first: usize,
    /// Where it was left.
    top: usize = 0,
    sub: usize = 0,
};

pub const Pager = struct {
    gpa: std.mem.Allocator,
    opts: Options,
    text: std.ArrayList(u8) = .empty,
    /// Offset of the start of each line in `text`.
    starts: std.ArrayList(usize) = .empty,
    /// Cached count of screen rows per line; 0 = not computed.
    rowc: std.ArrayList(u32) = .empty,
    at_line_start: bool = true,
    rows: usize,
    cols: usize,
    top: usize = 0,
    sub: usize = 0,
    /// All the input has arrived.
    eof: bool = false,
    /// Follow mode: new data is read as it comes, and the view moves with it
    /// while it is at the bottom. The keys keep working.
    follow: bool = false,
    /// The input is a file that may still grow after `finish`.
    growing: bool = false,
    mode: enum { browse, input } = .browse,
    forward: bool = true,
    input: std.ArrayList(u8) = .empty,
    pattern: std.ArrayList(u8) = .empty,
    /// No longer used; kept so that the 0.6 interface stays.
    msg_buf: [256]u8 = undefined,
    message: []const u8 = "",
    /// Where a prompt string is expanded.
    prompt_text: std.ArrayList(u8) = .empty,
    /// The question of `ask`.
    question: []const u8 = "",
    /// Where counting the rows of a line, and finding a row of it to draw, got
    /// to: so that a line that is still growing is not walked from its start
    /// again each time.
    counted: ?RowMark = null,
    drawn: ?RowMark = null,
    /// A line without its escape sequences, for searching.
    stripped: std.ArrayList(u8) = .empty,
    /// For each byte of `stripped`, where it is in the line.
    origin: std.ArrayList(usize) = .empty,
    /// The byte ranges of a line that match, for highlighting.
    spans: std.ArrayList([2]usize) = .empty,
    /// The compiled search pattern; null for a plain text search.
    compiled: ?posixre.Compiled = null,
    invert: bool = false,
    literal: bool = false,
    input_invert: bool = false,
    input_literal: bool = false,
    highlight_on: bool = true,
    /// The line the last search stopped at (all files).
    found: ?usize = null,
    /// A number typed before a command.
    count: ?usize = null,
    pending: enum { none, mark_set, mark_goto, colon, option, quit_z, ctrl_x } = .none,
    marks: [52]?Mark = @splat(null),
    /// Where the last jump started, for ''.
    previous: ?Mark = null,
    /// Set by d, u, z and w.
    half: usize = 0,
    window: usize = 0,
    /// Columns scrolled sideways (chop only).
    shift: usize = 0,
    files: std.ArrayList(FileSpan) = .empty,
    file: usize = 0,
    /// The end has been reached once (for less -e).
    ended: bool = false,
    /// Where the view was when a search prompt was opened.
    typed_from: Mark = .{ .file = 0, .line = 0, .sub = 0 },
    /// The first line not seen before (all files).
    unread: ?usize = null,
    /// The name has been shown in the prompt.
    greeted: bool = false,
    /// A search could not look at a line for want of memory.
    search_failed: bool = false,
    name: []const u8 = "",
    input_kind: Input = .search,
    /// Only the lines that match all of these are shown (&).
    filters: std.ArrayList(*Filter) = .empty,
    /// For each line, whether the filters were found to show it: 0 not looked
    /// at, 1 shown, 2 hidden.
    filtered: std.ArrayList(u8) = .empty,
    /// See `Request`; the caller takes it and sets it back to null.
    request: ?Request = null,
    /// The command of the last ! (for !!).
    last_shell: std.ArrayList(u8) = .empty,
    /// The lines that the command being typed after | is to get.
    pipe_from: usize = 0,
    pipe_to: usize = 0,
    /// The file shown before this one.
    previous_file: ?usize = null,
    /// Shown in place of the file name prompt, as for "(tag 1 of 2)".
    note: []const u8 = "",

    pub fn init(gpa: std.mem.Allocator, opts: Options, rows: usize, cols: usize) Pager {
        return .{ .gpa = gpa, .opts = opts, .rows = @max(rows, 2), .cols = @max(cols, 1), .window = opts.window };
    }

    pub fn deinit(p: *Pager) void {
        p.text.deinit(p.gpa);
        p.starts.deinit(p.gpa);
        p.rowc.deinit(p.gpa);
        p.input.deinit(p.gpa);
        p.pattern.deinit(p.gpa);
        p.stripped.deinit(p.gpa);
        p.origin.deinit(p.gpa);
        p.spans.deinit(p.gpa);
        p.files.deinit(p.gpa);
        if (p.compiled) |*c| c.deinit(p.gpa);
        p.clearFilters();
        p.filters.deinit(p.gpa);
        p.filtered.deinit(p.gpa);
        p.last_shell.deinit(p.gpa);
        p.prompt_text.deinit(p.gpa);
    }

    /// What is appended from now on belongs to a new file, `name` (which the
    /// caller keeps alive). The first file is the one shown.
    pub fn addFile(p: *Pager, name: []const u8) !void {
        if (p.files.items.len == 0 and p.starts.items.len > 0) try p.files.append(p.gpa, .{ .name = p.name, .first = 0 });
        try p.files.append(p.gpa, .{ .name = name, .first = p.starts.items.len });
        p.at_line_start = true;
        if (p.files.items.len == 1) p.name = name;
    }

    /// The lines of the shown file, among all of them.
    fn firstLine(p: *const Pager) usize {
        return if (p.files.items.len == 0) 0 else p.files.items[p.file].first;
    }

    /// Show another file, where it was last left. False if there is none.
    pub fn showFile(p: *Pager, n: usize) bool {
        if (n >= p.files.items.len) return false;
        const old = &p.files.items[p.file];
        old.top = p.top;
        old.sub = p.sub;
        p.previous_file = p.file;
        p.file = n;
        const f = p.files.items[n];
        p.top = f.top;
        p.sub = f.sub;
        p.name = f.name;
        p.counted = null;
        p.drawn = null;
        p.greeted = false;
        return true;
    }

    /// Show a new file, `name` (which the caller keeps alive) holding
    /// `bytes`, placed after the shown one. For input that has ended: what
    /// is appended later would belong to the last file, so following stops.
    pub fn insertFile(p: *Pager, name: []const u8, bytes: []const u8) !void {
        if (p.files.items.len == 0) try p.files.append(p.gpa, .{ .name = p.name, .first = 0 });
        try p.files.ensureUnusedCapacity(p.gpa, 1);
        const old = p.file;
        p.files.items[old].top = p.top;
        p.files.items[old].sub = p.sub;
        const at = old + 1;
        const first = if (at < p.files.items.len) p.files.items[at].first else p.starts.items.len;
        p.files.insertAssumeCapacity(at, .{ .name = name, .first = first });
        for (&p.marks) |*m| if (m.*) |*mark| {
            if (mark.file >= at) mark.file += 1;
        };
        if (p.previous) |*m| if (m.file >= at) {
            m.file += 1;
        };
        p.file = at;
        p.top = 0;
        p.sub = 0;
        p.replaceFile(bytes) catch |e| {
            _ = p.files.orderedRemove(at);
            p.file = old;
            p.top = p.files.items[old].top;
            p.sub = p.files.items[old].sub;
            return e;
        };
        p.previous_file = old;
        p.name = name;
        p.greeted = false;
        p.growing = false;
        p.follow = false;
    }

    /// Put `question` (kept alive by the caller) at the bottom; the next key
    /// comes back as `Request.answer`, but q quits.
    pub fn ask(p: *Pager, question: []const u8) void {
        p.question = question;
        p.prompt(.answer, null);
    }

    /// Lines of the shown file.
    pub fn lineCount(p: *const Pager) usize {
        const next = if (p.file + 1 < p.files.items.len) p.files.items[p.file + 1].first else p.starts.items.len;
        return next - p.firstLine();
    }

    /// Add more input. Returns true when the visible screen or the status may
    /// have changed (so the caller should redraw).
    pub fn append(p: *Pager, bytes: []const u8) !bool {
        if (bytes.len == 0) return false;
        const was_full = p.screenFull();
        // Only a view that is at the end moves with the data.
        const pinned = p.follow and p.atBottom();
        const base = p.text.items.len;
        try p.text.appendSlice(p.gpa, bytes);
        // The line that was still open grows.
        if (p.rowc.items.len > 0 and !p.at_line_start) p.rowc.items[p.rowc.items.len - 1] = 0;
        if (!p.at_line_start and p.filtered.items.len == p.starts.items.len and p.filtered.items.len > 0) p.filtered.items[p.filtered.items.len - 1] = 0;
        for (bytes, 0..) |c, k| {
            if (p.at_line_start) {
                try p.starts.append(p.gpa, base + k);
                try p.rowc.append(p.gpa, 0);
                p.at_line_start = false;
            }
            if (c == '\n') p.at_line_start = true;
        }
        if (pinned) {
            p.toBottom();
            return true;
        }
        return !was_full;
    }

    /// The input has ended.
    pub fn finish(p: *Pager) void {
        p.eof = true;
        if (!p.growing) p.follow = false;
    }

    fn textCols(p: *const Pager) usize {
        const used: usize = (if (p.opts.numbers) @as(usize, number_cols) else 0) + (if (p.opts.status_column) @as(usize, status_cols) else 0);
        return if (p.cols > used) p.cols - used else 1;
    }

    fn headerRows(p: *const Pager) usize {
        return @min(p.opts.header, p.rows -| 2);
    }

    /// Rows for the text below any header.
    fn body(p: *const Pager) usize {
        return p.rows - 1 - p.headerRows();
    }

    /// Line `i` of the shown file, without its newline.
    pub fn line(p: *const Pager, i: usize) []const u8 {
        return p.anyLine(p.firstLine() + i);
    }

    /// Line `g` of all the files.
    fn anyLine(p: *const Pager, g: usize) []const u8 {
        const a = p.starts.items[g];
        var b = if (g + 1 < p.starts.items.len) p.starts.items[g + 1] else p.text.items.len;
        if (b > a and p.text.items[b - 1] == '\n') b -= 1;
        if (b > a and p.text.items[b - 1] == '\r') b -= 1;
        return p.text.items[a..b];
    }

    /// One thing to show: a byte, or a whole UTF-8 character.
    const Unit = struct {
        len: usize,
        width: usize,
        form: enum {
            text,
            tab,
            /// ^X
            caret,
            /// <U+009B>: a C1 control, which a terminal would obey.
            code,
            /// <9B>: a byte that is not part of any UTF-8 character.
            byte,
        },
        /// Overstruck: the character shown is at `at`, this many bytes in.
        at: usize = 0,
        bold: bool = false,
        underline: bool = false,
    };

    /// How many times a character may be struck over and still be one.
    const max_strikes = 4;

    /// `plainUnit`, taking in what is struck over it with backspaces.
    fn unitAt(p: *const Pager, s: []const u8, col: usize) Unit {
        var u = plainUnit(s, col, p.opts.tab_width);
        if (p.opts.show_backspaces or u.form != .text) return u;
        var strikes: usize = 0;
        while (strikes < max_strikes and u.len + 1 < s.len and s[u.len] == 0x08) : (strikes += 1) {
            const next = plainUnit(s[u.len + 1 ..], col, p.opts.tab_width);
            if (next.form != .text) break;
            const shown = s[u.at..][0..plainUnit(s[u.at..], col, p.opts.tab_width).len];
            const over = s[u.len + 1 ..][0..next.len];
            if (std.mem.eql(u8, shown, over)) {
                u.bold = true;
                u.at = u.len + 1;
            } else if (std.mem.eql(u8, shown, "_")) {
                u.underline = true;
                u.at = u.len + 1;
            } else if (std.mem.eql(u8, over, "_")) {
                u.underline = true;
            } else u.at = u.len + 1;
            u.width = next.width;
            u.len += 1 + next.len;
        }
        return u;
    }

    /// What starts at `s[0]`, shown at column `col`.
    fn plainUnit(s: []const u8, col: usize, tab: usize) Unit {
        const b = s[0];
        if (b == '\t') return .{ .len = 1, .width = tab - col % tab, .form = .tab };
        if (b < 0x20 or b == 0x7f) return .{ .len = 1, .width = 2, .form = .caret };
        if (b < 0x80) return .{ .len = 1, .width = 1, .form = .text };
        const d = unicode.decode(s, 0);
        if (!d.valid) return .{ .len = 1, .width = "<9B>".len, .form = .byte };
        if (d.cp < 0xa0) return .{ .len = d.len, .width = "<U+009B>".len, .form = .code };
        // Wide characters take two columns and combining ones none, as
        // wcwidth(3); what is not printable is left the one it had.
        return .{ .len = d.len, .width = if (unicode.isPrint(d.cp)) unicode.width(d.cp) else 1, .form = .text };
    }

    /// Length of the escape sequence at the start of `s` that raw mode lets
    /// through (0 if there is none): a colour or style, ESC [ ... m, or an
    /// OSC 8 hyperlink. Anything else could move the cursor, erase, or make
    /// the terminal answer, and is shown as text.
    fn escLen(rest: []const u8) usize {
        const s = rest[0..@min(rest.len, max_escape)];
        if (s.len < 3 or s[0] != 0x1b) return 0;
        if (s[1] == '[') {
            var k: usize = 2;
            while (k < s.len and (std.ascii.isDigit(s[k]) or s[k] == ';' or s[k] == ':')) k += 1;
            return if (k < s.len and s[k] == 'm') k + 1 else 0;
        }
        if (!std.mem.startsWith(u8, s[1..], link_start)) return 0;
        var k: usize = 1 + link_start.len;
        while (k < s.len and s[k] >= 0x20 and s[k] <= 0x7e) k += 1;
        if (k >= s.len) return 0;
        if (s[k] == 0x07) return k + 1;
        return if (s[k] == 0x1b and k + 1 < s.len and s[k + 1] == '\\') k + 2 else 0;
    }

    /// Longer than this is not taken for an escape sequence. It bounds how far
    /// back text that is added to a line can change what is already there.
    const max_escape = 4096;
    const link_start = "]8;";
    const link_end = "\x1b]8;;\x1b\\";

    /// Whether `ln` may leave a hyperlink open behind it.
    fn hasLink(ln: []const u8) bool {
        return std.mem.indexOf(u8, ln, "\x1b" ++ link_start) != null;
    }

    /// Byte offset where the screen row that starts at `start` ends.
    fn rowEnd(p: *const Pager, ln: []const u8, start: usize) usize {
        const width = p.textCols();
        var i = start;
        var col: usize = 0;
        var after_blank: ?usize = null;
        while (i < ln.len) {
            if (p.opts.raw) {
                const e = escLen(ln[i..]);
                if (e > 0) {
                    i += e;
                    continue;
                }
            }
            const u = p.unitAt(ln[i..], col);
            if (col + u.width > width and col > 0) {
                if (p.opts.word_wrap) {
                    // Blanks at the break are not carried over.
                    if (ln[i] == ' ' or ln[i] == '\t') return std.mem.indexOfNonePos(u8, ln, i, " \t") orelse ln.len;
                    if (after_blank) |at| return at;
                }
                break;
            }
            col += u.width;
            if (ln[i] == ' ' or ln[i] == '\t') after_blank = i + u.len;
            i += u.len;
        }
        return i;
    }

    /// Row `row` of line `line` starts at byte `at`.
    const RowMark = struct { line: usize, row: usize, at: usize };

    /// Whether more text added to `ln` can no longer move a row start at `at`.
    fn settled(p: *const Pager, ln: []const u8, at: usize) bool {
        // At the end there may be part of a character, a CR that goes when its
        // newline comes, a character yet to be struck over, or with `raw`
        // the start of an escape sequence.
        var open_end: usize = if (p.opts.raw) max_escape else (max_strikes + 1) * 5;
        // With word wrapping a row ends only once the next word is known.
        if (p.opts.word_wrap) open_end += p.cols * 4;
        return ln.len >= open_end and at <= ln.len - open_end;
    }

    /// The start of row `want` of line `i`, or of its last row if it has fewer:
    /// the row found, and the offset. `mark` is where to go on from.
    fn findRow(p: *const Pager, mark: *?RowMark, i: usize, want: usize) RowMark {
        const ln = p.line(i);
        var here: RowMark = .{ .line = i, .row = 0, .at = 0 };
        if (mark.*) |m| if (m.line == i and m.row <= want) {
            here = m;
        };
        while (here.row < want) {
            const e = p.rowEnd(ln, here.at);
            if (e >= ln.len) break;
            here = .{ .line = i, .row = here.row + 1, .at = e };
            if (p.settled(ln, e)) mark.* = here;
        }
        return here;
    }

    fn rowsOf(p: *Pager, i: usize) usize {
        if (p.opts.chop) return 1;
        const g = p.firstLine() + i;
        if (p.rowc.items[g] != 0) return p.rowc.items[g];
        const n = p.findRow(&p.counted, i, std.math.maxInt(usize)).row + 1;
        p.rowc.items[g] = @intCast(n);
        return n;
    }

    /// A blank line after a blank line, not shown with `squeeze`.
    fn squeezed(p: *const Pager, i: usize) bool {
        return p.opts.squeeze and i > 0 and p.line(i).len == 0 and p.line(i - 1).len == 0;
    }

    /// Whether line `i` of the shown file is left out: by the & patterns, or
    /// as a repeated blank line.
    fn skipped(p: *Pager, i: usize) bool {
        return p.squeezed(i) or p.filteredOut(p.firstLine() + i);
    }

    fn filteredOut(p: *Pager, g: usize) bool {
        if (p.filters.items.len == 0) return false;
        while (p.filtered.items.len <= g) p.filtered.append(p.gpa, 0) catch return false;
        if (p.filtered.items[g] == 0) p.filtered.items[g] = if (p.passes(g)) 1 else 2;
        return p.filtered.items[g] == 2;
    }

    fn passes(p: *Pager, g: usize) bool {
        const hay = p.searchText(p.anyLine(g)) orelse return true;
        for (p.filters.items) |f| {
            const found = if (f.finder) |*finder|
                (finder.find(hay, 0) catch null) != null
            else if (f.ignore_case)
                std.ascii.findIgnoreCase(hay, f.pattern) != null
            else
                std.mem.indexOf(u8, hay, f.pattern) != null;
            if (found == f.invert) return false;
        }
        return true;
    }

    /// The first line from `i` on that is shown, going down or up.
    fn shownFrom(p: *Pager, i: usize, down: bool) ?usize {
        var at = i;
        while (at < p.lineCount()) {
            if (!p.skipped(at)) return at;
            if (down) at += 1 else if (at == 0) break else at -= 1;
        }
        return null;
    }

    /// Move the top of the screen off a line that is not shown.
    fn settleTop(p: *Pager) void {
        if (p.lineCount() == 0 or !p.skipped(p.top)) return;
        p.sub = 0;
        p.top = p.shownFrom(p.top, true) orelse p.shownFrom(p.top, false) orelse p.top;
    }

    fn stepDown(p: *Pager, pos: *Pos) bool {
        if (pos.sub + 1 < p.rowsOf(pos.line)) {
            pos.sub += 1;
            return true;
        }
        pos.line = p.shownFrom(pos.line + 1, true) orelse return false;
        pos.sub = 0;
        return true;
    }

    fn stepUp(p: *Pager, pos: *Pos) bool {
        if (pos.sub > 0) {
            pos.sub -= 1;
            return true;
        }
        if (pos.line == 0) return false;
        pos.line = p.shownFrom(pos.line - 1, false) orelse return false;
        pos.sub = p.rowsOf(pos.line) - 1;
        return true;
    }

    /// The topmost position that still shows the last row at the bottom.
    fn bottomPos(p: *Pager) Pos {
        if (p.lineCount() == 0) return .{ .line = 0, .sub = 0 };
        const last = p.shownFrom(p.lineCount() - 1, false) orelse return .{ .line = p.top, .sub = 0 };
        var pos: Pos = .{ .line = last, .sub = p.rowsOf(last) - 1 };
        var k: usize = 1;
        while (k < p.body()) : (k += 1) {
            if (!p.stepUp(&pos)) break;
        }
        return pos;
    }

    fn toBottom(p: *Pager) void {
        const b = p.bottomPos();
        p.top = b.line;
        p.sub = b.sub;
    }

    fn atBottom(p: *Pager) bool {
        const b = p.bottomPos();
        return p.top > b.line or (p.top == b.line and p.sub >= b.sub);
    }

    /// The text fills the screen already.
    fn screenFull(p: *Pager) bool {
        var pos: Pos = .{ .line = p.top, .sub = p.sub };
        if (p.lineCount() == 0) return false;
        var k: usize = 1;
        while (k < p.body()) : (k += 1) {
            if (!p.stepDown(&pos)) return false;
        }
        return true;
    }

    /// The whole text fits on one screen: no pager is needed (less -F).
    pub fn fits(p: *Pager) bool {
        if (p.files.items.len > 1) return false;
        var total: usize = 0;
        for (0..p.lineCount()) |i| {
            total += p.rowsOf(i);
            if (total > p.rows) return false;
        }
        return true;
    }

    pub fn resize(p: *Pager, rows: usize, cols: usize) void {
        const nr = @max(rows, 2);
        const nc = @max(cols, 1);
        if (nr == p.rows and nc == p.cols) return;
        p.rows = nr;
        if (nc != p.cols) {
            p.cols = nc;
            @memset(p.rowc.items, 0);
            p.counted = null;
            p.drawn = null;
            p.sub = 0;
        }
        if (p.atBottom()) p.toBottom();
    }

    fn scrollRows(p: *Pager, delta: isize) void {
        var pos: Pos = .{ .line = p.top, .sub = p.sub };
        const limit = p.bottomPos();
        var n: usize = @abs(delta);
        if (delta > 0) {
            while (n > 0) : (n -= 1) {
                if (pos.line > limit.line or (pos.line == limit.line and pos.sub >= limit.sub)) break;
                if (!p.stepDown(&pos)) break;
            }
        } else {
            while (n > 0) : (n -= 1) {
                if (!p.stepUp(&pos)) break;
            }
        }
        p.top = pos.line;
        p.sub = pos.sub;
    }

    pub fn key(p: *Pager, k: Key) Action {
        p.message = "";
        p.note = "";
        p.greeted = true;
        p.belowHeader();
        defer {
            p.settleTop();
            p.belowHeader();
        }
        if (p.mode == .input) return p.inputKey(k);
        // ^C and ^X end following; every other key does what it always does.
        if (p.follow and (k == .interrupt or (k == .char and k.char == 0x18))) {
            p.follow = false;
            return .redraw;
        }
        if (p.pending != .none) return p.secondKey(k);
        // A number for the command that follows.
        if (k == .char and std.ascii.isDigit(k.char)) {
            p.count = (p.count orelse 0) *| 10 +| (k.char - '0');
            return .redraw;
        }
        const count = p.count;
        p.count = null;
        const page = if (p.window > 0 and p.window < p.body()) p.window else p.body();
        const half = if (p.half > 0) p.half else @max(p.rows / 2, 1);
        switch (k) {
            .interrupt => return .quit,
            .char => |c| switch (c) {
                'q', 'Q' => return .quit,
                'Z' => p.pending = .quit_z,
                ' ', 'f' => return p.forwardRows(count orelse page),
                'z' => {
                    if (count) |n| p.window = n;
                    return p.forwardRows(count orelse page);
                },
                'b' => p.backRows(count orelse page),
                'w' => {
                    if (count) |n| p.window = n;
                    p.backRows(count orelse page);
                },
                'd' => {
                    if (count) |n| p.half = n;
                    return p.forwardRows(count orelse half);
                },
                'u' => {
                    if (count) |n| p.half = n;
                    p.backRows(count orelse half);
                },
                'j', 'e', 'J', 0x05 => return p.forwardRows(count orelse 1),
                'k', 'y', 'K', 'Y', 0x19 => p.backRows(count orelse 1),
                'g', '<' => p.gotoLine(count orelse 1),
                'G', '>' => if (count) |n| p.gotoLine(n) else {
                    p.remember();
                    p.toBottom();
                },
                'p', '%' => p.gotoPercent(count orelse 0),
                'F' => {
                    p.follow = true;
                    p.toBottom();
                },
                '&' => p.prompt(.filter, count),
                'v' => {
                    if (!p.opts.host_commands) return .none;
                    p.request = .edit;
                },
                '!', '#' => {
                    if (!p.opts.host_commands) return .none;
                    p.prompt(if (c == '!') .shell else .pshell, count);
                },
                '|' => {
                    if (!p.opts.host_commands) return .none;
                    p.prompt(.mark, count);
                },
                't', 'T' => {
                    if (!p.opts.host_commands) return .none;
                    const n: isize = std.math.cast(isize, count orelse 1) orelse 1;
                    p.request = .{ .tag_step = if (c == 't') n else -n };
                },
                '{', '(', '[', '}', ')', ']' => {
                    const open: u8 = switch (c) {
                        '{', '}' => '{',
                        '(', ')' => '(',
                        else => '[',
                    };
                    const close: u8 = switch (open) {
                        '{' => '}',
                        '(' => ')',
                        else => ']',
                    };
                    p.matchBracket(open, close, c == open, count orelse 1);
                },
                'E' => {
                    if (!p.opts.host_commands) return .none;
                    p.prompt(.examine, null);
                },
                0x18 => {
                    if (!p.opts.host_commands) return .none;
                    p.pending = .ctrl_x;
                },
                's' => {
                    if (!p.opts.host_commands) return .none;
                    // Only what has no name can be a pipe.
                    if (p.named()) p.message = "Input is not a pipe" else p.prompt(.save, null);
                },
                '/', '?' => {
                    p.mode = .input;
                    p.input_kind = .search;
                    p.forward = c == '/';
                    p.count = count;
                    p.input_invert = false;
                    p.input_literal = false;
                    p.input.clearRetainingCapacity();
                    p.typed_from = p.spot();
                },
                'n' => p.search(p.forward, count orelse 1, false),
                'N' => p.search(!p.forward, count orelse 1, false),
                'm' => p.pending = .mark_set,
                '\'' => p.pending = .mark_goto,
                ':' => {
                    p.pending = .colon;
                    p.count = count;
                },
                '-' => p.pending = .option,
                '=', 0x07 => p.position(),
                'r', 'R' => {},
                'h', 'H' => p.message = "q quit  space/b page  d/u half  j/k row  g/G ends  / ? search  n/N next  & filter  m ' mark  :n :p file  F follow",
                else => return .none,
            },
            .page_down => return p.forwardRows(count orelse page),
            .page_up => p.backRows(count orelse page),
            .half_down => return p.forwardRows(count orelse half),
            .half_up => p.backRows(count orelse half),
            .down, .enter => return p.forwardRows(count orelse 1),
            .up => p.backRows(count orelse 1),
            .wheel_down => return p.forwardRows(p.opts.wheel_lines),
            .wheel_up => p.backRows(p.opts.wheel_lines),
            .right => p.sideways(count, true),
            .left => p.sideways(count, false),
            .meta => |c| switch (c) {
                ' ' => return p.forwardRows(page),
                'v' => p.backRows(page),
                ')' => p.sideways(count, true),
                '(' => p.sideways(count, false),
                'u' => p.highlight_on = !p.highlight_on,
                'F' => {
                    p.follow = true;
                    p.toBottom();
                },
                // ESC-^F and ESC-^B: the two brackets are typed next.
                0x06, 0x02 => {
                    p.prompt(.brackets, count);
                    p.forward = c == 0x06;
                },
                else => return .none,
            },
            .home => p.gotoLine(1),
            .end => p.toBottom(),
            .redraw => {},
            .escape, .backspace => return .none,
        }
        return .redraw;
    }

    /// Scroll chopped lines sideways.
    fn sideways(p: *Pager, count: ?usize, right: bool) void {
        if (!p.opts.chop) return;
        const n = count orelse if (p.opts.shift_columns > 0) p.opts.shift_columns else p.textCols() / 2;
        if (right) p.shift +|= n else p.shift -|= n;
    }

    /// Run a command as given to less with + (as in +G, +F, +/PATTERN, +50).
    pub fn command(p: *Pager, text: []const u8) Action {
        if (text.len == 0) return .none;
        if (text[0] == '/' or text[0] == '?') {
            p.find(text[1..], text[0] == '/');
            return .redraw;
        }
        var action: Action = .redraw;
        for (text) |c| {
            action = p.key(.{ .char = c });
            if (action == .quit) return action;
        }
        // +!cmd, +&pattern: the end of the command ends what is typed.
        if (p.mode == .input) switch (p.input_kind) {
            .search, .mark, .answer, .brackets => {},
            else => action = p.key(.enter),
        };
        // A number on its own is a line to go to.
        if (p.count) |n| {
            p.count = null;
            p.gotoLine(n);
        }
        return action;
    }

    /// The key after m, ', :, - or Z.
    fn secondKey(p: *Pager, k: Key) Action {
        const what = p.pending;
        p.pending = .none;
        const count = p.count;
        p.count = null;
        if (what == .ctrl_x) {
            // ^V arrives as the key that pages down.
            if (k == .page_down or (k == .char and (k.char == 'v' or k.char == 'V'))) p.prompt(.examine, null);
            return .redraw;
        }
        if (k != .char) return .redraw;
        const c = k.char;
        switch (what) {
            .none, .ctrl_x => unreachable,
            .quit_z => if (c == 'Z') return .quit,
            .mark_set => if (markIndex(c)) |i| {
                p.marks[i] = p.spot();
            },
            .mark_goto => switch (c) {
                '\'' => if (p.previous) |m| p.jump(m),
                '^' => p.gotoLine(1),
                '$' => p.toBottom(),
                else => if (markIndex(c)) |i| {
                    if (p.marks[i]) |m| p.jump(m) else p.message = "Mark not set";
                },
            },
            .colon => switch (c) {
                'q', 'Q' => return .quit,
                'n' => if (!p.showFile(p.file +| (count orelse 1))) {
                    p.message = "No next file";
                },
                'p' => {
                    const n = count orelse 1;
                    if (n > p.file or !p.showFile(p.file - n)) p.message = "No previous file";
                },
                'x' => _ = p.showFile((count orelse 1) -| 1),
                'f' => p.position(),
                't' => if (p.opts.host_commands) p.prompt(.tag, null),
                'e' => if (p.opts.host_commands) p.prompt(.examine, null),
                else => return .redraw,
            },
            .option => {
                switch (c) {
                    'S' => p.opts.chop = !p.opts.chop,
                    'N' => p.opts.numbers = !p.opts.numbers,
                    'i' => p.opts.case = if (p.opts.case == .smart) .sensitive else .smart,
                    'I' => p.opts.case = if (p.opts.case == .ignore) .sensitive else .ignore,
                    't' => {
                        if (p.opts.host_commands) p.prompt(.tag, null);
                        return .redraw;
                    },
                    else => return .redraw,
                }
                p.reflow();
                if (p.pattern.items.len > 0) p.compilePattern();
            },
        }
        return .redraw;
    }

    fn markIndex(c: u8) ?usize {
        if (c >= 'a' and c <= 'z') return c - 'a';
        if (c >= 'A' and c <= 'Z') return 26 + @as(usize, c - 'A');
        return null;
    }

    fn spot(p: *const Pager) Mark {
        return .{ .file = p.file, .line = p.top, .sub = p.sub };
    }

    fn remember(p: *Pager) void {
        p.previous = p.spot();
    }

    fn jump(p: *Pager, m: Mark) void {
        const from = p.spot();
        if (m.file != p.file and !p.showFile(m.file)) return;
        p.top = @min(m.line, p.lineCount() -| 1);
        p.sub = if (p.lineCount() > 0 and m.sub < p.rowsOf(p.top)) m.sub else 0;
        p.previous = from;
    }

    /// Put line `n` (from 1) at the target row.
    fn gotoLine(p: *Pager, n: usize) void {
        p.remember();
        p.place(@min(n -| 1, p.lineCount() -| 1));
    }

    /// Scroll so that line `l` is at the target row, or as near as the lines
    /// above it allow.
    fn place(p: *Pager, l: usize) void {
        var pos: Pos = .{ .line = l, .sub = 0 };
        if (p.lineCount() > 0 and p.skipped(l)) pos.line = p.shownFrom(l, true) orelse p.shownFrom(l, false) orelse l;
        if (p.lineCount() > 0) for (0..p.targetRow()) |_| if (!p.stepUp(&pos)) break;
        p.top = pos.line;
        p.sub = pos.sub;
    }

    /// The header lines are not scrolled over: the text starts below them.
    fn belowHeader(p: *Pager) void {
        const h = p.headerRows();
        if (p.top < h and p.lineCount() > h) {
            p.top = h;
            p.sub = 0;
        }
    }

    /// The line `percent` of the way through the shown file, counted in bytes.
    fn gotoPercent(p: *Pager, percent: usize) void {
        if (p.lineCount() == 0) return;
        const first = p.starts.items[p.firstLine()];
        const size = p.byteEnd(p.lineCount() - 1) - first;
        const at = first + size / 100 * @min(percent, 100) + size % 100 * @min(percent, 100) / 100;
        var lo: usize = 0;
        var hi: usize = p.lineCount();
        while (hi - lo > 1) {
            const mid = lo + (hi - lo) / 2;
            if (p.starts.items[p.firstLine() + mid] <= at) lo = mid else hi = mid;
        }
        p.gotoLine(lo + 1);
    }

    /// The offset in `text` where line `i` of the shown file ends.
    fn byteEnd(p: *const Pager, i: usize) usize {
        const g = p.firstLine() + i;
        return if (g + 1 < p.starts.items.len) p.starts.items[g + 1] else p.text.items.len;
    }

    fn forwardRows(p: *Pager, n: usize) Action {
        if (p.eof and p.atBottom()) switch (p.opts.quit_at_end) {
            .no => {},
            .second, .first => if (!p.follow and p.file + 1 >= p.files.items.len) return .quit,
        };
        const seen = p.bottomLine();
        p.scrollRows(std.math.cast(isize, n) orelse std.math.maxInt(isize));
        if (p.opts.show_unread and n > 1) p.unread = if (seen) |l| p.firstLine() + l + 1 else null;
        if (p.opts.quit_at_end == .first and p.eof and p.atBottom() and p.file + 1 >= p.files.items.len) return .quit;
        return .redraw;
    }

    fn backRows(p: *Pager, n: usize) void {
        p.unread = null;
        p.scrollRows(-(std.math.cast(isize, n) orelse std.math.maxInt(isize)));
    }

    /// The last line with a row on the screen.
    fn bottomLine(p: *Pager) ?usize {
        if (p.lineCount() == 0) return null;
        var pos: Pos = .{ .line = p.top, .sub = p.sub };
        var k: usize = 1;
        while (k < p.body()) : (k += 1) if (!p.stepDown(&pos)) break;
        return pos.line;
    }

    /// The = command.
    fn position(p: *Pager) void {
        p.message = p.promptFor(p.opts.prompts.equals orelse Prompts.default_equals);
    }

    /// `fmt` expanded for the status row. The result is good until the next.
    fn promptFor(p: *Pager, fmt: []const u8) []const u8 {
        p.prompt_text.clearRetainingCapacity();
        p.expandPrompt(fmt, .{}, p.gpa, &p.prompt_text) catch return "Out of memory";
        return p.prompt_text.items;
    }

    /// Expand a prompt string (less(1), PROMPTS) into `out`.
    pub fn expandPrompt(p: *Pager, fmt: []const u8, values: PromptValues, gpa: std.mem.Allocator, out: *std.ArrayList(u8)) error{OutOfMemory}!void {
        var i: usize = 0;
        _ = try p.expandPart(fmt, &i, values, gpa, out, out.items.len, true, 0);
    }

    /// Up to a `.` or `:` that ends a test (`depth` > 0); which of them, or 0.
    fn expandPart(p: *Pager, fmt: []const u8, i: *usize, values: PromptValues, gpa: std.mem.Allocator, out: *std.ArrayList(u8), from: usize, keep: bool, depth: usize) error{OutOfMemory}!u8 {
        while (i.* < fmt.len) {
            const c = fmt[i.*];
            i.* += 1;
            switch (c) {
                '\\' => if (i.* < fmt.len) {
                    if (keep) try out.append(gpa, fmt[i.*]);
                    i.* += 1;
                },
                // As less does: outside a test a `.` is nothing, and a `:`
                // drops what follows up to the next one.
                '.', ':' => if (depth > 0) return c else if (c == ':') {
                    _ = try p.expandPart(fmt, i, values, gpa, out, from, false, 1);
                },
                '?' => {
                    if (i.* >= fmt.len) return 0;
                    const condition = fmt[i.*];
                    i.* += 1;
                    var which: u8 = 't';
                    if (std.mem.indexOfScalar(u8, "bdlpP", condition) != null and i.* < fmt.len) {
                        which = fmt[i.*];
                        i.* += 1;
                    }
                    const yes = switch (condition) {
                        'a' => out.items.len > from,
                        'b' => true,
                        'B', 's', 'L', 'D' => p.eof,
                        'c' => p.shift > 0,
                        'd', 'l' => p.lineCount() > 0 and p.screenLine(which) != null,
                        'e' => p.eof and p.atBottom(),
                        'f' => p.named(),
                        'm' => p.files.items.len > 1,
                        'n' => !p.greeted,
                        'p', 'P' => p.eof,
                        'x' => p.file + 1 < p.files.items.len,
                        else => false,
                    };
                    // (Past any sensible nesting the rest is dropped.)
                    if (depth >= 64) return 0;
                    if (try p.expandPart(fmt, i, values, gpa, out, from, keep and yes, depth + 1) == ':') {
                        _ = try p.expandPart(fmt, i, values, gpa, out, from, keep and !yes, depth + 1);
                    }
                },
                '%' => {
                    if (i.* >= fmt.len) return 0;
                    const item = fmt[i.*];
                    i.* += 1;
                    var which: u8 = 't';
                    if (std.mem.indexOfScalar(u8, "bdlpP", item) != null and i.* < fmt.len) {
                        which = fmt[i.*];
                        i.* += 1;
                    }
                    if (!keep) continue;
                    if (item == 't') {
                        while (out.items.len > from and out.items[out.items.len - 1] == ' ') out.items.len -= 1;
                        continue;
                    }
                    try p.expandItem(item, which, values, gpa, out);
                },
                else => if (keep) try out.append(gpa, c),
            }
        }
        return 0;
    }

    /// The shown input has a file name.
    fn named(p: *const Pager) bool {
        return p.name.len > 0 and !std.mem.eql(u8, p.name, "-");
    }

    /// The line (from 0) a %l, %b, %d, %p or %P item speaks of; `B`, the one
    /// after the bottom, may be one past the last.
    fn screenLine(p: *Pager, which: u8) ?usize {
        if (p.lineCount() == 0) return if (which == 'B') 0 else null;
        const rows = switch (which) {
            't' => 0,
            'm' => (p.body() - 1) / 2,
            'b', 'B' => p.body() - 1,
            'j' => p.targetRow(),
            else => return null,
        };
        var pos: Pos = .{ .line = p.top, .sub = p.sub };
        for (0..rows) |_| if (!p.stepDown(&pos)) break;
        return pos.line + @intFromBool(which == 'B');
    }

    fn expandItem(p: *Pager, item: u8, which: u8, values: PromptValues, gpa: std.mem.Allocator, out: *std.ArrayList(u8)) error{OutOfMemory}!void {
        const n = p.lineCount();
        const first = if (n == 0) 0 else p.starts.items[p.firstLine()];
        const size: u64 = if (n == 0) 0 else p.byteEnd(n - 1) - first;
        const page = p.body();
        const name = if (p.named()) p.name else "-";
        const next: ?[]const u8 = if (p.file + 1 < p.files.items.len) p.files.items[p.file + 1].name else null;
        var num: ?u64 = null;
        var word: []const u8 = "?";
        switch (item) {
            'b' => if (p.screenLine(which)) |l| {
                num = if (l >= n) size else p.starts.items[p.firstLine() + l] - first;
            },
            'B', 's' => if (p.eof) {
                num = size;
            },
            'c' => num = p.shift,
            'd' => if (p.screenLine(which)) |l| {
                num = l / page + 1;
            },
            'D' => if (p.eof) {
                num = (n +| (page - 1)) / page;
            },
            'E' => word = values.editor,
            'f' => word = values.name orelse name,
            'F' => word = values.base orelse std.fs.path.basename(name),
            'g' => if (values.quoted) |q| {
                word = q;
            } else {
                // For reading only: a command gets `values.quoted`.
                for (name) |c| {
                    if (std.mem.indexOfScalar(u8, shell_marks, c) != null) try out.append(gpa, '\\');
                    try out.append(gpa, c);
                }
                return;
            },
            'i' => num = p.file + 1,
            'l' => if (p.screenLine(which)) |l| {
                num = @min(l + 1, n);
            },
            'L' => if (p.eof) {
                num = n;
            },
            'm' => num = @max(p.files.items.len, 1),
            'o' => {},
            // Percent through the file, by bytes and by lines, to the nearest.
            'p' => if (p.eof) if (p.screenLine(which)) |l| {
                const at: u64 = if (l >= n) size else p.starts.items[p.firstLine() + l] - first;
                num = if (size == 0) 0 else (at * 100 + size / 2) / size;
            },
            // (less 668 counts one line more than the file has here.)
            'P' => if (p.eof) if (p.screenLine(which)) |l| {
                num = (@as(u64, l + 1) * 100 + (n + 1) / 2) / (n + 1);
            },
            'T' => word = "file",
            'x' => word = values.next orelse next orelse "?",
            // An unknown item is nothing.
            else => return,
        }
        if (num) |v| try out.print(gpa, "{d}", .{v}) else try out.appendSlice(gpa, word);
    }

    const shell_marks = " ;*?\t\n'\"()<>[]|&^`#\\$%=~{},!";

    /// { ( [ and } ) ]: from the `count`th such bracket in the top line go to
    /// its partner, shown on the bottom row; or from one in the bottom line
    /// back to its partner, shown on the top row.
    fn matchBracket(p: *Pager, open: u8, close: u8, forward: bool, count: usize) void {
        const n = p.lineCount();
        var pos: Pos = .{ .line = p.top, .sub = p.sub };
        if (!forward) for (0..p.body() - 1) |_| if (!p.stepDown(&pos)) {
            p.message = "Nothing in bottom line";
            return;
        };
        if (n == 0) {
            p.message = "No bracket in top line";
            return;
        }
        const own = if (forward) open else close;
        const other = if (forward) close else open;
        var l = pos.line;
        var ln = p.line(l);
        var at: usize = 0;
        var left = @max(count, 1);
        while (std.mem.indexOfScalarPos(u8, ln, at, own)) |found| {
            at = found;
            left -= 1;
            if (left == 0) break;
            at += 1;
        }
        if (left > 0) {
            p.message = if (forward) "No bracket in top line" else "No bracket in bottom line";
            return;
        }
        var depth: usize = 0;
        while (true) {
            // The next byte, in the direction of travel.
            if (forward) {
                at += 1;
                while (at >= ln.len) {
                    l += 1;
                    if (l >= n) {
                        p.message = "No matching bracket";
                        return;
                    }
                    ln = p.line(l);
                    at = 0;
                }
            } else {
                while (at == 0) {
                    if (l == 0) {
                        p.message = "No matching bracket";
                        return;
                    }
                    l -= 1;
                    ln = p.line(l);
                    at = ln.len;
                }
                at -= 1;
            }
            if (ln[at] == own and own != other) {
                depth += 1;
            } else if (ln[at] == other) {
                if (depth == 0) break;
                depth -= 1;
            }
        }
        p.remember();
        var to: Pos = .{ .line = l, .sub = 0 };
        if (forward) {
            to.sub = p.rowsOf(l) - 1;
            for (0..p.body() - 1) |_| if (!p.stepUp(&to)) break;
        }
        p.top = to.line;
        p.sub = to.sub;
    }

    /// Row counts depend on the options and the width.
    fn reflow(p: *Pager) void {
        @memset(p.rowc.items, 0);
        p.counted = null;
        p.drawn = null;
        p.sub = 0;
        p.shift = 0;
    }

    fn prompt(p: *Pager, kind: Input, count: ?usize) void {
        p.mode = .input;
        p.input_kind = kind;
        p.count = count;
        p.input_invert = false;
        p.input_literal = false;
        p.input.clearRetainingCapacity();
    }

    /// The letter after |: what is to be piped runs from that mark to the
    /// screen.
    fn pipeMark(p: *Pager, k: Key) void {
        p.mode = .browse;
        const n = p.lineCount();
        const c: u8 = switch (k) {
            .char => |c| c,
            .enter => '.',
            else => return,
        };
        if (n == 0) return;
        const top = p.top;
        const bottom = p.bottomLine() orelse 0;
        const at: usize = switch (c) {
            '.' => top,
            '^' => 0,
            '$' => n - 1,
            else => at: {
                const m = p.marks[markIndex(c) orelse return] orelse {
                    p.message = "Mark not set";
                    return;
                };
                if (m.file != p.file) {
                    p.message = "Mark not in current file";
                    return;
                }
                break :at @min(m.line, n - 1);
            },
        };
        p.pipe_from = @min(at, top);
        p.pipe_to = @max(at, bottom);
        p.prompt(.pipe, null);
    }

    /// The line typed for anything but a search has ended.
    fn accept(p: *Pager) void {
        p.mode = .browse;
        p.count = null;
        const text = p.input.items;
        switch (p.input_kind) {
            .search, .mark, .answer, .brackets => {},
            .examine => p.request = .{ .examine = text },
            .save => p.request = .{ .save = text },
            .filter => p.addFilter(text),
            .shell => {
                // "!!" repeats the last command.
                if (!std.mem.eql(u8, text, "!")) {
                    p.last_shell.clearRetainingCapacity();
                    p.last_shell.appendSlice(p.gpa, text) catch return;
                }
                p.request = .{ .shell = .{ .command = p.last_shell.items, .prompt_style = false } };
            },
            .pshell => p.request = .{ .shell = .{ .command = text, .prompt_style = true } },
            .pipe => p.request = .{ .pipe = .{ .command = text, .from = p.pipe_from, .to = p.pipe_to } },
            .tag => {
                const name = std.mem.trim(u8, text, " \t");
                if (name.len > 0) p.request = .{ .tag = name };
            },
        }
    }

    /// Show only the lines that match `pattern` as well (&); an empty one
    /// shows them all again.
    fn addFilter(p: *Pager, pattern: []const u8) void {
        p.filtered.clearRetainingCapacity();
        if (pattern.len == 0) return p.clearFilters();
        const ignore = switch (p.opts.case) {
            .sensitive => false,
            .ignore => true,
            .smart => for (pattern) |c| {
                if (std.ascii.isUpper(c)) break false;
            } else true,
        };
        const f = p.gpa.create(Filter) catch return;
        f.* = .{ .pattern = undefined, .compiled = null, .invert = p.input_invert, .ignore_case = ignore };
        f.pattern = p.gpa.dupe(u8, pattern) catch return p.gpa.destroy(f);
        if (!p.input_literal) {
            f.compiled = posixre.compile(p.gpa, f.pattern, true, ignore) catch |e| {
                p.message = if (e == error.OutOfMemory) "Out of memory" else "Invalid pattern";
                return p.freeFilter(f);
            };
            f.finder = posixre.Finder.init(p.gpa, &f.compiled.?) catch return p.freeFilter(f);
        }
        p.filters.append(p.gpa, f) catch p.freeFilter(f);
    }

    fn freeFilter(p: *Pager, f: *Filter) void {
        if (f.finder) |*finder| finder.deinit();
        if (f.compiled) |*c| c.deinit(p.gpa);
        p.gpa.free(f.pattern);
        p.gpa.destroy(f);
    }

    fn clearFilters(p: *Pager) void {
        for (p.filters.items) |f| p.freeFilter(f);
        p.filters.clearRetainingCapacity();
        p.filtered.clearRetainingCapacity();
    }

    /// The text of lines `from` up to and including `to` of the shown file,
    /// as they came.
    pub fn linesBytes(p: *const Pager, from: usize, to: usize) []const u8 {
        const n = p.lineCount();
        if (n == 0 or from >= n or to < from) return "";
        return p.text.items[p.starts.items[p.firstLine() + from]..p.byteEnd(@min(to, n - 1))];
    }

    /// The lines (from 0) at the top, the middle and the bottom of the screen.
    pub fn screenLines(p: *Pager) struct { top: usize, middle: usize, bottom: usize } {
        const bottom = p.bottomLine() orelse 0;
        return .{ .top = p.top, .middle = @min(p.top + (p.body() - 1) / 2, bottom), .bottom = bottom };
    }

    /// Put line `n` (from 1) where a search puts what it finds.
    pub fn goToLine(p: *Pager, n: usize) void {
        p.gotoLine(n);
    }

    /// The shown file has changed: `bytes` is what it holds now. The view
    /// stays where it was.
    pub fn replaceFile(p: *Pager, bytes: []const u8) !void {
        const first = p.firstLine();
        const count = p.lineCount();
        const from = if (count == 0) (if (first < p.starts.items.len) p.starts.items[first] else p.text.items.len) else p.starts.items[first];
        const to = if (count == 0) from else p.byteEnd(count - 1);
        var lines: std.ArrayList(usize) = .empty;
        defer lines.deinit(p.gpa);
        var start = true;
        for (bytes, 0..) |c, k| {
            if (start) try lines.append(p.gpa, from + k);
            start = c == '\n';
        }
        try p.text.ensureUnusedCapacity(p.gpa, bytes.len);
        try p.starts.ensureUnusedCapacity(p.gpa, lines.items.len);
        try p.rowc.ensureUnusedCapacity(p.gpa, lines.items.len);
        p.text.replaceRangeAssumeCapacity(from, to - from, bytes);
        const after = first + count;
        for (p.starts.items[after..]) |*at| at.* = at.* - (to - from) + bytes.len;
        if (after == p.starts.items.len) p.at_line_start = start;
        p.starts.replaceRangeAssumeCapacity(first, count, lines.items);
        p.rowc.resize(p.gpa, p.starts.items.len) catch unreachable;
        if (p.files.items.len > 0) for (p.files.items[p.file + 1 ..]) |*f| {
            f.first = f.first - count + lines.items.len;
        };
        p.filtered.clearRetainingCapacity();
        p.found = null;
        p.reflow();
        p.top = @min(p.top, p.lineCount() -| 1);
    }

    fn inputKey(p: *Pager, k: Key) Action {
        if (p.input_kind == .mark) {
            p.pipeMark(k);
            return .redraw;
        }
        if (p.input_kind == .answer) {
            switch (k) {
                .interrupt, .escape => p.mode = .browse,
                .char => |c| {
                    if (c == 'q' or c == 'Q') return .quit;
                    p.mode = .browse;
                    p.request = .{ .answer = c };
                },
                else => {},
            }
            return .redraw;
        }
        if (p.input_kind == .brackets) {
            switch (k) {
                .char => |c| {
                    p.input.append(p.gpa, c) catch {
                        p.mode = .browse;
                        return .redraw;
                    };
                    if (p.input.items.len == 2) {
                        p.mode = .browse;
                        const count = p.count orelse 1;
                        p.count = null;
                        p.matchBracket(p.input.items[0], p.input.items[1], p.forward, count);
                    }
                },
                else => {
                    p.mode = .browse;
                    p.count = null;
                },
            }
            return .redraw;
        }
        if (p.input_kind != .search) {
            switch (k) {
                .interrupt, .escape, .meta => {
                    p.mode = .browse;
                    p.count = null;
                },
                .enter => p.accept(),
                .backspace => {
                    if (p.input.items.len == 0) p.mode = .browse else _ = p.input.pop();
                },
                .down => if (p.input.items.len == 0 and p.input_kind == .filter) {
                    p.input_invert = !p.input_invert;
                },
                .char => |c| if (p.input_kind == .examine and c == '\t') {
                    p.request = .complete;
                } else if (p.input_kind == .filter and p.input.items.len == 0 and c == '!') {
                    p.input_invert = !p.input_invert;
                } else if (p.input_kind == .filter and p.input.items.len == 0 and c == 0x12) {
                    p.input_literal = !p.input_literal;
                } else if (c >= 0x20 or c == '\t') p.input.append(p.gpa, c) catch {},
                else => {},
            }
            return .redraw;
        }
        if (p.opts.incremental) {
            // Each search starts again from where the prompt was opened.
            p.top = p.typed_from.line;
            p.sub = p.typed_from.sub;
        }
        defer if (p.opts.incremental and p.mode == .input and p.input.items.len > 0) p.preview();
        switch (k) {
            .interrupt, .escape, .meta => {
                p.mode = .browse;
                p.count = null;
            },
            .enter => {
                p.mode = .browse;
                const count = p.count orelse 1;
                p.count = null;
                if (p.input.items.len > 0) {
                    p.pattern.clearRetainingCapacity();
                    p.pattern.appendSlice(p.gpa, p.input.items) catch {};
                }
                p.invert = p.input_invert;
                p.literal = p.input_literal;
                p.compilePattern();
                if (p.message.len == 0) p.search(p.forward, count, true);
            },
            .backspace => {
                if (p.input.items.len == 0) p.mode = .browse else _ = p.input.pop();
            },
            // ^N, which arrives as the down key.
            .down => if (p.input.items.len == 0) {
                p.input_invert = !p.input_invert;
            },
            .char => |c| if (p.input.items.len == 0 and c == '!') {
                p.input_invert = !p.input_invert;
            } else if (p.input.items.len == 0 and c == 0x12) {
                p.input_literal = !p.input_literal;
            } else if (c >= 0x20) p.input.append(p.gpa, c) catch {},
            else => {},
        }
        return .redraw;
    }

    /// Show where the pattern typed so far would lead.
    fn preview(p: *Pager) void {
        const before = p.previous;
        p.pattern.clearRetainingCapacity();
        p.pattern.appendSlice(p.gpa, p.input.items) catch return;
        p.invert = p.input_invert;
        p.literal = p.input_literal;
        p.compilePattern();
        if (p.compiled != null or p.literal) p.search(p.forward, 1, true);
        p.message = "";
        p.previous = before;
    }

    /// Start a search from outside the keys (less -p, +/PATTERN).
    pub fn find(p: *Pager, pattern: []const u8, forward: bool) void {
        p.pattern.clearRetainingCapacity();
        p.pattern.appendSlice(p.gpa, pattern) catch return;
        p.forward = forward;
        p.invert = false;
        p.literal = false;
        p.message = "";
        p.compilePattern();
        if (p.message.len == 0) p.search(forward, 1, true);
    }

    fn ignoreCase(p: *const Pager) bool {
        return switch (p.opts.case) {
            .sensitive => false,
            .ignore => true,
            .smart => for (p.pattern.items) |c| {
                if (std.ascii.isUpper(c)) break false;
            } else true,
        };
    }

    fn compilePattern(p: *Pager) void {
        if (p.compiled) |*c| c.deinit(p.gpa);
        p.compiled = null;
        p.found = null;
        p.highlight_on = true;
        if (p.literal or p.pattern.items.len == 0) return;
        p.compiled = posixre.compile(p.gpa, p.pattern.items, true, p.ignoreCase()) catch |e| {
            p.message = if (e == error.OutOfMemory) "Out of memory" else "Invalid pattern";
            return;
        };
    }

    /// The text of a line as it is searched: without escape sequences and
    /// overstrikes. Fills `origin` when it differs from the line.
    fn searchText(p: *Pager, raw: []const u8) ?[]const u8 {
        p.origin.clearRetainingCapacity();
        if (std.mem.indexOfScalar(u8, raw, 0x1b) == null and (p.opts.show_backspaces or std.mem.indexOfScalar(u8, raw, 0x08) == null)) return raw;
        // A copy, in a buffer that is kept from line to line.
        p.stripped.clearRetainingCapacity();
        var k: usize = 0;
        while (k < raw.len) {
            const e = escLen(raw[k..]);
            if (e > 0) {
                k += e;
                continue;
            }
            const u = p.unitAt(raw[k..], 0);
            const from = k + u.at;
            const len = if (u.form == .text) plainUnit(raw[from..], 0, p.opts.tab_width).len else u.len;
            p.stripped.appendSlice(p.gpa, raw[from..][0..len]) catch return null;
            for (0..len) |j| p.origin.append(p.gpa, from + j) catch return null;
            k += u.len;
        }
        return p.stripped.items;
    }

    /// The next match in `hay` from `from`.
    fn matchIn(p: *Pager, finder: ?*posixre.Finder, hay: []const u8, from: usize) ?[2]usize {
        if (finder) |f| {
            const m = (f.find(hay, from) catch return null) orelse return null;
            return .{ m.start(), m.end() };
        }
        if (from > hay.len) return null;
        const at = (if (p.ignoreCase()) std.ascii.findIgnoreCase(hay[from..], p.pattern.items) else std.mem.indexOf(u8, hay[from..], p.pattern.items)) orelse return null;
        return .{ from + at, from + at + p.pattern.items.len };
    }

    /// Does line `g` (of all the files) match the pattern?
    fn lineMatches(p: *Pager, finder: ?*posixre.Finder, g: usize) bool {
        const hay = p.searchText(p.anyLine(g)) orelse {
            p.search_failed = true;
            return false;
        };
        return (p.matchIn(finder, hay, 0) != null) != p.invert;
    }

    /// The screen row, counted from 0, where a result is put.
    fn targetRow(p: *const Pager) usize {
        const rows: isize = @intCast(p.body());
        const t: isize = if (p.opts.target_fraction > 0)
            @intFromFloat(@floor(p.opts.target_fraction * @as(f32, @floatFromInt(p.rows))))
        else
            p.opts.target_line;
        return @intCast(std.math.clamp(if (t > 0) t - 1 else rows + t, 0, rows - 1));
    }

    /// Go to the `count`th matching line. A new search (`fresh`) looks at the
    /// line at the target row too (backwards: at the bottom of the screen);
    /// a repeated one starts beside it.
    fn search(p: *Pager, forward: bool, count: usize, fresh: bool) void {
        if (p.pattern.items.len == 0) {
            p.message = "No previous search pattern";
            return;
        }
        if (!p.literal and p.compiled == null) {
            p.message = "Invalid pattern";
            return;
        }
        const n = p.lineCount();
        if (n == 0) return;
        var finder: ?posixre.Finder = if (p.compiled) |*c| posixre.Finder.init(p.gpa, c) catch {
            p.message = "Out of memory";
            return;
        } else null;
        defer if (finder) |*f| f.deinit();
        const fp: ?*posixre.Finder = if (finder) |*f| f else null;

        var target: Pos = .{ .line = p.top, .sub = p.sub };
        for (0..p.targetRow()) |_| if (!p.stepDown(&target)) break;
        // The first line to look at.
        var i: ?usize = if (!fresh)
            (if (forward) target.line + 1 else if (target.line > 0) target.line - 1 else null)
        else if (!forward)
            p.bottomLine()
        else if (p.opts.search_skips_screen)
            (p.bottomLine() orelse 0) + 1
        else
            target.line;
        p.search_failed = false;
        var left = @max(count, 1);
        while (i) |l| : (i = if (forward) l + 1 else if (l > 0) l - 1 else null) {
            if (l >= n) break; // no wrap: the end of the data
            if (p.filteredOut(p.firstLine() + l) or !p.lineMatches(fp, p.firstLine() + l)) continue;
            left -= 1;
            if (left > 0) continue;
            p.remember();
            // At the target row even in the last screenful, as less does: the
            // next search goes on from here.
            p.place(l);
            p.found = p.firstLine() + l;
            return;
        }
        p.message = if (p.search_failed) "Out of memory: not every line was searched" else "Pattern not found";
    }

    /// Fill `spans` with the byte ranges of line `g` to highlight.
    fn matchSpans(p: *Pager, finder: ?*posixre.Finder, g: usize) void {
        p.spans.clearRetainingCapacity();
        if (p.pattern.items.len == 0 or p.invert or !p.highlight_on) return;
        if (p.opts.highlight == .none or (p.opts.highlight == .last and p.found != g)) return;
        if (!p.literal and finder == null) return;
        const raw = p.anyLine(g);
        const hay = p.searchText(raw) orelse return;
        var from: usize = 0;
        while (from <= hay.len) {
            const m = p.matchIn(finder, hay, from) orelse break;
            if (m[1] == m[0]) {
                from = m[0] + 1;
                continue;
            }
            var a = m[0];
            var b = m[1];
            if (p.origin.items.len > 0) {
                a = p.origin.items[m[0]];
                b = p.origin.items[m[1] - 1] + 1;
            }
            p.spans.append(p.gpa, .{ a, b }) catch return;
            from = m[1];
        }
    }

    /// The hyperlink open at byte `upto` of `ln`, to restore on a wrapped
    /// row; empty when there is none.
    fn activeLink(ln: []const u8, upto: usize) []const u8 {
        var link: []const u8 = "";
        var i: usize = 0;
        while (i < upto) {
            const e = escLen(ln[i..upto]);
            if (e == 0) {
                i += 1;
                continue;
            }
            const seq = ln[i .. i + e];
            i += e;
            if (seq[1] != ']') continue;
            // ESC ] 8 ; params ; URI end: an empty URI closes the link.
            const semi = std.mem.indexOfScalarPos(u8, seq, 1 + link_start.len, ';') orelse continue;
            const first = seq[semi + 1];
            link = if (first == 0x07 or first == 0x1b) "" else seq;
        }
        return link;
    }

    /// The control sequences that are in effect at byte `upto` of `ln`
    /// (colours set earlier in the line), to restore on a wrapped row.
    fn activeStyle(ln: []const u8, upto: usize, buf: []u8) []const u8 {
        var len: usize = 0;
        var i: usize = 0;
        while (i < upto) {
            const e = escLen(ln[i..upto]);
            if (e == 0) {
                i += 1;
                continue;
            }
            const seq = ln[i .. i + e];
            i += e;
            if (seq[seq.len - 1] != 'm') continue;
            if (seq.len <= 4 and (seq.len == 3 or seq[2] == '0')) {
                len = 0; // ESC[m or ESC[0m resets
                continue;
            }
            if (len + seq.len <= buf.len) {
                @memcpy(buf[len .. len + seq.len], seq);
                len += seq.len;
            }
        }
        return buf[0..len];
    }

    /// Whether nothing in `s` takes room.
    fn onlyEscapes(p: *const Pager, s: []const u8) bool {
        var i: usize = 0;
        while (i < s.len) {
            const e = if (p.opts.raw) escLen(s[i..]) else 0;
            if (e > 0) {
                i += e;
                continue;
            }
            // A combining character takes no column either.
            const u = plainUnit(s[i..], 0, p.opts.tab_width);
            if (u.width != 0) break;
            i += u.len;
        }
        return i == s.len;
    }

    /// Write bytes [start, end) of `ln` as one screen row: tabs expanded,
    /// control characters as ^X (C1 controls as <U+009B>, bytes that are not
    /// UTF-8 as <9B>), colours passed with `raw`, clipped at the row width,
    /// `spans` of `ln` highlighted, the first `skip` columns left out.
    fn emitRow(p: *const Pager, w: *Io.Writer, ln: []const u8, start: usize, end: usize, spans: []const [2]usize, skip: usize) Io.Writer.Error!void {
        const width = p.textCols();
        var col: usize = 0;
        var i = start;
        var span: usize = 0;
        var lit = false;
        defer if (lit) w.writeAll("\x1b[27m") catch {};
        while (i < end) {
            if (p.opts.raw) {
                const e = escLen(ln[i..end]);
                if (e > 0) {
                    try w.writeAll(ln[i .. i + e]);
                    i += e;
                    continue;
                }
            }
            const u = p.unitAt(ln[i..], col);
            // Columns to the left of the window.
            if (col < skip) {
                col += u.width;
                i += u.len;
                if (col > skip) try w.splatByteAll(' ', col - skip);
                continue;
            }
            // Blanks carried past the edge by word wrapping are not drawn.
            if (p.opts.word_wrap and !p.opts.chop and col + u.width > width and col > 0) break;
            // A line that goes on past the edge ends in '>'.
            if (p.opts.chop) {
                const used = col - skip + u.width;
                if (used > width or (used == width and !p.onlyEscapes(ln[i + u.len .. end]))) {
                    try w.splatByteAll(' ', width - 1 -| (col - skip));
                    try w.writeByte('>');
                    break;
                }
            }
            while (span < spans.len and spans[span][1] <= i) span += 1;
            const inside = span < spans.len and spans[span][0] < i + u.len;
            if (inside != lit) {
                try w.writeAll(if (inside) "\x1b[7m" else "\x1b[27m");
                lit = inside;
            }
            const b = ln[i];
            if (u.bold) try w.writeAll("\x1b[1m");
            if (u.underline) try w.writeAll("\x1b[4m");
            defer {
                if (u.bold) w.writeAll("\x1b[22m") catch {};
                if (u.underline) w.writeAll("\x1b[24m") catch {};
            }
            switch (u.form) {
                .text => try w.writeAll(ln[i + u.at ..][0..plainUnit(ln[i + u.at ..], col, p.opts.tab_width).len]),
                .tab => try w.splatByteAll(' ', u.width),
                .caret => {
                    try w.writeByte('^');
                    try w.writeByte(if (b == 0x7f) '?' else b + '@');
                },
                .code => try w.print("<U+{X:0>4}>", .{unicode.decode(ln[i..], 0).cp}),
                .byte => try w.print("<{X:0>2}>", .{b}),
            }
            col += u.width;
            i += u.len;
        }
    }

    /// Write all the lines to a screen that is not being paged (less -F):
    /// each as `render` would show it, one after another, with no cursor
    /// positioning and the terminal left to wrap them.
    pub fn print(p: *const Pager, w: *Io.Writer) Io.Writer.Error!void {
        const total = p.starts.items.len;
        for (0..total) |i| {
            const ln = p.anyLine(i);
            if (p.opts.squeeze and i > 0 and ln.len == 0 and p.anyLine(i - 1).len == 0) continue;
            if (p.opts.numbers) try w.print("\x1b[90m{d: >7} \x1b[0m", .{i + 1});
            try p.emitRow(w, ln, 0, ln.len, &.{}, 0);
            if (p.opts.raw and std.mem.indexOfScalar(u8, ln, 0x1b) != null) try w.writeAll("\x1b[0m");
            if (p.opts.raw and hasLink(ln)) try w.writeAll(link_end);
            // The last line may still be without its newline.
            if (i + 1 < total or p.at_line_start) try w.writeByte('\n');
        }
    }

    /// One screen row of line `at.line`.
    fn drawRow(p: *Pager, w: *Io.Writer, finder: ?*posixre.Finder, at: Pos) Io.Writer.Error!void {
        const ln = p.line(at.line);
        const g = p.firstLine() + at.line;
        // Where does this screen row start and end inside the line?
        const start = if (p.opts.chop) 0 else p.findRow(&p.drawn, at.line, at.sub).at;
        const end = if (p.opts.chop) ln.len else p.rowEnd(ln, start);
        p.matchSpans(finder, g);
        if (p.opts.status_column) {
            var sign: u8 = ' ';
            for (p.marks, 0..) |m, i| if (m) |mark| {
                if (mark.file == p.file and mark.line == at.line) sign = if (i < 26) 'a' + @as(u8, @intCast(i)) else 'A' + @as(u8, @intCast(i - 26));
            };
            if (sign == ' ' and p.spans.items.len > 0) sign = '*';
            if (at.sub != 0) sign = ' ';
            try w.print("{c} ", .{sign});
        }
        if (p.opts.numbers) {
            if (at.sub == 0) try w.print("\x1b[90m{d: >7} \x1b[0m", .{at.line + 1}) else try w.splatByteAll(' ', number_cols);
        }
        if (p.unread == g and at.sub == 0) try w.writeAll("\x1b[1m");
        if (start > 0 and p.opts.raw) {
            var sb: [256]u8 = undefined;
            try w.writeAll(activeStyle(ln, start, &sb));
            try w.writeAll(activeLink(ln, start));
        }
        try p.emitRow(w, ln, start, end, p.spans.items, if (p.opts.chop) p.shift else 0);
        try w.writeAll("\x1b[0m");
        if (p.opts.raw and hasLink(ln)) try w.writeAll(link_end);
    }

    /// Draw the whole frame at the top of the screen: the visible rows and
    /// the status row.
    pub fn render(p: *Pager, w: *Io.Writer) Io.Writer.Error!void {
        p.belowHeader();
        try w.writeAll("\x1b[H");
        var finder: ?posixre.Finder = if (p.compiled) |*c| posixre.Finder.init(p.gpa, c) catch null else null;
        defer if (finder) |*f| f.deinit();
        const fp: ?*posixre.Finder = if (finder) |*f| f else null;
        // Header lines stay put, one row each.
        for (0..p.headerRows()) |i| {
            try w.writeAll("\x1b[K");
            if (i < p.lineCount()) try p.drawRow(w, fp, .{ .line = i, .sub = 0 });
            try w.writeAll("\r\n");
        }
        p.settleTop();
        var pos: Pos = .{ .line = p.top, .sub = p.sub };
        var have = p.lineCount() > 0 and !p.skipped(pos.line);
        for (0..p.body()) |_| {
            // Clear the row before drawing it: line wrapping is off, so after
            // a full row the cursor is still on the last column, and clearing
            // then would erase the character there.
            try w.writeAll("\x1b[K");
            if (have) {
                try p.drawRow(w, fp, pos);
                have = p.stepDown(&pos);
            } else if (!p.opts.no_tilde) try w.writeAll("~");
            try w.writeAll("\r\n");
        }
        try w.writeAll("\x1b[K");
        try p.drawStatus(w);
    }

    fn drawStatus(p: *Pager, w: *Io.Writer) Io.Writer.Error!void {
        if (p.mode == .input) {
            if (p.input_invert) try w.writeAll("Non-match ");
            if (p.input_literal) try w.writeAll("Literal ");
            try w.writeAll(switch (p.input_kind) {
                .search => if (p.forward) "/" else "?",
                .filter => "&/",
                .shell => "!",
                .pshell => "#",
                .mark => "|mark: ",
                .pipe => "!",
                .tag => "tag: ",
                .examine => "Examine: ",
                .save => "log file: ",
                .answer => p.question,
                .brackets => "Brackets: ",
            });
            // (A completed file name may hold control characters.)
            try w.print("{f}", .{quote.Visible{ .name = p.input.items }});
        } else if (p.message.len > 0) {
            try w.print("\x1b[7m{f}\x1b[0m", .{quote.Visible{ .name = p.message }});
        } else if (p.note.len > 0) {
            if (p.filters.items.len > 0) try w.writeAll("& ");
            try w.print("\x1b[7m{f} {s}\x1b[0m", .{ quote.Visible{ .name = p.name }, p.note });
        } else if (p.pending == .colon) {
            try w.writeAll(" :");
        } else if (p.count) |n| {
            try w.print(":{d}", .{n});
        } else if (p.follow) {
            if (p.opts.prompts.waiting) |fmt| return p.drawPrompt(w, fmt);
            try w.writeAll(if (p.atBottom())
                "\x1b[7mWaiting for data... (^X or ^C to stop)\x1b[0m"
            else
                "\x1b[7mFollowing (G: go to the end, ^X or ^C: stop)\x1b[0m");
        } else {
            // A reminder that not every line is shown.
            if (p.filters.items.len > 0) try w.writeAll("& ");
            const custom = p.opts.prompts;
            try p.drawPrompt(w, switch (p.opts.prompt) {
                .short => custom.short orelse Prompts.default_short,
                .medium => custom.medium orelse Prompts.default_medium,
                .long => custom.long orelse Prompts.default_long,
            });
        }
    }

    /// The expansion of `fmt`, highlighted, its end kept when it is too wide;
    /// a colon when there is nothing.
    fn drawPrompt(p: *Pager, w: *Io.Writer, fmt: []const u8) Io.Writer.Error!void {
        var text = p.promptFor(fmt);
        if (text.len == 0) return w.writeByte(':');
        var width: usize = 0;
        var i: usize = 0;
        while (i < text.len) : (i += unicode.decode(text, i).len) width += 1;
        while (width > p.cols) : (width -= 1) text = text[unicode.decode(text, 0).len..];
        try w.print("\x1b[7m{f}\x1b[0m", .{quote.Visible{ .name = text }});
    }

    pub const enter_sequence = "\x1b[?1049h\x1b[?7l\x1b[2J";
    pub const leave_sequence = "\x1b[?7h\x1b[?1049l";

    /// Switch to the alternate screen with line wrapping off.
    pub fn enter(w: *Io.Writer) Io.Writer.Error!void {
        try w.writeAll(enter_sequence);
    }

    /// Back to the normal screen.
    pub fn leave(w: *Io.Writer) Io.Writer.Error!void {
        try w.writeAll(leave_sequence);
    }
};

/// How many bytes at the end of `s` begin a UTF-8 character that `s` does not
/// finish. Input shown a piece at a time keeps them for the next piece.
pub fn partialTail(s: []const u8) usize {
    var n: usize = 1;
    while (n <= @min(s.len, 3)) : (n += 1) {
        const b = s[s.len - n];
        if (b & 0xc0 == 0x80) continue;
        const need: usize = if (b >= 0xc2 and b <= 0xdf) 2 else if (b >= 0xe0 and b <= 0xef) 3 else if (b >= 0xf0 and b <= 0xf4) 4 else 0;
        return if (need > n) n else 0;
    }
    return 0;
}

test "pager: C1 controls and stray bytes are shown, not sent" {
    const gpa = std.testing.allocator;
    for ([_]bool{ false, true }) |raw| {
        var p = Pager.init(gpa, .{ .raw = raw }, 5, 80);
        defer p.deinit();
        _ = try p.append("a\xc2\x9b2J c\x9b d\xe2\x82 \xc0\xaf \xc3\xa9\xc2\xa0\n");
        var aw: Io.Writer.Allocating = .init(gpa);
        defer aw.deinit();
        try p.print(&aw.writer);
        try std.testing.expectEqualStrings("a<U+009B>2J c<9B> d<E2><82> <C0><AF> \xc3\xa9\xc2\xa0\n", aw.written());
    }
    // The replacement text takes its own width when lines wrap.
    var p = Pager.init(gpa, .{}, 5, 10);
    defer p.deinit();
    _ = try p.append("ab\xc2\x9bcd\n");
    try std.testing.expectEqual(@as(usize, 2), p.rowsOf(0));
}

test "pager: raw mode passes colours and links, nothing else" {
    const gpa = std.testing.allocator;
    const pass = [_][]const u8{ "\x1b[m", "\x1b[0m", "\x1b[31;1m", "\x1b[38:5:1m", "\x1b]8;;http://x/\x07", "\x1b]8;id=1;file:///a\x1b\\", "\x1b]8;;\x1b\\" };
    for (pass) |s| try std.testing.expectEqual(s.len, Pager.escLen(s));
    const refuse = [_][]const u8{ "\x1b[6n", "\x1b[2;1H", "\x1b[3J", "\x1b[?25l", "\x1b[?1m", "\x1b[>4;2m", "\x1b[31", "\x1b[31 hello m", "\x1bc", "\x1b]0;T\x07", "\x1b]52;c;aGk=\x07", "\x1b]8;;http://x/", "\x1b]8;;a\x1b[2J\x07", "\x1b]8;;a\nb\x07", "\x1b" };
    for (refuse) |s| try std.testing.expectEqual(@as(usize, 0), Pager.escLen(s));

    var p = Pager.init(gpa, .{ .raw = true }, 5, 80);
    defer p.deinit();
    _ = try p.append("x\x1b[6ny\x1b[31mz\x1b[3Jw\n");
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try p.print(&aw.writer);
    try std.testing.expectEqualStrings("x^[[6ny\x1b[31mz^[[3Jw\x1b[0m\n", aw.written());
}

test "pager: a link is closed at the end of a row and reopened on the next" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{ .raw = true }, 5, 4);
    defer p.deinit();
    _ = try p.append("\x1b]8;;u\x07abcdefgh\x1b]8;;\x07\n");
    p.finish();
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try p.render(&aw.writer);
    const frame = aw.written();
    try std.testing.expect(std.mem.indexOf(u8, frame, "\x1b]8;;u\x07abcd\x1b[0m\x1b]8;;\x1b\\\r\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, frame, "\x1b[K\x1b]8;;u\x07efgh") != null);
}

test "pager: search looks at the whole of a long line" {
    const gpa = std.testing.allocator;
    for ([_][]const u8{ "", "\x1b[1m" }) |style| {
        var p = Pager.init(gpa, .{ .raw = true }, 4, 80);
        defer p.deinit();
        for (0..20) |_| _ = try p.append("short\n");
        _ = try p.append(style);
        const filler: [9000]u8 = @splat('a');
        _ = try p.append(&filler);
        _ = try p.append("NEE\x1b[0mDLE\n");
        for (0..20) |_| _ = try p.append("short\n");
        p.finish();
        _ = p.key(.{ .char = '/' });
        for ("NEEDLE") |c| _ = p.key(.{ .char = c });
        _ = p.key(.enter);
        try std.testing.expectEqual(@as(usize, 20), p.top);
        try std.testing.expectEqualStrings("", p.message);
    }
}

test "pager: a line fed in pieces wraps as one fed at once" {
    const gpa = std.testing.allocator;
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);
    // Characters of every width, sequences, and some that only look like one
    // until more has come.
    const parts = [_][]const u8{ "a", "bc ", "\t", "\x01", "\xc3\xa9", "\xe2\x82\xac", "\xc2\x9b", "\xff", "\r", "\x1b[31m", "\x1b[0m", "\x1b]8;;http://x/\x07", "\x1b]8;;\x07", "\x1b[2J", "\x1b[31", "long plain text " };
    var prng = std.Random.DefaultPrng.init(7);
    const random = prng.random();
    while (text.items.len < 40000) try text.appendSlice(gpa, parts[random.uintLessThan(usize, parts.len)]);
    for ([_]bool{ false, true }) |raw| {
        var whole = Pager.init(gpa, .{ .raw = raw }, 6, 13);
        defer whole.deinit();
        _ = try whole.append(text.items);
        var pieces = Pager.init(gpa, .{ .raw = raw }, 6, 13);
        defer pieces.deinit();
        var at: usize = 0;
        while (at < text.items.len) {
            const n = @min(1 + random.uintLessThan(usize, 700), text.items.len - at);
            _ = try pieces.append(text.items[at..][0..n]);
            at += n;
            const rows = pieces.rowsOf(0);
            // The same count as from the start.
            var fresh: ?Pager.RowMark = null;
            try std.testing.expectEqual(pieces.findRow(&fresh, 0, std.math.maxInt(usize)).row + 1, rows);
            var from_start: ?Pager.RowMark = null;
            const wanted = random.uintLessThan(usize, rows);
            try std.testing.expectEqual(pieces.findRow(&from_start, 0, wanted).at, pieces.findRow(&pieces.drawn, 0, wanted).at);
        }
        try std.testing.expectEqual(whole.rowsOf(0), pieces.rowsOf(0));
    }
}

test "partial UTF-8 at the end" {
    for ([_]struct { []const u8, usize }{ .{ "", 0 }, .{ "a", 0 }, .{ "a\xc3", 1 }, .{ "a\xc3\xa9", 0 }, .{ "\xe2\x82", 2 }, .{ "\xf0\x9f\x98", 3 }, .{ "\xf0\x9f\x98\x80", 0 }, .{ "\x80\x80\x80", 0 }, .{ "\xff", 0 } }) |c| {
        try std.testing.expectEqual(c[1], partialTail(c[0]));
    }
}

test "key parser: sequences and plain keys" {
    var p: KeyParser = .{};
    try std.testing.expectEqual(@as(?Key, .{ .char = 'q' }), p.feed('q'));
    try std.testing.expectEqual(@as(?Key, null), p.feed(0x1b));
    try std.testing.expectEqual(@as(?Key, null), p.feed('['));
    try std.testing.expectEqual(@as(?Key, .up), p.feed('A'));
    try std.testing.expectEqual(@as(?Key, null), p.feed(0x1b));
    try std.testing.expectEqual(@as(?Key, null), p.feed('['));
    try std.testing.expectEqual(@as(?Key, null), p.feed('6'));
    try std.testing.expectEqual(@as(?Key, .page_down), p.feed('~'));
    try std.testing.expectEqual(@as(?Key, .interrupt), p.feed(3));
}

fn feedLines(p: *Pager, n: usize) !void {
    for (0..n) |i| {
        var b: [32]u8 = undefined;
        _ = try p.append(try std.fmt.bufPrint(&b, "line {d}\n", .{i}));
    }
}

test "pager: scrolling, ends and fits" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 11, 80); // 10 body rows
    defer p.deinit();
    try feedLines(&p, 100);
    p.finish();
    try std.testing.expectEqual(@as(usize, 100), p.lineCount());
    try std.testing.expect(!p.fits());
    try std.testing.expectEqual(Action.redraw, p.key(.{ .char = ' ' }));
    try std.testing.expectEqual(@as(usize, 10), p.top);
    _ = p.key(.{ .char = 'j' });
    try std.testing.expectEqual(@as(usize, 11), p.top);
    _ = p.key(.{ .char = 'b' });
    try std.testing.expectEqual(@as(usize, 1), p.top);
    _ = p.key(.{ .char = 'G' });
    try std.testing.expectEqual(@as(usize, 90), p.top);
    _ = p.key(.{ .char = 'j' }); // stays at the end
    try std.testing.expectEqual(@as(usize, 90), p.top);
    _ = p.key(.{ .char = 'g' });
    try std.testing.expectEqual(@as(usize, 0), p.top);
    try std.testing.expectEqual(Action.quit, p.key(.{ .char = 'q' }));

    var q = Pager.init(gpa, .{}, 11, 80);
    defer q.deinit();
    try feedLines(&q, 5);
    try std.testing.expect(q.fits());
}

test "pager: a row that fills the window is not cleared after it is drawn" {
    const gpa = std.testing.allocator;
    for ([_]bool{ false, true }) |chop| {
        var p = Pager.init(gpa, .{ .chop = chop }, 4, 10);
        defer p.deinit();
        _ = try p.append("abcdefghiZ\n");
        p.finish();
        var aw: Io.Writer.Allocating = .init(gpa);
        defer aw.deinit();
        try p.render(&aw.writer);
        try std.testing.expect(std.mem.indexOf(u8, aw.written(), "\x1b[KabcdefghiZ\x1b[0m\r\n") != null);
    }
}

test "pager: long lines wrap into rows and scroll by row" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 4, 10); // 3 body rows, 10 columns
    defer p.deinit();
    _ = try p.append("aaaaaaaaaabbbbbbbbbbcc\nsecond\nthird\nfourth\n");
    p.finish();
    try std.testing.expectEqual(@as(usize, 3), p.rowsOf(0)); // 22 bytes in 10 columns
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try p.render(&aw.writer);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "aaaaaaaaaa") != null);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "bbbbbbbbbb") != null);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "second") == null);
    _ = p.key(.down);
    try std.testing.expectEqual(@as(usize, 1), p.sub);
    _ = p.key(.{ .char = 'G' });
    aw.clearRetainingCapacity();
    try p.render(&aw.writer);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "fourth") != null);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "(END)") != null);
}

test "pager: chop clips at the width" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{ .chop = true }, 3, 5);
    defer p.deinit();
    _ = try p.append("0123456789\nxy\n");
    p.finish();
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try p.render(&aw.writer);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "0123>\x1b") != null);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "56789") == null);
}

test "pager: wide characters take two columns, combining ones none" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 6, 4);
    defer p.deinit();
    _ = try p.append("\u{65e5}\u{672c}\u{8a9e}\nabcde\u{301}\nabc\u{65e5}\n");
    p.finish();
    try std.testing.expectEqual(@as(usize, 2), p.rowsOf(0));
    try std.testing.expectEqual(@as(usize, 2), p.rowsOf(1));
    try std.testing.expectEqual(@as(usize, 2), p.rowsOf(2));
    var c = Pager.init(gpa, .{ .chop = true }, 3, 4);
    defer c.deinit();
    _ = try c.append("abcd\u{301}\n");
    c.finish();
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try c.render(&aw.writer);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "abcd\u{301}") != null);
}

test "pager: program keys do nothing unless the caller asks; & filters" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 6, 20);
    defer p.deinit();
    _ = try p.append("one\ntwo\nthree\n");
    p.finish();
    for ("v!#|tT:t-t") |c| _ = p.key(.{ .char = c });
    try std.testing.expect(p.request == null and p.mode == .browse);
    for ("&t") |c| _ = p.key(.{ .char = c });
    _ = p.key(.enter);
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try p.render(&aw.writer);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "one") == null);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "three") != null);
    _ = p.key(.{ .char = '&' });
    _ = p.key(.enter);
    _ = p.key(.{ .char = 'g' });
    aw.clearRetainingCapacity();
    try p.render(&aw.writer);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "one") != null);

    var h = Pager.init(gpa, .{ .host_commands = true }, 6, 20);
    defer h.deinit();
    _ = try h.append("one\n");
    h.finish();
    for ("!ls") |c| _ = h.key(.{ .char = c });
    _ = h.key(.enter);
    try std.testing.expectEqualStrings("ls", h.request.?.shell.command);
}

test "pager: colour escapes cost no width and are restored on wrapped rows" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{ .raw = true }, 4, 6);
    defer p.deinit();
    _ = try p.append("\x1b[31mabcdefghij\x1b[0m\n");
    p.finish();
    try std.testing.expectEqual(@as(usize, 2), p.rowsOf(0));
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try p.render(&aw.writer);
    // The second row starts with the colour again.
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "\x1b[31mghij") != null);
}

test "pager: growing input and follow" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 4, 80);
    defer p.deinit();
    try std.testing.expect(try p.append("one\n"));
    try std.testing.expect(try p.append("two\n")); // screen not full yet: redraw
    _ = try p.append("three\nfour\nfive\n");
    try std.testing.expect(!(try p.append("six\n"))); // full and not following: no redraw
    _ = p.key(.{ .char = 'F' });
    try std.testing.expect(p.follow);
    try std.testing.expect(try p.append("seven\n"));
    try std.testing.expectEqual(@as(usize, 4), p.top); // 7 lines, 3 body rows
    // Scrolling back keeps following, and the view stays where it was put.
    _ = p.key(.up);
    try std.testing.expect(p.follow);
    try std.testing.expectEqual(@as(usize, 3), p.top);
    try std.testing.expect(!(try p.append("eight\n")));
    try std.testing.expectEqual(@as(usize, 3), p.top);
    // Back at the end, the view moves with the data again.
    _ = p.key(.{ .char = 'G' });
    try std.testing.expect(try p.append("nine\n"));
    try std.testing.expectEqual(@as(usize, 6), p.top);
    // A growing file is still followed at its present end; a stream is not.
    p.growing = true;
    p.finish();
    try std.testing.expect(p.follow);
    try std.testing.expectEqual(Action.redraw, p.key(.interrupt)); // ends following only
    try std.testing.expect(!p.follow);
    _ = p.key(.{ .char = 'F' });
    _ = p.key(.{ .char = 0x18 }); // ^X
    try std.testing.expect(!p.follow);
    _ = p.key(.{ .char = 'F' });
    try std.testing.expectEqual(Action.quit, p.key(.{ .char = 'q' }));
    p.follow = false;
    p.growing = false;
    // A partial line keeps growing in place.
    _ = try p.append("par");
    _ = try p.append("tial\n");
    try std.testing.expectEqual(@as(usize, 10), p.lineCount());
    try std.testing.expectEqualStrings("partial", p.line(9));
}

test "pager: search ignores escape sequences, smart case, no wrap" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{ .case = .smart, .raw = true }, 3, 80); // 2 body rows
    defer p.deinit();
    _ = try p.append("alpha\n\x1b[31mbe\x1b[0mta\nGamma\nalpha again\n");
    p.finish();
    _ = p.key(.{ .char = '/' });
    for ("beta") |c| _ = p.key(.{ .char = c });
    _ = p.key(.enter);
    try std.testing.expectEqual(@as(usize, 1), p.top);
    _ = p.key(.{ .char = '/' });
    for ("gamma") |c| _ = p.key(.{ .char = c }); // lower case: ignores case
    _ = p.key(.enter);
    try std.testing.expectEqual(@as(usize, 2), p.top);
    _ = p.key(.{ .char = '/' });
    for ("zzz") |c| _ = p.key(.{ .char = c });
    _ = p.key(.enter);
    try std.testing.expectEqualStrings("Pattern not found", p.message);
}

test "pager: printing without paging filters like a drawn row" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 10, 80);
    defer p.deinit();
    _ = try p.append("a\x1b]0;t\x07\rb\r\n\x1b[2Jend");
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try p.print(&aw.writer);
    try std.testing.expectEqualStrings("a^[]0;t^G^Mb\n^[[2Jend", aw.written());
}

test "pager: control characters are shown as ^X without raw" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 3, 80);
    defer p.deinit();
    _ = try p.append("a\x1bb\tc\n");
    p.finish();
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try p.render(&aw.writer);
    try std.testing.expect(std.mem.indexOf(u8, aw.written(), "a^[b ") != null);
}

fn frameOf(p: *Pager, aw: *Io.Writer.Allocating) ![]const u8 {
    aw.clearRetainingCapacity();
    try p.render(&aw.writer);
    return aw.written();
}

fn typeKeys(p: *Pager, keys: []const u8) void {
    for (keys) |c| _ = if (c == '\n') p.key(.enter) else p.key(.{ .char = c });
}

test "pager: matches are highlighted, through colours and overstrikes" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{ .raw = true }, 6, 40);
    defer p.deinit();
    _ = try p.append("one two three\n\x1b[31mtw\x1b[0mo\nN\x08NA\x08A _\x08u\n");
    p.finish();
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    typeKeys(&p, "/tw.|NA\n");
    var frame = try frameOf(&p, &aw);
    try std.testing.expect(std.mem.indexOf(u8, frame, "one \x1b[7mtwo\x1b[27m three") != null);
    try std.testing.expect(std.mem.indexOf(u8, frame, "\x1b[31m\x1b[7mtw\x1b[0m") != null);
    // Overstruck letters are bold or underlined, and matched as written.
    try std.testing.expect(std.mem.indexOf(u8, frame, "\x1b[7m\x1b[1mN\x1b[22m\x1b[1mA\x1b[22m\x1b[27m \x1b[4mu\x1b[24m") != null);
    // ESC-u turns the highlighting off.
    _ = p.key(.{ .meta = 'u' });
    frame = try frameOf(&p, &aw);
    try std.testing.expect(std.mem.indexOf(u8, frame, "\x1b[7mtwo") == null);
}

test "pager: a bad pattern is reported, a literal one needs no syntax" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 3, 40);
    defer p.deinit();
    _ = try p.append("a\nb\nc\nx(y\n");
    p.finish();
    typeKeys(&p, "/(\n");
    try std.testing.expectEqualStrings("Invalid pattern", p.message);
    typeKeys(&p, "/\x12x(\n");
    try std.testing.expectEqual(@as(usize, 3), p.top);
}

test "pager: searching as the pattern is typed, and giving up" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{ .incremental = true }, 3, 40);
    defer p.deinit();
    _ = try p.append("a\nb\nzed\nzulu\n");
    p.finish();
    typeKeys(&p, "/zu");
    try std.testing.expectEqual(@as(usize, 3), p.top);
    _ = p.key(.backspace);
    try std.testing.expectEqual(@as(usize, 2), p.top);
    _ = p.key(.escape);
    try std.testing.expectEqual(@as(usize, 0), p.top);
}

test "pager: commands from outside, and quitting at the end" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{ .quit_at_end = .second }, 5, 40);
    defer p.deinit();
    for (0..20) |i| {
        var b: [16]u8 = undefined;
        _ = try p.append(try std.fmt.bufPrint(&b, "n{d}\n", .{i}));
    }
    p.finish();
    _ = p.command("7");
    try std.testing.expectEqual(@as(usize, 6), p.top);
    _ = p.command("/n12");
    try std.testing.expectEqual(@as(usize, 12), p.top);
    try std.testing.expectEqual(Action.redraw, p.command("G"));
    try std.testing.expectEqual(Action.quit, p.key(.{ .char = ' ' }));
    try std.testing.expectEqual(Action.quit, p.command("ZZ"));
}

test "pager: mouse wheel and meta keys" {
    var k: KeyParser = .{};
    for ("\x1b[<64;1;1") |b| try std.testing.expectEqual(@as(?Key, null), k.feed(b));
    try std.testing.expectEqual(@as(?Key, .wheel_up), k.feed('M'));
    for ("\x1b[<65;10;2") |b| _ = k.feed(b);
    try std.testing.expectEqual(@as(?Key, .wheel_down), k.feed('M'));
    _ = k.feed(0x1b);
    try std.testing.expectEqual(@as(?Key, .{ .meta = 'u' }), k.feed('u'));
}

test "pager: prompt strings, their conditions and items" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 5, 80);
    defer p.deinit();
    p.name = "f";
    _ = try p.append("a\nb\nc\nd\ne\nf\ng\nh\n");
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    const cases = [_][2][]const u8{
        .{ "%f %lt-%lb ?e(END):more. %L", "f 1-4 more ?" },
        .{ "?a(a)x?a(a2).", "" },
        .{ "?n?f%f.\\:..%t|", "f:|" },
        .{ "a.b:c.d:e", "abd" },
        .{ "%z%%x?q(q):no.", "xno" },
    };
    for (cases) |c| {
        out.clearRetainingCapacity();
        try p.expandPrompt(c[0], .{}, gpa, &out);
        try std.testing.expectEqualStrings(c[1], out.items);
    }
    p.finish();
    out.clearRetainingCapacity();
    try p.expandPrompt("%L %B %pB %PB %dt/%D ?e(END):%lB.", .{}, gpa, &out);
    try std.testing.expectEqualStrings("8 16 50 56 1/2 5", out.items);
}

test "pager: brackets go to their partner" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{}, 4, 40);
    defer p.deinit();
    _ = try p.append("x { (\n1\n2\n3\n4\n{ }\n5\n) } y\n6\n7\n8\n9\n");
    p.finish();
    _ = p.key(.{ .char = '{' });
    try std.testing.expectEqual(@as(usize, 5), p.top);
    // The last bracket's partner, from the bottom line to the top one.
    _ = p.key(.{ .char = '}' });
    try std.testing.expectEqualStrings("x { (", p.line(p.top));
    _ = p.command("2{");
    try std.testing.expectEqualStrings("No bracket in top line", p.message);
    for ([_]Key{ .{ .meta = 0x06 }, .{ .char = '(' }, .{ .char = ')' } }) |k| _ = p.key(k);
    try std.testing.expectEqual(@as(usize, 5), p.top);
}

test "pager: a file inserted after the shown one" {
    const gpa = std.testing.allocator;
    var p = Pager.init(gpa, .{ .host_commands = true }, 5, 40);
    defer p.deinit();
    try p.addFile("a");
    _ = try p.append("a1\n");
    try p.addFile("c");
    _ = try p.append("c1\n");
    p.finish();
    try p.insertFile("b", "b1\nb2\n");
    try std.testing.expectEqualStrings("b1\nb2\n", p.linesBytes(0, 9));
    try std.testing.expect(p.showFile(2));
    try std.testing.expectEqualStrings("c1\n", p.linesBytes(0, 9));
    try std.testing.expect(p.showFile(0));
    try std.testing.expectEqualStrings("a1\n", p.linesBytes(0, 9));
}
