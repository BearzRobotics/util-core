// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! wc: count lines, words, characters, bytes and the longest line.
//!
//! Written from POSIX wc, the GNU coreutils manual ("wc invocation"), and the
//! observed behaviour of the installed program and of the previous build of
//! this command (which code points separate words, what takes a column, and
//! how the number columns are sized).

const std = @import("std");
const common = @import("common.zig");
const scan = @import("../bytes.zig");
const wordcount = @import("../wordcount.zig");
const quotearg = @import("../quotearg.zig");
const unicode = @import("../unicode.zig");
const sys = @import("../sys.zig");
const Io = std.Io;

pub const Input = common.Input;

pub const Env = common.Env;

pub const Counts = struct {
    lines: u64 = 0,
    words: u64 = 0,
    chars: u64 = 0,
    bytes: u64 = 0,
    max_line: u64 = 0,

    pub fn add(t: *Counts, o: Counts) void {
        t.lines +|= o.lines;
        t.words +|= o.words;
        t.chars +|= o.chars;
        t.bytes +|= o.bytes;
        t.max_line = @max(t.max_line, o.max_line);
    }
};

/// Which counts to print. All false means the default (lines, words, bytes).
pub const Show = struct {
    lines: bool = false,
    words: bool = false,
    chars: bool = false,
    bytes: bool = false,
    max_line: bool = false,
};

/// When to print the line of totals (--total).
pub const Total = enum {
    /// When there is more than one input.
    auto,
    always,
    /// Only the totals, unlabelled.
    only,
    never,
};

/// How characters, words and widths are told apart.
pub const Encoding = enum {
    /// Characters are counted as UTF-8, words and widths as ASCII.
    mixed,
    /// The C locale: every byte is a character.
    bytes,
    /// A UTF-8 locale.
    utf8,
};

pub const Options = struct {
    encoding: Encoding = .mixed,
    /// No-break spaces do not separate words (POSIXLY_CORRECT).
    posixly_correct: bool = false,
    show: Show = .{},
    total: Total = .auto,
    /// One JSON object per input instead of the table.
    json: bool = false,
};

/// Something went wrong with one input; the run continues with the next.
pub const Event = struct {
    /// The input as the caller named it ("-" for standard input).
    name: []const u8,
    err: anyerror,
};

pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// True when at least one input failed (the wrapper exits 1).
    failed: bool = false,
};

fn isAsciiSpace(c: u32) bool {
    return c == ' ' or (c >= '\t' and c <= '\r');
}

fn isNoBreakSpace(cp: u32) bool {
    return cp == 0xa0 or cp == 0x2007 or cp == 0x202f or cp == 0x2060;
}

/// The other separators of a UTF-8 locale.
fn isWideSpace(cp: u32) bool {
    return switch (cp) {
        0x1680, 0x2000...0x2006, 0x2008...0x200a, 0x2028, 0x2029, 0x205f, 0x3000 => true,
        else => false,
    };
}

/// Whether `s` is only the start of a sequence, so that more bytes are needed
/// to decide what it is.
fn incomplete(s: []const u8) bool {
    const need: usize = switch (s[0]) {
        0xc2...0xdf => 2,
        0xe0...0xef => 3,
        0xf0...0xf4 => 4,
        else => return false,
    };
    if (s.len >= need) return false;
    for (s[1..]) |b| if (b & 0xc0 != 0x80) return false;
    return true;
}

const Block = @Vector(32, u8);

/// Per-file scanning state carried across chunk boundaries.
pub const Scanner = struct {
    c: Counts = .{},
    in_word: bool = false,
    line_len: u64 = 0,
    /// Only lines and/or bytes are wanted: count newlines with a vector loop
    /// instead of running the per-byte state machine.
    lines_only: bool = false,
    encoding: Encoding = .mixed,
    posixly_correct: bool = false,
    /// A UTF-8 character cut off at the end of a chunk.
    held: [4]u8 = undefined,
    held_len: u3 = 0,

    pub fn feed(s: *Scanner, chunk: []const u8) void {
        s.c.bytes += chunk.len;
        if (s.lines_only) {
            s.c.lines += scan.count(chunk, '\n');
            return;
        }
        var i: usize = 0;
        // Finish a character left over from the last chunk, byte by byte.
        while (s.held_len > 0 and i < chunk.len) {
            s.held[s.held_len] = chunk[i];
            s.held_len += 1;
            i += 1;
            s.drainHeld(false);
        }
        while (i < chunk.len) {
            if (chunk.len - i >= 32 and s.block(chunk[i..][0..32])) {
                i += 32;
                continue;
            }
            const stop = @min(chunk.len, i + 32);
            while (i < stop) {
                const b = chunk[i];
                if (b < 0x80) {
                    s.ascii(b);
                    i += 1;
                } else if (s.encoding != .utf8) {
                    s.high(b);
                    i += 1;
                } else if (incomplete(chunk[i..])) {
                    const rest = chunk[i..];
                    @memcpy(s.held[0..rest.len], rest);
                    s.held_len = @intCast(rest.len);
                    return;
                } else i += s.character(chunk, i);
            }
        }
    }

    pub fn finish(s: *Scanner) Counts {
        s.drainHeld(true);
        s.c.max_line = @max(s.c.max_line, s.line_len);
        return s.c;
    }

    fn drainHeld(s: *Scanner, at_end: bool) void {
        while (s.held_len > 0) {
            const have = s.held[0..s.held_len];
            if (!at_end and have[0] >= 0x80 and incomplete(have)) return;
            var used: usize = 1;
            if (have[0] < 0x80) s.ascii(have[0]) else used = s.character(have, 0);
            const left = s.held_len - used;
            std.mem.copyForwards(u8, s.held[0..left], s.held[used..s.held_len]);
            s.held_len = @intCast(left);
        }
    }

    /// Thirty-two bytes of printable ASCII and newlines at once; false when
    /// there is anything else among them.
    fn block(s: *Scanner, p: *const [32]u8) bool {
        const v: Block = p.*;
        const newline: u32 = @bitCast(v == @as(Block, @splat('\n')));
        const printable: u32 = @bitCast((v -% @as(Block, @splat(' '))) < @as(Block, @splat(0x7f - ' ')));
        if (printable | newline != std.math.maxInt(u32)) return false;
        const space: u32 = newline | @as(u32, @bitCast(v == @as(Block, @splat(' '))));
        // A word starts at a non-space that follows a space.
        const after_space = (space << 1) | @intFromBool(!s.in_word);
        s.c.words += @popCount(~space & after_space);
        s.in_word = space >> 31 == 0;
        s.c.chars += 32;
        var rest = newline;
        var from: u32 = 0;
        while (rest != 0) : (rest &= rest - 1) {
            const at: u32 = @ctz(rest);
            s.c.max_line = @max(s.c.max_line, s.line_len + (at - from));
            s.line_len = 0;
            from = at + 1;
        }
        s.line_len += 32 - from;
        s.c.lines += @popCount(newline);
        return true;
    }

    fn separator(s: *Scanner) void {
        s.in_word = false;
    }

    fn wordByte(s: *Scanner) void {
        s.c.words += @intFromBool(!s.in_word);
        s.in_word = true;
    }

    fn ascii(s: *Scanner, b: u8) void {
        s.c.chars += 1;
        switch (b) {
            '\n', '\r', 0x0c => {
                s.c.lines += @intFromBool(b == '\n');
                s.c.max_line = @max(s.c.max_line, s.line_len);
                s.line_len = 0;
                s.separator();
            },
            '\t' => {
                s.line_len += 8 - s.line_len % 8;
                s.separator();
            },
            ' ' => {
                s.line_len += 1;
                s.separator();
            },
            0x0b => s.separator(),
            else => {
                s.line_len += @intFromBool(b > ' ' and b < 0x7f);
                s.wordByte();
            },
        }
    }

    /// A byte above ASCII where it is not part of a decoded character.
    fn high(s: *Scanner, b: u8) void {
        switch (s.encoding) {
            .bytes => {
                s.c.chars += 1;
                // The C locale's one byte above ASCII that separates words.
                if (b == 0xa0 and !s.posixly_correct) return s.separator();
            },
            .mixed => s.c.chars += @intFromBool(b & 0xc0 != 0x80),
            .utf8 => {},
        }
        s.wordByte();
    }

    /// One UTF-8 character at `text[i]` (not ASCII); the bytes it used.
    fn character(s: *Scanner, text: []const u8, i: usize) usize {
        const d = unicode.decode(text, i);
        if (!d.valid) {
            s.wordByte();
            return 1;
        }
        s.c.chars += 1;
        s.line_len += unicode.width(d.cp);
        if (isWideSpace(d.cp) or (isNoBreakSpace(d.cp) and !s.posixly_correct))
            s.separator()
        else
            s.wordByte();
        return d.len;
    }
};

/// The counts in the order they are printed (the fields of `Show`).
const columns_in_order = .{ "lines", "words", "chars", "bytes", "max_line" };

fn selection(show: Show) Show {
    if (show.lines or show.words or show.chars or show.bytes or show.max_line) return show;
    return .{ .lines = true, .words = true, .bytes = true };
}

/// The width of the number columns for these inputs, found before any of them
/// is read, as GNU does.
pub fn columnWidth(env: Env, opts: Options, inputs: []const Input) usize {
    if (opts.total == .only or inputs.len == 0) return 1;
    const show = selection(opts.show);
    var columns: usize = 0;
    inline for (columns_in_order) |name| columns += @intFromBool(@field(show, name));
    // A single number needs no alignment.
    if (columns == 1 and inputs.len == 1) return 1;

    var total: u64 = 0;
    var least: usize = 1;
    for (inputs) |in| {
        const st = switch (in.source) {
            .path => |p| Io.Dir.cwd().statFile(env.io, p, .{}),
            .file => |f| f.stat(env.io),
        } catch continue;
        // The size of anything else says nothing about its counts.
        if (st.kind == .file) total +|= st.size else least = 7;
    }
    var digits: usize = 1;
    while (total >= 10) : (total /= 10) digits += 1;
    return @max(digits, least);
}

/// The bytes left in a regular file, found without reading it; null when it
/// has to be read.
fn sizeLeft(io: Io, file: Io.File) ?u64 {
    const st = file.stat(io) catch return null;
    if (st.kind != .file) return null;
    if (!(common.sizeIsReal(io, file, st.size) catch return null)) return null;
    const here = sys.filePosition(file.handle) orelse return null;
    // Leave the offset where reading would have left it.
    var err: std.os.linux.E = .SUCCESS;
    const seek_end = 2;
    _ = sys.seekFd(file.handle, 0, seek_end, &err) orelse return null;
    return st.size -| here;
}

/// A report built one input at a time, for a caller that learns the names as
/// it goes (--files0-from reading a pipe). `run` does this for a whole list.
pub const Report = struct {
    env: Env,
    opts: Options,
    width: usize,
    out: *Io.Writer,
    observer: Observer,
    sum: Counts = .{},
    /// Inputs named so far, counted or not.
    named: usize = 0,
    result: Result = .{},

    pub fn init(env: Env, opts: Options, width: usize, out: *Io.Writer, obs: Observer) Report {
        return .{ .env = env, .opts = opts, .width = width, .out = out, .observer = obs };
    }

    /// Count one input and write its line.
    pub fn add(r: *Report, in: Input) Io.Writer.Error!void {
        r.named += 1;
        const io = r.env.io;
        const show = selection(r.opts.show);
        var s: Scanner = .{
            .encoding = r.opts.encoding,
            .posixly_correct = r.opts.posixly_correct,
            .lines_only = !(show.words or show.chars or show.max_line),
        };

        const opened = in.open(io) catch |e| {
            // A directory still gets its line of zeros, ahead of the message.
            if (e == error.IsDir) try r.line(.{}, in.name, false);
            try r.fail(in, e);
            return;
        };
        defer opened.close(io);

        var read_error: ?anyerror = null;
        const known: ?u64 = if (show.bytes and !show.lines and s.lines_only) sizeLeft(io, opened.file) else null;
        if (known) |n| {
            s.c.bytes = n;
        } else {
            var buf: [64 * 1024]u8 = undefined;
            while (true) {
                const n = common.readChunk(io, opened.file, &buf) catch |e| {
                    // What was counted before the error is still printed,
                    // ahead of the message.
                    read_error = e;
                    break;
                };
                if (n == 0) break;
                s.feed(buf[0..n]);
            }
        }
        const counts = s.finish();
        r.sum.add(counts);
        try r.line(counts, in.name, false);
        if (read_error) |e| try r.fail(in, e);
    }

    /// Note a name the caller refused: it still counts towards `Total.auto`.
    pub fn refuse(r: *Report) void {
        r.named += 1;
        r.result.failed = true;
    }

    /// Write the totals, if they are due.
    pub fn finish(r: *Report) Io.Writer.Error!Result {
        const due = switch (r.opts.total) {
            .auto => r.named > 1,
            .always, .only => true,
            .never => false,
        };
        if (due) {
            const label: ?[]const u8 = if (r.opts.total == .only) null else "total";
            try r.line(r.sum, label, true);
        }
        return r.result;
    }

    fn fail(r: *Report, in: Input, err: anyerror) Io.Writer.Error!void {
        r.result.failed = true;
        // Keep the message in its place among the lines already written.
        try r.out.flush();
        r.observer.emit(.{ .name = in.name orelse "-", .err = err });
    }

    fn line(r: *Report, c: Counts, name: ?[]const u8, is_total: bool) Io.Writer.Error!void {
        if (!is_total and r.opts.total == .only) return;
        const show = selection(r.opts.show);
        const out = r.out;
        if (r.opts.json) {
            return wordcount.writeEntry(out, .{
                .file = if (is_total) null else name,
                .total = is_total,
                .lines = if (show.lines) c.lines else null,
                .words = if (show.words) c.words else null,
                .chars = if (show.chars) c.chars else null,
                .bytes = if (show.bytes) c.bytes else null,
                .max_line_length = if (show.max_line) c.max_line else null,
            });
        }
        var first = true;
        inline for (columns_in_order) |column| {
            if (@field(show, column)) {
                if (!first) try out.writeByte(' ');
                first = false;
                var digits: [24]u8 = undefined;
                const text = std.fmt.bufPrint(&digits, "{d}", .{@field(c, column)}) catch unreachable;
                if (r.width > text.len) try out.splatByteAll(' ', r.width - text.len);
                try out.writeAll(text);
            }
        }
        if (name) |n| {
            try out.writeByte(' ');
            // A newline in a name would break the table, so quote such names.
            const quoted: ?[]u8 = if (std.mem.findScalar(u8, n, '\n') != null)
                quotearg.quoteAlloc(r.env.gpa, n, .shell_escape, null) catch null
            else
                null;
            defer if (quoted) |q| r.env.gpa.free(q);
            try out.writeAll(quoted orelse n);
        }
        try out.writeByte('\n');
    }
};

/// Count every input and write the report to `out`.
pub fn run(env: Env, opts: Options, inputs: []const Input, out: *Io.Writer, obs: Observer) (Io.Writer.Error || error{OutOfMemory})!Result {
    var report: Report = .init(env, opts, columnWidth(env, opts, inputs), out, obs);
    for (inputs) |in| try report.add(in);
    return report.finish();
}

test "scanner counts" {
    var s: Scanner = .{};
    s.feed("hello wor");
    s.feed("ld\n\tfoo  bar\n");
    const c = s.finish();
    try std.testing.expectEqual(@as(u64, 2), c.lines);
    try std.testing.expectEqual(@as(u64, 4), c.words);
    try std.testing.expectEqual(@as(u64, 22), c.bytes);
    try std.testing.expectEqual(@as(u64, 16), c.max_line); // "\tfoo  bar" = 8+3+2+3
}

test "wc: counts do not depend on where chunks split" {
    const text = "héllo\u{3000}日本 \xe2\x80a\xff\tx\u{a0}y\r\n" ++ "plain words on a long enough line to fill a block twice over, surely\n\xf0\x9f";
    for ([_]Encoding{ .utf8, .bytes, .mixed }) |encoding| {
        var whole: Scanner = .{ .encoding = encoding };
        whole.feed(text);
        const want = whole.finish();
        for (1..8) |step| {
            var s: Scanner = .{ .encoding = encoding };
            var i: usize = 0;
            while (i < text.len) : (i += step) s.feed(text[i..@min(i + step, text.len)]);
            try std.testing.expectEqual(want, s.finish());
        }
    }
}
