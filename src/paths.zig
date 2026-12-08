// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Canonical absolute file names, for realpath, readlink, ln -r and others.
//!
//! Written from the GNU coreutils manual (readlink and realpath), the Linux
//! path_resolution(7), readlink(2) and stat(2) manual pages, the observed
//! behaviour of the previously built programs and the callers in this tree.
//!
//! The names are looked up one at a time from the root. A symbolic link's
//! text takes its place among the names still to come, so that ".." means
//! what it would to the kernel.

const std = @import("std");
const winpath = @import("winpath.zig");
const errtext = @import("errtext.zig");
const sys = @import("sys.zig");
const builtin = @import("builtin");

const Allocator = std.mem.Allocator;
const windows = builtin.os.tag == .windows;
const sep: u8 = if (windows) '\\' else '/';

/// The kernel's limit on the links followed for one name.
const max_links = 40;

pub const Mode = enum {
    none,

    /// All but the last component must exist.
    canonical,

    existing,

    missing,
};

pub const Error = error{
    NotFound,
    NotDir,
    Loop,
    OutOfMemory,
    NameTooLong,
    AccessDenied,
    PermissionDenied,
    InputOutput,
    SystemResources,
    /// Any other failure to examine a component.
    Unexpected,
};

/// The diagnostic text of a failure.
pub fn errorText(e: Error) []const u8 {
    return switch (e) {
        error.NotFound => errtext.errText(error.FileNotFound),
        error.Loop => errtext.errText(error.SymLinkLoop),
        error.OutOfMemory => errtext.errText(error.SystemResources),
        else => errtext.errText(e),
    };
}

fn fromErrno(e: sys.E) Error {
    return switch (e) {
        .NOENT => error.NotFound,
        .NOTDIR => error.NotDir,
        .LOOP => error.Loop,
        .NAMETOOLONG => error.NameTooLong,
        .ACCES => error.AccessDenied,
        .PERM => error.PermissionDenied,
        .IO => error.InputOutput,
        .NOMEM => error.SystemResources,
        else => error.Unexpected,
    };
}

/// Whether what follows a name asks it to be a directory without looking
/// anything up in it, which would find that out: a final separator or ".",
/// or "..".
fn needsDirectory(rest: []const u8) bool {
    if (rest.len == 0 or !winpath.isSep(rest[0])) return false;
    var names = std.mem.tokenizeAny(u8, rest, winpath.separators);
    while (names.next()) |name| {
        if (std.mem.eql(u8, name, "..")) return true;
        if (!std.mem.eql(u8, name, ".")) return false;
    }
    return true;
}

test "needsDirectory" {
    try std.testing.expect(needsDirectory("/"));
    try std.testing.expect(needsDirectory("/./"));
    try std.testing.expect(needsDirectory("/./.."));
    try std.testing.expect(needsDirectory("//../x"));
    try std.testing.expect(!needsDirectory(""));
    try std.testing.expect(!needsDirectory("/x"));
    try std.testing.expect(!needsDirectory("/./x/.."));
    try std.testing.expect(!needsDirectory("/..."));
}

fn onlySeparators(s: []const u8) bool {
    for (s) |c| if (!winpath.isSep(c)) return false;
    return true;
}

/// The name built so far. Its first `floor` bytes are the root, which ".."
/// does not go above.
const Name = struct {
    text: std.ArrayList(u8) = .empty,
    floor: usize = 0,

    /// Start again at the root that `path` begins with, of length `len`.
    fn setRoot(n: *Name, gpa: Allocator, path: []const u8, len: usize) !void {
        n.text.clearRetainingCapacity();
        if (!windows) {
            try n.text.append(gpa, '/');
        } else {
            // "C:\", or "\\server\share" without a separator after it.
            const trimmed = std.mem.trimEnd(u8, path[0..len], winpath.separators);
            try n.text.appendSlice(gpa, trimmed);
            std.mem.replaceScalar(u8, n.text.items, '/', '\\');
            if (trimmed.len == 2 and trimmed[1] == ':') try n.text.append(gpa, sep);
        }
        n.floor = n.text.items.len;
    }

    fn push(n: *Name, gpa: Allocator, component: []const u8) !void {
        if (n.text.items[n.text.items.len - 1] != sep) try n.text.append(gpa, sep);
        try n.text.appendSlice(gpa, component);
    }

    fn pop(n: *Name) void {
        const at = std.mem.findScalarLast(u8, n.text.items, sep) orelse 0;
        n.text.shrinkRetainingCapacity(@max(at, n.floor));
    }
};

/// Put the root of `path` (or of the current directory) in `name`, and return
/// what remains to be looked up, which the caller frees.
fn start(io: std.Io, gpa: Allocator, name: *Name, path: []const u8) Error![]u8 {
    const root = winpath.rootEnd(path);
    // On Windows "\x" is on the current drive, and "C:x" is relative.
    const absolute = if (!windows) root > 0 else (root >= 3 and winpath.hasDrive(path) and winpath.isSep(path[2])) or
        (path.len >= 2 and winpath.isSep(path[0]) and winpath.isSep(path[1]));
    if (absolute) {
        try name.setRoot(gpa, path, root);
        return gpa.dupe(u8, path[root..]);
    }

    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const len = std.process.currentPath(io, &buf) catch return error.NotFound;
    const cwd = buf[0..len];
    const cwd_root = winpath.rootEnd(cwd);
    // Removed, or outside our root.
    if (cwd_root == 0) return error.NotFound;

    if (windows and winpath.hasDrive(path)) {
        // Only the current drive's directory is known; elsewhere use the root.
        if (winpath.hasDrive(cwd) and std.ascii.toUpper(cwd[0]) == std.ascii.toUpper(path[0])) {
            try name.setRoot(gpa, cwd, cwd_root);
            return std.mem.concat(gpa, u8, &.{ cwd[cwd_root..], "\\", path[2..] });
        }
        try name.setRoot(gpa, path, 2);
        return gpa.dupe(u8, path[2..]);
    }
    try name.setRoot(gpa, cwd, cwd_root);
    if (windows and root > 0) return gpa.dupe(u8, path[root..]);
    return std.mem.concat(gpa, u8, &.{ cwd[cwd_root..], "/", path });
}

const Found = union(enum) {
    /// The length of the link's text.
    link: usize,
    other,
    failure: sys.E,
};

/// What `path` is, without following it.
fn examine(path: []const u8, buf: []u8) Found {
    var err: sys.E = .SUCCESS;
    // Elsewhere readlink does not tell a file apart from an I/O error.
    if (builtin.os.tag != .linux) {
        const st = sys.fileStat(path, false, &err) orelse return .{ .failure = err };
        if (!st.isLink()) return .other;
    }
    if (sys.readlinkPath(path, buf, &err)) |n| return .{ .link = n };
    // Not a link; or, elsewhere, one with no text to read, such as a Windows
    // mount point, which is then gone through like any directory.
    return if (err == .INVAL or (builtin.os.tag != .linux and err == .IO)) .other else .{ .failure = err };
}

/// Follow `path`; the errno unless it leads to something, which is a
/// directory if `directory` asks.
fn reach(path: []const u8, directory: bool) ?sys.E {
    var err: sys.E = .SUCCESS;
    const st = sys.fileStat(path, true, &err) orelse return err;
    return if (directory and !st.isDir()) .NOTDIR else null;
}

/// Absolute canonical form of `path` (caller frees). `ctx` is anything with
/// `.io` and `.gpa` (a `cli.Context` or a `common.Env`).
pub fn resolve(ctx: anytype, path: []const u8, mode: Mode) Error![]u8 {
    return walk(ctx.io, ctx.gpa, path, mode, true);
}

/// Like `resolve`. With `follow` false, symlinks stay as they are, so that
/// ".." removes the name before it; the path must still be valid.
pub fn resolveLinks(ctx: anytype, path: []const u8, mode: Mode, follow: bool) Error![]u8 {
    return walk(ctx.io, ctx.gpa, path, mode, follow);
}

fn walk(io: std.Io, gpa: Allocator, path: []const u8, mode: Mode, follow: bool) Error![]u8 {
    if (path.len == 0) return error.NotFound;
    var name: Name = .{};
    defer name.text.deinit(gpa);
    var pending = try start(io, gpa, &name, path);
    defer gpa.free(pending);
    var rest: []const u8 = pending;
    var links: usize = 0;
    var target: [std.fs.max_path_bytes]u8 = undefined;

    while (true) {
        while (rest.len > 0 and winpath.isSep(rest[0])) rest = rest[1..];
        if (rest.len == 0) break;
        const end = winpath.nextSep(rest, 0) orelse rest.len;
        const component = rest[0..end];
        rest = rest[end..];
        if (std.mem.eql(u8, component, ".")) continue;
        if (std.mem.eql(u8, component, "..")) {
            name.pop();
            continue;
        }
        const parent = name.text.items.len;
        try name.push(gpa, component);
        const directory = needsDirectory(rest);

        var failure: ?sys.E = null;
        if (follow) {
            switch (examine(name.text.items, &target)) {
                .link => |n| {
                    if (links == max_links) {
                        // With `missing` the link stays in the name.
                        if (mode != .missing) return error.Loop;
                        continue;
                    }
                    links += 1;
                    const text = target[0..n];
                    const joined = try std.mem.concat(gpa, u8, &.{ text, rest });
                    gpa.free(pending);
                    pending = joined;
                    const root = winpath.rootEnd(text);
                    rest = pending[root..];
                    if (root == 0) {
                        name.text.shrinkRetainingCapacity(parent);
                    } else if (windows and root == 1) {
                        // Rooted on the drive the link is on.
                        name.text.shrinkRetainingCapacity(name.floor);
                    } else try name.setRoot(gpa, pending, root);
                    continue;
                },
                .other => if (directory) {
                    failure = reach(name.text.items, true);
                },
                .failure => |e| failure = e,
            }
        } else failure = reach(name.text.items, directory);

        const e = failure orelse continue;
        switch (mode) {
            .missing => {},
            .existing => return fromErrno(e),
            // The last name may be absent. When links are left alone, so may
            // any that nothing after it needs as a directory.
            .none, .canonical => if (e != .NOENT or
                !(onlySeparators(rest) or (!follow and !directory))) return fromErrno(e),
        }
    }
    return name.text.toOwnedSlice(gpa);
}

/// The length of the part of an absolute name that two must share for one to
/// be reachable from the other: nothing here, the drive or share on Windows.
fn volumeLength(path: []const u8) usize {
    return if (windows) std.mem.trimEnd(u8, path[0..winpath.rootEnd(path)], winpath.separators).len else 0;
}

fn sameName(a: []const u8, b: []const u8) bool {
    return if (windows) std.ascii.eqlIgnoreCase(a, b) else std.mem.eql(u8, a, b);
}

/// `path` relative to directory `from`; both absolute and canonical.
pub fn relativeTo(gpa: Allocator, path: []const u8, from: []const u8) ![]u8 {
    const path_volume = volumeLength(path);
    const from_volume = volumeLength(from);
    if (!sameName(path[0..path_volume], from[0..from_volume])) return error.DifferentVolume;

    var to = std.mem.tokenizeAny(u8, path[path_volume..], winpath.separators);
    var base = std.mem.tokenizeAny(u8, from[from_volume..], winpath.separators);
    while (to.peek()) |a| {
        const b = base.peek() orelse break;
        if (!sameName(a, b)) break;
        _ = to.next();
        _ = base.next();
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    while (base.next() != null) {
        if (out.items.len > 0) try out.append(gpa, sep);
        try out.appendSlice(gpa, "..");
    }
    while (to.next()) |a| {
        if (out.items.len > 0) try out.append(gpa, sep);
        try out.appendSlice(gpa, a);
    }
    if (out.items.len == 0) try out.append(gpa, '.');
    return out.toOwnedSlice(gpa);
}

test "relativeTo" {
    if (windows) return;
    const gpa = std.testing.allocator;
    for ([_][3][]const u8{
        .{ "/", "/", "." },
        .{ "/a/b", "/", "a/b" },
        .{ "/", "/a/b", "../.." },
        .{ "/a/bc", "/a/b", "../bc" },
        .{ "/a/b/c", "/a/b", "c" },
    }) |case| {
        const got = try relativeTo(gpa, case[0], case[1]);
        defer gpa.free(got);
        try std.testing.expectEqualStrings(case[2], got);
    }
}
