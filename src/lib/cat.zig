// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! cat library (decision 0004): concatenate inputs to a writer. References:
//! GNU coreutils cat(1), POSIX cat, and bat(1) for the terminal view.
//!
//! Two output paths:
//!   * GNU path (the default, `Options.view == null`): byte-for-byte GNU
//!     behaviour. With no formatting option the input is copied in large
//!     chunks without inspection. With any of show_ends, number,
//!     number_nonblank, show_tabs, show_nonprinting or squeeze_blank each
//!     byte goes through a small state machine whose state (line start, line
//!     number, blank-line run) persists across inputs, because GNU cat treats
//!     the inputs as one stream.
//!   * bat view (`Options.view != null`): a documented extension (decision
//!     0005): header, grid and line numbers per `View.style`, optional syntax
//!     highlighting through a grammar `Session`. The host decides when to use
//!     it (the cat command: stdout is a terminal and no GNU formatting option
//!     was given); the library never inspects the terminal or the environment.

const std = @import("std");
const quote = @import("../quote.zig");
const Io = std.Io;
const sys = @import("../sys.zig");
const common = @import("common.zig");
const stickyout = @import("stickyout.zig");
const syntax = @import("../syntax/root.zig");
const gitchanges = @import("gitchanges.zig");
const unicode = @import("../unicode.zig");

pub const Env = common.Env;
pub const Input = common.Input;

pub const Options = struct {
    number: bool = false, // -n
    number_nonblank: bool = false, // -b (wins over -n)
    show_ends: bool = false, // -E
    show_tabs: bool = false, // -T
    show_nonprinting: bool = false, // -v
    squeeze_blank: bool = false, // -s
    /// Only these lines of each input (--line-range, an extension); empty:
    /// all. Formatting options apply to what is selected.
    line_ranges: []const LineRange = &.{},
    /// Terminal view (an extension, decision 0005); null: GNU output.
    view: ?View = null,
    /// The file the writer ends in, when it is one: an input that is the same
    /// file with data still ahead of where it is written is not copied (the
    /// event's `err` is `error.OutputIsInput`).
    output: ?Io.File = null,

    /// Any GNU formatting option forces the GNU path, even on a terminal.
    pub fn gnuFormatting(o: Options) bool {
        return !o.plain();
    }

    pub fn plain(o: Options) bool {
        return !(o.number or o.number_nonblank or o.show_ends or o.show_tabs or
            o.show_nonprinting or o.squeeze_blank);
    }
};

/// Lines of one input, counted from 1: `first` to `last` inclusive, or, when
/// `tail` is not zero, the last `tail` lines.
pub const LineRange = struct {
    first: u64 = 1,
    last: u64 = std.math.maxInt(u64),
    tail: u64 = 0,

    pub fn contains(r: LineRange, n: u64) bool {
        return r.tail == 0 and n >= r.first and n <= r.last;
    }

    pub fn anyContains(ranges: []const LineRange, n: u64) bool {
        for (ranges) |r| if (r.contains(n)) return true;
        return false;
    }

    /// bat's forms: `N`, `N:M`, `:M`, `N:`, `N:+K`, `-K:` (the last K lines),
    /// `N::C` (C lines around N) and `N:M:C`. Null when `text` is none of
    /// them.
    pub fn parse(text: []const u8) ?LineRange {
        var it = std.mem.splitScalar(u8, text, ':');
        const a = it.next().?;
        const b = it.next();
        const c = it.next();
        if (it.next() != null) return null;
        const to_end = std.math.maxInt(u64);
        if (b == null) {
            const n = number(a) orelse return null;
            return .{ .first = n, .last = n };
        }
        if (a.len > 1 and a[0] == '-') {
            if (b.?.len != 0 or c != null) return null;
            return .{ .tail = number(a[1..]) orelse return null };
        }
        var r: LineRange = .{ .first = if (a.len == 0) 1 else number(a) orelse return null };
        if (a.len == 0 and b.?.len == 0) return null;
        if (b.?.len == 0) {
            r.last = if (c == null) to_end else if (a.len == 0) return null else r.first;
        } else if (b.?[0] == '+') {
            r.last = r.first +| (number(b.?[1..]) orelse return null);
        } else r.last = number(b.?) orelse return null;
        if (r.last < r.first) return null;
        if (c) |context| {
            const n = number(context) orelse return null;
            r.first = @max(1, r.first -| n);
            r.last +|= n;
        }
        return r;
    }

    /// A positive decimal number.
    fn number(text: []const u8) ?u64 {
        for (text) |d| if (!std.ascii.isDigit(d)) return null;
        const n = std.fmt.parseInt(u64, text, 10) catch return null;
        return if (n == 0) null else n;
    }
};

const Formatter = struct {
    opts: Options,
    out: *stickyout.Out,
    at_line_start: bool = true,
    prev_line_blank: bool = false,
    line_no: u64 = 0,
    /// -E shows a carriage return that directly precedes a newline as "^M".
    /// A '\r' at the end of a chunk is held back until the next byte (which
    /// may be in the next chunk or the next file) says which it is.
    pending_cr: bool = false,

    /// Call after the last input: a held-back '\r' was not followed by '\n'.
    fn finish(f: *Formatter) void {
        if (f.pending_cr) f.out.writeByte('\r');
        f.pending_cr = false;
    }

    /// Resolve a held-back '\r' given the next byte.
    fn resolveCr(f: *Formatter, next: u8) void {
        f.pending_cr = false;
        if (next == '\n') f.out.write("^M") else f.out.writeByte('\r');
    }

    fn feed(f: *Formatter, bytes: []const u8) void {
        // -v and -T rewrite bytes inside lines, so they need the byte loop;
        // everything else only treats '\n' specially and can copy whole runs.
        if (f.opts.show_nonprinting or f.opts.show_tabs) return f.feedBytes(bytes);
        var i: usize = 0;
        while (i < bytes.len) {
            if (f.pending_cr) f.resolveCr(bytes[i]);
            if (f.at_line_start) {
                if (bytes[i] == '\n') {
                    i += 1;
                    f.blankLine();
                    continue;
                }
                f.prev_line_blank = false;
                if (f.opts.number or f.opts.number_nonblank) f.numberLine();
                f.at_line_start = false;
            }
            const nl = std.mem.indexOfScalarPos(u8, bytes, i, '\n');
            var end = nl orelse bytes.len;
            const cr = f.opts.show_ends and end > i and bytes[end - 1] == '\r';
            if (cr) end -= 1;
            f.out.write(bytes[i..end]);
            if (cr) {
                if (nl != null) f.out.write("^M") else f.pending_cr = true;
                end += 1;
            }
            i = end;
            if (i < bytes.len) {
                if (f.opts.show_ends) f.out.writeByte('$');
                f.out.writeByte('\n');
                f.at_line_start = true;
                i += 1;
            }
        }
    }

    /// An empty line (a '\n' at the start of a line), honouring -s, -n and -E.
    fn blankLine(f: *Formatter) void {
        if (f.opts.squeeze_blank and f.prev_line_blank) return;
        f.prev_line_blank = true;
        if (f.opts.number and !f.opts.number_nonblank) f.numberLine();
        if (f.opts.show_ends) f.out.writeByte('$');
        f.out.writeByte('\n');
    }

    fn feedBytes(f: *Formatter, bytes: []const u8) void {
        for (bytes) |c| {
            if (f.pending_cr) f.resolveCr(c);
            if (f.at_line_start) {
                if (c == '\n') {
                    f.blankLine();
                    continue;
                }
                f.prev_line_blank = false;
                if (f.opts.number or f.opts.number_nonblank) f.numberLine();
                f.at_line_start = false;
            }
            if (c == '\n') {
                if (f.opts.show_ends) f.out.writeByte('$');
                f.out.writeByte('\n');
                f.at_line_start = true;
            } else if (c == '\r' and f.opts.show_ends and !f.opts.show_nonprinting) {
                f.pending_cr = true;
            } else f.byte(c);
        }
    }

    /// "%6d\t" without the format machinery.
    fn numberLine(f: *Formatter) void {
        f.line_no += 1;
        var buf: [32]u8 = undefined;
        var i: usize = buf.len;
        i -= 1;
        buf[i] = '\t';
        var n = f.line_no;
        var digits: usize = 0;
        while (true) {
            i -= 1;
            buf[i] = '0' + @as(u8, @intCast(n % 10));
            n /= 10;
            digits += 1;
            if (n == 0) break;
        }
        while (digits < 6) : (digits += 1) {
            i -= 1;
            buf[i] = ' ';
        }
        f.out.write(buf[i..]);
    }

    fn byte(f: *Formatter, c: u8) void {
        if (c == '\t') {
            if (f.opts.show_tabs) f.out.write("^I") else f.out.writeByte('\t');
        } else if (!f.opts.show_nonprinting) {
            f.out.writeByte(c);
        } else if (c >= 128) {
            f.out.write("M-");
            f.control(c - 128);
        } else f.control(c);
    }

    /// Caret notation for control characters; printable bytes pass through.
    fn control(f: *Formatter, c: u8) void {
        if (c < 32) {
            f.out.writeByte('^');
            f.out.writeByte(c + 64);
        } else if (c == 127) {
            f.out.write("^?");
        } else f.out.writeByte(c);
    }
};

/// Which bat decorations to draw (bat --style components that are implemented).
pub const Style = struct {
    header: bool = true, // File: <name>
    size: bool = false, // Size: <n>; bat's default style has none, `full` does
    grid: bool = true,
    numbers: bool = true,
    changes: bool = true, // git markers in the gutter
    snip: bool = true, // mark between line ranges that are not adjacent
    rule: bool = false, // line between files (without grid)

    pub const full: Style = .{ .size = true };

    pub const plain: Style = .{ .header = false, .size = false, .grid = false, .numbers = false, .changes = false, .snip = false };

    pub fn none(s: Style) bool {
        return !(s.header or s.size or s.grid or s.numbers or s.changes or s.snip or s.rule);
    }

    /// Parse a comma-separated bat --style list. Later items add to earlier
    /// ones, except "plain"/"full"/"auto", which replace the set.
    pub fn parse(list: []const u8) ?Style {
        var st: Style = .{};
        var it = std.mem.splitScalar(u8, list, ',');
        var first = true;
        while (it.next()) |item| {
            if (std.mem.eql(u8, item, "full")) {
                st = full;
            } else if (std.mem.eql(u8, item, "auto")) {
                st = .{};
            } else if (std.mem.eql(u8, item, "plain")) {
                st = plain;
            } else {
                if (first) st = plain;
                if (std.mem.eql(u8, item, "header") or std.mem.eql(u8, item, "header-filename")) {
                    st.header = true;
                } else if (std.mem.eql(u8, item, "header-filesize")) {
                    st.size = true;
                } else if (std.mem.eql(u8, item, "grid")) {
                    st.grid = true;
                } else if (std.mem.eql(u8, item, "numbers")) {
                    st.numbers = true;
                } else if (std.mem.eql(u8, item, "changes")) {
                    st.changes = true;
                } else if (std.mem.eql(u8, item, "snip")) {
                    st.snip = true;
                } else if (std.mem.eql(u8, item, "rule")) {
                    st.rule = true;
                } else return null;
            }
            first = false;
        }
        return st;
    }
};

const sidebar_width = 5; // 4-digit number + " " (as bat)
const gray = "\x1b[90m"; // color: secondary text
const faint = "\x1b[2m"; // style: secondary text when color is off
const bold = "\x1b[1m";
const reset = "\x1b[0m";
const tab_width = 4; // bat expands tabs to 4 columns by default

/// --line-range `-N:` holds the last lines until the end is known; these bound
/// what it holds.
const max_tail_lines = 1 << 20;
const max_tail_bytes = 64 << 20;

/// Longest line (bytes) that is syntax-highlighted. Longer lines are written
/// unhighlighted so memory stays bounded; highlighting resumes on the next line.
const max_highlight_line = 1 << 20;

/// Per-file highlighting state: the grammar's context stack plus the line
/// being collected.
const ActiveHighlight = struct {
    gpa: std.mem.Allocator,
    hl: syntax.engine.Highlighter,
    st: syntax.engine.State,
    line: std.ArrayList(u8) = .empty,
    overflow: bool = false,

    fn deinit(a: *ActiveHighlight) void {
        a.line.deinit(a.gpa);
        a.st.deinit(a.gpa);
        a.hl.deinit();
    }
};

/// bat-style view of one file at a time. Line numbers restart per file, and
/// the header/grid are emitted lazily so an empty file prints nothing.
const BatView = struct {
    gpa: std.mem.Allocator,
    style: Style,
    /// Color escapes allowed (syntax colors, gray gutter).
    color: bool,
    /// Non-color styles allowed (bold, faint). Independent of NO_COLOR.
    styled: bool = false,
    width: usize,
    out: *stickyout.Out,
    name: []const u8 = "",
    line_no: u64 = 0,
    col: usize = 0,
    /// Column in the line, over its wrapped rows: tab stops count from here.
    line_col: usize = 0,
    /// Bytes of a UTF-8 character not yet complete.
    pending: [4]u8 = undefined,
    pending_len: u8 = 0,
    at_line_start: bool = true,
    started: bool = false,
    /// --line-range: the current line is not to be shown.
    skip: bool = false,
    /// Number of the last line shown, for the snip mark.
    last_shown: u64 = 0,
    /// --highlight-line, and the escape that marks such a line.
    marked: []const LineRange = &.{},
    mark_sgr: []const u8 = "",
    /// The mark fills the rest of the row (a background color does).
    mark_fill: bool = false,
    mark_buf: [32]u8 = undefined,
    /// The mark is on in the current line.
    marking: bool = false,
    session: ?*syntax.session.Session = null,
    active: ?ActiveHighlight = null,
    /// Size of the current input in bytes; null for pipes and terminals.
    size: ?u64 = null,
    /// A previous file produced output (for the blank line between headers).
    printed_any: bool = false,
    /// Git change marks of the current file; the marker column exists only
    /// when this is set.
    changes: ?gitchanges.Changes = null,

    /// Highlight the current file with `syn`. Needs v.session.
    fn attach(v: *BatView, gpa: std.mem.Allocator, syn: *syntax.definition.Syntax) !void {
        const sess = v.session.?;
        v.active = .{
            .gpa = gpa,
            .hl = syntax.engine.Highlighter.init(&sess.reg),
            .st = try syntax.engine.State.init(gpa, syn),
        };
    }

    /// End of a file: flush pending output and drop highlighting state.
    fn endFile(v: *BatView) void {
        defer if (v.changes) |*c| {
            c.deinit(v.gpa);
            v.changes = null;
        };
        if (v.active) |*a| {
            if (a.line.items.len > 0 and !a.overflow) v.renderLine(a);
            v.flushChar();
            v.finish();
            a.deinit();
            v.active = null;
        } else v.finish();
    }

    fn begin(v: *BatView, name: []const u8, size: ?u64, changes: ?gitchanges.Changes) void {
        v.name = name;
        v.changes = changes;
        v.size = size;
        v.line_no = 0;
        v.col = 0;
        v.line_col = 0;
        v.at_line_start = true;
        v.started = false;
        v.skip = false;
        v.last_shown = 0;
    }

    /// Gutter and rules: gray with color, faint with only styles, else plain.
    fn paintDim(v: *BatView) void {
        if (v.color) v.out.write(gray) else if (v.styled) v.out.write(faint);
    }

    fn paintBold(v: *BatView) void {
        if (v.styled) v.out.write(bold);
    }

    fn paintReset(v: *BatView) void {
        if (v.color or v.styled) v.out.write(reset);
    }

    /// Width of the line-number and marker columns together.
    fn sidebar(v: *const BatView) usize {
        const nums: usize = if (v.style.numbers) sidebar_width else 0;
        const marks: usize = if (v.changes != null) 2 else 0;
        return nums + marks;
    }

    fn hasSidebar(v: *const BatView) bool {
        return v.sidebar() != 0;
    }

    fn spaces(v: *BatView, n: usize) void {
        for (0..n) |_| v.out.writeByte(' ');
    }

    /// Horizontal rule; `joint` is drawn above the sidebar/content divider.
    fn rule(v: *BatView, joint: []const u8) void {
        v.paintDim();
        const sb = v.sidebar();
        const w = @max(v.width, sb + 3);
        for (0..w) |i| {
            if (sb != 0 and i == sb) v.out.write(joint) else v.out.write("─");
        }
        v.paintReset();
        v.out.writeByte('\n');
    }

    /// The mark between two ranges: scissors in a dashed line.
    fn snip(v: *BatView) void {
        const sb = v.sidebar();
        const divider = v.style.grid and v.hasSidebar();
        // Without the grid the dashes follow the dots directly.
        const gutter: usize = if (divider) sb + 2 else if (v.style.numbers) 4 else 0;
        const room = @max(v.width, gutter + 6) - gutter;
        v.paintDim();
        if (v.style.numbers) v.out.write(" ...");
        if (divider) {
            v.spaces(sb -| 4 * @as(usize, @intFromBool(v.style.numbers)));
            v.out.write("│ ");
        }
        // As bat places it.
        const before = (room - 1) / 4;
        for (0..before) |_| v.out.write("─ ");
        v.out.write("8<");
        for (0..(room - 2 * before - 2) / 2) |_| v.out.write(" ─");
        v.paintReset();
        v.out.writeByte('\n');
    }

    /// One header line: the gutter, the divider when there is a grid, then text.
    fn headerLine(v: *BatView, label: []const u8, text: []const u8, suffix: []const u8) void {
        v.spaces(v.sidebar());
        if (v.style.grid and v.hasSidebar()) {
            v.paintDim();
            v.out.write("│ ");
            v.paintReset();
        } else if (v.style.grid) {
            // header and grid without numbers: no divider, text starts at column 0
        }
        v.col = 0;
        v.out.write(label);
        v.col = label.len;
        v.line_col = label.len;
        v.paintBold();
        // The text can be a file name: what a terminal would act on is shown.
        var shown: [4096]u8 = undefined;
        var w: std.Io.Writer = .fixed(&shown);
        w.print("{f}", .{quote.Visible{ .name = text }}) catch {};
        for (w.buffered()) |c| v.putByte(c);
        v.flushChar();
        v.paintReset();
        v.out.write(suffix);
        v.out.writeByte('\n');
        v.col = 0;
        v.line_col = 0;
    }

    /// Header and top rule, printed lazily so unused inputs print nothing.
    /// `empty` marks a zero-byte input: bat shows it as `<EMPTY>` with no
    /// separator rule.
    fn start(v: *BatView, empty: bool) void {
        v.started = true;
        const has_header = v.style.header or v.style.size;
        if (v.printed_any and !v.style.grid) {
            if (v.style.rule) {
                v.paintDim();
                for (0..v.width) |_| v.out.write("─");
                v.paintReset();
                v.out.writeByte('\n');
            } else if (has_header) v.out.writeByte('\n');
        }
        v.printed_any = true;
        if (v.style.grid) v.rule("┬");
        if (v.style.header) {
            const stdin = std.mem.eql(u8, v.name, "-");
            v.headerLine(if (stdin) "" else "File: ", if (stdin) "STDIN" else v.name, if (empty) "   <EMPTY>" else "");
        }
        if (v.style.size) {
            var buf: [32]u8 = undefined;
            v.headerLine("Size: ", if (v.size) |n| humanSize(&buf, n) else "-", "");
        }
        if (has_header and v.style.grid and !empty) v.rule("┼");
    }

    fn linePrefix(v: *BatView) void {
        v.line_no += 1;
        if (v.style.snip and v.last_shown != 0 and v.line_no > v.last_shown + 1) v.snip();
        v.last_shown = v.line_no;
        defer v.startMark();
        v.line_col = 0;
        if (!v.hasSidebar() and !v.style.grid) return;
        v.paintDim();
        if (v.style.numbers) v.out.print("{d: >4} ", .{v.line_no});
        v.paintReset();
        if (v.changes) |*c| {
            if (c.at(v.line_no)) |m| {
                if (v.color) v.out.write(switch (m) {
                    .added => "\x1b[32m",
                    .modified => "\x1b[33m",
                    .removed_above, .removed_below => "\x1b[31m",
                });
                v.out.write(m.char());
                if (v.color) v.out.write(reset);
            } else v.out.writeByte(' ');
            v.out.writeByte(' ');
        }
        if (v.style.grid and v.hasSidebar()) {
            v.paintDim();
            v.out.write("│ ");
            v.paintReset();
        }
    }

    fn startMark(v: *BatView) void {
        if (v.mark_sgr.len == 0 or !LineRange.anyContains(v.marked, v.line_no)) return;
        v.marking = true;
        v.out.write(v.mark_sgr);
    }

    /// Close the mark on this row, filling it first if the mark shows on
    /// blanks.
    fn closeMark(v: *BatView) void {
        if (!v.marking) return;
        if (v.mark_fill) v.spaces(v.textWidth() -| v.col);
        v.out.write(reset);
    }

    /// The end of a source line.
    fn endLine(v: *BatView) void {
        v.flushChar();
        v.closeMark();
        v.marking = false;
        v.out.writeByte('\n');
        v.at_line_start = true;
        v.col = 0;
        v.line_col = 0;
    }

    /// Columns available for text next to the gutter (at least 1).
    fn textWidth(v: *const BatView) usize {
        const gutter = v.sidebar() + (if (v.style.grid and v.hasSidebar()) @as(usize, 2) else 0);
        return @max(v.width, gutter + 1) - gutter;
    }

    /// Continuation row of a wrapped line: blank sidebar, divider, no number.
    fn wrapBreak(v: *BatView) void {
        v.closeMark();
        v.out.writeByte('\n');
        if (v.hasSidebar()) {
            v.paintDim();
            v.spaces(v.sidebar());
            if (v.style.grid) v.out.write("│ ");
            v.paintReset();
        }
        if (v.marking) v.out.write(v.mark_sgr);
        v.col = 0;
    }

    /// Write one byte of text, wrapping at the text width. Tabs expand to the
    /// next 4-column stop of the line. A UTF-8 character takes the columns a
    /// terminal gives it (none, one or two) and is never cut; a byte that is
    /// not UTF-8 takes one, a control byte none.
    fn putByte(v: *BatView, c: u8) void {
        if (v.pending_len != 0) {
            if (c & 0xc0 == 0x80) {
                v.pending[v.pending_len] = c;
                v.pending_len += 1;
                if (v.pending_len == std.unicode.utf8ByteSequenceLength(v.pending[0]) catch 1) v.flushChar();
                return;
            }
            v.flushChar();
        }
        if (c == '\t') {
            for (0..tab_width - v.line_col % tab_width) |_| v.putCells(" ", 1);
        } else if (c >= 0xc2 and c <= 0xf4) {
            v.pending[0] = c;
            v.pending_len = 1;
        } else v.putCells(&.{c}, @intFromBool(c >= 0x20 and c != 0x7f));
    }

    /// Write the collected bytes of a character (a cut one as single bytes).
    fn flushChar(v: *BatView) void {
        const bytes = v.pending[0..v.pending_len];
        if (bytes.len == 0) return;
        v.pending_len = 0;
        const d = unicode.decode(bytes, 0);
        if (d.valid and d.len == bytes.len) return v.putCells(bytes, unicode.width(d.cp));
        for (bytes) |b| v.putCells(&.{b}, 1);
    }

    fn putCells(v: *BatView, bytes: []const u8, cells: usize) void {
        if (cells != 0 and v.col != 0 and v.col + cells > v.textWidth()) v.wrapBreak();
        v.out.write(bytes);
        v.col += cells;
        v.line_col += cells;
    }

    /// Write text, expanding tabs and wrapping.
    fn writeText(v: *BatView, text: []const u8) void {
        for (text) |c| v.putByte(c);
    }

    const Sink = struct {
        v: *BatView,
        line: []const u8,

        pub fn token(s: *Sink, a: usize, b: usize, scopes: []const syntax.definition.ScopeId) void {
            var text = s.line[a..b];
            if (text.len > 0 and text[text.len - 1] == '\n') text = text[0 .. text.len - 1];
            if (text.len == 0) return;
            const sess = s.v.session.?;
            const color = sess.theme.colorFor(sess.gpa, &sess.reg, scopes) catch null;
            if (color) |c| s.v.out.write(c);
            s.v.writeText(text);
            if (color != null) {
                s.v.out.write(reset);
                if (s.v.marking) s.v.out.write(s.v.mark_sgr);
            }
        }
    };

    /// Takes the tokens of a line that is not shown.
    const Discard = struct {
        pub fn token(_: *Discard, _: usize, _: usize, _: []const syntax.definition.ScopeId) void {}
    };

    /// Highlight and print the collected line (which ends with '\n').
    fn renderLine(v: *BatView, a: *ActiveHighlight) void {
        if (a.line.items.len == 0 or a.line.items[a.line.items.len - 1] != '\n') {
            a.line.append(a.gpa, '\n') catch return;
        }
        if (v.skip) {
            // Still highlighted: it can open a comment or a string.
            var discard: Discard = .{};
            a.hl.highlightLine(&a.st, a.line.items, &discard) catch {};
            v.line_no += 1;
            a.line.clearRetainingCapacity();
            return;
        }
        if (!v.started) v.start(false);
        v.linePrefix();
        v.col = 0;
        var sink: Sink = .{ .v = v, .line = a.line.items };
        a.hl.highlightLine(&a.st, a.line.items, &sink) catch {
            // Out of memory while highlighting: print the line as it is.
            v.writeText(a.line.items[0 .. a.line.items.len - 1]);
        };
        v.endLine();
        a.line.clearRetainingCapacity();
    }

    /// Collect bytes into lines and render each complete line.
    fn feedHighlighted(v: *BatView, a: *ActiveHighlight, bytes: []const u8) void {
        var rest = bytes;
        while (rest.len > 0) {
            const nl = std.mem.indexOfScalar(u8, rest, '\n');
            const part = if (nl) |n| rest[0..n] else rest;

            if (a.overflow) {
                if (!v.skip) v.writeText(part);
            } else if (v.skip and a.line.items.len + part.len > max_highlight_line) {
                a.line.clearRetainingCapacity();
                a.overflow = true;
            } else if (a.line.items.len + part.len > max_highlight_line) {
                // Too long to highlight: print what we have and the rest raw.
                if (!v.started) v.start(false);
                if (a.line.items.len == 0 or v.at_line_start) {
                    v.linePrefix();
                    v.at_line_start = false;
                    v.col = 0;
                }
                v.writeText(a.line.items);
                a.line.clearRetainingCapacity();
                a.overflow = true;
                v.writeText(part);
            } else {
                a.line.appendSlice(a.gpa, part) catch return;
            }

            if (nl) |n| {
                if (a.overflow) {
                    if (v.skip) v.line_no += 1 else v.endLine();
                    a.overflow = false;
                } else {
                    a.line.append(a.gpa, '\n') catch return;
                    v.renderLine(a);
                }
                rest = rest[n + 1 ..];
            } else break;
        }
    }

    fn feed(v: *BatView, bytes: []const u8) void {
        if (v.active) |*a| return v.feedHighlighted(a, bytes);
        if (v.skip) return;
        for (bytes) |c| {
            if (!v.started) v.start(false);
            if (v.at_line_start) {
                v.linePrefix();
                v.at_line_start = false;
            }
            switch (c) {
                '\n' => v.endLine(),
                else => v.putByte(c),
            }
        }
    }

    /// End of one file: terminate an unfinished last line and close the grid.
    fn finish(v: *BatView) void {
        if (!v.started) {
            // Only a zero-byte input reaches here with nothing printed.
            if (v.size != null and v.size.? == 0 and (v.style.header or v.style.size)) v.start(true) else return;
        }
        if (!v.at_line_start) v.endLine();
        if (v.style.grid) v.rule("┴");
    }
};

/// bat's size text: bytes below 1000, then decimal KB / MB / GB with one
/// decimal. The switch to MB only after 2^20 bytes is copied from observing
/// bat 0.26.1 (1048576 prints as "1048.6 KB"); other boundaries are inferred.
pub fn humanSize(buf: []u8, n: u64) []const u8 {
    const f: f64 = @floatFromInt(n);
    const text = if (n < 1000)
        std.fmt.bufPrint(buf, "{d} B", .{n})
    else if (n <= 1 << 20)
        std.fmt.bufPrint(buf, "{d:.1} KB", .{f / 1e3})
    else if (n <= 1 << 30)
        std.fmt.bufPrint(buf, "{d:.1} MB", .{f / 1e6})
    else
        std.fmt.bufPrint(buf, "{d:.1} GB", .{f / 1e9});
    return text catch "?";
}

/// The bat-style presentation extension (decision 0005). Never used unless
/// the host sets `Options.view`.
pub const View = struct {
    style: Style = .{},
    /// Color escapes allowed (syntax colors, gray gutter).
    color: bool = false,
    /// Non-color styles allowed (bold, faint).
    styled: bool = false,
    /// Terminal width in columns, for the horizontal rules.
    width: usize = 80,
    /// Loaded grammars; null: no highlighting.
    session: ?*syntax.session.Session = null,
    /// Highlight every input with this grammar instead of detecting one.
    forced: ?*syntax.definition.Syntax = null,
    /// Lines to mark (--highlight-line).
    highlight_lines: []const LineRange = &.{},
};

/// A problem with one input; the run continues with the next one.
pub const Event = struct {
    name: []const u8,
    err: anyerror,
};

pub const Result = struct { failed: bool = false };

pub const Observer = common.Observer(Event);

/// Passes on the lines --line-range asks for, to the view or the formatter.
/// Without `-N:` it holds nothing; with it, the last lines wait for the end.
const Selector = struct {
    gpa: std.mem.Allocator,
    ranges: []const LineRange,
    view: ?*BatView,
    fmt: *Formatter,
    /// Lines completed or in progress.
    line_no: u64 = 0,
    in_line: bool = false,
    shown: bool = false,
    /// The largest `-N:`, and the last number any other range can select.
    tail: u64 = 0,
    last: u64 = 0,
    /// Lines held back: `held[head..]`, each with its newline if it has one.
    held: std.ArrayList([]u8) = .empty,
    head: usize = 0,
    held_bytes: usize = 0,
    partial: std.ArrayList(u8) = .empty,
    /// A wanted line did not fit in what may be held.
    lost: bool = false,

    fn init(gpa: std.mem.Allocator, ranges: []const LineRange, view: ?*BatView, fmt: *Formatter) Selector {
        var s: Selector = .{ .gpa = gpa, .ranges = ranges, .view = view, .fmt = fmt };
        for (ranges) |r| {
            if (r.tail != 0) s.tail = @max(s.tail, r.tail) else s.last = @max(s.last, r.last);
        }
        return s;
    }

    fn deinit(s: *Selector) void {
        for (s.held.items[s.head..]) |l| s.gpa.free(l);
        s.held.deinit(s.gpa);
        s.partial.deinit(s.gpa);
    }

    /// Nothing further can be wanted.
    fn done(s: *const Selector) bool {
        return s.tail == 0 and !s.in_line and s.line_no >= s.last;
    }

    fn begin(s: *Selector, n: u64, shown: bool) void {
        s.shown = shown;
        if (s.view) |v| {
            v.skip = !shown;
            v.line_no = n - 1;
        }
    }

    fn pass(s: *Selector, bytes: []const u8) void {
        if (s.view) |v| v.feed(bytes) else if (!s.shown) return else if (s.fmt.opts.plain()) s.fmt.out.write(bytes) else s.fmt.feed(bytes);
    }

    fn feed(s: *Selector, bytes: []const u8) error{OutOfMemory}!void {
        var rest = bytes;
        while (rest.len > 0 and !s.done()) {
            if (!s.in_line) {
                s.line_no += 1;
                s.in_line = true;
                if (s.tail == 0) s.begin(s.line_no, LineRange.anyContains(s.ranges, s.line_no));
            }
            const nl = std.mem.indexOfScalar(u8, rest, '\n');
            const part = rest[0..if (nl) |n| n + 1 else rest.len];
            if (s.tail == 0) {
                s.pass(part);
            } else if (s.partial.items.len + part.len <= max_tail_bytes) {
                try s.partial.appendSlice(s.gpa, part);
            } else s.lost = true;
            rest = rest[part.len..];
            if (nl != null) {
                s.in_line = false;
                if (s.tail != 0) try s.hold();
            }
        }
    }

    /// Put the finished line in the queue and release what is too old to be
    /// among the last ones.
    fn hold(s: *Selector) error{OutOfMemory}!void {
        const line = try s.partial.toOwnedSlice(s.gpa);
        errdefer s.gpa.free(line);
        try s.held.append(s.gpa, line);
        s.held_bytes += line.len;
        const want = @min(s.tail, max_tail_lines);
        while (s.held.items.len - s.head > want or s.held_bytes > max_tail_bytes) {
            if (s.held.items.len - s.head <= want) s.lost = true;
            s.release(false);
        }
        if (s.tail > max_tail_lines and s.line_no > max_tail_lines) s.lost = true;
        // Drop the released front once it is half of the list.
        if (s.head > s.held.items.len / 2) {
            s.held.replaceRangeAssumeCapacity(0, s.head, &.{});
            s.head = 0;
        }
    }

    fn release(s: *Selector, at_end: bool) void {
        const line = s.held.items[s.head];
        const held: u64 = s.held.items.len - s.head;
        const n = s.line_no - (held - 1);
        var shown = LineRange.anyContains(s.ranges, n);
        if (at_end) for (s.ranges) |r| {
            if (held <= r.tail) shown = true;
        };
        s.begin(n, shown);
        s.pass(line);
        s.head += 1;
        s.held_bytes -= line.len;
        s.gpa.free(line);
    }

    /// The end of an input: what was held back is among its last lines.
    fn finish(s: *Selector) error{OutOfMemory}!void {
        if (s.tail != 0) {
            if (s.partial.items.len != 0) try s.hold();
            while (s.head < s.held.items.len) s.release(true);
        }
    }
};

pub fn run(env: Env, options: Options, inputs: []const Input, writer: *Io.Writer, observer: Observer) error{ OutOfMemory, WriteFailed }!Result {
    var out = stickyout.Out.init(writer);
    var fmt: Formatter = .{ .opts = options, .out = &out };
    const bat_view = options.view != null;
    var view: BatView = if (options.view) |v| .{
        .gpa = env.gpa,
        .style = v.style,
        .color = v.color,
        .styled = v.styled,
        .width = v.width,
        .out = &out,
        .session = v.session,
        .marked = v.highlight_lines,
    } else .{ .gpa = env.gpa, .style = .{}, .color = false, .width = 80, .out = &out };
    const color_on = view.color;
    if (view.marked.len != 0) {
        const mark: syntax.theme.Mark = if (color_on and view.session != null)
            view.session.?.theme.lineMark(&view.mark_buf)
        else
            .{ .sgr = if (view.styled) "\x1b[4m" else "", .fill = false };
        view.mark_sgr = mark.sgr;
        view.mark_fill = mark.fill;
    }
    const forced: ?*syntax.definition.Syntax = if (options.view) |v| v.forced else null;
    var result: Result = .{};
    var buf: [64 * 1024]u8 = undefined;

    for (inputs) |in| {
        const path = in.name orelse "-";
        const opened = in.open(env.io) catch |e| {
            observer.emit(.{ .name = path, .err = e });
            result.failed = true;
            continue;
        };
        defer opened.close(env.io);
        const file = opened.file;
        if (options.output) |output| if (copiesOntoItself(file, output)) {
            out.flush();
            observer.emit(.{ .name = path, .err = error.OutputIsInput });
            result.failed = true;
            continue;
        };

        const marks: ?gitchanges.Changes = if (bat_view and view.style.changes and in.source == .path) gitchanges.load(env, path) else null;
        if (bat_view) view.begin(path, fileSize(env, file), marks);
        defer if (bat_view) view.endFile();
        var first_chunk = true;
        var selector: ?Selector = if (options.line_ranges.len == 0) null else .init(env.gpa, options.line_ranges, if (bat_view) &view else null, &fmt);
        defer if (selector) |*sel| sel.deinit();

        while (true) {
            const n = common.readChunk(env.io, file, &buf) catch |e| {
                observer.emit(.{ .name = path, .err = e });
                result.failed = true;
                break;
            };
            if (n == 0) break;
            if (bat_view) {
                if (first_chunk and view.session != null and color_on) {
                    first_chunk = false;
                    const nl = std.mem.indexOfScalar(u8, buf[0..n], '\n');
                    const first_line = buf[0..if (nl) |k| k + 1 else n];
                    if (forced orelse view.session.?.reg.detect(path, first_line)) |syn| {
                        try view.attach(env.gpa, syn);
                    }
                }
                if (selector == null) view.feed(buf[0..n]);
            }
            if (selector) |*sel| {
                // Input with nothing selected still gets its header.
                if (bat_view and !view.started) view.start(false);
                try sel.feed(buf[0..n]);
            } else if (bat_view) {} else if (options.plain()) {
                out.write(buf[0..n]);
            } else fmt.feed(buf[0..n]);
            // As in GNU, what has been read is written before waiting for
            // more: the input may be someone typing.
            out.flush();
            if (out.failed) return error.WriteFailed;
            if (selector) |*sel| if (sel.done()) break;
        }
        if (selector) |*sel| {
            try sel.finish();
            if (sel.lost) {
                observer.emit(.{ .name = path, .err = error.LineRangeTooLarge });
                result.failed = true;
            }
        }
    }
    fmt.finish();
    try out.finish();
    return result;
}

/// Whether `input` is the regular file `output` writes to, with data still to
/// be read before the place written: copying would never catch up (GNU's test).
fn copiesOntoItself(input: Io.File, output: Io.File) bool {
    var e: sys.E = .SUCCESS;
    const in = sys.fstatFd(input.handle, &e) orelse return false;
    const to = sys.fstatFd(output.handle, &e) orelse return false;
    if (in.ino != to.ino or in.dev_major != to.dev_major or in.dev_minor != to.dev_minor) return false;
    // (No file numbers on Windows: nothing can be told apart there.)
    if (in.ino == 0 or in.mode & 0o170000 != 0o100000) return false;
    const read_at = sys.filePosition(input.handle) orelse return false;
    const flags = sys.getStatusFlags(output.handle, &e) orelse return false;
    const write_at = if (flags & sys.O.APPEND != 0) to.size else sys.filePosition(output.handle) orelse return false;
    return read_at < write_at;
}

/// Size of a regular file, or null (pipes, terminals, errors).
fn fileSize(env: Env, file: Io.File) ?u64 {
    const st = file.stat(env.io) catch return null;
    return if (st.kind == .file) st.size else null;
}

fn testOut(aw: *Io.Writer.Allocating) stickyout.Out {
    return stickyout.Out.init(&aw.writer);
}

test "formatter: -n -E -s" {
    var aw: Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();
    var out = testOut(&aw);
    var f: Formatter = .{ .opts = .{ .number = true, .show_ends = true, .squeeze_blank = true }, .out = &out };
    f.feed("a\n\n\nb");
    try std.testing.expectEqualStrings("     1\ta$\n     2\t$\n     3\tb", aw.written());
}

test "formatter: -v notation" {
    var aw: Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();
    var out = testOut(&aw);
    var f: Formatter = .{ .opts = .{ .show_nonprinting = true, .show_tabs = true }, .out = &out };
    f.feed("\x01\t\x7f\x80\xff");
    try std.testing.expectEqualStrings("^A^I^?M-^@M-^?", aw.written());
}

test "bat view: full style, as bat 0.26.1 prints it" {
    var aw: Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();
    var out = testOut(&aw);
    var v: BatView = .{ .gpa = std.testing.allocator, .style = Style.full, .color = false, .width = 20, .out = &out };
    v.begin("f.txt", 5, null);
    v.feed("a\tb\nc");
    v.finish();
    try std.testing.expectEqualStrings(
        "─────┬──────────────\n" ++
            "     │ File: f.txt\n" ++
            "     │ Size: 5 B\n" ++
            "─────┼──────────────\n" ++
            "   1 │ a   b\n" ++
            "   2 │ c\n" ++
            "─────┴──────────────\n",
        aw.written(),
    );
}

test "bat view: empty file shows <EMPTY> only with a header" {
    var aw: Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();
    var out = testOut(&aw);
    var v: BatView = .{ .gpa = std.testing.allocator, .style = Style.full, .color = false, .width = 20, .out = &out };
    v.begin("e", 0, null);
    v.finish();
    try std.testing.expectEqualStrings(
        "─────┬──────────────\n" ++
            "     │ File: e   <EMPTY>\n" ++
            "     │ Size: 0 B\n" ++
            "─────┴──────────────\n",
        aw.written(),
    );

    aw.clearRetainingCapacity();
    var g: BatView = .{ .gpa = std.testing.allocator, .style = Style.parse("numbers,grid").?, .color = false, .width = 20, .out = &out };
    g.begin("e", 0, null);
    g.finish();
    try std.testing.expectEqual(@as(usize, 0), aw.written().len);
}

test "bat view: long lines wrap under a blank gutter" {
    var aw: Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();
    var out = testOut(&aw);
    var v: BatView = .{ .gpa = std.testing.allocator, .style = .{}, .color = false, .width = 12, .out = &out };
    v.begin("f", 10, null);
    v.feed("abcdefghij\n");
    v.finish();
    try std.testing.expectEqualStrings(
        "─────┬──────\n" ++
            "     │ File: \n" ++
            "     │ f\n" ++
            "─────┼──────\n" ++
            "   1 │ abcde\n" ++
            "     │ fghij\n" ++
            "─────┴──────\n",
        aw.written(),
    );
}

test "human sizes follow bat" {
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("10 B", humanSize(&buf, 10));
    try std.testing.expectEqualStrings("1.0 KB", humanSize(&buf, 1023));
    try std.testing.expectEqualStrings("10.2 KB", humanSize(&buf, 10240));
    try std.testing.expectEqualStrings("1048.6 KB", humanSize(&buf, 1048576));
    try std.testing.expectEqualStrings("2.0 MB", humanSize(&buf, 2000000));
}

test "style list parsing" {
    try std.testing.expect(Style.parse("plain").?.none());
    const s = Style.parse("numbers").?;
    try std.testing.expect(s.numbers and !s.grid and !s.header and !s.size);
    try std.testing.expect(Style.parse("bogus") == null);
}
