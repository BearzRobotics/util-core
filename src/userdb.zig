// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Look-ups in /etc/passwd and /etc/group, and for what they do not hold in
//! the name service cache daemon, if one is running (`nscd.zig`,
//! docs/decisions/0010-accounts-from-nscd.md). No NSS module is loaded.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const common = @import("lib/common.zig");
const nscd = @import("nscd.zig");

/// Redox keeps `name;uid;gid;gecos;home;shell` in /etc/passwd (no password field)
/// and `name;x;gid;members` in /etc/group. Recognised by name so that a Zig
/// without a `.redox` tag still builds this.
const is_redox = std.mem.eql(u8, @tagName(@import("builtin").os.tag), "redox");
const sep: u8 = if (is_redox) ';' else ':';

pub const User = struct { name: []const u8, uid: u32, gid: u32 };
pub const Group = struct { name: []const u8, gid: u32, members: []const u8 };

/// Whole contents of a small text file, or null. Caller frees.
fn slurp(gpa: std.mem.Allocator, io: Io, path: []const u8) ?[]u8 {
    const f = Io.Dir.cwd().openFile(io, path, .{}) catch return null;
    defer f.close(io);
    var list: std.ArrayList(u8) = .empty;
    while (true) {
        list.ensureUnusedCapacity(gpa, 8192) catch return null;
        const n = common.readChunk(io, f, list.unusedCapacitySlice()) catch return null;
        if (n == 0) break;
        list.items.len += n;
    }
    return list.toOwnedSlice(gpa) catch null;
}

/// The databases, loaded once per process. Entries are valid until `deinit`.
/// Not for use by two threads.
pub const Db = struct {
    gpa: std.mem.Allocator,
    passwd: []u8 = &.{},
    group: []u8 = &.{},
    /// What the cache daemon has answered. Null: the files alone.
    remote: ?*Remote = null,

    pub fn load(gpa: std.mem.Allocator, io: Io) Db {
        return .{
            .gpa = gpa,
            .passwd = slurp(gpa, io, "/etc/passwd") orelse &.{},
            .group = slurp(gpa, io, "/etc/group") orelse &.{},
            .remote = Remote.create(gpa, nscd.default_socket) catch null,
        };
    }

    pub fn deinit(d: *Db) void {
        if (d.remote) |remote| remote.destroy(d.gpa);
        d.gpa.free(d.passwd);
        d.gpa.free(d.group);
    }

    fn parseUser(line: []const u8) ?User {
        var it = std.mem.splitScalar(u8, line, sep);
        const name = it.next() orelse return null;
        if (!is_redox) _ = it.next() orelse return null; // password
        const uid = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null;
        const gid = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null;
        return .{ .name = name, .uid = uid, .gid = gid };
    }

    fn parseGroup(line: []const u8) ?Group {
        var it = std.mem.splitScalar(u8, line, sep);
        const name = it.next() orelse return null;
        _ = it.next() orelse return null;
        const gid = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null;
        return .{ .name = name, .gid = gid, .members = it.next() orelse "" };
    }

    pub fn userByUid(d: *const Db, uid: u32) ?User {
        var lines = std.mem.splitScalar(u8, d.passwd, '\n');
        while (lines.next()) |l| if (parseUser(l)) |u| if (u.uid == uid) return u;
        const remote = d.remote orelse return null;
        var buf: [10]u8 = undefined;
        return remote.user(.user_by_id, std.fmt.bufPrint(&buf, "{d}", .{uid}) catch unreachable);
    }

    pub fn userByName(d: *const Db, name: []const u8) ?User {
        var lines = std.mem.splitScalar(u8, d.passwd, '\n');
        while (lines.next()) |l| if (parseUser(l)) |u| if (std.mem.eql(u8, u.name, name)) return u;
        const remote = d.remote orelse return null;
        return remote.user(.user_by_name, name);
    }

    pub fn groupByGid(d: *const Db, gid: u32) ?Group {
        var lines = std.mem.splitScalar(u8, d.group, '\n');
        while (lines.next()) |l| if (parseGroup(l)) |g| if (g.gid == gid) return g;
        const remote = d.remote orelse return null;
        var buf: [10]u8 = undefined;
        return remote.group(.group_by_id, std.fmt.bufPrint(&buf, "{d}", .{gid}) catch unreachable);
    }

    pub fn groupByName(d: *const Db, name: []const u8) ?Group {
        var lines = std.mem.splitScalar(u8, d.group, '\n');
        while (lines.next()) |l| if (parseGroup(l)) |g| if (std.mem.eql(u8, g.name, name)) return g;
        const remote = d.remote orelse return null;
        return remote.group(.group_by_name, name);
    }

    /// Group ids `user` belongs to: `primary` first, then every group whose
    /// member list names the user, in file order (what getgrouplist returns),
    /// then those only the cache daemon knows.
    pub fn groupsOf(d: *const Db, gpa: std.mem.Allocator, user: []const u8, primary: u32) ![]u32 {
        var out: std.ArrayList(u32) = .empty;
        errdefer out.deinit(gpa);
        try out.append(gpa, primary);
        var lines = std.mem.splitScalar(u8, d.group, '\n');
        while (lines.next()) |l| {
            const g = parseGroup(l) orelse continue;
            var members = std.mem.splitScalar(u8, g.members, ',');
            while (members.next()) |m| {
                if (std.mem.eql(u8, m, user)) {
                    if (std.mem.indexOfScalar(u32, out.items, g.gid) == null) try out.append(gpa, g.gid);
                    break;
                }
            }
        }
        if (d.remote) |remote| {
            var arena: std.heap.ArenaAllocator = .init(gpa);
            defer arena.deinit();
            if (try nscd.groupsOf(arena.allocator(), remote.socket, user)) |ids| {
                // a set: the daemon may list very many
                var seen: std.AutoHashMapUnmanaged(u32, void) = .empty;
                for (out.items) |id| try seen.put(arena.allocator(), id, {});
                for (ids) |id| {
                    if (!(try seen.getOrPut(arena.allocator(), id)).found_existing) try out.append(gpa, id);
                }
            }
        }
        return out.toOwnedSlice(gpa);
    }
};

/// Answers of the cache daemon, kept so that entries stay valid as long as
/// the Db and each key is asked once (`ls -l` names the same owner over and
/// over).
const Remote = struct {
    arena: std.heap.ArenaAllocator,
    socket: []const u8,
    users: std.StringHashMapUnmanaged(?User) = .empty,
    groups: std.StringHashMapUnmanaged(?Group) = .empty,

    fn create(gpa: Allocator, socket: []const u8) Allocator.Error!*Remote {
        const remote = try gpa.create(Remote);
        remote.* = .{ .arena = .init(gpa), .socket = socket };
        return remote;
    }

    fn destroy(remote: *Remote, gpa: Allocator) void {
        remote.arena.deinit();
        gpa.destroy(remote);
    }

    // A lookup has no error to give: out of memory reads as unknown, and the
    // caller then shows the number.

    fn user(remote: *Remote, request: nscd.Request, key: []const u8) ?User {
        return remote.cached(User, &remote.users, request, key, nscd.user);
    }

    fn group(remote: *Remote, request: nscd.Request, key: []const u8) ?Group {
        return remote.cached(Group, &remote.groups, request, key, nscd.group);
    }

    fn cached(
        remote: *Remote,
        comptime Entry: type,
        map: *std.StringHashMapUnmanaged(?Entry),
        request: nscd.Request,
        key: []const u8,
        comptime ask: anytype,
    ) ?Entry {
        // The request number keeps a name apart from an id spelled the same.
        // A key too long for the buffer is too long for the daemon.
        var buf: [1100]u8 = undefined;
        const id = std.fmt.bufPrint(&buf, "{d}:{s}", .{ @backingInt(request), key }) catch return null;
        if (map.get(id)) |answer| return answer;
        const arena = remote.arena.allocator();
        const found = ask(arena, remote.socket, request, key) catch return null;
        const answer: ?Entry = if (found) |f| convert(Entry, f) else null;
        const kept = arena.dupe(u8, id) catch return answer;
        map.put(arena, kept, answer) catch {};
        return answer;
    }

    /// The daemon's records have the fields of ours.
    fn convert(comptime Entry: type, from: anytype) Entry {
        var to: Entry = undefined;
        inline for (@typeInfo(Entry).@"struct".field_names) |name| @field(to, name) = @field(from, name);
        return to;
    }
};
