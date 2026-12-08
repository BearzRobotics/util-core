// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Move a file that is about to be replaced to its backup name.
//!
//! Written from the GNU coreutils manual ("Backup options"), the Linux
//! rename(2) manual page, the observed behaviour of the previously built
//! programs and the callers in this tree.

const std = @import("std");
const winpath = @import("winpath.zig");
const common = @import("lib/common.zig");
const sys = @import("sys.zig");

const Allocator = std.mem.Allocator;

pub const Type = enum {
    none,

    /// NAME and a suffix, replacing an earlier backup of that name.
    simple,

    /// `numbered` for a file that has numbered backups, else `simple`.
    numbered_existing,

    /// NAME.~N~, N one above the highest there is.
    numbered,
};

/// Rename `name` (relative to `dir`) to its backup name, which is returned in
/// `arena`, spelled like `name` without its trailing separators. `suffix` is
/// that of simple backups. Null on failure, with the reason in `err`.
pub fn backupRename(env: common.Env, suffix: []const u8, arena: Allocator, dir: sys.Handle, name: []const u8, kind: Type, err: *sys.E) ?[]const u8 {
    return attempt(env.gpa, suffix, arena, dir, winpath.trimKeepingRoot(name), kind, err) catch {
        err.* = .NOMEM;
        return null;
    };
}

fn attempt(gpa: Allocator, suffix: []const u8, arena: Allocator, dir: sys.Handle, name: []const u8, kind: Type, err: *sys.E) error{OutOfMemory}!?[]const u8 {
    if (kind == .none) {
        err.* = .INVAL;
        return null;
    }
    const to = try choose(gpa, suffix, arena, dir, name, kind);
    // A numbered backup must never replace one: the directory may not have
    // been readable, or someone else may have just taken the number.
    const flags: u32 = if (to.numbered) sys.RENAME_NOREPLACE else 0;
    if (sys.renameAt(dir, name, dir, to.name, flags)) |e| {
        err.* = e;
        return null;
    }
    return to.name;
}

/// The name `backupRename` would choose now, without renaming anything.
pub fn backupName(env: common.Env, suffix: []const u8, arena: Allocator, dir: sys.Handle, name: []const u8, kind: Type) error{OutOfMemory}![]const u8 {
    return (try choose(env.gpa, suffix, arena, dir, winpath.trimKeepingRoot(name), kind)).name;
}

const Choice = struct { name: []const u8, numbered: bool };

fn choose(gpa: Allocator, suffix: []const u8, arena: Allocator, dir: sys.Handle, name: []const u8, kind: Type) error{OutOfMemory}!Choice {
    const highest = switch (kind) {
        .none, .simple => null,
        .numbered_existing, .numbered => try highestNumber(gpa, arena, dir, name),
    };
    const numbered = kind == .numbered or (kind == .numbered_existing and highest != null);
    return .{ .numbered = numbered, .name = if (numbered)
        try std.mem.concat(arena, u8, &.{ name, ".~", try successor(arena, highest orelse "0"), "~" })
    else
        try std.mem.concat(arena, u8, &.{ name, suffix }) };
}

/// The digits of the highest numbered backup of `name`, or null when there is
/// none or its directory cannot be listed.
fn highestNumber(gpa: Allocator, arena: Allocator, dir: sys.Handle, name: []const u8) error{OutOfMemory}!?[]const u8 {
    const start = if (winpath.lastSep(name)) |s| s + 1 else if (winpath.hasDrive(name)) @as(usize, 2) else 0;
    const base = name[start..];
    const above: []const u8 = if (start == 0)
        "."
    else if (winpath.hasDrive(name) and start == 2)
        name[0..2]
    else
        winpath.trimKeepingRoot(name[0..start]);

    var err: sys.E = .SUCCESS;
    const fd = sys.openFdAt(dir, above, sys.O.RDONLY | sys.O.DIRECTORY, 0, &err) orelse return null;
    defer _ = sys.closeFd(fd);
    const entries = sys.readDirNamesFd(gpa, fd, &err) orelse return null;
    defer sys.freeDirEntries(gpa, entries);

    var best: []const u8 = "";
    for (entries) |entry| {
        const digits = numberOf(base, entry.name) orelse continue;
        if (greater(digits, best)) best = digits;
    }
    return if (best.len == 0) null else try arena.dupe(u8, best);
}

/// N when `entry` is `base`.~N~ with N a positive number without leading zeros.
fn numberOf(base: []const u8, entry: []const u8) ?[]const u8 {
    if (entry.len < base.len + 4 or !std.mem.startsWith(u8, entry, base)) return null;
    const rest = entry[base.len..];
    if (!std.mem.startsWith(u8, rest, ".~") or rest[rest.len - 1] != '~') return null;
    const digits = rest[2 .. rest.len - 1];
    if (digits[0] == '0') return null;
    for (digits) |c| if (!std.ascii.isDigit(c)) return null;
    return digits;
}

// Numbers are compared and counted as text, so none is too large.
fn greater(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return a.len > b.len;
    return std.mem.order(u8, a, b) == .gt;
}

fn successor(arena: Allocator, digits: []const u8) error{OutOfMemory}![]const u8 {
    const out = try arena.alloc(u8, digits.len + 1);
    out[0] = '0';
    @memcpy(out[1..], digits);
    var i = out.len - 1;
    while (out[i] == '9') : (i -= 1) out[i] = '0';
    out[i] += 1;
    return if (out[0] == '0') out[1..] else out;
}

test "numbered backup names" {
    try std.testing.expectEqualStrings("12", numberOf("a", "a.~12~").?);
    for ([_][]const u8{ "a.~~", "a.~0~", "a.~01~", "a.~1", "a.~1x~", "a~", "b.~1~", "a.~1~~" }) |no| {
        try std.testing.expect(numberOf("a", no) == null);
    }
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for ([_][2][]const u8{ .{ "0", "1" }, .{ "9", "10" }, .{ "199", "200" }, .{ "99999999999999999999", "100000000000000000000" } }) |case| {
        try std.testing.expectEqualStrings(case[1], try successor(arena.allocator(), case[0]));
    }
}
