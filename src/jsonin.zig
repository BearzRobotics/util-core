// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! `--json-in`: the files a command works on, taken from JSON records on
//! standard input (docs/decisions/0003-json-output.md). Never guessed: only the
//! option makes a command read its input this way.
//!
//! Every record is checked before the first file is touched, so a bad input
//! changes nothing.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const cli = @import("cli.zig");

/// More input than this is refused.
const max_input = 1 << 28;

pub const Failure = struct {
    /// The record, counted from 1; 0 when the input as a whole is at fault.
    record: usize = 0,
    reason: []const u8,
};

pub const Result = union(enum) { names: [][]const u8, failure: Failure };

/// The names in `text`, one JSON array of records or one record per line.
/// `changes`: the command alters or removes files, so a name that may not be
/// the real one is refused. Allocate with an arena.
pub fn parse(arena: Allocator, text: []const u8, changes: bool) Allocator.Error!Result {
    var names: std.ArrayList([]const u8) = .empty;
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    var record: usize = 0;
    if (std.mem.startsWith(u8, trimmed, "[")) {
        const value = std.json.parseFromSliceLeaky(std.json.Value, arena, trimmed, .{}) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .failure = .{ .reason = "invalid JSON" } },
        };
        if (value != .array) return .{ .failure = .{ .reason = "invalid JSON" } };
        for (value.array.items) |item| {
            record += 1;
            if (try add(arena, &names, item, changes)) |reason| return .{ .failure = .{ .record = record, .reason = reason } };
        }
    } else {
        var lines = std.mem.splitScalar(u8, trimmed, '\n');
        while (lines.next()) |line| {
            if (std.mem.trim(u8, line, " \t\r").len == 0) continue;
            record += 1;
            const value = std.json.parseFromSliceLeaky(std.json.Value, arena, line, .{}) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return .{ .failure = .{ .record = record, .reason = "invalid JSON" } },
            };
            if (try add(arena, &names, value, changes)) |reason| return .{ .failure = .{ .record = record, .reason = reason } };
        }
    }
    return .{ .names = names.items };
}

/// Take the file of one record into `names`; the reason when it cannot.
fn add(arena: Allocator, names: *std.ArrayList([]const u8), value: std.json.Value, changes: bool) Allocator.Error!?[]const u8 {
    if (value != .object) return "not an object";
    // a sum names no file, whatever else it says
    if (value.object.get("total")) |total| if (total == .bool and total.bool) return null;
    var name: []const u8 = undefined;
    if (value.object.get("path_bytes")) |hex| {
        if (hex != .string or hex.string.len % 2 != 0) return "bad path_bytes";
        const bytes = try arena.alloc(u8, hex.string.len / 2);
        name = std.fmt.hexToBytes(bytes, hex.string) catch return "bad path_bytes";
    } else {
        const path = value.object.get("path") orelse return "no path";
        if (path != .string) return "no path";
        name = path.string;
        if (changes and std.mem.indexOf(u8, name, "\u{FFFD}") != null) return "path is not the file's exact name and there is no path_bytes";
    }
    if (name.len == 0) return "empty path";
    if (std.mem.indexOfScalar(u8, name, 0) != null) return "path holds a NUL byte";
    // a file called "-" is not standard input
    try names.append(arena, if (std.mem.eql(u8, name, "-")) "./-" else name);
    return null;
}

pub const Names = struct {
    arena: std.heap.ArenaAllocator,
    list: [][]const u8,

    pub fn deinit(n: *Names) void {
        n.arena.deinit();
    }
};

/// For a command given `--json-in`: refuse file `operands` beside it, then read
/// standard input. Null means a diagnostic was written and the command fails.
/// An empty list means there is nothing to do.
pub fn readNames(ctx: cli.Context, operands: []const []const u8, changes: bool) ?Names {
    if (operands.len > 0) {
        cli.warn(ctx, "extra operand {f}\nfile operands cannot be combined with --json-in\nTry '{s} --help' for more information.", .{ cli.quoteNameA(ctx, operands[0]), ctx.name });
        return null;
    }
    var arena = std.heap.ArenaAllocator.init(ctx.gpa);
    var buffer: [4096]u8 = undefined;
    var reader = Io.File.stdin().readerStreaming(ctx.io, &buffer);
    const text = reader.interface.allocRemaining(arena.allocator(), .limited(max_input)) catch |e| {
        cli.warn(ctx, "--json-in: {s}", .{switch (e) {
            error.OutOfMemory => "memory exhausted",
            error.StreamTooLong => "input too large",
            error.ReadFailed => "read error",
        }});
        arena.deinit();
        return null;
    };
    const result = parse(arena.allocator(), text, changes) catch {
        cli.warn(ctx, "--json-in: memory exhausted", .{});
        arena.deinit();
        return null;
    };
    switch (result) {
        .names => |list| return .{ .arena = arena, .list = list },
        .failure => |f| {
            if (f.record == 0) cli.warn(ctx, "--json-in: {s}", .{f.reason}) else cli.warn(ctx, "--json-in: record {d}: {s}", .{ f.record, f.reason });
            arena.deinit();
            return null;
        },
    }
}

/// What a command holds on to while it works on names read from its input.
pub const Held = struct {
    names: ?Names = null,

    pub fn deinit(h: *Held) void {
        if (h.names) |*n| n.deinit();
    }

    /// `read`, keeping the memory until `deinit`.
    pub fn read(h: *Held, ctx: cli.Context, operands: []const []const u8, changes: bool) ?[][]const u8 {
        h.names = readNames(ctx, operands, changes) orelse return null;
        return h.names.?.list;
    }
};

/// How `--json-in` fits a command that is wrapped by `wrap` (the commands whose
/// operands are file names and which have no `--json-in` code of their own).
pub const Spec = struct {
    /// Operands that are not file names and come first (the pattern of grep, the
    /// script of sed).
    leading: u8 = 0,
    /// Short options that supply those operands instead (`-e` and `-f`).
    leading_unless: []const u8 = "",
    /// Short options that take a value, written as a separate argument when the
    /// option ends the cluster.
    value_short: []const u8 = "",
    /// Long options that take a value (`--opt value` as well as `--opt=value`).
    value_long: []const []const u8 = &.{},
    /// The command creates, changes or removes files: names that may not be the
    /// real ones are refused.
    changes: bool = false,
    /// More records than this are refused; 0 means any number.
    max: u8 = 0,
    /// The names are sources and the destination must be given with `-t`.
    needs_target: bool = false,
};

const Shape = struct {
    /// Operands that are not file names: counted up to and after `--`.
    operands: usize = 0,
    /// The first two.
    ops: [2][]const u8 = .{ "", "" },
    supplied: bool = false,
    target: bool = false,
    help: bool = false,
};

/// Look at the arguments the way a getopt would, only far enough to count the
/// operands. A value taken for an operand (or the other way round) can only
/// make `--json-in` refuse a call, never act on the wrong file.
fn shape(args: []const []const u8, spec: Spec) Shape {
    var s: Shape = .{};
    var i: usize = 0;
    var past = false;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (past or a.len < 2 or a[0] != '-') {
            if (s.operands < 2) s.ops[s.operands] = a;
            s.operands += 1;
            continue;
        }
        if (std.mem.eql(u8, a, "--")) {
            past = true;
            continue;
        }
        if (a[1] == '-') {
            const body = a[2..];
            const name = if (std.mem.indexOfScalar(u8, body, '=')) |e| body[0..e] else body;
            if (std.mem.eql(u8, name, "help")) s.help = true;
            if (std.mem.eql(u8, name, "target-directory")) s.target = true;
            if (std.mem.eql(u8, name, "regexp") or std.mem.eql(u8, name, "file") or std.mem.eql(u8, name, "expression")) {
                if (spec.leading_unless.len > 0) s.supplied = true;
            }
            if (std.mem.indexOfScalar(u8, body, '=') == null) {
                for (spec.value_long) |v| if (std.mem.eql(u8, v, name)) {
                    i += 1;
                    break;
                };
            }
            continue;
        }
        var k: usize = 1;
        while (k < a.len) : (k += 1) {
            const c = a[k];
            if (c == 't') s.target = true;
            if (std.mem.indexOfScalar(u8, spec.leading_unless, c) != null) s.supplied = true;
            if (std.mem.indexOfScalar(u8, spec.value_short, c) != null) {
                if (k + 1 == a.len) i += 1;
                break;
            }
        }
    }
    return s;
}

/// The note `--help` ends with: `--json-in` is not in GNU and not in the
/// command's own option list.
const help_note = "Not in GNU: --json-in takes the file names from JSON records on standard input (not in GNU)\n";

/// Run `inner` with `--json-in` understood: the names come from standard input
/// and follow `--`, so the command sees them as its file operands.
pub fn wrap(ctx: cli.Context, comptime spec: Spec, inner: cli.CommandFn) u8 {
    var at: ?usize = null;
    var wants_help = false;
    for (ctx.args, 0..) |a, i| {
        if (std.mem.eql(u8, a, "--")) break;
        if (std.mem.eql(u8, a, "--help")) wants_help = true;
        if (at == null and std.mem.eql(u8, a, "--json-in")) at = i;
    }
    const where = at orelse {
        const status = inner(ctx);
        if (wants_help and status == 0) _ = cli.writeStdout(ctx.io, help_note);
        return status;
    };
    if (wants_help) return inner(ctx);

    var arena = std.heap.ArenaAllocator.init(ctx.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const rest = a.alloc([:0]const u8, ctx.args.len - 1) catch return oom(ctx);
    var n: usize = 0;
    for (ctx.args, 0..) |arg, i| {
        if (i == where) continue;
        rest[n] = arg;
        n += 1;
    }
    const plain = a.alloc([]const u8, rest.len) catch return oom(ctx);
    for (rest, plain) |r, *q| q.* = r;
    const seen = shape(plain, spec);
    const allowed: usize = if (seen.supplied) 0 else spec.leading;
    if (seen.operands > allowed) {
        const extra = seen.ops[@min(allowed, 1)];
        cli.warn(ctx, "extra operand {f}\nfile operands cannot be combined with --json-in\nTry '{s} --help' for more information.", .{ cli.quoteNameA(ctx, extra), ctx.name });
        return 1;
    }
    if (spec.needs_target and !seen.target) {
        cli.warn(ctx, "--json-in needs the destination given with -t DIRECTORY\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }
    var held: Held = .{};
    defer held.deinit();
    const names = held.read(ctx, &.{}, spec.changes) orelse return 1;
    if (names.len == 0) return 0;
    if (spec.max != 0 and names.len > spec.max) {
        cli.warn(ctx, "--json-in: {d} records, but {s} takes at most {d} file name(s)", .{ names.len, ctx.name, spec.max });
        return 1;
    }
    var has_end = false;
    for (plain) |x| if (std.mem.eql(u8, x, "--")) {
        has_end = true;
        break;
    };
    const full = a.alloc([:0]const u8, rest.len + names.len + @intFromBool(!has_end)) catch return oom(ctx);
    @memcpy(full[0..rest.len], rest);
    var w = rest.len;
    if (!has_end) {
        full[w] = "--";
        w += 1;
    }
    for (names) |name| {
        full[w] = a.dupeSentinel(u8, name, 0) catch return oom(ctx);
        w += 1;
    }
    var inner_ctx = ctx;
    inner_ctx.args = full;
    return inner(inner_ctx);
}

/// Commands wrapped by `wrap`; `commands.get` applies it.
pub fn specFor(comptime name: []const u8) ?Spec {
    const table = .{
        .{ "cat", Spec{} },
        .{ "head", Spec{ .value_short = "nc", .value_long = &.{ "bytes", "lines" } } },
        .{ "tail", Spec{ .value_short = "ncs", .value_long = &.{ "bytes", "lines", "pid", "sleep-interval", "max-unchanged-stats" } } },
        .{ "nl", Spec{ .value_short = "bdfhilnsvw" } },
        .{ "od", Spec{ .value_short = "AjNSt" } },
        .{ "fold", Spec{ .value_short = "w" } },
        .{ "fmt", Spec{ .value_short = "wpg" } },
        .{ "expand", Spec{ .value_short = "t" } },
        .{ "unexpand", Spec{ .value_short = "t" } },
        .{ "cut", Spec{ .value_short = "bcdf" } },
        .{ "paste", Spec{ .value_short = "d" } },
        .{ "sort", Spec{ .value_short = "ktSTo", .value_long = &.{ "key", "field-separator", "buffer-size", "temporary-directory", "output" } } },
        .{ "tac", Spec{ .value_short = "s" } },
        .{ "pr", Spec{ .value_short = "DNWhlow" } },
        .{ "join", Spec{ .value_short = "12jtoea" } },
        .{ "comm", Spec{} },
        .{ "tsort", Spec{ .max = 1 } },
        .{ "sum", Spec{} },
        .{ "uniq", Spec{ .value_short = "fsw", .max = 1 } },
        .{ "base64", Spec{ .value_short = "w", .max = 1 } },
        .{ "base32", Spec{ .value_short = "w", .max = 1 } },
        .{ "basenc", Spec{ .value_short = "w", .max = 1 } },
        .{ "shuf", Spec{ .value_short = "ino", .max = 1 } },
        .{ "ptx", Spec{ .value_short = "FMSWbigow" } },
        .{ "dircolors", Spec{ .max = 1 } },
        .{ "cmp", Spec{ .value_short = "in" } },
        .{ "diff", Spec{ .value_short = "CDFILSUWxX" } },
        .{ "diff3", Spec{ .value_short = "L" } },
        .{ "sdiff", Spec{ .value_short = "oIw" } },
        .{ "grep", Spec{ .leading = 1, .leading_unless = "ef", .value_short = "ABCDXdefm", .value_long = &.{ "regexp", "file", "after-context", "before-context", "context", "max-count", "include", "exclude", "exclude-dir", "directories", "devices", "label" } } },
        .{ "sed", Spec{ .leading = 1, .leading_unless = "ef", .changes = true, .value_short = "efl", .value_long = &.{ "expression", "file", "line-length" } } },
        .{ "readlink", Spec{} },
        .{ "realpath", Spec{ .value_long = &.{ "relative-to", "relative-base" } } },
        .{ "truncate", Spec{ .changes = true, .value_short = "sr", .value_long = &.{ "size", "reference" } } },
        .{ "install", Spec{ .changes = true, .needs_target = true, .value_short = "gmotS", .value_long = &.{ "target-directory", "owner", "group", "mode", "suffix" } } },
        .{ "ln", Spec{ .changes = true, .needs_target = true, .value_short = "St", .value_long = &.{ "target-directory", "suffix" } } },
        .{ "mkdir", Spec{ .changes = true, .value_short = "m", .value_long = &.{"mode"} } },
        .{ "rmdir", Spec{ .changes = true } },
        .{ "unlink", Spec{ .changes = true, .max = 1 } },
        .{ "mkfifo", Spec{ .changes = true, .value_short = "m", .value_long = &.{"mode"} } },
        .{ "pathchk", Spec{} },
        .{ "df", Spec{ .value_short = "BFtx", .value_long = &.{ "block-size", "type", "exclude-type" } } },
        .{ "ls", Spec{ .value_short = "wITT", .value_long = &.{ "width", "ignore", "tabsize", "time-style", "block-size", "sort", "time", "format", "color", "indicator-style", "quoting-style", "hide" } } },
        .{ "dir", Spec{ .value_short = "wIT" } },
        .{ "vdir", Spec{ .value_short = "wIT" } },
        .{ "tree", Spec{ .value_short = "ILPHTo" } },
    };
    inline for (table) |row| if (comptime std.mem.eql(u8, row[0], name)) return row[1];
    return null;
}

fn oom(ctx: cli.Context) u8 {
    cli.warn(ctx, "memory exhausted", .{});
    return 1;
}

fn expectNames(text: []const u8, changes: bool, want: []const []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const got = (try parse(arena.allocator(), text, changes)).names;
    try std.testing.expectEqual(want.len, got.len);
    for (want, got) |w, g| try std.testing.expectEqualStrings(w, g);
}

fn expectFailure(text: []const u8, record: usize) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(record, (try parse(arena.allocator(), text, true)).failure.record);
}

test "jsonin: arrays, lines, bytes, totals and odd names" {
    try expectNames("", true, &.{});
    try expectNames(" \n", true, &.{});
    try expectNames("[]\n", true, &.{});
    try expectNames("[\n{\"path\":\"a b\",\"size\":1},\n{\"path\":\"-\"}\n]\n", true, &.{ "a b", "./-" });
    try expectNames("{\"path\":\"x\\ny\"}\n\n{\"path\":\"total\",\"total\":true}\n{\"path\":\"q\",\"total\":false}\n", true, &.{ "x\ny", "q" });
    try expectNames("{\"path\":\"b\\ufffd\",\"path_bytes\":\"62ff\"}", true, &.{"b\xff"});
    try expectNames("{\"path\":\"b\\ufffd\"}", false, &.{"b\u{FFFD}"});
}

test "jsonin: what is refused" {
    try expectFailure("name\n", 1);
    try expectFailure("[{\"path\":\"a\"},", 0);
    try expectFailure("{\"path\":\"a\"}\n{\"name\":\"b\"}\n", 2);
    try expectFailure("{\"path\":null}", 1);
    try expectFailure("{\"path\":\"\"}", 1);
    try expectFailure("{\"path\":\"a\\u0000b\"}", 1);
    try expectFailure("{\"path\":\"b\\ufffd\"}", 1);
    try expectFailure("{\"path_bytes\":\"6\"}", 1);
    try expectFailure("{\"path_bytes\":\"zz\"}", 1);
    try expectFailure("[\"a\"]", 1);
    try expectFailure("\"a\"", 1);
}
