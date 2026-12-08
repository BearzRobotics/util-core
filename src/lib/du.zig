// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The walk, the accounting and the report of `du`.
//!
//! Written from the du(1) manual page, this project's documents, interfaces
//! and tests, and the observed behaviour of the installed du and of the
//! previous build.
//!
//! The walk goes depth first, in the order the file system lists names, and
//! reports a directory once everything in it has been measured. Each entry is
//! named relative to its open parent (src/dirat.zig).

const std = @import("std");
const Io = std.Io;
const winpath = @import("../winpath.zig");
const common = @import("common.zig");
const Sink = @import("sink.zig").Sink;
const sys = @import("../sys.zig");
const tzmod = @import("../tz.zig");
const strftime = @import("../strftime.zig");
const human = @import("../human.zig");
const localedata = @import("../localedata.zig");
const diskusage = @import("../diskusage.zig");
const dirat = @import("../dirat.zig");
const fnmatch = @import("../fnmatch.zig");

pub const Env = common.Env;

pub const TimeType = enum { mtime, ctime, atime };

pub const Deref = enum { physical, comfollow, logical };

pub const Options = struct {
    /// -a: report files as well as directories.
    all: bool = false,

    /// --apparent-size (-b): file lengths instead of disk blocks.
    apparent_size: bool = false,

    /// -l: count hard links every time.
    count_links: bool = false,

    /// -S: a directory's size excludes its subdirectories.
    separate_dirs: bool = false,

    /// -d N / -s (0): deepest level reported.
    max_depth: u64 = std.math.maxInt(u64),

    /// -t: report only entries at least (positive) or at most (negative) this big.
    threshold: i64 = 0,

    /// human.zig option bits and the output block size (-h, -k, -m, -B ...).
    human_opts: u32 = 0,

    block_size: u64 = 1024,

    /// --inodes: count inodes instead of space.
    inodes: bool = false,

    /// --time: add a time column of `time_type`, formatted with `time_format`
    /// (strftime).
    show_time: bool = false,

    time_type: TimeType = .mtime,

    time_format: []const u8 = "",

    /// -P / -D (-H) / -L.
    deref: Deref = .physical,

    /// -x: do not leave the file system of each argument.
    one_file_system: bool = false,

    /// -c: add a "total" line.
    grand_total: bool = false,

    /// -0: end lines with NUL.
    nul_terminate: bool = false,

    /// GNU tracks hard links across arguments when several are given (or
    /// -L / --files0-from): remember every file, not only multiply linked
    /// ones. The caller sets it when it knows how many arguments follow.
    hash_all: bool = false,

    /// --exclude / --exclude-from patterns (shell wildcards; copied).
    excludes: []const []const u8 = &.{},

    /// Extension (decision 0003): the report as a JSON array.
    json: bool = false,

    /// With `json`: one object per line, written as the walk goes, instead of
    /// an array at the end.
    json_lines: bool = false,

    /// What would be reported goes here instead of to the writer, for another
    /// presentation (see du_chart.zig).
    entries: ?common.Observer(Measured) = null,
};

/// One entry of a report.
pub const Measured = struct {
    path: []const u8,

    /// 0 for a start point.
    depth: u64,

    /// Bytes, or inodes with `Options.inodes`.
    size: u64,

    is_dir: bool,
};

pub const Event = union(enum) {
    /// `errno` null: a dangling symbolic link (fts gives no errno).
    cannot_access: struct { path: []const u8, errno: ?std.os.linux.E },

    /// A directory that contains itself.
    circular: []const u8,

    cannot_read_dir: struct { path: []const u8, errno: std.os.linux.E },
};

/// What identifies a file, whatever name led to it.
const DevIno = struct {
    dev: u64,
    ino: u64,

    fn of(st: sys.FileStat) DevIno {
        return .{ .dev = dirat.devOf(st), .ino = st.ino };
    }
};

const Stamp = struct {
    sec: i64,
    nsec: u32,

    fn later(a: Stamp, b: Stamp) bool {
        return a.sec > b.sec or (a.sec == b.sec and a.nsec > b.nsec);
    }
};

/// The sums for one file or tree. They stop at the largest number rather
/// than wrap; a sum that got there is shown as unbounded.
const Dui = struct {
    size: u64 = 0,
    inodes: u64 = 0,
    /// The latest of the files counted; null while there are none.
    time: ?Stamp = null,

    fn add(sum: *Dui, more: Dui) void {
        sum.size +|= more.size;
        sum.inodes +|= more.inodes;
        const new = more.time orelse return;
        if (sum.time == null or new.later(sum.time.?)) sum.time = new;
    }
};

const unbounded = std.math.maxInt(u64);

/// An exclusion. One without wildcards is plain text, so that a backslash at
/// its end stands for itself instead of spoiling the pattern.
const Pattern = struct {
    text: []u8,
    /// Bytes of `text` in use; unquoting shortens it.
    len: usize,
    wildcard: bool,

    fn init(gpa: std.mem.Allocator, source: []const u8) error{OutOfMemory}!Pattern {
        const text = try gpa.dupe(u8, source);
        var i: usize = 0;
        while (i < text.len) : (i += 1) switch (text[i]) {
            '\\' => i += 1,
            '*', '?', '[' => return .{ .text = text, .len = text.len, .wildcard = true },
            else => {},
        };
        var len: usize = 0;
        i = 0;
        while (i < source.len) : (i += 1) {
            if (source[i] == '\\' and i + 1 < source.len) i += 1;
            text[len] = source[i];
            len += 1;
        }
        return .{ .text = text, .len = len, .wildcard = false };
    }

    fn matches(p: Pattern, name: []const u8) bool {
        const text = p.text[0..p.len];
        return if (p.wildcard) fnmatch.match(text, name, .{}) else std.mem.eql(u8, text, name);
    }
};

/// What one start point keeps through its walk.
const Walk = struct {
    /// The file system of the start point, for -x.
    dev: u64 = 0,
    ok: bool = true,
};

/// What an entry hands up to its directory.
const Counted = struct {
    sum: Dui,
    is_dir: bool,
};

/// One `du` run: feed it the command-line arguments with `walk`, then call
/// `finish`. Created by `init`; release with `deinit`.
pub const Du = struct {
    env: Env,

    out: Sink,

    observer: common.Observer(Event),

    opt_all: bool,

    apparent_size: bool,

    count_all: bool,

    hash_all: bool,

    nul_terminate: bool,

    print_grand_total: bool,

    separate_dirs: bool,

    max_depth: u64,

    threshold: i64,

    human_opts: u32,

    block_size: u64,

    inodes: bool,

    show_time: bool,

    time_type: TimeType,

    time_format: []const u8,

    zone: tzmod.Zone = undefined,

    zone_loaded: bool = false,

    /// For sizes written with the ' flag, with the memory it lives in.
    numeric_locale: ?localedata.Numeric = null,

    locale_arena: ?std.heap.ArenaAllocator = null,

    deref: Deref,

    xdev: bool,

    patterns: std.ArrayList(Pattern) = .empty,

    seen: std.AutoHashMap(DevIno, void),

    total: Dui = .{},

    entries: ?common.Observer(Measured) = null,

    /// --json: entries are serialized as they are produced (the path is only
    /// lent for the moment), one object per line.
    json: ?std.Io.Writer.Allocating = null,

    json_count: usize = 0,

    json_total: bool = false,

    json_lines: bool = false,

    ancestors: std.ArrayList(DevIno) = .empty,

    /// An exclusion could not be kept, so nothing may be counted.
    out_of_memory: bool = false,

    /// The path of the entry being visited.
    path: std.ArrayList(u8) = .empty,

    /// Start a run. `writer` receives the report; nothing is written until
    /// the first `walk`.
    pub fn init(env: Env, options: Options, writer: *Io.Writer, observer: common.Observer(Event)) Du {
        var s: Du = .{
            .env = env,
            .out = .init(writer),
            .observer = observer,
            .opt_all = options.all,
            .apparent_size = options.apparent_size,
            .count_all = options.count_links,
            .hash_all = options.hash_all,
            .nul_terminate = options.nul_terminate,
            .print_grand_total = options.grand_total,
            .separate_dirs = options.separate_dirs,
            .max_depth = options.max_depth,
            .threshold = options.threshold,
            .human_opts = options.human_opts,
            .block_size = options.block_size,
            .inodes = options.inodes,
            .show_time = options.show_time,
            .time_type = options.time_type,
            .time_format = options.time_format,
            .deref = options.deref,
            .xdev = options.one_file_system,
            .seen = .init(env.gpa),
            .entries = options.entries,
            .json = if (options.json and !options.json_lines) .init(env.gpa) else null,
            .json_lines = options.json and options.json_lines,
        };
        for (options.excludes) |source| s.addPattern(source) catch {
            s.out_of_memory = true;
        };
        if (options.human_opts & human.group_digits != 0) {
            s.locale_arena = .init(env.gpa);
            s.numeric_locale = localedata.numeric(env.io, s.locale_arena.?.allocator(), env.environ);
        }
        return s;
    }

    fn addPattern(s: *Du, source: []const u8) error{OutOfMemory}!void {
        try s.patterns.ensureUnusedCapacity(s.env.gpa, 1);
        s.patterns.appendAssumeCapacity(try .init(s.env.gpa, source));
    }

    pub fn deinit(s: *Du) void {
        const gpa = s.env.gpa;
        for (s.patterns.items) |p| gpa.free(p.text);
        s.patterns.deinit(gpa);
        s.seen.deinit();
        s.ancestors.deinit(gpa);
        s.path.deinit(gpa);
        if (s.json) |*j| j.deinit();
        if (s.zone_loaded) s.zone.deinit();
        if (s.locale_arena) |*a| a.deinit();
    }

    /// False when a problem was reported for it or something below it.
    pub fn walk(s: *Du, name: []const u8) bool {
        s.path.clearRetainingCapacity();
        s.ancestors.clearRetainingCapacity();
        const room = if (s.out_of_memory) error.OutOfMemory else s.path.appendSlice(s.env.gpa, name);
        room catch {
            s.observer.emit(.{ .cannot_access = .{ .path = name, .errno = .NOMEM } });
            return false;
        };
        var w: Walk = .{};
        _ = s.visit(&w, null, name, 0);
        return w.ok;
    }

    /// A pattern applies to the whole path and to what follows any separator
    /// in it.
    fn excluded(s: *const Du, path: []const u8) bool {
        if (s.patterns.items.len == 0) return false;
        var from: usize = 0;
        while (true) {
            for (s.patterns.items) |p| if (p.matches(path[from..])) return true;
            from = 1 + (winpath.nextSep(path, from) orelse return false);
        }
    }

    fn noAccess(s: *Du, w: *Walk, errno: ?sys.E) void {
        w.ok = false;
        s.observer.emit(.{ .cannot_access = .{ .path = s.path.items, .errno = errno } });
    }

    fn noListing(s: *Du, w: *Walk, errno: sys.E) void {
        w.ok = false;
        s.observer.emit(.{ .cannot_read_dir = .{ .path = s.path.items, .errno = errno } });
    }

    /// Measure and report `name` in `parent`; `s.path` is its full name.
    /// Null when it is not counted. `name` must not point into `s.path`,
    /// which grows and moves below here.
    fn visit(s: *Du, w: *Walk, parent: ?*dirat.Level, name: []const u8, depth: u64) ?Counted {
        const follow = s.deref == .logical or (depth == 0 and s.deref == .comfollow);
        var err: sys.E = .SUCCESS;
        const found = sys.fileStatAt(dirat.fdOf(parent), name, follow, &err);
        // Before the error: what is excluded is not complained about.
        if (s.excluded(s.path.items)) return null;
        const st = found orelse {
            var unused: sys.E = .SUCCESS;
            const dangling = follow and err == .NOENT and
                sys.fileStatAt(dirat.fdOf(parent), name, false, &unused) != null;
            s.noAccess(w, if (dangling) null else err);
            return null;
        };
        const id: DevIno = .of(st);
        if (depth == 0) {
            w.dev = id.dev;
        } else if (s.xdev and id.dev != w.dev) {
            return null;
        }
        const is_dir = st.isDir();
        // Ahead of the set of files seen, which would hide the loop.
        if (is_dir) for (s.ancestors.items) |above| {
            if (!std.meta.eql(above, id)) continue;
            // Followed links make loops as a matter of course.
            if (s.deref != .logical) {
                w.ok = false;
                s.observer.emit(.{ .circular = s.path.items });
            }
            return null;
        };
        if (!s.count_all and (s.hash_all or (!is_dir and st.nlink > 1))) {
            const entry = s.seen.getOrPut(id) catch {
                s.noAccess(w, .NOMEM);
                return null;
            };
            if (entry.found_existing) return null;
        }

        var sum = s.measure(st);
        s.total.add(sum);
        if (is_dir) s.descend(w, parent, name, depth, st, follow, &sum);
        if (depth == 0 or (depth <= s.max_depth and (is_dir or s.opt_all))) {
            if (s.passesThreshold(sum)) s.report(s.path.items, depth, sum, is_dir);
        }
        return .{ .sum = sum, .is_dir = is_dir };
    }

    /// Add what is in the directory `name` to `sum`.
    fn descend(s: *Du, w: *Walk, parent: ?*dirat.Level, name: []const u8, depth: u64, st: sys.FileStat, follow: bool, sum: *Dui) void {
        const gpa = s.env.gpa;
        var level: dirat.Level = undefined;
        if (dirat.enter(&level, parent, name, .{ .follow = follow, .expect = st })) |e| return s.noListing(w, e);
        // A parent that cannot be had back is noticed by the caller.
        defer _ = dirat.leave(&level);

        var err: sys.E = .SUCCESS;
        const list = sys.readDirNamesFd(gpa, level.fd, &err) orelse return s.noListing(w, err);
        defer sys.freeDirEntries(gpa, list);
        s.ancestors.append(gpa, .of(st)) catch return s.noListing(w, .NOMEM);
        defer _ = s.ancestors.pop();

        const length = s.path.items.len;
        // "C:" is a directory of its own, which "C:/" is not.
        const joined = (length > 0 and winpath.isSep(s.path.items[length - 1])) or
            (length == 2 and winpath.hasDrive(s.path.items));
        for (list) |entry| {
            s.path.ensureUnusedCapacity(gpa, entry.name.len + 1) catch return s.noListing(w, .NOMEM);
            if (!joined) s.path.appendAssumeCapacity('/');
            s.path.appendSliceAssumeCapacity(entry.name);
            const child = s.visit(w, &level, entry.name, depth + 1);
            s.path.shrinkRetainingCapacity(length);
            if (child) |c| {
                if (!(c.is_dir and s.separate_dirs)) sum.add(c.sum);
            }
            // It was closed to save descriptors and has since been moved.
            if (!level.open) return s.noListing(w, .NOENT);
        }
    }

    /// What the file itself amounts to.
    fn measure(s: *const Du, st: sys.FileStat) Dui {
        const size = if (!s.apparent_size)
            st.blocks *| 512
        else if (st.isReg() or st.isLink())
            st.size
        else
            0;
        const time: Stamp = switch (s.time_type) {
            .mtime => .{ .sec = st.mtime_s, .nsec = st.mtime_ns },
            .ctime => .{ .sec = st.ctime_s, .nsec = st.ctime_ns },
            .atime => .{ .sec = st.atime_s, .nsec = st.atime_ns },
        };
        return .{ .size = size, .inodes = 1, .time = time };
    }

    fn passesThreshold(s: *const Du, sum: Dui) bool {
        const n = if (s.inodes) sum.inodes else sum.size;
        // The magnitude is unsigned: the smallest threshold has no negation.
        return if (s.threshold < 0) n <= @abs(s.threshold) else n >= @abs(s.threshold);
    }

    /// Send one line of the report where it belongs.
    fn report(s: *Du, path: []const u8, depth: u64, sum: Dui, is_dir: bool) void {
        const n = if (s.inodes) sum.inodes else sum.size;
        if (s.entries) |to| return to.emit(.{ .path = path, .depth = depth, .size = n, .is_dir = is_dir });
        if (s.json != null or s.json_lines) return s.reportJson(path, sum);

        var buf: [human.longest]u8 = undefined;
        s.out.write(if (n == unbounded)
            "Infinity"
        else
            human.readableIn(n, &buf, s.human_opts, 1, s.block_size, s.numeric_locale));
        s.out.writeByte('\t');
        if (s.show_time) {
            s.writeTime(sum.time);
            s.out.writeByte('\t');
        }
        s.out.write(path);
        s.out.writeByte(if (s.nul_terminate) 0 else '\n');
        // Line by line, so that it keeps its place among the diagnostics and
        // a long walk shows its progress.
        s.out.flush();
    }

    /// With nothing counted, or a year no calendar here can hold, the number
    /// of seconds is shown.
    fn writeTime(s: *Du, time: ?Stamp) void {
        const t = time orelse return s.out.print("{d}", .{std.math.minInt(i64)});
        if (!s.zone_loaded) {
            s.zone = tzmod.load(s.env.gpa, s.env.io, s.env.getenv("TZ"));
            s.zone_loaded = true;
        }
        const tm = tzmod.localtime(&s.zone, t.sec);
        if (!tzmod.fitsStructTm(&tm)) return s.out.print("{d}", .{t.sec});
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(s.env.gpa);
        strftime.format(&text, s.env.gpa, s.time_format, &tm, t.sec, t.nsec) catch {
            s.out.failed = true;
            return;
        };
        s.out.write(text.items);
    }

    fn reportJson(s: *Du, path: []const u8, sum: Dui) void {
        const entry: diskusage.Entry = .{
            .path = path,
            .size = if (sum.size == unbounded) null else sum.size,
            .inodes = sum.inodes,
            .time = if (sum.time) |t| t.sec else null,
            .time_nsec = if (sum.time) |t| t.nsec else null,
            .time_kind = @tagName(s.time_type),
            .total = s.json_total,
        };
        if (s.json) |*array| {
            const to = &array.writer;
            to.writeAll(if (s.json_count == 0) "\n" else ",\n") catch {
                s.out.failed = true;
            };
            diskusage.writeEntry(to, entry) catch {
                s.out.failed = true;
            };
            s.json_count += 1;
        } else if (!s.out.failed) {
            diskusage.writeEntry(s.out.w, entry) catch {
                s.out.failed = true;
            };
            s.out.writeByte('\n');
        }
    }

    /// Print the grand total (`--total`), close the JSON array and flush.
    pub fn finish(s: *Du) error{WriteFailed}!void {
        if (s.print_grand_total) {
            s.json_total = true;
            s.report("total", 0, s.total, false);
        }
        if (s.json) |*array| {
            s.out.writeByte('[');
            s.out.write(array.written());
            s.out.write(if (s.json_count == 0) "]\n" else "\n]\n");
        }
        s.out.flush();
        try s.out.check();
    }
};

test "exclude patterns match whole names and trailing components" {
    const env: Env = .{ .io = std.testing.io, .gpa = std.testing.allocator };
    var aw: Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();
    var d = Du.init(env, .{ .excludes = &.{ "*.o", "skip" } }, &aw.writer, .none);
    defer d.deinit();
    try std.testing.expect(d.excluded("a/b.o"));
    try std.testing.expect(d.excluded("x/skip"));
    try std.testing.expect(!d.excluded("x/skipper"));
}
