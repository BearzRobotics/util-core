// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The engine of `csplit`: cuts one input into numbered files at line numbers
//! and at lines matching regular expressions.
//!
//! The whole input is read first and indexed by line, so that every pattern is
//! a matter of arithmetic on line numbers: a piece is a run of whole lines,
//! and a negative offset needs no look-behind buffer.
//!
//! Sources: POSIX.1-2024 `csplit`, the GNU coreutils manual and man page for
//! `csplit`, C `printf` for the suffix format, and the observed behaviour of
//! the installed programs. No GNU source code was read while writing it.

const std = @import("std");
const rx = @import("../regexutil.zig");
const common = @import("common.zig");
const posixre = @import("../posixre.zig");
const sys = @import("../sys.zig");
const Io = std.Io;

pub const Env = common.Env;

pub const Control = struct {
    offset: i64 = 0,

    lines_required: i64 = 0,

    repeat: i64 = 0,

    /// Index of the pattern operand, for diagnostics (into `Options.args`).
    argnum: usize = 0,

    repeat_forever: bool = false,

    ignore: bool = false,

    regexpr: bool = false,

    re: ?posixre.Compiled = null,
};

pub const Options = struct {
    /// The pattern operands as given (index 0 is the input file name); only
    /// used to quote the offending pattern in events.
    args: []const []const u8,

    /// Parsed patterns, in order.
    controls: []Control,

    prefix: []const u8 = "xx",

    /// --suffix-format (already validated); null: zero-padded decimal.
    suffix_format: ?[]const u8 = null,

    /// -n: minimum digits of the default suffix.
    digits: usize = 2,

    /// -s/-q: do not print the byte counts.
    suppress_count: bool = false,

    /// -k: keep the files created so far when an error stops the run.
    keep_files: bool = false,

    /// -z: remove empty output files.
    elide_empty_files: bool = false,

    /// --suppress-matched.
    suppress_matched: bool = false,
};

/// Problems, reported before the run ends with status 1 (the byte counts of
/// pieces written so far have already been printed).
pub const Event = union(enum) {
    /// The input is a directory: GNU fails on the first read.
    read_error_directory,

    /// Reading the input failed.
    read_error,

    create_failed: struct { name: []const u8, err: anyerror },

    write_error: []const u8,

    delete_failed: struct { name: []const u8, err: anyerror },

    /// `text` is the pattern operand (or the line number); `repetition` 0 means none.
    line_out_of_range: struct { text: []const u8, repetition: i64 },

    match_not_found: struct { text: []const u8, repetition: i64 },

    memory_exhausted,
};

pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// Process exit status the run ended with (0 or 1).
    status: u8 = 0,

    /// Writing the byte counts to the caller's writer failed (only
    /// reported when the run otherwise ended normally, as before).
    stdout_failed: bool = false,
};

/// Output goes to the file in portions of at least this size, the last one
/// when the piece is closed. It decides whether a failing disk is noticed
/// before or after a diagnostic about the pattern.
const portion = 64 * 1024;

/// The widest suffix (field width or precision) that is built at all.
const max_suffix_width = 1 << 20;

/// How the names of the output files are made: the prefix, then the suffix
/// format with the file's number put in.
const Naming = struct {
    prefix: []const u8,
    /// Text around the conversion; "%%" in it stands for "%".
    before: []const u8 = "",
    after: []const u8 = "",
    left: bool = false,
    zero: bool = false,
    alternate: bool = false,
    width: usize = 0,
    precision: ?usize = null,
    conversion: u8 = 'd',

    fn init(opts: Options) Naming {
        var n: Naming = .{ .prefix = opts.prefix };
        const fmt = opts.suffix_format orelse {
            n.zero = true;
            n.width = opts.digits;
            return n;
        };
        var i: usize = 0;
        while (i + 1 < fmt.len) : (i += 1) {
            if (fmt[i] != '%') continue;
            if (fmt[i + 1] != '%') break;
            i += 1;
        }
        n.before = fmt[0..i];
        i = @min(i + 1, fmt.len);
        while (i < fmt.len) : (i += 1) switch (fmt[i]) {
            '-' => n.left = true,
            '0' => n.zero = true,
            '#' => n.alternate = true,
            '\'' => {}, // no digit grouping in the C locale
            else => break,
        };
        n.width = decimal(fmt, &i);
        if (i < fmt.len and fmt[i] == '.') {
            i += 1;
            n.precision = decimal(fmt, &i);
        }
        if (i < fmt.len) {
            n.conversion = fmt[i];
            n.after = fmt[i + 1 ..];
        }
        return n;
    }

    fn decimal(text: []const u8, i: *usize) usize {
        var v: usize = 0;
        while (i.* < text.len and std.ascii.isDigit(text[i.*])) : (i.* += 1) {
            v = v *| 10 +| (text[i.*] - '0');
        }
        return v;
    }

    /// The name of file `number`, owned by the caller. A suffix too wide to
    /// build counts as running out of memory.
    fn name(n: Naming, gpa: std.mem.Allocator, number: u64) error{OutOfMemory}![]u8 {
        if (n.width > max_suffix_width or (n.precision orelse 0) > max_suffix_width) return error.OutOfMemory;

        var buf: [32]u8 = undefined;
        var digits: []const u8 = switch (n.conversion) {
            'o' => std.fmt.bufPrint(&buf, "{o}", .{number}) catch unreachable,
            'x' => std.fmt.bufPrint(&buf, "{x}", .{number}) catch unreachable,
            'X' => std.fmt.bufPrint(&buf, "{X}", .{number}) catch unreachable,
            else => std.fmt.bufPrint(&buf, "{d}", .{number}) catch unreachable,
        };
        if (number == 0 and n.precision == 0) digits = "";
        const zeros = (n.precision orelse 0) -| digits.len;
        const mark: []const u8 = if (!n.alternate) "" else switch (n.conversion) {
            // "#o" adds a zero unless the result is a lone "0" already.
            'o' => if (zeros == 0 and std.mem.eql(u8, digits, "0")) "" else "0",
            'x' => if (number == 0) "" else "0x",
            'X' => if (number == 0) "" else "0X",
            else => "",
        };
        const pad = n.width -| (mark.len + zeros + digits.len);
        const zero_pad = n.zero and !n.left and n.precision == null;

        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(gpa);
        try out.appendSlice(gpa, n.prefix);
        try appendLiteral(gpa, &out, n.before);
        if (!n.left and !zero_pad) try out.appendNTimes(gpa, ' ', pad);
        try out.appendSlice(gpa, mark);
        if (zero_pad) try out.appendNTimes(gpa, '0', pad);
        try out.appendNTimes(gpa, '0', zeros);
        try out.appendSlice(gpa, digits);
        if (n.left) try out.appendNTimes(gpa, ' ', pad);
        try appendLiteral(gpa, &out, n.after);
        return out.toOwnedSlice(gpa);
    }

    fn appendLiteral(gpa: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) error{OutOfMemory}!void {
        var i: usize = 0;
        while (i < text.len) : (i += 1) {
            try out.append(gpa, text[i]);
            if (text[i] == '%') i += 1;
        }
    }
};

/// The output file being filled. Its bytes are `data[start..end]` of the
/// input, of which those before `sent` are in the file already.
const Piece = struct {
    file: Io.File,
    name: []u8,
    start: usize,
    sent: usize,
    end: usize,
};

/// The run has been ended and everything about that has been done.
const Stop = error{Stop};

const Splitter = struct {
    env: Env,
    opts: Options,
    out: *Io.Writer,
    obs: Observer,
    naming: Naming,

    data: []const u8 = "",
    /// Where each line of `data` ends, its newline included.
    ends: []const usize = &.{},
    /// The input operand was a directory: it fails when first looked at.
    unreadable: bool = false,

    /// The first line (counted from 0) not yet written or skipped.
    next: usize = 0,
    /// The first line no pattern has looked at yet; never less than `next`.
    /// It runs ahead of `next` after a match with a negative offset.
    unseen: usize = 0,
    /// Output files in existence, which is also the next file's number.
    files: u64 = 0,
    piece: ?Piece = null,
    stdout_failed: bool = false,
    /// A "{*}" that ran out of matches ends the run successfully, whatever
    /// became of the byte counts.
    ran_out: bool = false,

    fn lineStart(s: *const Splitter, line: usize) usize {
        return if (line == 0) 0 else s.ends[line - 1];
    }

    fn lineText(s: *const Splitter, line: usize) []const u8 {
        const text = s.data[s.lineStart(line)..s.ends[line]];
        return if (text.len > 0 and text[text.len - 1] == '\n') text[0 .. text.len - 1] else text;
    }

    fn flushCounts(s: *Splitter) void {
        s.out.flush() catch {
            s.stdout_failed = true;
        };
    }

    /// Report why the run cannot go on, finish the open piece, and remove the
    /// output files unless they are to be kept.
    fn stop(s: *Splitter, why: Event) Stop {
        s.obs.emit(why);
        // A second failure, while finishing, is reported by `close` itself.
        s.close() catch {};
        s.removeFiles();
        return error.Stop;
    }

    /// As `stop`, with the byte counts so far shown ahead of the diagnostic.
    fn stopAfterCounts(s: *Splitter, why: Event) Stop {
        s.flushCounts();
        return s.stop(why);
    }

    fn removeFiles(s: *Splitter) void {
        if (s.opts.keep_files) return;
        while (s.files > 0) {
            s.files -= 1;
            // The name was built once already, so only memory can fail here.
            const name = s.naming.name(s.env.gpa, s.files) catch continue;
            defer s.env.gpa.free(name);
            Io.Dir.cwd().deleteFile(s.env.io, name) catch |e| s.obs.emit(.{ .delete_failed = .{ .name = name, .err = e } });
        }
    }

    fn open(s: *Splitter) Stop!void {
        const name = s.naming.name(s.env.gpa, s.files) catch return s.stop(.memory_exhausted);
        const file = Io.Dir.cwd().createFile(s.env.io, name, .{}) catch |e| {
            defer s.env.gpa.free(name);
            return s.stop(.{ .create_failed = .{ .name = name, .err = e } });
        };
        const at = s.lineStart(s.next);
        s.piece = .{ .file = file, .name = name, .start = at, .sent = at, .end = at };
        s.files += 1;
    }

    /// Write what the open piece has not sent yet. On failure the file is
    /// closed and the failure reported; no byte count is printed for it.
    fn send(s: *Splitter) Stop!void {
        const p = &s.piece.?;
        if (p.sent == p.end) return;
        p.file.writeStreamingAll(s.env.io, s.data[p.sent..p.end]) catch {
            const lost = p.*;
            s.piece = null;
            defer s.env.gpa.free(lost.name);
            s.obs.emit(.{ .write_error = lost.name });
            lost.file.close(s.env.io);
            s.removeFiles();
            return error.Stop;
        };
        p.sent = p.end;
    }

    /// Finish the open piece, if any: print its size, or drop it when it is
    /// empty and empty files are not wanted.
    fn close(s: *Splitter) Stop!void {
        if (s.piece == null) return;
        try s.send();
        const p = s.piece.?;
        s.piece = null;
        defer s.env.gpa.free(p.name);
        // The close is where a delayed write error shows.
        if (sys.closeFd(p.file.handle) != null) {
            s.obs.emit(.{ .write_error = p.name });
            s.removeFiles();
            return error.Stop;
        }
        const size = p.end - p.start;
        if (size == 0 and s.opts.elide_empty_files) {
            // A file that cannot be removed is left; its name is used again.
            Io.Dir.cwd().deleteFile(s.env.io, p.name) catch {};
            s.files -= 1;
        } else if (!s.opts.suppress_count) {
            s.out.print("{d}\n", .{size}) catch {
                s.stdout_failed = true;
            };
        }
    }

    /// Move on to line `to`, copying the lines passed into the open piece if
    /// there is one.
    fn advance(s: *Splitter, to: usize) Stop!void {
        while (s.next < to) : (s.next += 1) {
            if (s.piece) |*p| {
                p.end = s.ends[s.next];
                if (p.end - p.sent >= portion) try s.send();
            }
        }
        s.unseen = @max(s.unseen, s.next);
    }

    fn needInput(s: *Splitter) Stop!void {
        if (s.unreadable) return s.stop(.read_error_directory);
    }

    /// --suppress-matched: the line a split was made at belongs to no piece.
    fn dropBoundaryLine(s: *Splitter) void {
        if (s.opts.suppress_matched and s.next < s.ends.len) {
            s.next += 1;
            s.unseen = @max(s.unseen, s.next);
        }
    }

    /// Split before line number `number` (counted from 1).
    fn splitAtLine(s: *Splitter, number: u64, text: []const u8, repetition: i64) Stop!void {
        const out_of_range: Event = .{ .line_out_of_range = .{ .text = text, .repetition = repetition } };
        const boundary = number -| 1;
        try s.open();
        try s.needInput();
        // There has to be input left: something to copy, or, when the boundary
        // line is going to be dropped, a line no pattern has been through.
        const remaining = if (s.opts.suppress_matched) s.unseen else s.next;
        if (remaining >= s.ends.len) return s.stopAfterCounts(out_of_range);
        try s.advance(@intCast(@min(boundary, s.ends.len)));
        if (boundary > s.ends.len) return s.stopAfterCounts(out_of_range);
        try s.close();
        // The line split at has to exist, unless it was to be dropped anyway.
        if (!s.opts.suppress_matched and s.unseen >= s.ends.len) return s.stopAfterCounts(out_of_range);
        s.dropBoundaryLine();
    }

    /// Split at the next line matching `searcher`'s pattern. False when the
    /// patterns are exhausted: a "{*}" repetition found no further match.
    fn splitAtMatch(s: *Splitter, searcher: anytype, c: Control, text: []const u8, repetition: i64) Stop!bool {
        // "%REGEXP%" discards what it passes over: no file is open for it.
        if (!c.ignore) try s.open();
        try s.needInput();

        const first = s.unseen;
        var line = first;
        while (line < s.ends.len) : (line += 1) {
            const found = searcher.find(s.lineText(line), 0) catch |e| switch (e) {
                error.OutOfMemory => return s.stop(.memory_exhausted),
                else => null,
            };
            if (found != null) break;
        } else {
            try s.advance(s.ends.len);
            if (!c.repeat_forever) return s.stopAfterCounts(.{ .match_not_found = .{ .text = text, .repetition = repetition } });
            try s.close();
            return false;
        }

        const boundary = @as(i128, line) + c.offset;
        // An offset that leaves the input is reported without the repetition.
        const out_of_range: Event = .{ .line_out_of_range = .{ .text = text, .repetition = 0 } };
        if (boundary < s.next) return s.stop(out_of_range);
        if (boundary > s.ends.len) {
            // The piece takes all that is left. But when even the match's line
            // number (counted from 1) plus the offset is beyond counting, it
            // only grows by as many lines as the search went past.
            const countable = boundary + 1 <= std.math.maxInt(i64);
            try s.advance(if (countable) s.ends.len else s.next + (line - first));
            return s.stop(out_of_range);
        }
        try s.advance(@intCast(boundary));
        try s.close();
        s.unseen = @max(line, s.next) + 1;
        s.dropBoundaryLine();
        return true;
    }

    fn split(s: *Splitter) Stop!void {
        for (s.opts.controls) |*c| {
            const text = s.opts.args[c.argnum];
            var searcher = if (c.re) |*compiled|
                rx.searcher(&compiled.re, s.env.gpa) catch return s.stop(.memory_exhausted)
            else
                null;
            defer if (searcher) |*sr| sr.deinit();

            var repetition: i64 = 0;
            while (true) : (repetition +|= 1) {
                if (searcher) |*sr| {
                    if (!try s.splitAtMatch(sr, c.*, text, repetition)) {
                        s.ran_out = true;
                        return;
                    }
                } else {
                    // Each repetition of N is a further N lines on.
                    const number = @as(u64, @intCast(c.lines_required)) *| (@as(u64, @intCast(repetition)) + 1);
                    try s.splitAtLine(number, text, repetition);
                }
                if (!c.repeat_forever and repetition >= c.repeat) break;
            }
        }
        // Whatever the patterns left over is the last piece.
        try s.open();
        try s.needInput();
        try s.advance(s.ends.len);
        try s.close();
    }
};

/// Split the input into pieces. `input` is the open input file; null means the
/// input operand was a directory (GNU opens it fine and fails on the first
/// read). The byte count of each piece is written to `out_w`; files are
/// created in the current directory.
pub fn run(env: Env, opts: Options, input: ?Io.File, out_w: *Io.Writer, obs: Observer) Result {
    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(env.gpa);
    var ends: std.ArrayList(usize) = .empty;
    defer ends.deinit(env.gpa);

    if (input) |file| {
        while (true) {
            data.ensureUnusedCapacity(env.gpa, portion) catch return .{ .status = 1 };
            const n = common.readChunk(env.io, file, data.unusedCapacitySlice()) catch {
                obs.emit(.read_error);
                return .{ .status = 1 };
            };
            if (n == 0) break;
            data.items.len += n;
        }
        var at: usize = 0;
        while (at < data.items.len) {
            at = if (std.mem.findScalarPos(u8, data.items, at, '\n')) |nl| nl + 1 else data.items.len;
            ends.append(env.gpa, at) catch return .{ .status = 1 };
        }
    }

    var s: Splitter = .{
        .env = env,
        .opts = opts,
        .out = out_w,
        .obs = obs,
        .naming = .init(opts),
        .data = data.items,
        .ends = ends.items,
        .unreadable = input == null,
    };
    const status: u8 = if (s.split()) 0 else |_| 1;
    s.flushCounts();
    return .{ .status = status, .stdout_failed = status == 0 and !s.ran_out and s.stdout_failed };
}
