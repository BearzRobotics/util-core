// SPDX-License-Identifier: GPL-2.0-or-later
//! wc library: count lines, words, characters, bytes and maximum line length
//! of a set of inputs and write the GNU-format table (or the `--json` form).
//! Reference: GNU coreutils wc(1), POSIX wc.
//!
//! Deviations / limits (also in docs/compatibility/wc.md):
//!   - Locale-specific multibyte handling is not implemented; -m counts UTF-8
//!     code points (bytes that are not continuation bytes), independent of
//!     locale.
//!   - Column width follows GNU wc.c compute_number_width (behaviour confirmed
//!     against GNU wc 9.7): the width is the digit count of the summed st_size
//!     of the regular-file inputs (stdin included when it is a regular file);
//!     any input that is not a regular file (pipe, tty, device) forces a width
//!     of at least 7; inputs that cannot be examined are ignored.
//!   - Words are separated by ASCII whitespace (space, \t \n \v \f \r).
//!   - -L expands tabs to multiples of 8; printable ASCII has width 1 and every
//!     other byte (controls, bytes >= 0x80) width 0, as in the C locale.

const std = @import("std");
const Io = std.Io;
const common = @import("common.zig");
const scan = @import("../bytes.zig");
const wordcount = @import("../wordcount.zig");
const quotearg = @import("../quotearg.zig");

pub const Input = common.Input;
pub const Env = common.Env;
const unicode = @import("../unicode.zig");

pub const Counts = struct {
    lines: u64 = 0,
    words: u64 = 0,
    chars: u64 = 0,
    bytes: u64 = 0,
    max_line: u64 = 0,

    pub fn add(t: *Counts, o: Counts) void {
        t.lines += o.lines;
        t.words += o.words;
        t.chars += o.chars;
        t.bytes += o.bytes;
        t.max_line = @max(t.max_line, o.max_line);
    }
};

/// Which counts to print. All false means the default (lines, words, bytes).
pub const Show = struct { lines: bool = false, words: bool = false, chars: bool = false, bytes: bool = false, max_line: bool = false };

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
        if (s.encoding == .utf8) return s.feedUtf8(chunk);
        for (chunk) |b| {
            if (s.encoding == .bytes or (b & 0xC0) != 0x80) s.c.chars += 1;
            if (s.encoding == .bytes and b == 0xa0 and !s.posixly_correct) {
                s.in_word = false;
                continue;
            }
            s.byte(b);
        }
    }

    fn byte(s: *Scanner, b: u8) void {
            switch (b) {
                '\n' => {
                    s.c.lines += 1;
                    s.endLine();
                    s.in_word = false;
                },
                // GNU: \r and \f end the line for -L purposes.
                '\r', 0x0c => {
                    s.endLine();
                    s.in_word = false;
                },
                '\t' => {
                    s.line_len = (s.line_len / 8 + 1) * 8;
                    s.in_word = false;
                },
                ' ' => {
                    s.line_len += 1;
                    s.in_word = false;
                },
                0x0b => s.in_word = false,
                else => {
                    if (!s.in_word) s.c.words += 1;
                    s.in_word = true;
                    // Only printable ASCII has width (C-locale behaviour).
                    if (b > 0x20 and b < 0x7f) s.line_len += 1;
                },
            }
    }

    fn feedUtf8(s: *Scanner, chunk: []const u8) void {
        var i: usize = 0;
        // Finish the character the last chunk ended in.
        while (s.held_len > 0 and i < chunk.len) {
            if (chunk[i] & 0xC0 != 0x80) break;
            s.held[s.held_len] = chunk[i];
            s.held_len += 1;
            i += 1;
            if (s.held_len == sequenceLength(s.held[0])) break;
        }
        if (s.held_len > 0) {
            if (s.held_len < sequenceLength(s.held[0]) and i == chunk.len) return;
            const held = s.held[0..s.held_len];
            s.held_len = 0;
            s.characters(held);
        }
        // Hold back a character that the next chunk completes.
        var end = chunk.len;
        var back: usize = 1;
        while (back <= 3 and back <= end - i) : (back += 1) {
            const b = chunk[end - back];
            if (b & 0xC0 == 0x80) continue;
            if (sequenceLength(b) > back) {
                end -= back;
                @memcpy(s.held[0..back], chunk[end..]);
                s.held_len = @intCast(back);
            }
            break;
        }
        s.characters(chunk[i..end]);
    }

    fn sequenceLength(first: u8) u3 {
        return switch (first) {
            0xc2...0xdf => 2,
            0xe0...0xef => 3,
            0xf0...0xf4 => 4,
            else => 1,
        };
    }

    fn characters(s: *Scanner, text: []const u8) void {
        var i: usize = 0;
        while (i < text.len) {
            const d = unicode.decode(text, i);
            i += d.len;
            // A byte that is not UTF-8 is part of a word but no character.
            if (!d.valid) {
                if (!s.in_word) s.c.words += 1;
                s.in_word = true;
                continue;
            }
            s.c.chars += 1;
            if (d.cp < 0x80) {
                s.byte(@intCast(d.cp));
                continue;
            }
            s.line_len += unicode.width(d.cp);
            const space = switch (d.cp) {
                0x1680, 0x2000...0x2006, 0x2008...0x200a, 0x2028, 0x2029, 0x205f, 0x3000 => true,
                0x00a0, 0x2007, 0x202f, 0x2060 => !s.posixly_correct,
                else => false,
            };
            if (space) {
                s.in_word = false;
            } else {
                if (!s.in_word) s.c.words += 1;
                s.in_word = true;
            }
        }
    }

    fn endLine(s: *Scanner) void {
        s.c.max_line = @max(s.c.max_line, s.line_len);
        s.line_len = 0;
    }

    pub fn finish(s: *Scanner) Counts {
        if (s.held_len > 0) s.characters(s.held[0..s.held_len]);
        s.held_len = 0;
        s.endLine();
        return s.c;
    }
};

/// The width of the number columns for these inputs, found before any of them
/// is read, as GNU does.
pub fn columnWidth(env: Env, opts: Options, inputs: []const Input) usize {
    const show = selection(opts.show);
    const selected: u32 = @as(u32, @intFromBool(show.lines)) + @intFromBool(show.words) +
        @intFromBool(show.chars) + @intFromBool(show.bytes) + @intFromBool(show.max_line);
    if (opts.total == .only or (selected == 1 and inputs.len <= 1)) return 1;
    var size_sum: u64 = 0;
    var min_width: usize = 1;
    for (inputs) |in| {
        const st = switch (in.source) {
            .path => |p| Io.Dir.cwd().statFile(env.io, p, .{}),
            .file => |f| f.stat(env.io),
        } catch continue;
        if (st.kind == .file) size_sum +|= st.size else min_width = 7;
    }
    return @max(digits(size_sum), min_width);
}

fn selection(show: Show) Show {
    const any = show.lines or show.words or show.chars or show.bytes or show.max_line;
    return if (any) show else .{ .lines = true, .words = true, .bytes = true };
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
        var o = opts;
        o.show = selection(o.show);
        return .{ .env = env, .opts = o, .width = width, .out = out, .observer = obs };
    }

    /// Count one input and write its line.
    pub fn add(r: *Report, in: Input) Io.Writer.Error!void {
        r.named += 1;
        var buf: [64 * 1024]u8 = undefined;
        const counts = countInput(r.env, in, r.opts.show, r.opts.encoding, r.opts.posixly_correct, &buf) catch |e| failed: {
            // What was already counted comes before the diagnostic.
            try r.out.flush();
            r.observer.emit(.{ .name = in.name orelse "-", .err = e });
            r.result.failed = true;
            // GNU opens a directory fine and fails on the read, so it still
            // prints a line of zeros for it.
            if (e != error.IsDir) return;
            break :failed Counts{};
        };
        r.sum.add(counts);
        if (r.opts.total == .only) return;
        if (r.opts.json) return wordcount.writeEntry(r.out, jsonEntry(r.opts.show, counts, in.name, false));
        try printLine(r.out, r.opts.show, counts, r.width, in.name);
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
            if (r.opts.json) {
                try wordcount.writeEntry(r.out, jsonEntry(r.opts.show, r.sum, null, true));
            } else {
                try printLine(r.out, r.opts.show, r.sum, r.width, if (r.opts.total == .only) null else "total");
            }
        }
        return r.result;
    }
};

/// Count every input and write the report to `out`.
pub fn run(env: Env, opts: Options, inputs: []const Input, out: *Io.Writer, obs: Observer) (Io.Writer.Error || error{OutOfMemory})!Result {
    var report: Report = .init(env, opts, columnWidth(env, opts, inputs), out, obs);
    for (inputs) |in| try report.add(in);
    return report.finish();
}

/// The selected counts of one input as a `wordcount.Entry`.
fn jsonEntry(show: Show, c: Counts, file: ?[]const u8, is_total: bool) wordcount.Entry {
    return .{
        .file = file,
        .total = is_total,
        .lines = if (show.lines) c.lines else null,
        .words = if (show.words) c.words else null,
        .chars = if (show.chars) c.chars else null,
        .bytes = if (show.bytes) c.bytes else null,
        .max_line_length = if (show.max_line) c.max_line else null,
    };
}

fn countInput(env: Env, in: Input, show: Show, encoding: Encoding, posixly_correct: bool, buf: []u8) !Counts {
    const opened = try in.open(env.io);
    defer opened.close(env.io);
    const file = opened.file;
    var s: Scanner = .{ .encoding = encoding, .posixly_correct = posixly_correct, .lines_only = !show.words and !show.chars and !show.max_line };
    // -c alone: a regular file's size is its byte count (what GNU does too),
    // when the size can be trusted.
    const only_bytes = show.bytes and !show.lines and !show.words and !show.chars and !show.max_line;
    if (only_bytes and in.source == .path) {
        if (file.stat(env.io)) |st| {
            if (st.kind == .file and try common.sizeIsReal(env.io, file, st.size)) return .{ .bytes = st.size };
        } else |_| {}
    }
    while (true) {
        const n = try common.readChunk(env.io, file, buf);
        if (n == 0) break;
        s.feed(buf[0..n]);
    }
    return s.finish();
}

fn printLine(out: *Io.Writer, show: Show, c: Counts, width: usize, name: ?[]const u8) Io.Writer.Error!void {
    var first = true;
    inline for (.{
        .{ show.lines, "lines" },
        .{ show.words, "words" },
        .{ show.chars, "chars" },
        .{ show.bytes, "bytes" },
        .{ show.max_line, "max_line" },
    }) |item| {
        if (item[0]) {
            if (!first) try out.writeByte(' ');
            first = false;
            try padNumber(out, @field(c, item[1]), width);
        }
    }
    if (name) |n| {
        try out.writeByte(' ');
        // A name with a newline is quoted so that each input has one line.
        if (std.mem.indexOfScalar(u8, n, '\n') != null) try writeQuoted(out, n) else try out.writeAll(n);
    }
    try out.writeByte('\n');
}

fn writeQuoted(out: *Io.Writer, name: []const u8) Io.Writer.Error!void {
    var buf: [4096]u8 = undefined;
    var fixed: std.heap.FixedBufferAllocator = .init(&buf);
    const quoted = quotearg.quoteAlloc(fixed.allocator(), name, .shell_escape, null) catch return out.writeAll(name);
    try out.writeAll(quoted);
}

fn padNumber(out: *Io.Writer, value: u64, width: usize) Io.Writer.Error!void {
    var tmp: [20]u8 = undefined;
    const s = std.fmt.bufPrint(&tmp, "{d}", .{value}) catch unreachable;
    var i = s.len;
    while (i < width) : (i += 1) try out.writeByte(' ');
    try out.writeAll(s);
}

fn digits(n: u64) usize {
    var d: usize = 1;
    var v = n;
    while (v >= 10) : (v /= 10) d += 1;
    return d;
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
