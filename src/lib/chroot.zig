// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! chroot library: the decision logic of running a command with a different
//! root directory.
//! Reference: GNU coreutils manual "chroot invocation" (9.7).
//!
//! chroot(2), chdir and replacing the process are process-wide actions
//! (decision 0004) and stay in the wrapper (`src/commands/chroot.zig`); this
//! module validates the request, works out the ids of --userspec and --groups
//! and builds the command line.

const std = @import("std");
const userdb = @import("../userdb.zig");

/// The password and group files, as read from one root directory.
pub const Database = userdb.Db;

pub const Options = struct {
    /// NEWROOT operand.
    newroot: []const u8,
    skip_chdir: bool = false,
    userspec: ?[]const u8 = null,
    groups: ?[]const u8 = null,
};

pub const Problem = enum {
    /// --skip-chdir with a NEWROOT other than "/".
    skip_chdir_needs_root,
};

pub fn check(opts: Options) ?Problem {
    if (opts.skip_chdir and !std.mem.eql(u8, opts.newroot, "/")) return .skip_chdir_needs_root;
    return null;
}

/// --userspec or --groups given.
pub fn unsupported(opts: Options) bool {
    return opts.userspec != null or opts.groups != null;
}

/// The ids to take on, each only if it is to change.
pub const Credentials = struct {
    uid: ?u32 = null,
    gid: ?u32 = null,
    /// Supplementary groups; null: leave them (the caller still clears them
    /// when `uid` is set, as GNU does).
    groups: ?[]const u32 = null,
    /// The user and group were separated by '.', which GNU warns about.
    dot_separator: bool = false,
};

/// What is wrong with --userspec or --groups.
pub const Refusal = union(enum) {
    invalid_user,
    invalid_group,
    no_group_for_uid: u32,
    invalid_supplementary: []const u8,
    invalid_group_list,
};

pub const Resolution = union(enum) { ok: Credentials, refused: Refusal };

/// Resolve `opts.userspec` and `opts.groups`. Names are looked up in `inside`
/// (the files of the new root) and, failing that, in `outside` (those read
/// before changing root), as GNU does. The result borrows from `arena`.
pub fn resolve(arena: std.mem.Allocator, opts: Options, outside: *const Database, inside: *const Database) error{OutOfMemory}!Resolution {
    var creds: Credentials = .{};
    if (opts.userspec) |spec| {
        const before = parseSpec(spec, outside);
        const after = parseSpec(spec, inside);
        const found = if (after.refusal == null) after else before;
        if (found.refusal) |r| return .{ .refused = r };
        creds.uid = found.uid;
        creds.gid = found.gid;
        creds.dot_separator = found.dot;
    }

    var login: ?[]const u8 = null;
    if (creds.uid) |uid| if (creds.gid == null or opts.groups == null) {
        if (inside.userByUid(uid)) |u| {
            if (creds.gid == null) creds.gid = u.gid;
            login = u.name;
        } else if (creds.gid == null) return .{ .refused = .{ .no_group_for_uid = uid } };
    };

    if (opts.groups) |list| {
        var gids: std.ArrayList(u32) = .empty;
        var items = std.mem.splitScalar(u8, list, ',');
        while (items.next()) |item| {
            if (item.len == 0) continue;
            const gid = groupId(item, inside) orelse groupId(item, outside) orelse
                return .{ .refused = .{ .invalid_supplementary = item } };
            try gids.append(arena, gid);
        }
        if (gids.items.len == 0 and list.len > 0) return .{ .refused = .invalid_group_list };
        creds.groups = gids.items;
    } else if (creds.gid != null) if (login) |name| {
        creds.groups = inside.groupsOf(arena, name, creds.gid.?) catch return error.OutOfMemory;
    };
    return .{ .ok = creds };
}

const Spec = struct { uid: ?u32 = null, gid: ?u32 = null, dot: bool = false, refusal: ?Refusal = null };

/// USER, USER:, USER:GROUP or :GROUP; '.' stands in for ':' when the whole
/// thing is not a user. A name is tried before a number; "+N" is a number.
fn parseSpec(spec: []const u8, db: *const Database) Spec {
    if (std.mem.indexOfScalar(u8, spec, ':')) |i| return parsePair(spec[0..i], spec[i + 1 ..], db);
    const whole = parsePair(spec, null, db);
    if (whole.refusal != null) if (std.mem.indexOfScalar(u8, spec, '.')) |i| {
        var split = parsePair(spec[0..i], spec[i + 1 ..], db);
        split.dot = true;
        if (split.refusal == null) return split;
    };
    return whole;
}

fn parsePair(user: []const u8, group: ?[]const u8, db: *const Database) Spec {
    var out: Spec = .{};
    if (user.len > 0) {
        const named = if (user[0] != '+') db.userByName(user) else null;
        if (named) |u| {
            out.uid = u.uid;
            // "name:" means the user's login group.
            if (group != null and group.?.len == 0) out.gid = u.gid;
        } else out.uid = number(user) orelse return .{ .refusal = .invalid_user };
    }
    if (group) |g| if (g.len > 0) {
        out.gid = groupId(g, db) orelse return .{ .refusal = .invalid_group };
    };
    return out;
}

fn groupId(text: []const u8, db: *const Database) ?u32 {
    if (text[0] != '+') if (db.groupByName(text)) |g| return g.gid;
    return number(text);
}

/// An id written in decimal; the all-ones value means "unchanged" and is not one.
fn number(text: []const u8) ?u32 {
    const digits = if (text.len > 0 and text[0] == '+') text[1..] else text;
    if (digits.len == 0) return null;
    for (digits) |c| if (!std.ascii.isDigit(c)) return null;
    const v = std.fmt.parseInt(u32, digits, 10) catch return null;
    return if (v == std.math.maxInt(u32)) null else v;
}

/// The command to run: `command` (the operands after NEWROOT), or an
/// interactive shell (`shell`, else /bin/sh, with -i) when there is none.
/// The result is owned by `arena`.
pub fn commandLine(arena: std.mem.Allocator, command: []const []const u8, shell: ?[]const u8) error{OutOfMemory}![]const []const u8 {
    var argv: std.ArrayList([]const u8) = .empty;
    if (command.len > 0) {
        try argv.appendSlice(arena, command);
    } else {
        try argv.append(arena, if (shell != null and shell.?.len > 0) shell.? else "/bin/sh");
        try argv.append(arena, "-i");
    }
    return argv.items;
}

test "commandLine" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = try commandLine(arena.allocator(), &.{}, null);
    try std.testing.expectEqualStrings("/bin/sh", a[0]);
    try std.testing.expectEqualStrings("-i", a[1]);
    const b = try commandLine(arena.allocator(), &.{ "ls", "-l" }, "/bin/zsh");
    try std.testing.expectEqual(@as(usize, 2), b.len);
    try std.testing.expect(check(.{ .newroot = "/x", .skip_chdir = true }) != null);
}
