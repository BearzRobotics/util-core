// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The command-line and environment settings of backups, for cp, mv, ln and
//! install.
//!
//! Written from the GNU coreutils manual ("Backup options"), the observed
//! behaviour of the previously built programs and the callers in this tree.

const std = @import("std");
const cli = @import("cli.zig");
const argmatch = @import("argmatch.zig");
const backup = @import("backup.zig");

// The values are the positions in `backup.Type`.
pub const version_table = [_]argmatch.Entry{
    .{ .name = "none", .value = 0 },     .{ .name = "off", .value = 0 },
    .{ .name = "simple", .value = 1 },   .{ .name = "never", .value = 1 },
    .{ .name = "existing", .value = 2 }, .{ .name = "nil", .value = 2 },
    .{ .name = "numbered", .value = 3 }, .{ .name = "t", .value = 3 },
};

/// The simple backup suffix: S, else $SIMPLE_BACKUP_SUFFIX, else "~". A
/// suffix that is empty or contains a '/' is replaced by "~".
pub fn simpleSuffix(ctx: cli.Context, s_in: ?[]const u8) []const u8 {
    const suffix = s_in orelse cli.getenv(ctx, "SIMPLE_BACKUP_SUFFIX") orelse "~";
    // An empty one would back a file up onto itself.
    if (suffix.len == 0 or std.mem.findScalar(u8, suffix, '/') != null) return "~";
    return suffix;
}

/// xget_version: null (after printing the diagnostic) for a bad name.
pub fn parseVersion(ctx: cli.Context, context: []const u8, arg: ?[]const u8) ?backup.Type {
    var word = arg orelse "";
    var source = context;
    if (word.len == 0) {
        word = cli.getenv(ctx, "VERSION_CONTROL") orelse "";
        source = "$VERSION_CONTROL";
    }
    if (word.len == 0) return .numbered_existing;
    const result = argmatch.match(word, &version_table);
    switch (result) {
        .ok => |value| return @fromBackingInt(@intCast(value)),
        else => {
            argmatch.die(ctx, word, source, &version_table, result);
            return null;
        },
    }
}
