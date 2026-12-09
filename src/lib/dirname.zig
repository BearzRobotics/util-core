// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! dirname: strip the last path component (library form, decision 0004).
//! The separators are basename's (see basename.zig).

const std = @import("std");
const winpath = @import("../winpath.zig");
const Io = std.Io;
const common = @import("common.zig");

pub const Env = common.Env;

pub const Options = struct {
    /// Byte that ends each output line (NUL with -z).
    terminator: u8 = '\n',
};

/// Writes the directory part of each of `names`, each followed by the
/// terminator.
pub fn run(env: Env, opts: Options, names: []const []const u8, out: *Io.Writer) Io.Writer.Error!void {
    _ = env;
    for (names) |n| {
        try out.writeAll(dirName(n));
        try out.writeByte(opts.terminator);
    }
}

/// POSIX dirname. The result borrows from `path` (or is a static literal).
pub fn dirName(path: []const u8) []const u8 {
    if (path.len == 0) return ".";
    var end = winpath.trimKeepingRoot(path).len; // trailing slashes
    if (end == 1 and path[0] == '/') return "/";
    // A root, a drive or a share is its own directory.
    if (@import("builtin").os.tag == .windows and end <= winpath.rootEnd(path)) return path[0..end];
    // Drop the last component.
    while (end > 0 and !winpath.isSep(path[end - 1])) end -= 1;
    if (end == 0) return if (winpath.hasDrive(path)) path[0..2] else ".";
    // Drop the slashes that separated it from the parent.
    while (end > @max(1, winpath.driveFloor(path)) and winpath.isSep(path[end - 1])) end -= 1;
    return path[0..end];
}

test "dirName" {
    const t = std.testing;
    try t.expectEqualStrings("/usr/bin", dirName("/usr/bin/echo"));
    try t.expectEqualStrings("/usr", dirName("/usr/bin/"));
    try t.expectEqualStrings(".", dirName("echo"));
    try t.expectEqualStrings(".", dirName(""));
    try t.expectEqualStrings("/", dirName("/"));
    try t.expectEqualStrings("/", dirName("///"));
    try t.expectEqualStrings("/", dirName("/a"));
    try t.expectEqualStrings("a", dirName("a//b"));
    try t.expectEqualStrings("a", dirName("a/b/"));
    try t.expectEqualStrings(".", dirName("a/"));
    try t.expectEqualStrings("..", dirName("../x"));
}
