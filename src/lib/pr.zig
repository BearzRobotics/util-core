// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The page and column layout of `pr`.
//!
//! The pieces, from the input side to the output side:
//!
//!  * `Source` hands out the bytes of one input.
//!  * `renderLine` turns one input line into the bytes of one column cell:
//!    expanding tabs, spelling out control characters, truncating and putting
//!    the line number in front. Cells go either straight to the output or,
//!    when columns are filled downwards, into a buffer holding one page.
//!  * `Cursor` is the output side: it knows the print position and holds back
//!    blanks so that they can be written as tabs, or not at all at a line end.
//!  * `Document` arranges rows and columns into pages.
//!
//! Only down-the-page columns need a page held in memory; everything else is
//! written as it is read, so the input and its lines may be endless.
//!
//! Sources: POSIX.1-2024 `pr`, the GNU coreutils manual and man page for `pr`,
//! and the observed behaviour of the installed programs. No GNU source code
//! was used.

const std = @import("std");
const common = @import("common.zig");
const tzmod = @import("../tz.zig");
const strftime = @import("../strftime.zig");
const sys = @import("../sys.zig");
const Io = std.Io;

pub const Env = common.Env;

/// The page layout settings; the defaults are GNU's.
pub const Options = struct {
    parallel_files: bool = false,

    explicit_columns: bool = false,

    extremities: bool = true,

    keep_ff: bool = false,

    use_form_feed: bool = false,

    print_across_flag: bool = false,

    storing_columns: bool = true,

    balance_columns: bool = false,

    lines_per_page: i32 = 66,

    chars_per_line: i32 = 72,

    truncate_lines: bool = false,

    join_lines: bool = false,

    untabify_input: bool = false,

    input_tab_char: u8 = '\t',

    chars_per_input_tab: i32 = 8,

    tabify_output: bool = false,

    output_tab_char: u8 = '\t',

    chars_per_output_tab: i32 = 8,

    chars_per_margin: i32 = 0,

    columns: i32 = 1,

    /// 0 means page 1.
    first_page_number: u64 = 0,

    last_page_number: u64 = std.math.maxInt(u64),

    numbered_lines: bool = false,

    number_separator: u8 = '\t',

    skip_count: bool = true,

    start_line_num: i32 = 1,

    chars_per_number: i32 = 5,

    use_esc_sequence: bool = false,

    use_cntrl_prefix: bool = false,

    double_space: bool = false,

    /// -r: do not report files that cannot be opened.
    ignore_failed_opens: bool = false,

    use_col_separator: bool = false,

    col_sep_string: []const u8 = "",

    col_sep_length: i32 = 0,

    /// -h: replaces the file name in the page header.
    custom_header: ?[]const u8 = null,

    /// -D: strftime format of the header date.
    date_format: ?[]const u8 = null,

    /// When set, standard input ("-" or no operand) is read from this buffer
    /// instead of the process's standard input (used by `diff -l`).
    stdin_data: ?[]const u8 = null,
};

pub const Event = union(enum) {
    page_width_too_narrow,

    /// A file could not be opened (not sent with -r).
    open_failed: struct { name: []const u8, err: anyerror },

    /// Reading a file failed. Sent when printing reaches the point where it
    /// did; nothing more is printed.
    read_failed: struct { name: []const u8, err: anyerror },

    start_page_exceeds: struct { page: u64, count: u64 },

    page_number_overflow,

    /// Lines per page, columns and column width are too large to lay out.
    integer_overflow,
};

pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// Some file could not be opened, or printing stopped on an error.
    failed: bool = false,
};

pub const Error = error{ OutOfMemory, WriteFailed };

/// Tab stops of an input TAB when no other width applies, and of the
/// separator after a line number.
const tab_stop = 8;
const header_lines = 5;
const footer_lines = 5;
const default_date_format = "%Y-%m-%d %H:%M";

/// What ended a line, or why an input has no more lines for this page.
const Term = enum { newline, form_feed, end };

const ReadError = error{ReadFailed};

/// The bytes of one input. Standard input is a single Source however often it
/// is named.
const Source = struct {
    io: Io,
    file: ?Io.File,
    /// The bytes not yet handed out: part of `buffer`, or of the caller's
    /// `stdin_data`.
    pending: []const u8 = "",
    finished: bool = false,
    failure: anyerror = error.Unexpected,
    buffer: [16 * 1024]u8 = undefined,

    fn peek(s: *Source) ReadError!?u8 {
        if (s.pending.len == 0) {
            if (s.finished) return null;
            const file = s.file orelse return null;
            const n = common.readChunk(s.io, file, &s.buffer) catch |e| {
                s.failure = e;
                return error.ReadFailed;
            };
            if (n == 0) {
                s.finished = true;
                return null;
            }
            s.pending = s.buffer[0..n];
        }
        return s.pending[0];
    }

    fn take(s: *Source) ReadError!?u8 {
        const byte = try s.peek() orelse return null;
        s.pending = s.pending[1..];
        return byte;
    }

    /// After a form feed: the newline right behind it belongs to it.
    fn takeNewline(s: *Source) ReadError!void {
        if (try s.peek() == '\n') _ = try s.take();
    }
};

/// One column's worth of input: a file with -m, otherwise the file being
/// printed.
const Input = struct {
    source: *Source,
    /// The name used in diagnostics.
    name: []const u8,
    /// Set once this input has nothing more for the current page.
    over: ?Term = null,
    /// Its line in the current row, if it had one.
    in_row: bool = false,
    /// A form feed standing by itself ended its page.
    bare_feed: bool = false,
    /// With -m: `bare_feed` as the rows before have seen it.
    fed_before: bool = false,
    /// With -m: this file is still to pass over a form feed (see `hasLine`).
    armed: bool = false,

    /// Whether another line for this page follows. A form feed standing where
    /// a line would start is consumed here.
    /// `pass` says to skip a form feed found first.
    fn hasLine(in: *Input, pass: bool) ReadError!bool {
        if (in.over != null) return false;
        if (pass and try in.source.peek() == '\x0c') {
            _ = try in.source.take();
            try in.source.takeNewline();
        }
        const byte = try in.source.peek() orelse {
            in.over = .end;
            return false;
        };
        if (byte != '\x0c') return true;
        _ = try in.source.take();
        try in.source.takeNewline();
        in.over = .form_feed;
        in.bare_feed = true;
        return false;
    }

    fn end(in: *Input, term: Term) void {
        if (term != .newline) in.over = term;
    }
};

/// The output and the position reached on the current line. With `tabify`,
/// blanks are only counted until something else follows. The count may be
/// negative: text that overran its column is made up for by writing fewer of
/// the blanks that come after it.
const Cursor = struct {
    w: *Io.Writer,
    tabify: bool,
    tab_char: u8,
    tab_width: i64,
    column: i64 = 0,
    blanks: i64 = 0,

    fn spaces(c: *Cursor, n: i64) Error!void {
        if (c.tabify) {
            c.blanks += n;
        } else if (n > 0) {
            try repeat(c.w, ' ', n);
            c.column += n;
        }
    }

    /// Blank out up to print position `target`.
    fn padTo(c: *Cursor, target: i64) Error!void {
        try c.spaces(target - c.column - c.blanks);
    }

    fn nextStop(c: *const Cursor) i64 {
        return c.column - @mod(c.column, c.tab_width) + c.tab_width;
    }

    /// Write the blanks held back. A run of two or more uses tabs as far as
    /// the tab stops allow.
    fn flush(c: *Cursor) Error!void {
        if (c.blanks <= 0) return;
        const target = c.column + c.blanks;
        // The last single position is always a space.
        while (target - c.column > 1 and c.nextStop() <= target) {
            try c.w.writeByte(c.tab_char);
            c.column = c.nextStop();
        }
        try repeat(c.w, ' ', target - c.column);
        c.column = target;
        c.blanks = 0;
    }

    /// Write a byte that takes up `advance` positions.
    fn put(c: *Cursor, byte: u8, advance: i64) Error!void {
        try c.flush();
        try c.w.writeByte(byte);
        c.column += advance;
    }

    /// A byte of a column's text.
    fn text(c: *Cursor, byte: u8) Error!void {
        if (byte == ' ') return c.spaces(1);
        try c.put(byte, if (std.ascii.isPrint(byte)) 1 else if (byte == '\x08') -1 else 0);
    }

    /// The TAB after a line number, where it is written as such.
    fn numberTab(c: *Cursor) Error!void {
        try c.flush();
        try c.put('\t', c.nextStop() - c.column);
    }

    fn newline(c: *Cursor) Error!void {
        try c.w.writeByte('\n');
        c.column = 0;
        c.blanks = 0;
    }
};

fn repeat(w: *Io.Writer, byte: u8, count: i64) Error!void {
    if (count <= 0) return;
    var block: [64]u8 = undefined;
    @memset(&block, byte);
    var left: u64 = @intCast(count);
    while (left > 0) {
        const n: usize = @intCast(@min(left, block.len));
        try w.writeAll(block[0..n]);
        left -= n;
    }
}

/// The measurements shared by every file of a run.
const Layout = struct {
    /// Columns side by side.
    columns: usize,
    /// Width of a column; for -m the line number is not part of it.
    width: i64,
    separator: []const u8,
    separator_width: i64,
    /// A separator was asked for.
    explicit_separator: bool,
    /// More than one column was asked for.
    several: bool,
    margin: i64,
    merge: bool,
    /// Columns are filled down the page, which must therefore be held.
    down: bool,
    /// Columns start at fixed positions.
    aligned: bool,
    truncate: bool,
    expand_tabs: bool,
    input_tab: u8,
    input_tab_width: i64,
    numbered: bool,
    number_digits: i64,
    /// Positions a line number and its separator take up.
    number_width: i64,
    number_separator: u8,
    show_octal: bool,
    show_caret: bool,
    /// Lines of text (rows) on a page.
    rows: u64,
    /// Pages have a header and are filled out to their length.
    paged: bool,
    double: bool,
    form_feed_ends_page: bool,
    /// Without pagination, form feeds of the input are passed on.
    keep_form_feeds: bool,

    fn numberWidth(opts: Options) i64 {
        const digits: i64 = opts.chars_per_number;
        return digits + if (opts.number_separator == '\t') tab_stop - @rem(digits, tab_stop) else 1;
    }

    /// The width of one of `count` columns, from the page width; below 1 the
    /// page is too narrow.
    fn columnWidth(opts: Options, count: i64) i64 {
        var room: i64 = opts.chars_per_line;
        room -= (count - 1) *| separatorWidth(opts);
        if (opts.parallel_files and opts.numbered_lines) room -= numberWidth(opts);
        return @divTrunc(room, count);
    }

    /// What goes between columns. A single TAB given for columns that are
    /// not joined stands for a blank.
    fn separatorText(opts: Options) []const u8 {
        if (!opts.use_col_separator) return if (opts.join_lines) "\t" else " ";
        if (!opts.join_lines and std.mem.eql(u8, opts.col_sep_string, "\t")) return " ";
        return opts.col_sep_string;
    }

    fn separatorWidth(opts: Options) i64 {
        return if (opts.use_col_separator) opts.col_sep_length else 1;
    }

    /// `columns` is the number actually printed. `several` says whether more
    /// than one was asked for, which with -m is not the same when a file did
    /// not open; `width` was worked out from the number asked for too.
    fn init(opts: Options, columns: usize, several: bool, width: i64) Layout {
        const paged = opts.extremities and opts.lines_per_page > header_lines + footer_lines;
        var rows: i64 = opts.lines_per_page;
        if (paged) rows -= header_lines + footer_lines;
        if (opts.double_space) rows = @max(1, @divTrunc(rows, 2));
        return .{
            .columns = columns,
            .width = width,
            .separator = separatorText(opts),
            .separator_width = separatorWidth(opts),
            .explicit_separator = opts.use_col_separator,
            .several = several,
            .margin = opts.chars_per_margin,
            .merge = opts.parallel_files,
            .down = columns > 1 and opts.storing_columns and !opts.parallel_files and !opts.print_across_flag,
            .aligned = !opts.join_lines,
            .truncate = !opts.join_lines and (several or opts.truncate_lines),
            // Columns need their tabs expanded, unless they are merely
            // joined by TABs.
            .expand_tabs = opts.untabify_input or (several and
                !(opts.join_lines and std.mem.eql(u8, separatorText(opts), "\t"))),
            .input_tab = opts.input_tab_char,
            .input_tab_width = opts.chars_per_input_tab,
            .numbered = opts.numbered_lines,
            .number_digits = opts.chars_per_number,
            .number_width = numberWidth(opts),
            .number_separator = opts.number_separator,
            .show_octal = opts.use_esc_sequence,
            .show_caret = opts.use_cntrl_prefix,
            .rows = @intCast(@max(1, rows)),
            .paged = paged,
            .double = opts.double_space,
            .form_feed_ends_page = opts.use_form_feed,
            .keep_form_feeds = opts.keep_ff or opts.lines_per_page <= header_lines + footer_lines,
        };
    }

    /// Where the text of column `index` begins on the printed line.
    fn columnStart(l: *const Layout, index: usize) i64 {
        const before: i64 = if (l.merge and l.numbered) l.number_width else 0;
        return l.margin + before + @as(i64, @intCast(index)) *| (l.width +| l.separator_width);
    }
};

/// What one input byte looks like on the page.
const Glyph = union(enum) {
    /// The byte itself.
    byte: u8,
    blanks,
    /// A spelled-out form such as ^A or \001.
    spelled: [4]u8,
};

const Shape = struct { glyph: Glyph, width: i64 };

/// How `byte` is shown when it comes at position `at` of its column.
fn shape(l: *const Layout, byte: u8, at: i64) Shape {
    if (l.expand_tabs and (byte == l.input_tab or byte == '\t')) {
        const stop: i64 = if (byte == l.input_tab) l.input_tab_width else tab_stop;
        return .{ .glyph = .blanks, .width = stop - @mod(at, stop) };
    }
    if (byte == '\t') return .{ .glyph = .{ .byte = byte }, .width = tab_stop - @mod(at, tab_stop) };
    if (std.ascii.isPrint(byte)) return .{ .glyph = .{ .byte = byte }, .width = 1 };
    if (l.show_octal or (l.show_caret and byte >= 0x80)) {
        return .{
            .glyph = .{ .spelled = .{ '\\', '0' + (byte >> 6), '0' + (byte >> 3 & 7), '0' + (byte & 7) } },
            .width = 4,
        };
    }
    if (l.show_caret) return .{ .glyph = .{ .spelled = .{ '^', byte ^ 0x40, 0, 0 } }, .width = 2 };
    return .{ .glyph = .{ .byte = byte }, .width = if (byte == '\x08') -1 else 0 };
}

const Line = struct {
    term: Term,
    /// The positions its text takes up; with truncation, the number too.
    width: i64,
    /// Nothing at all is printed for the line: not even its first character
    /// fits the column.
    void_line: bool,
};

/// Read one line and give its cell to `cell`, which has `start` (called once,
/// before anything of the line), `spaces` and `byte`.
fn renderLine(l: *const Layout, source: *Source, cell: anytype) (Error || ReadError)!Line {
    // The position within the column, for tab stops and truncation. The line
    // number counts only where it shares a column of limited width.
    var at: i64 = 0;
    var started = false;
    var cut = false;
    const term: Term = while (try source.take()) |byte| {
        if (byte == '\n') break .newline;
        if (byte == '\x0c') {
            try source.takeNewline();
            break .form_feed;
        }
        if (cut) continue;
        const s = shape(l, byte, at);
        if (l.truncate and at + s.width > l.width) {
            cut = true;
            continue;
        }
        // A backspace at the left edge has nowhere to go and is dropped.
        const dropped = at + s.width < 0;
        if (!started) {
            started = true;
            try cell.start();
            if (l.truncate and l.numbered and !l.merge) at += l.number_width;
        }
        if (dropped) continue;
        at += s.width;
        switch (s.glyph) {
            .byte => |b| try cell.byte(b),
            .blanks => try cell.spaces(s.width),
            .spelled => |text| for (text[0..@intCast(s.width)]) |b| try cell.byte(b),
        }
    } else .end;
    const void_line = !started and cut;
    if (!started and !cut) try cell.start();
    return .{ .term = term, .width = at, .void_line = void_line };
}

/// The line number, cut to its last digits if it does not fit.
fn numberText(buffer: *[16]u8, number: i32, digits: i64) struct { pad: i64, text: []const u8 } {
    const all = std.fmt.bufPrint(buffer, "{d}", .{number}) catch unreachable;
    if (all.len > digits) return .{ .pad = 0, .text = all[all.len - @as(usize, @intCast(digits)) ..] };
    return .{ .pad = digits - @as(i64, @intCast(all.len)), .text = all };
}

/// A cell held for a page whose columns are filled downwards.
const Slot = struct { from: usize, to: usize, width: i64, term: Term };

const Buffer = struct {
    gpa: std.mem.Allocator,
    bytes: std.ArrayList(u8) = .empty,
    slots: std.ArrayList(Slot) = .empty,
    layout: *const Layout,
    number: *i32,

    fn start(b: *Buffer) Error!void {
        const l = b.layout;
        if (!l.numbered) return;
        var scratch: [16]u8 = undefined;
        const n = numberText(&scratch, b.number.*, l.number_digits);
        b.number.* +%= 1;
        try b.spaces(n.pad);
        try b.bytes.appendSlice(b.gpa, n.text);
        if (l.number_separator == '\t')
            try b.spaces(l.number_width - l.number_digits)
        else
            try b.byte(l.number_separator);
    }

    fn spaces(b: *Buffer, n: i64) Error!void {
        try b.bytes.appendNTimes(b.gpa, ' ', @intCast(@max(0, n)));
    }

    fn byte(b: *Buffer, value: u8) Error!void {
        try b.bytes.append(b.gpa, value);
    }
};

/// Writes one input, or with -m all of them, as numbered pages.
const Document = struct {
    layout: Layout,
    cursor: Cursor,
    inputs: []Input,
    /// Header texts, and the width of the header line.
    line_width: i64,
    date: []const u8,
    title: []const u8,
    buffer: Buffer,

    page: u64 = 1,
    number: i32,
    /// State of the page being written.
    headed: bool = false,
    body_lines: u64 = 0,
    printed_rows: u64 = 0,
    /// Whether the last row was left without the end of its last line.
    short_row: bool = false,
    row_open: bool = false,
    /// Separators of columns that had a line but nothing to show for it;
    /// they are written along with that of the next column that does.
    owed: usize = 0,
    /// Columns from this one on are still to pass over a form feed.
    armed_from: usize = std.math.maxInt(usize),
    /// The input a read failed on.
    failed_input: usize = 0,

    fn header(d: *Document) Error!void {
        if (d.headed or !d.layout.paged) return;
        d.headed = true;
        const c = &d.cursor;
        const w = c.w;
        // The first of the blank lines carries the margin too.
        try c.spaces(d.layout.margin);
        try c.flush();
        try c.newline();
        try c.newline();
        try repeat(w, ' ', d.layout.margin);

        var page_text: [32]u8 = undefined;
        const page = std.fmt.bufPrint(&page_text, "Page {d}", .{d.page}) catch unreachable;
        // The title is centred between date and page number, with at least one
        // blank on either side.
        const free: i64 = d.line_width - printable(d.date) - printable(d.title) - printable(page);
        const left = @divTrunc(free, 2);
        try w.writeAll(d.date);
        try repeat(w, ' ', @max(1, left));
        try w.writeAll(d.title);
        try repeat(w, ' ', @max(1, free - left));
        try w.writeAll(page);
        try w.writeAll("\n\n\n");
    }

    fn lineNumber(d: *Document) Error!void {
        const l = &d.layout;
        const c = &d.cursor;
        var scratch: [16]u8 = undefined;
        const n = numberText(&scratch, d.number, l.number_digits);
        d.number +%= 1;
        try c.spaces(n.pad);
        for (n.text) |b| try c.text(b);
        if (l.number_separator != '\t') {
            if (l.number_separator == ' ') try c.spaces(1) else try c.put(l.number_separator, 1);
        } else if (l.columns > 1) {
            // Beside other columns the TAB has one fixed width.
            try c.spaces(l.number_width - l.number_digits);
        } else try c.numberTab();
    }

    /// The first of several merged files has stopped in the middle of a line:
    /// its blanks are written out and the row is numbered once more. With a
    /// margin, they are instead set back by as much as has been printed past
    /// the margin, which swallows that many of the blanks that follow. (Where
    /// padding is worked out from the position this makes no difference.)
    fn firstFileStopped(d: *Document) Error!void {
        const c = &d.cursor;
        if (d.layout.margin == 0) try c.flush() else c.blanks = @min(0, d.layout.margin - c.column);
        if (d.layout.numbered) try d.lineNumber();
    }

    /// With several columns, blanks do not run from one part into the next.
    fn settle(d: *Document) Error!void {
        if (d.layout.columns > 1) try d.cursor.flush();
    }

    /// Whether all of these merged inputs have a line that showed nothing:
    /// none is through, whether for good or just for this page.
    fn allSilent(inputs: []const Input) bool {
        for (inputs) |in| {
            if (!in.in_row or in.over == .form_feed) return false;
        }
        return true;
    }

    /// Start a printed line, the first thing on it being in column `first`.
    fn openRow(d: *Document, first: usize) Error!void {
        const l = &d.layout;
        try d.header();
        d.row_open = true;
        d.printed_rows += 1;
        try d.cursor.spaces(d.layout.margin);
        // The margin runs into what follows in plain single-column output, and
        // when the columns before the first one printed showed nothing. A
        // merged row then goes unnumbered too.
        const silent_before = first > 0 and (!l.merge or allSilent(d.inputs[0..first]));
        if (silent_before) return;
        if (l.several or l.explicit_separator) try d.cursor.flush();
        if (l.merge and l.numbered) try d.lineNumber();
    }

    /// Move to column `index`: blank out the rest of the one before and write
    /// the separator.
    fn beginColumn(d: *Document, index: usize) Error!void {
        if (index == 0) return;
        const l = &d.layout;
        if (l.aligned) try d.cursor.padTo(l.columnStart(index) - l.separator_width);
        for (0..d.owed + 1) |_| {
            for (l.separator) |b| {
                if (b == ' ') try d.cursor.spaces(1) else try d.cursor.put(b, 1);
            }
            try d.settle();
        }
        d.owed = 0;
    }

    fn endRow(d: *Document) Error!void {
        if (!d.row_open) return;
        d.row_open = false;
        try d.cursor.newline();
        d.body_lines += 1;
    }

    fn blankLine(d: *Document) Error!void {
        try d.cursor.newline();
        d.body_lines += 1;
    }

    /// The cell of column `column` written straight out.
    const Direct = struct {
        d: *Document,
        column: usize,

        fn start(cell: Direct) Error!void {
            const d = cell.d;
            const l = &d.layout;
            if (!d.row_open) {
                try d.openRow(cell.column);
                // Inputs with nothing left still hold their columns, and
                // then so do those whose line showed nothing.
                if (l.merge and !allSilent(d.inputs[0..cell.column])) {
                    d.owed = 0;
                    for (1..cell.column) |i| try d.beginColumn(i);
                }
            }
            // Joined columns drop what is held back for a column with no line.
            if (l.merge and !l.aligned and cell.column > 0 and !d.inputs[cell.column - 1].in_row)
                d.cursor.blanks = @min(0, d.cursor.blanks);
            try d.beginColumn(cell.column);
            if (l.numbered and !l.merge) try d.lineNumber();
        }

        fn spaces(cell: Direct, n: i64) Error!void {
            try cell.d.cursor.spaces(n);
        }

        fn byte(cell: Direct, value: u8) Error!void {
            try cell.d.cursor.text(value);
        }
    };

    fn startPage(d: *Document) void {
        d.headed = false;
        d.body_lines = 0;
        d.printed_rows = 0;
        d.short_row = false;
        for (d.inputs) |*in| {
            if (in.over != .end) in.over = null;
            in.bare_feed = false;
            in.fed_before = false;
        }
    }

    // A form feed right after a full page only repeats the page break. So
    // once a page has been filled (and not by a line that ended in a form
    // feed itself), the next time each column begins one form feed is passed
    // over there. A column that a short page does not reach keeps its turn.

    fn endPage(d: *Document, full: bool) void {
        if (!full) return;
        for (d.inputs) |*in| in.armed = in.over != .form_feed;
        if (d.inputs[0].armed) d.armed_from = 0;
    }

    /// Whether input `i` has a line to be the `taken`th of this page, counted
    /// in the order of reading.
    fn nextLine(d: *Document, i: usize, taken: u64, down: bool) ReadError!bool {
        const l = &d.layout;
        const in = &d.inputs[i];
        if (in.over != null) return false;
        d.failed_input = i;
        var pass = false;
        if (l.merge) {
            if (taken == 0) {
                pass = in.armed;
                in.armed = false;
            }
        } else if (if (down) taken % l.rows == 0 else taken < l.columns) {
            const column: usize = @intCast(if (down) taken / l.rows else taken);
            if (column >= d.armed_from) {
                pass = true;
                d.armed_from = column + 1;
            }
        }
        return in.hasLine(pass);
    }

    fn sawFormFeed(d: *const Document) bool {
        for (d.inputs) |in| {
            if (in.over == .form_feed) return true;
        }
        return false;
    }

    fn finishPage(d: *Document) Error!void {
        const l = &d.layout;
        const form_feed = d.sawFormFeed();
        if (!l.paged) {
            if (form_feed and l.keep_form_feeds) try d.cursor.w.writeByte('\x0c');
            return;
        }
        // A form feed by itself makes a page even with nothing printed on it.
        for (d.inputs) |in| {
            if (in.bare_feed) try d.header();
        }
        if (!d.headed) return;
        const w = d.cursor.w;
        if (l.form_feed_ends_page) {
            if (d.body_lines == 0) try w.writeByte('\n');
            if (l.double and d.printed_rows < l.rows and d.body_lines < 2 * l.rows and !d.short_row)
                try w.writeByte('\n');
            try w.writeByte('\x0c');
        } else {
            const full = l.rows * @as(u64, if (l.double) 2 else 1);
            try repeat(w, '\n', @intCast((full -| d.body_lines) + footer_lines));
        }
    }

    fn anyLeft(d: *const Document) bool {
        for (d.inputs) |in| {
            if (in.over == null) return true;
        }
        return false;
    }

    /// Write a page of rows read left to right: one column, columns filled
    /// across, or one column per input. False when there was no page left.
    fn rowsPage(d: *Document) (Error || ReadError)!bool {
        const l = &d.layout;
        d.startPage();
        var rows: u64 = 0;
        var complete = false;
        while (rows < l.rows) : (rows += 1) {
            for (d.inputs) |*in| in.in_row = false;
            d.owed = 0;
            var any = false;
            // Whether the row ended with the end of an input line, which is
            // what an unpaginated double-spaced row needs to get its blank.
            var row_complete = false;
            // A merged file ended its page here with a form feed of its own.
            var fed = false;
            for (0..l.columns) |column| {
                const i = if (l.merge) column else 0;
                const in = &d.inputs[i];
                if (!try d.nextLine(i, if (l.merge) rows else rows * l.columns + column, false)) {
                    if (!l.merge) break;
                    if (in.over == .form_feed and in.bare_feed and !in.fed_before) fed = true;
                    in.fed_before = in.bare_feed;
                    // Once every input is through, the row ends here.
                    if (d.row_open and d.anyLeft()) try d.beginColumn(column);
                    continue;
                }
                any = true;
                in.in_row = true;
                const line = try renderLine(l, in.source, Direct{ .d = d, .column = column });
                in.end(line.term);
                if (line.void_line and line.term == .end) {
                    // Cut off like this, it is as if there had been no line.
                    in.in_row = false;
                    if (d.row_open and d.anyLeft()) try d.beginColumn(column);
                } else if (line.void_line and column > 0) d.owed += 1;
                if (line.term == .newline and (l.merge or column == l.columns - 1)) row_complete = true;
                if (l.merge and l.columns > 1 and line.term == .end and !line.void_line and d.anyLeft()) {
                    if (column == 0) {
                        try d.firstFileStopped();
                    } else if (!l.aligned) {
                        try d.cursor.flush();
                    }
                }
            }
            if (!any) break;
            complete = row_complete;
            // That puts the header out at once, and the row then takes up a
            // line even with nothing on it.
            if (fed and l.paged and !d.row_open) {
                try d.header();
                try d.blankLine();
            }
            d.short_row = !complete;
            try d.endRow();
            if (l.double and d.printed_rows > 0 and (l.paged or complete)) try d.blankLine();
        }
        d.endPage(rows == l.rows);
        if (rows == 0 and !d.sawFormFeed()) return false;
        // A full double-spaced page makes up for lines that showed nothing.
        // (Where the page is not padded to its length anyway.)
        const unfilled = !l.paged or l.form_feed_ends_page;
        if (rows == l.rows and l.double and unfilled and complete and d.printed_rows > 0) {
            try repeat(d.cursor.w, '\n', @intCast((2 * l.rows) -| d.body_lines));
            d.body_lines = 2 * l.rows;
        }
        try d.finishPage();
        return true;
    }

    /// Write a page whose columns are filled downwards, evened out when there
    /// is not enough to fill it.
    fn downPage(d: *Document) (Error || ReadError)!bool {
        const l = &d.layout;
        const b = &d.buffer;
        const in = &d.inputs[0];
        d.startPage();
        b.bytes.clearRetainingCapacity();
        b.slots.clearRetainingCapacity();

        const capacity = l.rows *| l.columns;
        var taken: u64 = 0;
        while (taken < capacity and try d.nextLine(0, taken, true)) {
            const from = b.bytes.items.len;
            const line = try renderLine(l, in.source, b);
            in.end(line.term);
            if (line.term == .form_feed) in.bare_feed = true;
            // An empty cell is only kept for its newline.
            taken += 1;
            if (b.bytes.items.len == from and line.term != .newline) continue;
            try b.slots.append(b.gpa, .{
                .from = from,
                .to = b.bytes.items.len,
                .width = line.width,
                .term = line.term,
            });
        }
        const count = b.slots.items.len;
        d.endPage(taken == capacity);
        if (count == 0 and !d.sawFormFeed()) return false;

        // Every column gets `each` lines, the first `longer` of them one more.
        const each = count / l.columns;
        const longer = count % l.columns;
        const rows = each + @intFromBool(longer != 0);
        for (0..rows) |row| {
            try d.openRow(0);
            var complete = false;
            var first: usize = 0;
            for (0..l.columns) |column| {
                const height = each + @intFromBool(column < longer);
                if (row >= height) break;
                const slot = b.slots.items[first + row];
                first += height;
                try d.beginColumn(column);
                for (b.bytes.items[slot.from..slot.to]) |byte| try d.cursor.text(byte);
                // Joined columns have no fixed place, so after a stored cell
                // the position is taken from its width: from the margin for
                // the first column, from the left edge for the others.
                if (!l.aligned and d.cursor.blanks == 0)
                    d.cursor.column = slot.width + if (column == 0) l.margin else 0;
                if (column == l.columns - 1) complete = slot.term == .newline;
            }
            try d.endRow();
            const last = row + 1 == rows;
            const wanted = if (!last) true else rows == l.rows and (l.paged or complete);
            if (l.double and wanted) try d.blankLine();
        }
        try d.finishPage();
        return true;
    }

    /// Read past one page. False when the input ended within it.
    fn skipPage(d: *Document, count_lines: bool) ReadError!bool {
        const l = &d.layout;
        d.startPage();
        // With -m a row takes a line from every input; otherwise lines are
        // counted one by one, `columns` of them to a row.
        const limit = if (l.merge) l.rows else l.rows *| l.columns;
        var taken: u64 = 0;
        while (taken < limit) : (taken += 1) {
            var any = false;
            for (d.inputs, 0..) |*in, i| {
                const was_over = in.over;
                // Skipped lines are numbered by the first file alone, with
                // one more for finding its end between lines. Columns count
                // as filled across here, even when printing fills them
                // downwards.
                const counts = count_lines and i == 0;
                if (!try d.nextLine(i, taken, false)) {
                    if (counts and l.merge and was_over == null and in.over == .end) d.number +%= 1;
                    continue;
                }
                if (counts) d.number +%= 1;
                any = true;
                while (try in.source.take()) |byte| {
                    if (byte == '\n') break;
                    if (byte == '\x0c') {
                        try in.source.takeNewline();
                        in.over = .form_feed;
                        break;
                    }
                } else in.over = .end;
            }
            if (!any) break;
        }
        d.endPage(taken == limit);
        // A last line cut short by the end of the input does not leave room
        // for a further page.
        return (taken == limit and d.anyLeft()) or d.sawFormFeed();
    }

    fn write(d: *Document, opts: Options, obs: Observer) (Error || ReadError)!bool {
        const first = @max(1, opts.first_page_number);
        const across = !d.layout.merge and !d.layout.down and d.layout.columns > 1;
        // Filling across, an input that runs short after a form feed has
        // ended a skipped page is passed over without a word.
        var quiet = false;
        while (d.page < first) : (d.page += 1) {
            if (!try d.skipPage(opts.skip_count)) {
                if (!quiet) obs.emit(.{ .start_page_exceeds = .{ .page = first, .count = d.page } });
                return true;
            }
            if (across and d.sawFormFeed()) quiet = true;
        }
        while (d.page <= opts.last_page_number) {
            const more = if (d.layout.down) try d.downPage() else try d.rowsPage();
            if (!more) break;
            if (d.page == std.math.maxInt(u64)) {
                obs.emit(.page_number_overflow);
                return false;
            }
            d.page += 1;
        }
        return true;
    }
};

/// The width a header text counts for: its printable ASCII characters.
fn printable(text: []const u8) i64 {
    var n: i64 = 0;
    for (text) |c| n += @intFromBool(std.ascii.isPrint(c));
    return n;
}

const Run = struct {
    env: Env,
    opts: Options,
    out: *Io.Writer,
    obs: Observer,
    zone: tzmod.Zone,
    stdin: ?*Source = null,
    result: Result = .{},

    /// Open an operand; null after reporting that it cannot be.
    fn open(r: *Run, operand: []const u8) Error!?Input {
        const is_stdin = std.mem.eql(u8, operand, "-");
        if (is_stdin) {
            if (r.stdin == null) {
                const source = try r.env.gpa.create(Source);
                source.* = if (r.opts.stdin_data) |data|
                    .{ .io = r.env.io, .file = null, .pending = data }
                else
                    .{ .io = r.env.io, .file = Io.File.stdin() };
                r.stdin = source;
            }
            return .{ .source = r.stdin.?, .name = "standard input" };
        }
        const source = try r.env.gpa.create(Source);
        const file = Io.Dir.cwd().openFile(r.env.io, operand, .{ .allow_directory = false }) catch |e| {
            r.env.gpa.destroy(source);
            r.result.failed = true;
            if (!r.opts.ignore_failed_opens) r.obs.emit(.{ .open_failed = .{ .name = operand, .err = e } });
            return null;
        };
        source.* = .{ .io = r.env.io, .file = file };
        return .{ .source = source, .name = operand };
    }

    fn close(r: *Run, in: Input) void {
        if (in.source == r.stdin) return;
        in.source.file.?.close(r.env.io);
        r.env.gpa.destroy(in.source);
    }

    /// The header date: when `file` was last changed, or now.
    fn date(r: *Run, file: ?Io.File) Error![]u8 {
        var seconds: i64 = 0;
        var nanoseconds: u32 = 0;
        var known = false;
        if (file) |f| {
            var err: std.os.linux.E = .SUCCESS;
            if (sys.fstatFd(f.handle, &err)) |st| {
                seconds = st.mtime_s;
                nanoseconds = st.mtime_ns;
                known = true;
            }
        }
        if (!known) {
            const now = Io.Timestamp.now(r.env.io, .real).nanoseconds;
            seconds = @intCast(@divFloor(now, std.time.ns_per_s));
            nanoseconds = @intCast(@mod(now, std.time.ns_per_s));
        }
        var text: std.ArrayList(u8) = .empty;
        errdefer text.deinit(r.env.gpa);
        const broken_down = tzmod.localtime(&r.zone, seconds);
        const format = r.opts.date_format orelse default_date_format;
        try strftime.format(&text, r.env.gpa, format, &broken_down, seconds, nanoseconds);
        return text.toOwnedSlice(r.env.gpa);
    }

    /// Print `inputs` as one document. False when the run cannot go on.
    fn print(r: *Run, inputs: []Input, asked: i64, width: i64, dated: ?Io.File, title: []const u8) Error!bool {
        const when = try r.date(dated);
        defer r.env.gpa.free(when);
        const opts = r.opts;
        const columns: usize = if (opts.parallel_files) inputs.len else @intCast(@max(1, opts.columns));
        var d: Document = .{
            .layout = .init(opts, columns, asked > 1, width),
            .cursor = .{
                .w = r.out,
                .tabify = opts.tabify_output or asked > 1,
                .tab_char = opts.output_tab_char,
                .tab_width = @max(1, opts.chars_per_output_tab),
            },
            .inputs = inputs,
            .date = when,
            .title = opts.custom_header orelse title,
            .line_width = opts.chars_per_line,
            .buffer = undefined,
            .number = opts.start_line_num,
        };
        d.buffer = .{ .gpa = r.env.gpa, .layout = &d.layout, .number = &d.number };
        defer d.buffer.bytes.deinit(r.env.gpa);
        defer d.buffer.slots.deinit(r.env.gpa);

        // A page of downward columns is held in memory; refuse one whose size
        // cannot be counted in a 32-bit integer.
        if (d.layout.down) {
            const cells = @as(u128, d.layout.rows) * columns * @as(u128, @intCast(width + 1));
            if (cells > std.math.maxInt(i32)) {
                r.result.failed = true;
                r.obs.emit(.integer_overflow);
                return false;
            }
        }

        const go_on = d.write(opts, r.obs) catch |e| switch (e) {
            error.ReadFailed => {
                const in = d.inputs[d.failed_input];
                try r.out.flush();
                r.obs.emit(.{ .read_failed = .{ .name = in.name, .err = in.source.failure } });
                r.result.failed = true;
                return false;
            },
            error.OutOfMemory => return error.OutOfMemory,
            error.WriteFailed => return error.WriteFailed,
        };
        if (!go_on) r.result.failed = true;
        return go_on;
    }

    fn all(r: *Run, files: []const []const u8) Error!void {
        // With no file named there is nothing to merge.
        if (files.len == 0) r.opts.parallel_files = false;
        const opts = r.opts;
        const operands: []const []const u8 = if (files.len == 0) &.{"-"} else files;

        // Column widths follow from what was asked for, even if with -m some
        // file turns out not to open.
        const asked: i64 = if (opts.parallel_files) @intCast(operands.len) else @max(1, opts.columns);
        const width = Layout.columnWidth(opts, asked);
        if (width < 1) {
            r.result.failed = true;
            r.obs.emit(.page_width_too_narrow);
            return;
        }

        if (opts.parallel_files) {
            var inputs: std.ArrayList(Input) = .empty;
            defer inputs.deinit(r.env.gpa);
            defer for (inputs.items) |in| r.close(in);
            for (operands) |operand| {
                const in = try r.open(operand) orelse continue;
                inputs.append(r.env.gpa, in) catch |e| {
                    r.close(in);
                    return e;
                };
            }
            if (inputs.items.len > 0) _ = try r.print(inputs.items, asked, width, null, "");
            return;
        }
        for (operands) |operand| {
            var in = [1]Input{try r.open(operand) orelse continue};
            defer r.close(in[0]);
            const is_stdin = in[0].source == r.stdin;
            const dated = if (is_stdin) null else in[0].source.file;
            if (!try r.print(&in, asked, width, dated, if (is_stdin) "" else operand)) return;
        }
    }
};

/// Format `files` ("-" is standard input; none means standard input) onto
/// `out_w`. With `opts.parallel_files` they are merged side by side, otherwise
/// printed one after the other.
pub fn run(env: Env, opts: Options, files: []const []const u8, out_w: *Io.Writer, obs: Observer) Error!Result {
    var r: Run = .{
        .env = env,
        .opts = opts,
        .out = out_w,
        .obs = obs,
        .zone = tzmod.load(env.gpa, env.io, env.getenv("TZ")),
    };
    defer r.zone.deinit();
    defer if (r.stdin) |s| env.gpa.destroy(s);
    try r.all(files);
    try out_w.flush();
    return r.result;
}
