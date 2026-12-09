// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! tac library (decision 0004): concatenate inputs in reverse record order.
//! Reference: GNU coreutils manual "tac invocation" (9.7). A regular-
//! expression separator (-r) is compiled with `Separator.compile` and used
//! through `runRegex`.
//!
//! A named regular file is read backwards in windows, so memory stays
//! proportional to the window (and the longest record); pipes, an already
//! open file and size-0 pseudo files are read whole first. With a regular
//! expression every input is read whole: a match has no length limit.

const std = @import("std");
const Io = std.Io;
const common = @import("common.zig");
const scan = @import("../bytes.zig");
const stickyout = @import("stickyout.zig");
const posixre = @import("../posixre.zig");
const regex = @import("regex");

pub const Env = common.Env;
pub const Input = common.Input;

pub const Options = struct {
    /// The separator is attached to the start of the following record.
    before: bool = false,
    /// Record separator; empty means NUL, as in GNU.
    separator: []const u8 = "\n",
};

pub const Stage = enum { open, read };

/// A problem with one input; the run continues with the next one.
pub const Event = struct {
    name: []const u8,
    stage: Stage,
    err: anyerror,
};

pub const Result = struct { failed: bool = false };

pub const Observer = common.Observer(Event);

/// A compiled regular-expression separator, in the syntax GNU tac uses
/// (Emacs: `+` and `?` are operators, grouping is `\(` `\)`, `\|` alternates,
/// and `^` and `$` match at line boundaries).
pub const Separator = struct {
    re: regex.Regex,
    /// For an alternation, `(re)\z`: used to find the longest match.
    ends_here: ?regex.Regex,

    pub fn compile(gpa: std.mem.Allocator, pattern: []const u8) error{ OutOfMemory, BadPattern }!Separator {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var flags: posixre.Flags = .{};
        const ere = posixre.emacsToEre(a, pattern, true);
        const body = try posixre.translateFlags(a, ere, true, .{}, &flags);
        var re = try compilePerl(gpa, try std.fmt.allocPrint(a, "(?m)(?:{s})", .{body}));
        errdefer re.deinit(gpa);
        const ends_here: ?regex.Regex = if (flags.alt and !flags.right)
            try compilePerl(gpa, try std.fmt.allocPrint(a, "(?m)(?:{s})\\z", .{body}))
        else
            null;
        return .{ .re = re, .ends_here = ends_here };
    }

    fn compilePerl(gpa: std.mem.Allocator, source: []const u8) error{ OutOfMemory, BadPattern }!regex.Regex {
        return regex.Regex.compile(gpa, source, .{ .limits = posixre.big_limits }, null) catch |e| switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            else => error.BadPattern,
        };
    }

    pub fn deinit(s: *Separator, gpa: std.mem.Allocator) void {
        s.re.deinit(gpa);
        if (s.ends_here) |*r| r.deinit(gpa);
    }
};

/// How far past a shorter match a longer one of an alternation is looked for.
const longest_window = 512;

const Matcher = struct {
    first: regex.Searcher,
    ends_here: ?regex.Searcher,

    /// The end of the longest match that starts at `at` within `text`.
    fn endAt(m: *Matcher, text: []const u8, at: usize) regex.MatchError!?usize {
        const found = (try m.first.matchAt(text, at)) orelse return null;
        const short = found.end();
        if (m.ends_here) |*longer| {
            var end = @min(text.len, at +| longest_window);
            while (end > short) : (end -= 1) {
                if (try longer.matchAt(text[0..end], at) != null) return end;
            }
        }
        return short;
    }
};

pub fn run(env: Env, options: Options, inputs: []const Input, writer: *Io.Writer, observer: Observer) error{ OutOfMemory, WriteFailed }!Result {
    const sep: []const u8 = if (options.separator.len == 0) "\x00" else options.separator;
    var out = stickyout.Out.init(writer);
    var result: Result = .{};
    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(env.gpa);
    for (inputs) |in| {
        data.clearRetainingCapacity();
        const name = in.name orelse "-";
        tacInput(env, &out, in, sep, options.before, &data, observer) catch |e| {
            if (e != error.Reported) observer.emit(.{ .name = name, .stage = .read, .err = e });
            result.failed = true;
            continue;
        };
    }
    try out.finish();
    return result;
}

/// As `run`, with the records separated by matches of `separator`. The other
/// field of `options` used is `before`.
pub fn runRegex(env: Env, options: Options, separator: *const Separator, inputs: []const Input, writer: *Io.Writer, observer: Observer) error{ OutOfMemory, WriteFailed }!Result {
    var matcher: Matcher = .{ .first = separator.re.searcher(env.gpa) catch return error.OutOfMemory, .ends_here = null };
    defer matcher.first.deinit();
    if (separator.ends_here) |*r| matcher.ends_here = r.searcher(env.gpa) catch return error.OutOfMemory;
    defer if (matcher.ends_here) |*s| s.deinit();

    var out = stickyout.Out.init(writer);
    var result: Result = .{};
    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(env.gpa);
    for (inputs) |in| {
        data.clearRetainingCapacity();
        const name = in.name orelse "-";
        const opened = in.open(env.io) catch |e| {
            observer.emit(.{ .name = name, .stage = .open, .err = e });
            result.failed = true;
            continue;
        };
        defer opened.close(env.io);
        readWhole(env, opened.file, &data) catch |e| {
            observer.emit(.{ .name = name, .stage = .read, .err = e });
            result.failed = true;
            continue;
        };
        reverseMatches(&out, data.items, &matcher, options.before) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            // The pattern asked for more work than the matcher allows.
            observer.emit(.{ .name = name, .stage = .read, .err = e });
            result.failed = true;
        };
    }
    try out.finish();
    return result;
}

/// GNU's rule: the next separator to the left is the match that starts
/// furthest right in what is left of the text, however long a match that
/// starts earlier would be.
fn reverseMatches(out: *stickyout.Out, data: []const u8, matcher: *Matcher, before: bool) regex.MatchError!void {
    var past_end = data.len; // end of what has not been written
    var limit = data.len; // a separator lies before this
    var at = data.len;
    while (at > 0 and !out.failed) {
        at -= 1;
        const end = (try matcher.endAt(data[0..limit], at)) orelse continue;
        const cut = if (before) at else end;
        out.write(data[cut..past_end]);
        past_end = cut;
        limit = at;
    }
    out.write(data[0..past_end]);
}

fn readWhole(env: Env, file: Io.File, data: *std.ArrayList(u8)) !void {
    while (true) {
        try data.ensureUnusedCapacity(env.gpa, 64 * 1024);
        const n = try common.readChunk(env.io, file, data.unusedCapacitySlice());
        if (n == 0) return;
        data.items.len += n;
    }
}

fn tacInput(env: Env, out: *stickyout.Out, in: Input, sep: []const u8, before: bool, data: *std.ArrayList(u8), observer: Observer) !void {
    const opened = in.open(env.io) catch |e| {
        observer.emit(.{ .name = in.name orelse "-", .stage = .open, .err = e });
        return error.Reported;
    };
    defer opened.close(env.io);
    const file = opened.file;

    if (in.source == .path) {
        if (file.stat(env.io)) |st| {
            if (st.kind == .file and try common.sizeIsReal(env.io, file, st.size)) return tacBackwards(env, out, file, st.size, sep, before);
        } else |_| {}
    }
    try readWhole(env, file, data);
    _ = reverseWindow(out, data.items, sep, before, true);
}

const window_size = 64 * 1024;

/// Read `file` (of `size` bytes) from the end in windows. `carry` is the
/// leftmost piece of the previous window whose beginning is not known yet;
/// it is glued to the right end of the next window and rescanned.
fn tacBackwards(env: Env, out: *stickyout.Out, file: Io.File, size: u64, sep: []const u8, before: bool) !void {
    var window: std.ArrayList(u8) = .empty;
    defer window.deinit(env.gpa);
    var carry_len: usize = 0; // the carry is window.items[0..carry_len] after each pass
    var scratch: std.ArrayList(u8) = .empty; // old carry while the window is rebuilt
    defer scratch.deinit(env.gpa);
    var pos = size;
    while (pos > 0) {
        // Grow the window with the carry so one huge record costs O(n), not O(n^2).
        const want: usize = @intCast(@min(pos, @max(@as(u64, window_size), carry_len)));
        pos -= want;
        try scratch.resize(env.gpa, carry_len);
        @memcpy(scratch.items, window.items[0..carry_len]);
        try window.resize(env.gpa, want + carry_len);
        const got = try file.readPositionalAll(env.io, window.items[0..want], pos);
        if (got != want) return error.UnexpectedEof; // file shrank while reading
        @memcpy(window.items[want..], scratch.items);
        carry_len = reverseWindow(out, window.items, sep, before, pos == 0);
        if (out.failed) return;
    }
}

/// Write the complete records of `data` from the last to the first and return
/// the length of the unfinished piece at the start of `data` (0 when `final`:
/// that piece is then a record too).
///
/// Records end with `sep` (default) or start with it (`before`). With the
/// default, a separator at the very end of `data` terminates the last record
/// and the unterminated piece after the last separator is a record of its own,
/// printed first (GNU). Separators are found right to left, which fixes how
/// overlapping occurrences of a multi-byte separator are paired.
fn reverseWindow(out: *stickyout.Out, data: []const u8, sep: []const u8, before: bool, final: bool) usize {
    var end = data.len; // exclusive end of the not yet written suffix
    if (before) {
        while (lastIndexOfSep(data[0..end], sep)) |p| {
            out.write(data[p..end]);
            end = p;
        }
    } else {
        var cur = data.len;
        if (std.mem.endsWith(u8, data, sep)) cur -= sep.len; // terminator of the last record
        while (lastIndexOfSep(data[0..cur], sep)) |p| {
            out.write(data[p + sep.len .. end]);
            end = p + sep.len;
            cur = p;
        }
    }
    if (final) {
        out.write(data[0..end]);
        return 0;
    }
    return end;
}

fn lastIndexOfSep(hay: []const u8, sep: []const u8) ?usize {
    if (sep.len == 1) return scan.lastIndexOf(hay, sep[0]);
    return std.mem.lastIndexOf(u8, hay, sep);
}
