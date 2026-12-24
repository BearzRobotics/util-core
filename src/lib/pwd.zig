// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! pwd: print the working directory (library form, decision 0004).
//!
//! POSIX defaults to -L; GNU's standalone pwd defaults to -P unless
//! POSIXLY_CORRECT is set (the caller decides, via `Options.logical`).
//! Logical mode uses $PWD only if it is absolute, has no "." or ".."
//! component, and names the same directory as the physical working directory;
//! otherwise it behaves like physical mode (both specs).

const std = @import("std");
const Io = std.Io;
const common = @import("common.zig");
const sys = @import("../sys.zig");

pub const Env = common.Env;

pub const Options = struct {
    /// -L: prefer $PWD (from `Env.environ`) when it is valid.
    logical: bool = false,
};

pub const Error = std.process.CurrentPathError || Io.Writer.Error;

/// The directory to print, in `buf`'s storage or borrowed from the
/// environment. Fails when the current directory cannot be determined, or when
/// its name does not fit `buf` (`run` still writes that one).
pub fn currentDir(env: Env, opts: Options, buf: *[Io.Dir.max_path_bytes]u8) std.process.CurrentPathError![]const u8 {
    if (opts.logical) if (env.getenv("PWD")) |env_pwd| {
        if (pwdIsValid(env.io, env_pwd)) return env_pwd;
    };
    const n = try std.process.currentPath(env.io, buf);
    return buf[0..n];
}

/// Writes the working directory and a newline.
pub fn run(env: Env, opts: Options, out: *Io.Writer) Error!void {
    var buf: [Io.Dir.max_path_bytes]u8 = undefined;
    var long: ?[]u8 = null;
    defer if (long) |l| env.gpa.free(l);
    const path = currentDir(env, opts, &buf) catch |e| switch (e) {
        // Longer than the system gives in one piece: find it name by name.
        error.NameTooLong, error.PathExceedsLimit => blk: {
            long = walkUp(env) catch return e;
            break :blk long.?;
        },
        else => return e,
    };
    try out.writeAll(path);
    try out.writeByte('\n');
}

/// The working directory's path, found by looking each directory up in its
/// parent. The caller frees it.
fn walkUp(env: Env) ![]u8 {
    const gpa = env.gpa;
    const io = env.io;
    // The names from the innermost out.
    var names: std.ArrayList([]u8) = .empty;
    defer {
        for (names.items) |name| gpa.free(name);
        names.deinit(gpa);
    }
    var dir = try Io.Dir.cwd().openDir(io, ".", .{});
    defer dir.close(io);
    var here = try identity(dir);
    while (true) {
        var parent = try dir.openDir(io, "..", .{ .iterate = true });
        errdefer parent.close(io);
        const above = try identity(parent);
        if (above.same(here)) { // the root
            parent.close(io);
            break;
        }
        var it = parent.iterate();
        const name = while (try it.next(io)) |entry| {
            if (entry.kind != .directory and entry.kind != .unknown) continue;
            var child = parent.openDir(io, entry.name, .{ .follow_symlinks = false }) catch continue;
            defer child.close(io);
            if ((identity(child) catch continue).same(here)) break try gpa.dupe(u8, entry.name);
        } else return error.FileNotFound;
        names.append(gpa, name) catch |e| {
            gpa.free(name);
            return e;
        };
        dir.close(io);
        dir = parent;
        here = above;
    }
    var path: std.ArrayList(u8) = .empty;
    errdefer path.deinit(gpa);
    var k = names.items.len;
    while (k > 0) {
        k -= 1;
        try path.append(gpa, '/');
        try path.appendSlice(gpa, names.items[k]);
    }
    if (names.items.len == 0) try path.append(gpa, '/');
    return path.toOwnedSlice(gpa);
}

/// What makes two open directories the same one.
const Identity = struct {
    major: u32,
    minor: u32,
    ino: u64,

    fn same(a: Identity, b: Identity) bool {
        return a.major == b.major and a.minor == b.minor and a.ino == b.ino;
    }
};

fn identity(dir: Io.Dir) !Identity {
    var err: std.os.linux.E = .SUCCESS;
    const st = sys.fstatFd(dir.handle, &err) orelse return error.AccessDenied;
    return .{ .major = st.dev_major, .minor = st.dev_minor, .ino = st.ino };
}

/// True when `candidate` is absolute, free of "." / ".." components, and names
/// the working directory (the same device and inode).
fn pwdIsValid(io: Io, candidate: []const u8) bool {
    if (!hasNoDotComponents(candidate)) return false;
    var there = Io.Dir.cwd().openDir(io, candidate, .{}) catch return false;
    defer there.close(io);
    var here = Io.Dir.cwd().openDir(io, ".", .{}) catch return false;
    defer here.close(io);
    const a = identity(there) catch return false;
    const b = identity(here) catch return false;
    return a.same(b);
}

fn hasNoDotComponents(path: []const u8) bool {
    if (path.len == 0 or path[0] != '/') return false;
    var it = std.mem.splitScalar(u8, path, '/');
    while (it.next()) |comp| {
        if (std.mem.eql(u8, comp, ".") or std.mem.eql(u8, comp, "..")) return false;
    }
    return true;
}

test "hasNoDotComponents" {
    const t = std.testing;
    try t.expect(hasNoDotComponents("/a/b"));
    try t.expect(hasNoDotComponents("/"));
    try t.expect(!hasNoDotComponents("a/b"));
    try t.expect(!hasNoDotComponents("/a/./b"));
    try t.expect(!hasNoDotComponents("/a/../b"));
    try t.expect(!hasNoDotComponents(""));
}
