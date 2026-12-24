// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Match an option argument, possibly abbreviated, against a table of names,
//! and report one that matches nothing or too much.
//!
//! Written from the behaviour of the installed programs (what they accept and
//! print for good, bad and abbreviated arguments), the GNU coreutils manual,
//! and the callers in this tree.

const std = @import("std");
const cli = @import("cli.zig");

/// One accepted name. Names with the same `value` are synonyms; keep them
/// next to each other, as the list of valid arguments shows them on one line.
pub const Entry = struct {
    name: []const u8,

    value: u32,
};

pub const Result = union(enum) {
    /// The value of the name that was meant.
    ok: u32,

    /// No name begins with the argument.
    invalid,

    /// The argument begins names that mean different things.
    ambiguous,
};

/// A name written in full wins; otherwise the argument may be any beginning of
/// a name, as long as every name it begins has the same value.
pub fn match(arg: []const u8, table: []const Entry) Result {
    var found: Result = .invalid;
    for (table) |entry| {
        if (!std.mem.startsWith(u8, entry.name, arg)) continue;
        if (entry.name.len == arg.len) return .{ .ok = entry.value };
        switch (found) {
            .invalid => found = .{ .ok = entry.value },
            // Keep looking: the full name may still come.
            .ok => |value| if (value != entry.value) {
                found = .ambiguous;
            },
            .ambiguous => {},
        }
    }
    return found;
}

/// Print "invalid/ambiguous argument ... for 'CONTEXT'" plus the valid list
/// and the usage hint, as XARGMATCH does. The caller exits with status 1.
pub fn die(ctx: cli.Context, arg: []const u8, context: []const u8, table: []const Entry, r: Result) void {
    dieEx(ctx, arg, context, table, r, null);
}

/// Like `die`, with a usage line (GNU grep prints one) before the hint.
pub fn dieEx(ctx: cli.Context, arg: []const u8, context: []const u8, table: []const Entry, r: Result, usage_line: ?[]const u8) void {
    const problem = if (r == .ambiguous) "ambiguous" else "invalid";
    cli.warn(ctx, "{s} argument {f} for {f}", .{ problem, cli.quoteArg(ctx, arg), cli.quoteArg(ctx, context) });
    cli.writeStderr(ctx, "Valid arguments are:", .{});
    for (table, 0..) |entry, i| {
        const starts_line = i == 0 or table[i - 1].value != entry.value;
        const ends_line = i + 1 == table.len or table[i + 1].value != entry.value;
        cli.writeStderrNoNl(ctx, "{s}{f}{s}", .{
            if (starts_line) "  - " else ", ",
            cli.quoteArg(ctx, entry.name),
            if (ends_line) "\n" else "",
        });
    }
    if (usage_line) |line| cli.writeStderr(ctx, "{s}", .{line});
    cli.writeStderr(ctx, "Try '{s} --help' for more information.", .{ctx.name});
}

test "match" {
    const t = std.testing;
    const table = [_]Entry{
        .{ .name = "none", .value = 0 },
        .{ .name = "none-fail", .value = 1 },
        .{ .name = "atime", .value = 2 },
        .{ .name = "access", .value = 2 },
    };
    try t.expectEqual(Result{ .ok = 0 }, match("none", &table));
    try t.expectEqual(Result{ .ok = 1 }, match("none-", &table));
    try t.expectEqual(Result{ .ok = 2 }, match("a", &table));
    try t.expectEqual(Result.ambiguous, match("no", &table));
    try t.expectEqual(Result.ambiguous, match("", &table));
    try t.expectEqual(Result.invalid, match("nonesuch", &table));
}
