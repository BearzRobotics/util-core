// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! "." and ".." in Windows paths.
//!
//! Windows (and std.Io's Windows paths) take "." and ".." out of a path as
//! text, before looking at the disk: "dir\nosuch\.." means "dir" whether or
//! not "nosuch" exists. A mistyped name then does not fail, it names another
//! file, which is then removed or written over. POSIX systems look the names
//! up in order and report the one that is missing. So before a path is used,
//! whatever stands before a "." or ".." is looked up: it must exist and be a
//! directory.
//!
//! The programs reach the disk through one std.Io, so `guard` wraps its table
//! of functions; `sys/windows.zig`, which calls the system itself, uses
//! `verify`. Symbolic links before ".." keep their Windows meaning (".." removes
//! the name, it does not go to the target's parent).

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Dir = Io.Dir;
const File = Io.File;

/// Either separator, whatever this was built for (the parsing below).
fn anySep(c: u8) bool {
    return c == '/' or c == '\\';
}

const windows = builtin.os.tag == .windows;

// ---- separators of the system this is built for: "/", and "\" on Windows

pub const separators: []const u8 = if (windows) "/\\" else "/";

pub fn isSep(c: u8) bool {
    return c == '/' or (windows and c == '\\');
}

pub fn lastSep(path: []const u8) ?usize {
    return std.mem.lastIndexOfAny(u8, path, separators);
}

pub fn nextSep(path: []const u8, from: usize) ?usize {
    return std.mem.indexOfAnyPos(u8, path, from, separators);
}

/// On Windows, `path` starts with a drive, "C:".
pub fn hasDrive(path: []const u8) bool {
    return windows and path.len >= 2 and path[1] == ':' and std.ascii.isAlphabetic(path[0]);
}

/// How much of the start of `path` no trimming may take: the separator that
/// makes "C:\" the root of the drive ("C:" is the current directory there).
pub fn driveFloor(path: []const u8) usize {
    return if (windows and path.len >= 3 and path[1] == ':' and isSep(path[2])) 3 else 0;
}

/// `path` without trailing separators; a root keeps its own.
pub fn trimKeepingRoot(path: []const u8) []const u8 {
    const floor = @max(driveFloor(path), 1);
    var end = path.len;
    while (end > floor and isSep(path[end - 1])) end -= 1;
    return path[0..end];
}

/// The bytes at the start of `path` that no program has to create or may split:
/// the leading separators, and on Windows the drive or the share.
pub fn rootEnd(path: []const u8) usize {
    if (windows) return rootLength(path);
    var i: usize = 0;
    while (i < path.len and path[i] == '/') i += 1;
    return i;
}

/// The last component of `path` is "." or "..", whatever separators follow it.
/// On Windows "C:." counts, and so does a bare "C:" (the current directory of
/// that drive).
pub fn endsInDots(path: []const u8) bool {
    var p = std.mem.trimEnd(u8, path, separators);
    if (windows and p.len >= 2 and p[1] == ':' and std.ascii.isAlphabetic(p[0])) {
        if (path.len == 2) return true;
        if (p.len == 2) return false; // "C:\"
        p = p[2..];
    }
    const last = if (lastSep(p)) |i| p[i + 1 ..] else p;
    return std.mem.eql(u8, last, ".") or std.mem.eql(u8, last, "..");
}

/// "C:\", "\\server\share" and the like: all of a drive or a share.
pub fn isVolumeRoot(path: []const u8) bool {
    if (!windows) return false;
    const unc = path.len >= 2 and isSep(path[0]) and isSep(path[1]);
    const drive = driveFloor(path) == 3;
    return (unc or drive) and rootLength(path) == path.len;
}

/// The bytes at the start of `path` that name a root, which is not looked up:
/// "\", "C:", "C:\" or "\\server\share\".
pub fn rootLength(path: []const u8) usize {
    if (path.len >= 2 and anySep(path[0]) and anySep(path[1])) {
        var i: usize = 2;
        for (0..2) |_| {
            while (i < path.len and !anySep(path[i])) i += 1;
            while (i < path.len and anySep(path[i])) i += 1;
        }
        return i;
    }
    var i: usize = if (path.len >= 2 and path[1] == ':' and std.ascii.isAlphabetic(path[0])) 2 else 0;
    while (i < path.len and anySep(path[i])) i += 1;
    return i;
}

/// The starts of `path` that have to be directories: each one that ends in a
/// name followed by "." or "..". (One that ends in "." or ".." is a directory
/// if the checks before it passed.)
pub const Prefixes = struct {
    path: []const u8,
    pos: usize,
    /// Where the last name ends; null when "." , ".." or nothing came last.
    name_end: ?usize = null,

    pub fn init(path: []const u8) Prefixes {
        // Windows takes a path that starts with exactly this as it is written.
        const verbatim = std.mem.startsWith(u8, path, "\\\\?\\") or std.mem.startsWith(u8, path, "\\??\\");
        return .{ .path = path, .pos = if (verbatim) path.len else rootLength(path) };
    }

    pub fn next(it: *Prefixes) ?[]const u8 {
        while (it.pos < it.path.len) {
            var end = it.pos;
            while (end < it.path.len and !anySep(it.path[end])) end += 1;
            const name = it.path[it.pos..end];
            it.pos = end;
            while (it.pos < it.path.len and anySep(it.path[it.pos])) it.pos += 1;
            if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) {
                const found = it.name_end;
                it.name_end = null;
                if (found) |n| return it.path[0..n];
            } else it.name_end = end;
        }
        return null;
    }
};

/// The first name in `path` that Windows would cut short. In a path it makes
/// absolute (one that starts at a root or a drive, or climbs above where it
/// starts) it drops the dots and spaces that end a name, so "C:\x\name." means
/// "name". A plain relative path keeps them, as does one starting "\\?\".
pub fn trimmedName(path: []const u8) ?[]const u8 {
    if (std.mem.startsWith(u8, path, "\\\\?\\") or std.mem.startsWith(u8, path, "\\??\\")) return null;
    const root = rootLength(path);
    var absolute = root > 0;
    var depth: usize = 0;
    var found: ?[]const u8 = null;
    var it = std.mem.tokenizeAny(u8, path[root..], "/\\");
    while (it.next()) |name| {
        if (std.mem.eql(u8, name, ".")) continue;
        if (std.mem.eql(u8, name, "..")) {
            if (depth == 0) absolute = true else depth -= 1;
            continue;
        }
        depth += 1;
        if (found == null and (name[name.len - 1] == '.' or name[name.len - 1] == ' ')) found = name;
    }
    return if (absolute) found else null;
}

/// The device a path names: a bare device name ("NUL", "con", "COM1"), which is
/// what Windows 11 takes for one, or "/dev/null". Null for any other path.
/// std.Io would make an ordinary file called "NUL" in the current directory.
pub fn deviceName(path: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, path, "/dev/null")) return "\\\\.\\NUL";
    inline for (.{ "NUL", "CON", "CONIN$", "CONOUT$", "AUX", "PRN" }) |name| {
        if (std.ascii.eqlIgnoreCase(path, name)) return "\\\\.\\" ++ name;
    }
    inline for (.{ "COM", "LPT" }) |kind| {
        inline for ("123456789") |digit| {
            const name = kind ++ .{digit};
            if (std.ascii.eqlIgnoreCase(path, name)) return "\\\\.\\" ++ name;
        }
    }
    return null;
}

/// What a device is to a command that examines it.
const device_stat: File.Stat = .{
    .inode = 0,
    .nlink = 1,
    .size = 0,
    .permissions = .default_file,
    .kind = .character_device,
    .atime = null,
    .mtime = .zero,
    .ctime = .zero,
    .block_size = 1,
};

/// The command's name, for the notes below.
pub var program: []const u8 = "util-core";
var explained = false;

/// A line, ahead of the command's own message, saying what Windows' error does
/// not. Once.
fn note(vtable: *const Io.VTable, userdata: ?*anyopaque, comptime fmt: []const u8, args: anytype) void {
    if (explained) return;
    explained = true;
    var buffer: [1024]u8 = undefined;
    const text = std.fmt.bufPrint(&buffer, "{s}: " ++ fmt ++ "\n", .{program} ++ args) catch return;
    File.stderr().writeStreamingAll(.{ .vtable = vtable, .userdata = userdata }, text) catch {};
}

/// In UTF-16 units; leaves room for the "\\??\\" std.Io may add.
const max_link_target = 4000;

pub const Error = error{ FileNotFound, NotDir, AccessDenied, NameTooLong, BadPathName, Canceled, Unexpected };

fn verifyWith(vtable: *const Io.VTable, userdata: ?*anyopaque, dir: Dir, path: []const u8) Error!void {
    // An empty name names nothing. std.Io on Windows takes it for `dir` itself,
    // so that removing "" removed everything in the current directory.
    if (comptime windows) if (path.len == 0) return error.FileNotFound;
    if (comptime windows) if (trimmedName(path)) |name| {
        // "Invalid argument" would not say what is wrong.
        note(vtable, userdata, "refusing '{s}': in a full path Windows drops the dots and spaces ending '{s}' " ++
            "and would use another name; to mean it as written, start the full path with \\\\?\\", .{ path, name });
        return error.BadPathName;
    };
    var it: Prefixes = .init(path);
    while (it.next()) |prefix| {
        const st = vtable.dirStatFile(userdata, dir, prefix, .{}) catch |e| return switch (e) {
            // A name no file can have names nothing.
            error.FileNotFound, error.BadPathName => error.FileNotFound,
            error.NotDir => error.NotDir,
            error.AccessDenied, error.PermissionDenied => error.AccessDenied,
            error.NameTooLong => error.NameTooLong,
            error.Canceled => error.Canceled,
            else => error.Unexpected,
        };
        if (st.kind != .directory) return error.NotDir;
    }
}

/// Fail unless everything before each "." and ".." in `path` (relative to
/// `dir`) is a directory and, on Windows, `path` is not empty and no name in
/// it would be cut short.
pub fn verify(io: Io, dir: Dir, path: []const u8) Error!void {
    return verifyWith(io.vtable, io.userdata, dir, path);
}

var unguarded: *const Io.VTable = undefined;
var guarded: Io.VTable = undefined;
var ready = false;

/// `io` with every path checked first, on Windows; `io` itself elsewhere. The
/// first call, made before there are other threads, builds the table.
pub fn guard(io: Io) Io {
    if (comptime builtin.os.tag != .windows) return io;
    if (!ready) {
        unguarded = io.vtable;
        guarded = io.vtable.*;
        inline for (.{
            "dirCreateDir",          "dirOpenDir",          "dirStatFile",      "dirAccess",
            "dirCreateFile",         "dirCreateFileAtomic", "dirOpenFile",      "dirRealPathFile",
            "dirDeleteFile",         "dirDeleteDir",        "dirReadLink",      "dirSetFileOwner",
            "dirSetFilePermissions", "dirSetTimestamps",    "dirCreateDirPath", "dirCreateDirPathOpen",
            "fileStat",
        }) |name| @field(guarded, name) = @field(Checked, name);
        guarded.dirRename = Checked.dirRename;
        guarded.dirRenamePreserve = Checked.dirRenamePreserve;
        guarded.dirHardLink = Checked.dirHardLink;
        guarded.dirSymLink = Checked.dirSymLink;
        guarded.processSetCurrentPath = Checked.processSetCurrentPath;
        guarded.processSpawn = Checked.processSpawn;
        ready = true;
    }
    // Only the table that was copied can stand in for itself.
    if (io.vtable != unguarded) return io;
    return .{ .userdata = io.userdata, .vtable = &guarded };
}

/// A drive or volume ("\\.\PhysicalDrive1", "\\.\C:") refused to someone
/// without administrator rights.
fn noteVolume(userdata: ?*anyopaque, path: []const u8) void {
    if (!std.mem.startsWith(u8, path, "\\\\.\\") and !std.mem.startsWith(u8, path, "//./")) return;
    if (@import("sys/windows.zig").administrator() != false) return;
    note(unguarded, userdata, "opening '{s}' needs administrator rights; use an elevated prompt, sudo or gsudo", .{path});
}

fn check(userdata: ?*anyopaque, dir: Dir, path: []const u8) Error!void {
    return verifyWith(unguarded, userdata, dir, path);
}

// Where an operation has no error for "not found" or "not a directory", the
// nearest one it has stands in.
const Checked = struct {
    fn dirCreateDir(u: ?*anyopaque, dir: Dir, path: []const u8, permissions: Dir.Permissions) Dir.CreateDirError!void {
        try check(u, dir, path);
        return unguarded.dirCreateDir(u, dir, path, permissions);
    }
    /// An open device has to look as it did by name, or cp takes it for another
    /// file put in its place.
    fn fileStat(u: ?*anyopaque, file: File) File.StatError!File.Stat {
        if (comptime windows) if (@import("sys/windows.zig").isCharacterDevice(file.handle)) return device_stat;
        return unguarded.fileStat(u, file);
    }
    // These make the missing parts themselves: only the empty name is refused.
    fn dirCreateDirPath(u: ?*anyopaque, dir: Dir, path: []const u8, permissions: Dir.Permissions) Dir.CreateDirPathError!Dir.CreatePathStatus {
        if (path.len == 0) return error.FileNotFound;
        return unguarded.dirCreateDirPath(u, dir, path, permissions);
    }
    fn dirCreateDirPathOpen(u: ?*anyopaque, dir: Dir, path: []const u8, permissions: Dir.Permissions, options: Dir.OpenOptions) Dir.CreateDirPathOpenError!Dir {
        if (path.len == 0) return error.FileNotFound;
        return unguarded.dirCreateDirPathOpen(u, dir, path, permissions, options);
    }
    fn dirOpenDir(u: ?*anyopaque, dir: Dir, path: []const u8, options: Dir.OpenOptions) Dir.OpenError!Dir {
        try check(u, dir, path);
        return unguarded.dirOpenDir(u, dir, path, options);
    }
    fn dirStatFile(u: ?*anyopaque, dir: Dir, path: []const u8, options: Dir.StatFileOptions) Dir.StatFileError!File.Stat {
        if (deviceName(path) != null) return device_stat;
        try check(u, dir, path);
        return unguarded.dirStatFile(u, dir, path, options) catch |e| {
            // pagefile.sys and its like cannot be opened to be examined.
            if (e == error.FileBusy and (dir.handle == Dir.cwd().handle or std.fs.path.isAbsolute(path))) {
                if (@import("sys/windows.zig").directoryEntry(path)) |st| return st;
            }
            return e;
        };
    }
    fn dirAccess(u: ?*anyopaque, dir: Dir, path: []const u8, options: Dir.AccessOptions) Dir.AccessError!void {
        if (deviceName(path) != null) return;
        check(u, dir, path) catch |e| return switch (e) {
            error.NotDir => error.FileNotFound,
            else => |other| other,
        };
        return unguarded.dirAccess(u, dir, path, options);
    }
    fn dirCreateFile(u: ?*anyopaque, dir: Dir, path: []const u8, options: Dir.CreateFileOptions) File.OpenError!File {
        try check(u, dir, path);
        return unguarded.dirCreateFile(u, dir, deviceName(path) orelse path, options) catch |e| {
            if (e == error.AccessDenied) noteVolume(u, path);
            return e;
        };
    }
    fn dirCreateFileAtomic(u: ?*anyopaque, dir: Dir, path: []const u8, options: Dir.CreateFileAtomicOptions) Dir.CreateFileAtomicError!File.Atomic {
        try check(u, dir, path);
        return unguarded.dirCreateFileAtomic(u, dir, path, options);
    }
    fn dirOpenFile(u: ?*anyopaque, dir: Dir, path: []const u8, options: Dir.OpenFileOptions) File.OpenError!File {
        try check(u, dir, path);
        return unguarded.dirOpenFile(u, dir, deviceName(path) orelse path, options) catch |e| {
            if (e == error.AccessDenied) noteVolume(u, path);
            return e;
        };
    }
    fn dirRealPathFile(u: ?*anyopaque, dir: Dir, path: []const u8, out: []u8) Dir.RealPathFileError!usize {
        try check(u, dir, path);
        return unguarded.dirRealPathFile(u, dir, path, out);
    }
    // A junction or a link to a directory is a directory to Windows, which
    // will not delete it as a file. To the commands it is a link (that is how
    // it is examined), and removing it leaves what it leads to alone.
    fn dirDeleteFile(u: ?*anyopaque, dir: Dir, path: []const u8) Dir.DeleteFileError!void {
        try check(u, dir, path);
        unguarded.dirDeleteFile(u, dir, path) catch |failed| {
            // "link/" asks for the directory itself.
            if (failed != error.IsDir or isSep(path[path.len - 1])) return failed;
            const st = unguarded.dirStatFile(u, dir, path, .{ .follow_symlinks = false }) catch return failed;
            if (st.kind != .sym_link) return failed;
            unguarded.dirDeleteDir(u, dir, path) catch |e| return switch (e) {
                error.FileNotFound => error.FileNotFound,
                error.AccessDenied => error.AccessDenied,
                error.PermissionDenied => error.PermissionDenied,
                error.FileBusy => error.FileBusy,
                error.Canceled => error.Canceled,
                else => failed,
            };
        };
    }
    // POSIX refuses to remove or rename "x/." and "x/.."; Windows would take
    // the dots away and do it to the directory they stand for.
    fn dirDeleteDir(u: ?*anyopaque, dir: Dir, path: []const u8) Dir.DeleteDirError!void {
        try check(u, dir, path);
        if (endsInDots(path)) return error.FileBusy;
        return unguarded.dirDeleteDir(u, dir, path);
    }
    fn dirReadLink(u: ?*anyopaque, dir: Dir, path: []const u8, buffer: []u8) Dir.ReadLinkError!usize {
        try check(u, dir, path);
        return unguarded.dirReadLink(u, dir, path, buffer);
    }
    fn dirSetFileOwner(u: ?*anyopaque, dir: Dir, path: []const u8, uid: ?File.Uid, gid: ?File.Gid, options: Dir.SetFileOwnerOptions) Dir.SetFileOwnerError!void {
        check(u, dir, path) catch |e| return switch (e) {
            error.NotDir => error.FileNotFound,
            else => |other| other,
        };
        return unguarded.dirSetFileOwner(u, dir, path, uid, gid, options);
    }
    fn dirSetFilePermissions(u: ?*anyopaque, dir: Dir, path: []const u8, permissions: File.Permissions, options: Dir.SetFilePermissionsOptions) Dir.SetFilePermissionsError!void {
        check(u, dir, path) catch |e| return switch (e) {
            error.NotDir => error.FileNotFound,
            else => |other| other,
        };
        return unguarded.dirSetFilePermissions(u, dir, path, permissions, options);
    }
    fn dirSetTimestamps(u: ?*anyopaque, dir: Dir, path: []const u8, options: Dir.SetTimestampsOptions) Dir.SetTimestampsError!void {
        check(u, dir, path) catch |e| return switch (e) {
            error.NotDir, error.FileNotFound => error.BadPathName,
            else => |other| other,
        };
        return unguarded.dirSetTimestamps(u, dir, path, options);
    }
    fn dirRename(u: ?*anyopaque, old_dir: Dir, old: []const u8, new_dir: Dir, new: []const u8) Dir.RenameError!void {
        try check(u, old_dir, old);
        try check(u, new_dir, new);
        if (endsInDots(old) or endsInDots(new)) return error.FileBusy;
        return unguarded.dirRename(u, old_dir, old, new_dir, new);
    }
    fn dirRenamePreserve(u: ?*anyopaque, old_dir: Dir, old: []const u8, new_dir: Dir, new: []const u8) Dir.RenamePreserveError!void {
        try check(u, old_dir, old);
        try check(u, new_dir, new);
        if (endsInDots(old) or endsInDots(new)) return error.FileBusy;
        return unguarded.dirRenamePreserve(u, old_dir, old, new_dir, new);
    }
    fn dirHardLink(u: ?*anyopaque, old_dir: Dir, old: []const u8, new_dir: Dir, new: []const u8, options: Dir.HardLinkOptions) Dir.HardLinkError!void {
        try check(u, old_dir, old);
        try check(u, new_dir, new);
        return unguarded.dirHardLink(u, old_dir, old, new_dir, new, options);
    }
    // The target is only text to be stored.
    fn dirSymLink(u: ?*anyopaque, dir: Dir, target: []const u8, path: []const u8, flags: Dir.SymLinkFlags) Dir.SymLinkError!void {
        try check(u, dir, path);
        if (target.len == 0) return error.FileNotFound;
        // std.Io writes the target twice into a 16 KiB buffer without looking
        // at its length: a longer one crashed.
        if ((std.unicode.calcWtf16LeLen(target) catch 0) > max_link_target) return error.NameTooLong;
        if (comptime windows) @import("sys/windows.zig").useSymlinkPrivilege();
        const nothing_there = if (unguarded.dirStatFile(u, dir, path, .{ .follow_symlinks = false })) |_| false else |e| e == error.FileNotFound;
        return unguarded.dirSymLink(u, dir, target, path, flags) catch |e| {
            // std.Io makes an empty file or directory first, and leaves it
            // behind when it cannot make a link of it.
            if (nothing_there) removeEmpty(u, dir, path);
            // std.Io reports PRIVILEGE_NOT_HELD, and only that, this way.
            if (e == error.PermissionDenied)
                note(unguarded, u, "Windows creates symbolic links only with administrator rights, or with Developer Mode on", .{});
            return e;
        };
    }
    /// Remove an empty file or directory; leave anything else.
    fn removeEmpty(u: ?*anyopaque, dir: Dir, path: []const u8) void {
        const st = unguarded.dirStatFile(u, dir, path, .{ .follow_symlinks = false }) catch return;
        switch (st.kind) {
            .directory => unguarded.dirDeleteDir(u, dir, path) catch {},
            .file => if (st.size == 0) unguarded.dirDeleteFile(u, dir, path) catch {},
            else => {},
        }
    }
    fn processSpawn(u: ?*anyopaque, options: std.process.SpawnOptions) std.process.SpawnError!std.process.Child {
        return unguarded.processSpawn(u, options) catch |e| {
            // std.Io has no name for ERROR_ELEVATION_REQUIRED (740).
            if (e == error.Unexpected and @backingInt(std.os.windows.GetLastError()) == 740) {
                note(unguarded, u, "'{s}' asks for administrator rights; start the command from an elevated prompt, or with sudo or gsudo", .{options.argv[0]});
                return error.AccessDenied;
            }
            return e;
        };
    }
    fn processSetCurrentPath(u: ?*anyopaque, path: []const u8) std.process.SetCurrentPathError!void {
        try check(u, Dir.cwd(), path);
        return unguarded.processSetCurrentPath(u, path);
    }
};

fn expectPrefixes(path: []const u8, want: []const []const u8) !void {
    var it: Prefixes = .init(path);
    for (want) |w| try std.testing.expectEqualStrings(w, it.next() orelse return error.TooFewPrefixes);
    try std.testing.expectEqual(@as(?[]const u8, null), it.next());
}

test "the names that have to be directories" {
    try expectPrefixes("", &.{});
    try expectPrefixes("a/b", &.{});
    try expectPrefixes(".", &.{});
    try expectPrefixes("..", &.{});
    try expectPrefixes("../../x", &.{});
    try expectPrefixes("./a", &.{});
    try expectPrefixes("a/..", &.{"a"});
    try expectPrefixes("a\\nosuch\\..", &.{"a\\nosuch"});
    try expectPrefixes("a//..//b/.", &.{ "a", "a//..//b" });
    try expectPrefixes("a/./..", &.{"a"});
    try expectPrefixes("../a/../..", &.{"../a"});
    try expectPrefixes("a/...", &.{});
    try expectPrefixes("a/..b/c.", &.{});
    // Roots are not looked up.
    try expectPrefixes("\\..", &.{});
    try expectPrefixes("C:..", &.{});
    try expectPrefixes("C:\\..\\x", &.{});
    try expectPrefixes("C:x\\..", &.{"C:x"});
    try expectPrefixes("C:\\a\\..", &.{"C:\\a"});
    try expectPrefixes("\\\\server\\share\\..", &.{});
    try expectPrefixes("\\\\server\\share\\a\\..", &.{"\\\\server\\share\\a"});
    try expectPrefixes("\\\\.\\C:\\a\\..", &.{"\\\\.\\C:\\a"});
    // Taken as written by Windows itself.
    try expectPrefixes("\\\\?\\C:\\a\\..", &.{});
}

test "verify" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.createDir(io, "d", .default_dir);
    try tmp.dir.writeFile(io, .{ .sub_path = "d/f", .data = "x" });
    try verify(io, tmp.dir, "d/../d/./f");
    try verify(io, tmp.dir, "nosuch");
    try std.testing.expectError(error.FileNotFound, verify(io, tmp.dir, "d/nosuch/.."));
    try std.testing.expectError(error.FileNotFound, verify(io, tmp.dir, "nosuch/../d/f"));
    try std.testing.expectError(error.NotDir, verify(io, tmp.dir, "d/f/.."));
    try std.testing.expectError(error.NotDir, verify(io, tmp.dir, "d/f/."));
}

test "names Windows would cut short" {
    const t = std.testing;
    for ([_][]const u8{
        "C:\\x\\name.",     "C:\\x\\name ", "C:/x/dir./f", "\\x\\n...",        "/tmp/a ", "C:name.", "\\\\server\\share\\n.",
        "\\\\.\\C:\\x\\n.", "C:\\x\\.. ",   "..\\name.",   "a\\..\\..\\name.",
    }) |path| try t.expect(trimmedName(path) != null);
    for ([_][]const u8{
        "",     ".",                 "..",                  "name.", "name ", "dir\\...", "a/../name.", "..\\name", "C:\\x\\name", "C:\\x\\.\\..\\.hidden",
        "C:\\", "\\\\server\\share", "\\\\?\\C:\\x\\name.",
    }) |path| try t.expectEqual(@as(?[]const u8, null), trimmedName(path));
}

test "device names" {
    try std.testing.expectEqualStrings("\\\\.\\NUL", deviceName("nul").?);
    try std.testing.expectEqualStrings("\\\\.\\NUL", deviceName("/dev/null").?);
    try std.testing.expectEqualStrings("\\\\.\\COM1", deviceName("com1").?);
    for ([_][]const u8{ "", "NULL", "nul.txt", "dir/NUL", "dir\\NUL", "COM0", "/dev/zero" }) |path|
        try std.testing.expectEqual(@as(?[]const u8, null), deviceName(path));
}
