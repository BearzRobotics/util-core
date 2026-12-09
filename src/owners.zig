// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The names of a file's owner and group on Windows, for the places that print
//! them (ls -l, stat %U and %G, find -ls and -printf %u and %g).
//!
//! Windows owners are security identifiers, not numbers, so uid and gid stay 0
//! there and everything that compares or sets them works on those: only what is
//! printed as a name comes from here. A space in a name is shown as "_", which
//! keeps the columns of a listing apart. Elsewhere than on Windows there is
//! nothing to add: `lookup` says null and the user database has the names.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const winapi = @import("sys/windows.zig");

pub const supported = builtin.os.tag == .windows;

/// Either may be null: Windows would not say, or the identifier has no name.
pub const Names = struct { user: ?[]const u8, group: ?[]const u8 };

/// The names already asked for, kept by whoever lists files: asking Windows can
/// mean asking a domain controller.
pub const Cache = struct {
    /// From the binary identifier to its name, or to "" when it has none.
    names: std.StringHashMapUnmanaged([]const u8) = .empty,
    arena: ?std.heap.ArenaAllocator = null,

    pub fn deinit(c: *Cache) void {
        if (c.arena) |*a| a.deinit();
        c.* = .{};
    }

    /// The owner and group of `path` (relative to the current directory), of a
    /// symbolic link itself unless `follow`. The names live as long as the
    /// cache. Null elsewhere than on Windows, or when the file will not say.
    pub fn lookup(c: *Cache, gpa: std.mem.Allocator, path: []const u8, follow: bool) ?Names {
        if (comptime !supported) return null;
        var security = winapi.fileSecurity(Io.Dir.cwd().handle, path, follow) orelse return null;
        defer security.deinit();
        return .{ .user = c.name(gpa, security.owner), .group = c.name(gpa, security.group) };
    }

    fn name(c: *Cache, gpa: std.mem.Allocator, sid: ?winapi.Sid) ?[]const u8 {
        const identifier = sid orelse return null;
        if (c.arena == null) c.arena = std.heap.ArenaAllocator.init(gpa);
        const a = c.arena.?.allocator();
        const key = identifier.bytes();
        if (c.names.get(key)) |known| return if (known.len > 0) known else null;
        var buf: [1024]u8 = undefined;
        const found: []const u8 = identifier.accountName(&buf) orelse "";
        const kept = a.dupe(u8, found) catch return null;
        std.mem.replaceScalar(u8, kept, ' ', '_');
        c.names.put(a, a.dupe(u8, key) catch return null, kept) catch {};
        return if (kept.len > 0) kept else null;
    }
};

test "elsewhere than on Windows there is nothing to look up" {
    if (supported) return error.SkipZigTest;
    var cache: Cache = .{};
    defer cache.deinit();
    try std.testing.expectEqual(null, cache.lookup(std.testing.allocator, ".", true));
}
