// SPDX-License-Identifier: GPL-2.0-or-later
//! Path canonicalisation shared by readlink and realpath.
//! Reference: GNU coreutils manual "realpath invocation" / "readlink
//! invocation" (9.7); gnulib canonicalize_filename_mode.
//!
//! Resolved component by component so that `-m` can handle missing
//! components and `-s` can skip symlinks. Symlinks are expanded up to 40
//! levels (ELOOP, as the kernel does).
//!
//! As in gnulib, every component is examined, and any failure to do so is an
//! error: a name that could not be checked is never reported as canonical.
//! `.missing` (-m) tolerates all of them; `.canonical` (-f) only a last
//! component that does not exist (and without following links any missing one that
//! only names follow).

const std = @import("std");
const winpath = @import("winpath.zig");
const errtext = @import("errtext.zig");
const sys = @import("sys.zig");
const builtin = @import("builtin");
const Io = std.Io;

const windows = builtin.os.tag == .windows;

/// On Windows the work is done with "/", which it takes as well as "\"; the
/// result is written with "\".
fn forwardSlashes(path: []u8) void {
    if (windows) std.mem.replaceScalar(u8, path, '\\', '/');
}

/// How much of the absolute name `path` ("/" only) is its root, which ".."
/// never takes away: "/", and on Windows "C:/" or "//server/share". Zero for a
/// name that is not absolute.
fn anchorLength(path: []const u8) usize {
    if (windows) {
        if (path.len >= 3 and path[1] == ':' and path[2] == '/') return 3;
        if (path.len >= 2 and path[0] == '/' and path[1] == '/')
            return std.mem.trimEnd(u8, path[0..winpath.rootLength(path)], "/").len;
        return 0;
    }
    return if (path.len > 0 and path[0] == '/') 1 else 0;
}

/// The current directory (on Windows, of drive `drive` when given).
fn currentDir(io: Io, drive: ?u8, buf: []u8) Error![]u8 {
    var n = Io.Dir.cwd().realPath(io, buf) catch return error.NotFound;
    if (windows) if (drive) |letter| {
        if (n < 2 or std.ascii.toUpper(buf[0]) != std.ascii.toUpper(letter)) {
            const name = [_]u8{ letter, ':', '.' };
            n = Io.Dir.cwd().realPathFile(io, &name, buf) catch return error.NotFound;
        }
    };
    forwardSlashes(buf[0..n]);
    return buf[0..n];
}

pub const Mode = enum {
    none, // readlink without -f/-e/-m
    canonical, // -f: last component may be missing
    existing, // -e: everything must exist
    missing, // -m: nothing needs to exist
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

fn mapError(e: anyerror) Error {
    return switch (e) {
        // BadPathName: a name no Windows file can have, so there is none.
        error.FileNotFound, error.BadPathName => error.NotFound,
        error.NotDir => error.NotDir,
        error.SymLinkLoop => error.Loop,
        error.NameTooLong => error.NameTooLong,
        error.AccessDenied => error.AccessDenied,
        error.PermissionDenied => error.PermissionDenied,
        error.FileSystem, error.InputOutput => error.InputOutput,
        error.SystemResources => error.SystemResources,
        else => error.Unexpected,
    };
}

/// The diagnostic text of a failure.
pub fn errorText(e: Error) []const u8 {
    return switch (e) {
        error.NotFound => "No such file or directory",
        error.Loop => "Too many levels of symbolic links",
        error.Unexpected => "Unexpected error",
        else => errtext.errText(e),
    };
}

/// True when what follows a component demands that it be a directory: a
/// trailing slash, or "." or ".." (with only more "." between). A following
/// name needs no check here, since examining it fails if this is not one.
fn needsDirectory(rest: []const u8) bool {
    if (rest.len == 0) return false;
    var it = std.mem.tokenizeScalar(u8, rest, '/');
    while (it.next()) |c| {
        if (std.mem.eql(u8, c, ".")) continue;
        return std.mem.eql(u8, c, "..");
    }
    return true;
}

/// Check that `name` exists, as a directory when `directory`. `name` is
/// borrowed and left as it was.
fn mustExist(gpa: std.mem.Allocator, name: *std.ArrayList(u8), directory: bool) Error!void {
    const len = name.items.len;
    // "name/" only exists when it is a directory (or leads to one).
    if (directory and name.items[len - 1] != '/') try name.append(gpa, '/');
    defer name.shrinkRetainingCapacity(len);
    var e: sys.E = .SUCCESS;
    if (sys.fileStat(name.items, true, &e) != null) return;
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

/// Absolute canonical form of `path` (caller frees). `ctx` is anything with
/// `.io` and `.gpa` (a `cli.Context` or a `common.Env`).
pub fn resolve(ctx: anytype, path: []const u8, mode: Mode) Error![]u8 {
    return resolveLinks(ctx, path, mode, true);
}

/// Like `resolve`; `dotdot_first` applies ".." before symlink expansion
/// (realpath -L).
/// Like `resolve`. With `follow` false, symlinks stay as they are, so that
/// ".." removes the name before it; the path must still be valid.
pub fn resolveLinks(ctx: anytype, path: []const u8, mode: Mode, follow: bool) Error![]u8 {
    const gpa = ctx.gpa;
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);
    // Work list of path text still to process (symlink targets are pushed back).
    var pending: std.ArrayList(u8) = .empty;
    defer pending.deinit(gpa);

    if (path.len == 0) return error.NotFound;
    var anchor: usize = 0;
    {
        const name = try gpa.dupe(u8, path);
        defer gpa.free(name);
        forwardSlashes(name);
        var cwd_buf: [4096]u8 = undefined;
        anchor = anchorLength(name);
        if (anchor > 0) {
            try result.appendSlice(gpa, name[0..anchor]);
            try pending.append(gpa, '/');
            try pending.appendSlice(gpa, name[anchor..]);
        } else if (windows and name[0] == '/') {
            // The root of the current drive.
            const here = try currentDir(ctx.io, null, &cwd_buf);
            anchor = anchorLength(here);
            try result.appendSlice(gpa, here[0..anchor]);
            try pending.appendSlice(gpa, name);
        } else {
            // "C:name" starts where drive C: is.
            const drive: ?u8 = if (windows and name.len >= 2 and name[1] == ':') name[0] else null;
            const here = try currentDir(ctx.io, drive, &cwd_buf);
            anchor = anchorLength(here);
            try result.appendSlice(gpa, here);
            try pending.append(gpa, '/');
            try pending.appendSlice(gpa, if (drive != null) name[2..] else name);
        }
    }
    // `pending` starts with '/'; consume components from its front.
    var links: usize = 0;
    var pos: usize = 0;
    while (true) {
        while (pos < pending.items.len and pending.items[pos] == '/') pos += 1;
        if (pos >= pending.items.len) break;
        const end = std.mem.indexOfScalarPos(u8, pending.items, pos, '/') orelse pending.items.len;
        const comp = pending.items[pos..end];
        pos = end;
        if (std.mem.eql(u8, comp, ".")) continue;
        if (std.mem.eql(u8, comp, "..")) {
            // Pop the last component of the result (never above the root).
            if (result.items.len > anchor) {
                var k = result.items.len;
                while (k > anchor and result.items[k - 1] != '/') k -= 1;
                result.shrinkRetainingCapacity(if (k > anchor) k - 1 else anchor);
            }
            continue;
        }
        const before = result.items.len;
        if (result.items[result.items.len - 1] != '/') try result.append(gpa, '/');
        try result.appendSlice(gpa, comp);
        const rest = pending.items[pos..];
        const failure: Error = failed: {
            if (!follow) {
                mustExist(gpa, &result, needsDirectory(rest)) catch |e| break :failed e;
                continue;
            }
            var lbuf: [4096]u8 = undefined;
            if (Io.Dir.cwd().readLink(ctx.io, result.items, &lbuf)) |n| {
                links += 1;
                if (links > 40) break :failed error.Loop;
                // Replace the component by its target and keep going.
                result.shrinkRetainingCapacity(before);
                var target: std.ArrayList(u8) = .empty;
                defer target.deinit(gpa);
                forwardSlashes(lbuf[0..n]);
                const root = anchorLength(lbuf[0..n]);
                // After a root of its own, the walk starts there.
                if (root > 0) try target.append(gpa, '/');
                try target.appendSlice(gpa, lbuf[root..n]);
                try target.appendSlice(gpa, rest);
                pending.clearRetainingCapacity();
                try pending.appendSlice(gpa, target.items);
                pos = 0;
                if (root > 0) {
                    result.clearRetainingCapacity();
                    try result.appendSlice(gpa, lbuf[0..root]);
                    anchor = root;
                } else if (windows and lbuf[0] == '/') {
                    result.shrinkRetainingCapacity(anchor);
                }
                continue;
            } else |e| switch (e) {
                // It exists and is not a link.
                error.NotLink, error.UnsupportedReparsePointType => {
                    if (needsDirectory(rest)) mustExist(gpa, &result, true) catch |de| break :failed de;
                    continue;
                },
                else => break :failed mapError(e),
            }
        };
        // The component stays in the result unresolved when tolerated.
        if (failure == error.OutOfMemory) return failure;
        if (mode == .missing) continue;
        const last = std.mem.indexOfNone(u8, rest, "/") == null;
        if (failure == error.NotFound and last and mode != .existing) continue;
        // As GNU, -s lets names go on past a missing one, but not "." or "..".
        if (failure == error.NotFound and !follow and mode != .existing and !needsDirectory(rest)) continue;
        return failure;
    }
    if (windows) std.mem.replaceScalar(u8, result.items, '/', '\\');
    return result.toOwnedSlice(gpa);
}

/// Windows file names match whatever their case (ASCII here).
fn sameName(a: []const u8, b: []const u8) bool {
    return if (windows) std.ascii.eqlIgnoreCase(a, b) else std.mem.eql(u8, a, b);
}

/// `path` relative to directory `from`; both absolute and canonical.
pub fn relativeTo(gpa: std.mem.Allocator, path: []const u8, from: []const u8) ![]u8 {
    var pi = std.mem.tokenizeAny(u8, path, winpath.separators);
    var fi = std.mem.tokenizeAny(u8, from, winpath.separators);
    // Skip the common prefix of components.
    var p_rest: []const u8 = path;
    var f_rest: []const u8 = from;
    _ = &p_rest;
    _ = &f_rest;
    var common: usize = 0;
    var ptoks: std.ArrayList([]const u8) = .empty;
    defer ptoks.deinit(gpa);
    var ftoks: std.ArrayList([]const u8) = .empty;
    defer ftoks.deinit(gpa);
    while (pi.next()) |t| try ptoks.append(gpa, t);
    while (fi.next()) |t| try ftoks.append(gpa, t);
    while (common < ptoks.items.len and common < ftoks.items.len and sameName(ptoks.items[common], ftoks.items[common])) common += 1;
    // There is no way from one drive or share to another.
    if (windows and common < @as(usize, if (std.mem.startsWith(u8, from, "\\\\")) 2 else 1)) return gpa.dupe(u8, path);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var ups = ftoks.items.len - common;
    while (ups > 0) : (ups -= 1) {
        if (out.items.len > 0) try out.append(gpa, std.fs.path.sep);
        try out.appendSlice(gpa, "..");
    }
    for (ptoks.items[common..]) |t| {
        if (out.items.len > 0) try out.append(gpa, std.fs.path.sep);
        try out.appendSlice(gpa, t);
    }
    if (out.items.len == 0) try out.append(gpa, '.');
    return out.toOwnedSlice(gpa);
}

