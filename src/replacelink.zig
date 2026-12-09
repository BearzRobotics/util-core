// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Putting a link where a file already is, as ln -f and forced copies do.
//!
//! Written from link(2), symlink(2) and rename(2), and from the system calls
//! an earlier build was seen to make.

const std = @import("std");
const Io = std.Io;
const winpath = @import("winpath.zig");
const sys = @import("sys.zig");
const E = sys.E;

pub const Kind = union(enum) {
    /// A hard link to `source`; `follow` links to the target of a symlink.
    /// `source_dir`, when set, is the open directory `source` is a name in.
    hard: struct { follow: bool, source_dir: ?sys.Handle = null },

    /// A symbolic link whose text is `source`.
    symbolic,
};

const prefix = "Cu";
const random_len = 6;
/// Names tried before giving up on finding a free one.
const attempts = 101;

/// Make `dest` a link to `source`, replacing what is there (not a directory).
/// `dest` is resolved from the open directory `dest_dir` (`sys.cwdFd()` for a
/// path). Null on success, else the error, with `dest` unchanged.
pub fn replace(io: Io, source: []const u8, dest_dir: sys.Handle, dest: []const u8, kind: Kind) ?E {
    // Removing `dest` first would lose it if the link then failed. Instead
    // the link is made next to it and renamed over it, which is atomic.
    const dir_len = if (winpath.lastSep(dest)) |i| i + 1 else if (winpath.hasDrive(dest)) @as(usize, 2) else 0;
    var buf: [4096 + prefix.len + random_len]u8 = undefined;
    if (dir_len > buf.len - prefix.len - random_len) return .NAMETOOLONG;
    @memcpy(buf[0..dir_len], dest[0..dir_len]);
    @memcpy(buf[dir_len..][0..prefix.len], prefix);
    const temp = buf[0 .. dir_len + prefix.len + random_len];

    var tried: usize = 0;
    while (true) {
        randomName(io, temp[temp.len - random_len ..]);
        const failed = switch (kind) {
            .symbolic => sys.symlinkAt(source, dest_dir, temp),
            .hard => |h| sys.linkAt(h.source_dir orelse sys.cwdFd(), source, dest_dir, temp, h.follow),
        } orelse break;
        tried += 1;
        if (failed != .EXIST or tried == attempts) return failed;
    }

    const failed = sys.renameAt(dest_dir, temp, dest_dir, dest, 0);
    // Renaming a hard link onto another name of the same file succeeds and
    // does nothing, so the temporary name may still be there.
    if (failed != null or kind == .hard) _ = sys.unlinkAt(dest_dir, temp, false);
    return failed;
}

fn randomName(io: Io, name: []u8) void {
    const alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    var bytes: [random_len]u8 = undefined;
    io.random(&bytes);
    // A slight bias between characters does no harm: a clash is retried.
    for (name, bytes[0..name.len]) |*c, b| c.* = alphabet[b % alphabet.len];
}
