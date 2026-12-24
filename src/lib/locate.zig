// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! locate: search file-name databases.
//!
//! Written from the GNU findutils manual (the locate invocation and the
//! database formats), locatedb(5), docs/compatibility/locate.md and by
//! observing the behaviour of the previous util-core build.

const std = @import("std");
const rx = @import("../regexutil.zig");
const common = @import("common.zig");
const fu = @import("fu_common.zig");
const sys = @import("../sys.zig");
const regex = @import("regex");
const unicode = @import("../unicode.zig");
const fnmatch = @import("../fnmatch.zig");
const quote = @import("../quote.zig");
const json = @import("../json.zig");
const tzmod = @import("../tz.zig");
const strftime = @import("../strftime.zig");
const winpath = @import("../winpath.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Env = common.Env;

pub const RegexSyntax = fu.RegexSyntax;

pub const default_db = "/usr/local/var/locatedb";

pub const Check = enum {
    either,

    existing,

    non_existing,
};

pub const Options = struct {
    /// Colon-separated database list as -d / LOCATE_PATH give it: "-" is
    /// standard input, an empty element or "." is the default database. Null
    /// searches the system database (a missing one is not an error).
    database_path: ?[]const u8 = null,

    /// Standard input for a "-" database element.
    stdin: ?Io.File = null,

    check: Check = .either,

    /// Follow symbolic links when checking existence (-L).
    follow: bool = true,

    ignore_case: bool = false,

    /// -c: print only the number of matches.
    count_only: bool = false,

    basename_only: bool = false,

    /// Stop after this many matches.
    limit: ?u64 = null,

    use_regex: bool = false,

    regex_syntax: RegexSyntax = .emacs,

    statistics: bool = false,

    /// -A: every pattern must match (default: any).
    match_all: bool = false,

    /// Print the matching names.
    print: bool = true,

    /// Terminator after each name (0 for -0).
    separator: u8 = '\n',

    /// The writer is a terminal: as GNU locate does, show the unprintable
    /// characters of names as '?' (not with a NUL separator). The names in a
    /// database were chosen by whoever created the files.
    terminal: bool = false,

    /// UTF-8 locale: which characters `terminal` takes for printable.
    utf8: bool = false,

    /// --max-database-age in days.
    max_age_days: u64 = 8,

    /// Extension (decision 0003): write each match as a JSON object (`array`:
    /// one array, `lines`: one object per line); with `count_only`, one
    /// object with the count. Names are not made printable.
    json: ?json.Form = null,
};

pub const Event = union(enum) {
    /// The database could not be opened; the run ends successfully (GNU).
    open_failed: struct { name: []const u8, text: []const u8 },

    stat_failed: struct { name: []const u8, text: []const u8 },

    /// "-" given twice; the run ends successfully.
    stdin_twice,

    database_old: struct { name: []const u8, max_days: u64, age_days: f64 },

    unsupported_slocate_level: struct { name: []const u8, level: u8 },

    /// -E with a slocate database of non-zero security level.
    slocate_non_existing_unsupported,

    /// slocate database: -e turned on (only reported with output or -S).
    slocate_existing_forced: []const u8,

    old_format_too_short: []const u8,

    old_format: []const u8,

    corrupt: []const u8,

    /// A pattern is not a valid regular expression; the text is the diagnostic.
    bad_regex: []const u8,
};

pub const Observer = common.Observer(Event);

pub const Result = struct {
    found: u64 = 0,

    /// A database could not be opened (or stdin was named twice): the run
    /// ended early with status 0 and no count line.
    ended_early: bool = false,

    write_failed: bool = false,

    /// The executable's exit status (0 when something matched).
    exit_status: u8 = 1,
};

/// `error.Fatal`: the search was abandoned after the event saying why.
const Error = error{ OutOfMemory, Fatal };

/// Search the databases for `patterns` (no patterns: every name matches).
pub fn run(env: Env, options: Options, patterns: []const []const u8, writer: *Io.Writer, observer: Observer) Error!Result {
    var arena: std.heap.ArenaAllocator = .init(env.gpa);
    defer arena.deinit();
    var s: Search = .{
        .env = env,
        .arena = arena.allocator(),
        .options = options,
        .patterns = patterns,
        .writer = writer,
        .observer = observer,
    };
    defer s.deinit();
    // An abandoned search still leaves a complete array.
    errdefer s.closeJson();

    var list = std.mem.splitScalar(u8, options.database_path orelse default_db, ':');
    while (list.next()) |element| {
        if (s.full()) break;
        if (!try s.database(element)) {
            s.result.ended_early = true;
            break;
        }
    }
    if (!s.result.ended_early and options.count_only) {
        if (options.json != null) {
            s.print("{{\"count\":{d}}}\n", .{s.result.found});
        } else {
            var buf: [32]u8 = undefined;
            s.write(std.fmt.bufPrint(&buf, "{d}\n", .{s.result.found}) catch unreachable);
        }
    }
    s.closeJson();
    s.flush();
    const zero_is_fine = s.result.ended_early or options.statistics or options.limit == @as(u64, 0);
    s.result.exit_status = if (s.result.found > 0 or zero_is_fine) 0 else 1;
    return s.result;
}

const Matcher = union(enum) {
    text: []const u8,
    glob: []const u8,
    regex: regex.Searcher,
};

const Statistics = struct {
    names: u64 = 0,
    bytes: u64 = 0,
    with_space: u64 = 0,
    with_newline: u64 = 0,
    with_high_bit: u64 = 0,

    fn add(t: *Statistics, name: []const u8) void {
        var space = false;
        var newline = false;
        var high = false;
        for (name) |c| {
            space = space or std.ascii.isWhitespace(c);
            newline = newline or c == '\n';
            high = high or c >= 0x80;
        }
        t.names += 1;
        t.bytes += name.len;
        t.with_space += @intFromBool(space);
        t.with_newline += @intFromBool(newline);
        t.with_high_bit += @intFromBool(high);
    }
};

/// Byte-at-a-time access to a database. A read error ends it like end of file.
const Reader = struct {
    fd: sys.Handle,
    buf: [65536]u8 = undefined,
    start: usize = 0,
    end: usize = 0,

    fn more(r: *Reader) bool {
        var err: sys.E = .SUCCESS;
        if (r.start == r.end) {
            r.start = 0;
            r.end = 0;
        }
        const n = sys.readFd(r.fd, r.buf[r.end..], &err) orelse return false;
        r.end += n;
        return n > 0;
    }

    fn byte(r: *Reader) ?u8 {
        if (r.start == r.end and !r.more()) return null;
        defer r.start += 1;
        return r.buf[r.start];
    }

    /// Append up to the next NUL; false if the input ends first.
    fn rest(r: *Reader, gpa: Allocator, name: *std.ArrayList(u8)) Allocator.Error!bool {
        while (true) {
            if (r.start == r.end and !r.more()) return false;
            const have = r.buf[r.start..r.end];
            const nul = std.mem.indexOfScalar(u8, have, 0);
            try name.appendSlice(gpa, have[0 .. nul orelse have.len]);
            if (nul) |n| {
                r.start += n + 1;
                return true;
            }
            r.start = r.end;
        }
    }
};

const Search = struct {
    env: Env,
    arena: Allocator,
    options: Options,
    patterns: []const []const u8,
    writer: *Io.Writer,
    observer: Observer,
    result: Result = .{},
    matchers: ?[]Matcher = null,
    name: std.ArrayList(u8) = .empty,
    cleaned: std.ArrayList(u8) = .empty,
    stdin_read: bool = false,
    json_started: bool = false,
    json_closed: bool = false,

    /// One match as a JSON object (`path`, and `path_bytes` when the name is
    /// not UTF-8).
    fn jsonName(s: *Search, name: []const u8) void {
        if (s.result.write_failed) return;
        const array = s.options.json.? == .array;
        if (array) s.write(if (s.json_started) ",\n" else "[\n");
        s.json_started = true;
        s.writer.writeByte('{') catch {
            s.result.write_failed = true;
            return;
        };
        json.writeName(s.writer, "path", &.{name}) catch {
            s.result.write_failed = true;
            return;
        };
        s.write(if (array) "}" else "}\n");
    }

    /// End the array form: "]" (or "[]" when nothing matched).
    fn closeJson(s: *Search) void {
        if (s.json_closed) return;
        s.json_closed = true;
        const form = s.options.json orelse return;
        if (form != .array or s.options.count_only) return;
        s.write(if (s.json_started) "\n]\n" else "[]\n");
    }

    fn deinit(s: *Search) void {
        if (s.matchers) |list| for (list) |*m| switch (m.*) {
            .regex => |*r| r.deinit(),
            else => {},
        };
        s.name.deinit(s.env.gpa);
        s.cleaned.deinit(s.env.gpa);
    }

    fn full(s: *const Search) bool {
        return if (s.options.limit) |n| s.result.found >= n else false;
    }

    fn write(s: *Search, bytes: []const u8) void {
        if (s.result.write_failed) return;
        s.writer.writeAll(bytes) catch {
            s.result.write_failed = true;
        };
    }

    fn flush(s: *Search) void {
        if (s.result.write_failed) return;
        s.writer.flush() catch {
            s.result.write_failed = true;
        };
    }

    fn print(s: *Search, comptime fmt: []const u8, args: anytype) void {
        if (s.result.write_failed) return;
        s.writer.print(fmt, args) catch {
            s.result.write_failed = true;
        };
    }

    /// Report, after the output that came before.
    fn report(s: *Search, event: Event) void {
        s.flush();
        s.observer.emit(event);
    }

    /// Search one element of the database list; false to stop successfully.
    fn database(s: *Search, element: []const u8) Error!bool {
        var err: sys.E = .SUCCESS;
        if (std.mem.eql(u8, element, "-")) {
            if (s.stdin_read) {
                s.report(.stdin_twice);
                return false;
            }
            s.stdin_read = true;
            const file = s.options.stdin orelse {
                s.report(.{ .open_failed = .{ .name = "<stdin>", .text = sys.errnoText(.BADF) } });
                return false;
            };
            try s.read(file.handle, "<stdin>");
            return true;
        }
        const named = element.len > 0 and !std.mem.eql(u8, element, ".");
        const path = if (named) element else default_db;
        const fd = sys.openFd(path, sys.O.RDONLY, 0, &err) orelse {
            if (s.options.database_path == null and err == .NOENT) return true;
            s.report(.{ .open_failed = .{ .name = path, .text = sys.errnoText(err) } });
            return false;
        };
        defer _ = sys.closeFd(fd);
        try s.read(fd, path);
        return true;
    }

    fn read(s: *Search, fd: sys.Handle, name: []const u8) Error!void {
        var err: sys.E = .SUCCESS;
        const info = sys.fstatFd(fd, &err);
        if (info) |st| {
            const age = @as(i128, Io.Timestamp.now(s.env.io, .real).toSeconds()) - st.mtime_s;
            // The limit in seconds wraps at 32 bits, as it has here before
            // (it matters only past 136 years).
            const limit: u32 = @truncate(s.options.max_age_days *% std.time.s_per_day);
            if (age > limit) {
                s.report(.{ .database_old = .{
                    .name = name,
                    .max_days = s.options.max_age_days,
                    .age_days = @as(f64, @floatFromInt(age)) / std.time.s_per_day,
                } });
            }
        } else s.report(.{ .stat_failed = .{ .name = name, .text = sys.errnoText(err) } });

        const reader = try s.arena.create(Reader);
        reader.* = .{ .fd = fd };
        // An old-format database is told apart by being long enough to hold
        // its table of 128 pairs of bytes.
        const old_header = 256;
        while (reader.end < old_header and reader.more()) {}
        const head = reader.buf[0..reader.end];
        const magic = "\x00LOCATE02\x00";
        var slocate = false;
        var check = s.options.check;
        if (std.mem.startsWith(u8, head, magic)) {
            reader.start = magic.len;
        } else if (head.len >= 2 and std.ascii.isDigit(head[0]) and head[1] == 0) {
            slocate = true;
            reader.start = 2;
            const level = head[0] - '0';
            if (level > 1) return s.report(.{ .unsupported_slocate_level = .{ .name = name, .level = level } });
            if (level == 1) {
                // It must not tell of files the caller cannot see, so only
                // those that can be seen to exist are shown.
                if (check == .non_existing) return s.report(.slocate_non_existing_unsupported);
                if (check == .either) {
                    check = .existing;
                    if (s.options.print or s.options.statistics) s.report(.{ .slocate_existing_forced = name });
                }
            }
        } else {
            s.report(if (head.len < old_header) .{ .old_format_too_short = name } else .{ .old_format = name });
            return error.Fatal;
        }

        const matchers = try s.compile();
        if (s.options.statistics) s.print("Database {s} is in the {s} format.\n", .{ name, if (slocate) "slocate" else "GNU LOCATE02" });
        var totals: Statistics = .{};
        try s.entries(reader, name, slocate, check, matchers, &totals);
        if (s.options.statistics) try s.statistics(info, check, totals);
    }

    /// The patterns, compiled when the first usable database is reached.
    fn compile(s: *Search) Error![]Matcher {
        if (s.matchers) |m| return m;
        const list = try s.arena.alloc(Matcher, s.patterns.len);
        for (list) |*m| m.* = .{ .text = "" };
        s.matchers = list;
        for (s.patterns, list) |pattern, *m| {
            if (s.options.use_regex) {
                var failure: fu.RegexFailure = .{ .text = "" };
                const re = fu.compileRegexIn(s.arena, pattern, s.options.regex_syntax, s.options.ignore_case, false, s.options.utf8, &failure) catch |e| switch (e) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.BadRegex => {
                        s.report(.{ .bad_regex = failure.text });
                        return error.Fatal;
                    },
                };
                m.* = .{ .regex = try rx.searcher(re, s.env.gpa) };
            } else m.* = if (hasMeta(pattern)) .{ .glob = pattern } else .{ .text = pattern };
        }
        return list;
    }

    fn entries(
        s: *Search,
        reader: *Reader,
        database_name: []const u8,
        slocate: bool,
        check: Check,
        matchers: []Matcher,
        totals: *Statistics,
    ) Error!void {
        const gpa = s.env.gpa;
        s.name.clearRetainingCapacity();
        var shared: i64 = 0;
        // slocate's first name has no count.
        var counted = !slocate;
        while (!s.full()) {
            if (counted) {
                const first = reader.byte() orelse return;
                var difference: i64 = @as(i8, @bitCast(first));
                if (first == 0x80) {
                    const high = reader.byte() orelse return;
                    const low = reader.byte() orelse return;
                    difference = std.mem.readInt(i16, &.{ high, low }, .big);
                }
                shared += difference;
                if (shared < 0 or shared > s.name.items.len) return s.corrupt(database_name);
                s.name.shrinkRetainingCapacity(@intCast(shared));
            }
            counted = true;
            if (!try reader.rest(gpa, &s.name)) return;
            const name = s.name.items;
            if (name.len == 0) return s.corrupt(database_name);
            if (!s.matches(matchers, name)) continue;
            if (check != .either and s.exists(name) != (check == .existing)) continue;
            s.result.found += 1;
            if (s.options.statistics) totals.add(name);
            if (s.options.print and s.options.json != null) {
                s.jsonName(name);
            } else if (s.options.print) {
                if (s.options.terminal and s.options.separator != 0) {
                    s.cleaned.clearRetainingCapacity();
                    try quote.appendForTerminal(&s.cleaned, gpa, name, s.options.utf8);
                    s.write(s.cleaned.items);
                } else s.write(name);
                s.write(&.{s.options.separator});
            }
        }
    }

    fn corrupt(s: *Search, name: []const u8) Error {
        s.report(.{ .corrupt = name });
        return error.Fatal;
    }

    fn matches(s: *Search, matchers: []Matcher, name: []const u8) bool {
        if (matchers.len == 0) return true;
        const subject = if (s.options.basename_only) lastComponent(name) else name;
        const fold = s.options.ignore_case;
        for (matchers) |*m| {
            const hit = switch (m.*) {
                .text => |t| if (fold) containsCase(subject, t) or
                    (s.options.utf8 and containsFolded(subject, t)) else std.mem.indexOf(u8, subject, t) != null,
                .glob => |g| fnmatch.match(g, subject, .{ .casefold = fold, .utf8 = s.options.utf8 }),
                .regex => |*r| if (r.find(subject, 0)) |found| found != null else |_| false,
            };
            if (hit != s.options.match_all) return hit;
        }
        return s.options.match_all;
    }

    fn exists(s: *Search, name: []const u8) bool {
        var err: sys.E = .SUCCESS;
        return sys.fileStat(name, s.options.follow, &err) != null;
    }

    fn statistics(s: *Search, info: ?sys.FileStat, check: Check, t: Statistics) Allocator.Error!void {
        const size: u64 = if (info) |st| st.size else 0;
        if (info) |st| {
            var zone = tzmod.load(s.env.gpa, s.env.io, s.env.getenv("TZ"));
            defer zone.deinit();
            const tm = tzmod.localtime(&zone, st.mtime_s);
            var text: std.ArrayList(u8) = .empty;
            defer text.deinit(s.env.gpa);
            try strftime.format(&text, s.env.gpa, "%Y:%m:%d %H:%M:%S.%N %z", &tm, st.mtime_s, st.mtime_ns);
            s.print("Database was last modified at {s}\n", .{text.items});
        }
        const every = s.patterns.len == 0;
        s.print("Locate database size: {d} bytes\n", .{size});
        s.print("{s} Filenames: {d}\n", .{ if (every and check == .either) "All" else "Matching", t.names });
        s.print("File names have a cumulative length of {d} bytes.\n", .{t.bytes});
        s.print("Of those file names,\n\n\t{d} contain whitespace, \n\t{d} contain newline characters, \n\tand {d} contain characters with the high bit set.\n", .{ t.with_space, t.with_newline, t.with_high_bit });
        if (every) {
            if (check != .either) {
                s.print("Some filenames may have been filtered out, so we cannot compute the compression ratio.\n", .{});
            } else if (t.bytes == 0) {
                s.print("Compression ratio is undefined\n", .{});
            } else {
                const saved = @as(f64, @floatFromInt(t.bytes)) - @as(f64, @floatFromInt(size));
                s.print("Compression ratio {d:.2}% (higher is better)\n", .{100.0 * saved / @as(f64, @floatFromInt(t.bytes))});
            }
        }
        s.write("\n");
    }
};

/// What -b matches: the last component with any trailing slashes; empty for a
/// name made of slashes.
fn lastComponent(name: []const u8) []const u8 {
    var end = name.len;
    while (end > 0 and winpath.isSep(name[end - 1])) end -= 1;
    if (end == 0) return name[name.len..];
    return name[if (winpath.lastSep(name[0..end])) |i| i + 1 else 0..];
}

/// A pattern with any of these is a shell pattern for the whole name.
fn hasMeta(pattern: []const u8) bool {
    return std.mem.indexOfAny(u8, pattern, "*?[]\\") != null;
}

fn containsCase(text: []const u8, part: []const u8) bool {
    return part.len == 0 or std.ascii.findIgnoreCase(text, part) != null;
}

/// `containsCase` for letters outside ASCII, comparing UTF-8 characters.
fn containsFolded(text: []const u8, part: []const u8) bool {
    if (!std.unicode.utf8ValidateSlice(text) or !std.unicode.utf8ValidateSlice(part)) return false;
    var from: usize = 0;
    while (from < text.len) : (from += unicode.decode(text, from).len) {
        var i = from;
        var j: usize = 0;
        while (i < text.len and j < part.len) {
            const a = unicode.decode(text, i);
            const b = unicode.decode(part, j);
            if (unicode.toLower(a.cp) != unicode.toLower(b.cp)) break;
            i += a.len;
            j += b.len;
        }
        if (j == part.len) return true;
    }
    return false;
}

test "lastComponent follows gnulib" {
    try std.testing.expectEqualStrings("c", lastComponent("/a/b/c"));
    try std.testing.expectEqualStrings("c/", lastComponent("/a/b/c/"));
    try std.testing.expectEqualStrings("", lastComponent("/"));
}

test "hasMeta and containsCase" {
    try std.testing.expect(hasMeta("a*b"));
    try std.testing.expect(!hasMeta("abc"));
    try std.testing.expect(containsCase("Hello", "ELL"));
}
