// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The operand handling of `cp`: where each source goes, and the directories
//! `--parents` makes on the way. The copying is `copy.zig`'s.
//!
//! Written from the GNU coreutils manual ("cp invocation"), POSIX, the Linux
//! manual pages and the observed behaviour of the previously built program.

const std = @import("std");
const winpath = @import("../winpath.zig");
const common = @import("common.zig");
const copy = @import("../copy.zig");
const backup = @import("../backup.zig");
const quote = @import("../quote.zig");
const sys = @import("../sys.zig");
const posixacl = @import("../posixacl.zig");
const dirat = @import("../dirat.zig");

const Allocator = std.mem.Allocator;

pub const Env = common.Env;

pub const Options = copy.Opts;

pub const Event = copy.Event;

pub const Observer = copy.Observer;

pub const Prompt = copy.Prompt;

pub const Confirm = copy.Confirm;

pub const Sink = copy.Sink;

pub const Destination = union(enum) {
    /// Copy every source into this directory.
    directory: []const u8,

    /// `sources` is [source, dest]: copy source onto dest. `new_dst` says the
    /// destination does not exist yet.
    file: struct { new_dst: bool },
};

pub const Params = struct {
    destination: Destination,

    /// --parents: re-create the source's directory path under the target.
    parents: bool = false,

    /// --strip-trailing-slashes.
    strip_trailing_slashes: bool = false,
};

/// Copy `sources` as `params` says. Returns false when any copy failed.
pub fn run(env: Env, x: Options, sources: []const []const u8, params: Params, sink: Sink) error{OutOfMemory}!bool {
    var arena: std.heap.ArenaAllocator = .init(env.gpa);
    defer arena.deinit();

    var options = x;
    // One source named twice, or two sources of one name, are noticed.
    options.track_dest = true;
    options.track_src = true;

    switch (params.destination) {
        .directory => |target| {
            var copier: copy.Copier = .init(env, sink, options);
            defer copier.deinit();
            var ok = true;
            for (sources) |given| {
                const source = if (params.strip_trailing_slashes) winpath.trimKeepingRoot(given) else given;
                const done = if (params.parents)
                    try withParents(&copier, arena.allocator(), source, target)
                else
                    try intoDirectory(&copier, arena.allocator(), source, target);
                if (!done) ok = false;
            }
            return ok;
        },
        .file => |file| {
            const source = if (params.strip_trailing_slashes) winpath.trimKeepingRoot(sources[0]) else sources[0];
            var dest = sources[1];
            // `cp --force --backup FILE FILE` is the way to keep a backup of
            // FILE: copy it to the backup name instead.
            if (!file.new_dst and options.unlink_dest_after_failed_open and options.backup_type != .none and std.mem.eql(u8, source, dest)) {
                var err: sys.E = .SUCCESS;
                if (sys.fileStatAt(sys.cwdFd(), dest, true, &err)) |st| {
                    if (st.isReg()) {
                        dest = try backup.backupName(env, options.backup_suffix, arena.allocator(), sys.cwdFd(), dest, options.backup_type);
                        options.backup_type = .none;
                    }
                }
            }
            var copier: copy.Copier = .init(env, sink, options);
            defer copier.deinit();
            var into_self = false;
            var renamed: ?bool = null;
            return copier.copy(source, dest, if (file.new_dst) -1 else 0, &into_self, &renamed);
        },
    }
}

fn intoDirectory(c: *copy.Copier, arena: Allocator, source: []const u8, target: []const u8) error{OutOfMemory}!bool {
    const trimmed = winpath.trimKeepingRoot(source);
    var base = trimmed[if (winpath.lastSep(trimmed)) |s| s + 1 else if (winpath.hasDrive(trimmed)) @as(usize, 2) else 0..];
    // The contents of ".." go into the target itself, not above it.
    if (std.mem.eql(u8, base, "..")) base = "";
    var into_self = false;
    var renamed: ?bool = null;
    return c.copy(source, try copy.joinName(arena, target, base), 0, &into_self, &renamed);
}

/// A directory of a source's path and its counterpart under the target.
const Step = struct {
    src_name: []const u8,
    dst_name: []const u8,
    /// The source directory; null when nothing of it is wanted.
    src: ?sys.FileStat,
    /// The destination directory as first seen.
    dst: sys.FileStat,
    created: bool,
    /// It was given u+rwx so that it can be filled.
    widened: bool,
};

fn withParents(c: *copy.Copier, arena: Allocator, source: []const u8, target: []const u8) error{OutOfMemory}!bool {
    const path = winpath.trimKeepingRoot(source);
    const dst_name = try copy.joinName(arena, target, path);

    const name_start: usize = if (winpath.lastSep(path)) |s| s + 1 else 0;
    var dir_end = name_start;
    while (dir_end > 0 and winpath.isSep(path[dir_end - 1])) dir_end -= 1;
    const name = path[name_start..];
    const parent_name = try copy.joinName(arena, target, path[0..dir_end]);

    var steps: std.ArrayList(Step) = .empty;
    var err: sys.E = .SUCCESS;
    var parent: dirat.Level = undefined;
    // `name` has no leading separator, so it cannot lead out of the target.
    // A path of separators only has none: the target receives the copy.
    const entry: copy.Entry = .{ .dir = &parent, .name = if (name.len == 0 and path.len != 0) "." else name };

    var expected_new = false;
    if (sys.fileStatAt(sys.cwdFd(), parent_name, true, &err)) |st| {
        // The whole directory is there already, and is left as it is.
        if (!st.isDir()) return notDirectory(c, parent_name);
        if (dirat.enter(&parent, null, parent_name, .{ .follow = true, .path_only = true })) |e| {
            return report(c, "cannot stat", parent_name, e);
        }
    } else {
        const top = try copy.joinName(arena, target, "");
        if (dirat.enter(&parent, null, top, .{ .follow = true, .path_only = true })) |e| {
            return report(c, "cannot stat", top, e);
        }
        expected_new = walk(c, arena, path[0..dir_end], target, &parent, &steps) catch |e| {
            _ = dirat.leave(&parent);
            return switch (e) {
                error.Reported => false,
                error.OutOfMemory => error.OutOfMemory,
            };
        };
    }
    defer _ = dirat.leave(&parent);

    var into_self = false;
    var renamed: ?bool = null;
    // In a directory just made nothing is there to look at; a "." or ".."
    // that is there after all makes the creation fail.
    var ok = c.copyAt(source, entry, dst_name, if (expected_new) 1 else 0, &into_self, &renamed);

    // Even after a failed copy: the directories are there.
    var i = steps.items.len;
    while (i > 0) {
        i -= 1;
        if (!restore(c, steps.items[i])) {
            ok = false;
            break;
        }
    }
    return ok;
}

/// Make the directories of `dirs` under the target, which `at` holds, leaving
/// `at` at the last one. Returns whether that one is new.
fn walk(
    c: *copy.Copier,
    arena: Allocator,
    dirs: []const u8,
    target: []const u8,
    at: *dirat.Level,
    steps: *std.ArrayList(Step),
) error{ OutOfMemory, Reported }!bool {
    const x = &c.x;
    const preserving = x.preserve_ownership or x.preserve_mode or x.preserve_timestamps;
    var created = false;
    var i: usize = 0;
    while (true) {
        while (i < dirs.len and winpath.isSep(dirs[i])) i += 1;
        if (i == dirs.len) return created;
        const start = i;
        while (i < dirs.len and !winpath.isSep(dirs[i])) i += 1;
        const component = dirs[start..i];
        var step: Step = .{
            .src_name = dirs[0..i],
            .dst_name = try copy.joinName(arena, target, dirs[0..i]),
            .src = null,
            .dst = undefined,
            .created = false,
            .widened = false,
        };

        var err: sys.E = .SUCCESS;
        var found = sys.fileStatAt(at.fd, component, true, &err);
        if (found == null or preserving) {
            const st = sys.fileStatAt(sys.cwdFd(), step.src_name, true, &err) orelse {
                _ = report(c, "failed to get attributes of", step.src_name, err);
                return error.Reported;
            };
            if (!st.isDir()) {
                _ = report(c, "failed to get attributes of", step.src_name, .NOTDIR);
                return error.Reported;
            }
            step.src = st;
        }
        if (found == null) {
            // Nobody else gets in before the owner and mode are settled.
            const mode: u32 = if (x.explicit_no_preserve_mode) 0o777 else step.src.?.mode & 0o7777;
            if (sys.mkdirAt(at.fd, component, mode & ~withheld(x, step.src.?))) |e| {
                _ = report(c, "cannot make directory", step.dst_name, e);
                return error.Reported;
            }
            step.created = true;
            found = sys.fileStatAt(at.fd, component, false, &err) orelse {
                _ = report(c, "cannot stat", step.dst_name, err);
                return error.Reported;
            };
            if (found.?.mode & 0o700 != 0o700) {
                const spot: dirat.Spot = .{ .dir = at.fd, .name = component };
                if (spot.setMode(0o040000, (found.?.mode & 0o7777) | 0o700)) |e| {
                    _ = report(c, "setting permissions for", step.dst_name, e);
                    return error.Reported;
                }
                step.widened = true;
            }
            if (x.verbose) {
                const line = try std.fmt.allocPrint(arena, "{s} -> {s}\n", .{ step.src_name, step.dst_name });
                c.emit(.{ .out = line });
            }
        } else if (!found.?.isDir()) {
            _ = notDirectory(c, step.dst_name);
            return error.Reported;
        }
        step.dst = found.?;
        created = step.created;

        // A link that was there is gone through; one that has just taken
        // the place of a new directory is not.
        const nofollow: u32 = if (step.created) sys.O.NOFOLLOW else 0;
        const fd = sys.openFdAt(at.fd, component, sys.O.PATH | sys.O.DIRECTORY | nofollow, 0, &err) orelse {
            _ = report(c, "cannot stat", step.dst_name, err);
            return error.Reported;
        };
        _ = sys.closeFd(at.fd);
        at.fd = fd;
        at.dev = dirat.devOf(step.dst);
        at.ino = step.dst.ino;
        try steps.append(arena, step);
    }
}

fn withheld(x: *const Options, st: sys.FileStat) u32 {
    const mask: u32 = if (x.preserve_ownership) 0o077 else if (x.preserve_mode) 0o022 else 0;
    return st.mode & mask;
}

/// Give a directory of the destination what is to be preserved, or a new one
/// the permissions that were held back. False ends the work for this source.
fn restore(c: *copy.Copier, step: Step) bool {
    const x = &c.x;
    const st = step.src orelse return true;
    const preserving = x.preserve_ownership or x.preserve_mode or x.preserve_timestamps;
    if (!preserving and !step.created) return true;

    var level: dirat.Level = undefined;
    if (dirat.enter(&level, null, step.dst_name, .{ .follow = true, .path_only = true, .expect = step.dst })) |e| {
        return report(c, if (x.preserve_timestamps) "failed to preserve times for" else "failed to preserve permissions for", step.dst_name, e);
    }
    defer _ = dirat.leave(&level);
    const here: dirat.Spot = .{ .dir = level.fd, .name = "." };

    if (x.preserve_timestamps) {
        const times: [2]sys.TimeSpec = .{ .{ .sec = st.atime_s, .nsec = st.atime_ns }, .{ .sec = st.mtime_s, .nsec = st.mtime_ns } };
        if (sys.setTimesAt(here.dir, here.name, times, false)) |e| return report(c, "failed to preserve times for", step.dst_name, e);
    }

    var owner_kept = true;
    if (x.preserve_ownership) {
        // A link on the way keeps its own owner in step, not its target's.
        const dir = if (level.through_link) sys.cwdFd() else here.dir;
        const name = if (level.through_link) step.dst_name else here.name;
        if (sys.chownAtDir(dir, name, st.uid, st.gid, true)) |e| {
            owner_kept = false;
            const expected = (e == .PERM or e == .INVAL or e == .ACCES) and !x.chown_privileges;
            if (!expected) {
                _ = report(c, "failed to preserve ownership for", step.dst_name, e);
                if (x.require_preserve) return false;
            }
            // The group alone may still be allowed.
            _ = sys.chownAtDir(dir, name, std.math.maxInt(u32), st.gid, true);
        }
    }

    if (x.preserve_mode) {
        // Set-ID and sticky bits mean something else under another owner.
        const mode = st.mode & (if (owner_kept) @as(u32, 0o7777) else 0o777);
        const to: posixacl.Place = .{ .entry = .{ .spot = here, .type_bits = 0o040000 } };
        if (posixacl.preserve(.{ .path = step.src_name }, to, mode, true)) |e| {
            return report(c, "failed to preserve permissions for", step.dst_name, e);
        }
    } else if (step.created) {
        const back = withheld(x, st) & ~x.umask;
        const had = step.dst.mode & 0o7777;
        if (step.widened or back & ~had != 0) {
            if (here.setMode(0o040000, had | back)) |e| return report(c, "failed to preserve permissions for", step.dst_name, e);
        }
    }
    return true;
}

// The messages about parent directories do not push out pending output first,
// unlike the copying's own.

fn report(c: *copy.Copier, what: []const u8, name: []const u8, e: sys.E) bool {
    return diagnose(c, "{s} {f}: {s}", .{ what, quote.quoteA(name), sys.errnoText(e) });
}

fn notDirectory(c: *copy.Copier, name: []const u8) bool {
    return diagnose(c, "{f} exists but is not a directory", .{quote.quoteA(name)});
}

fn diagnose(c: *copy.Copier, comptime fmt: []const u8, args: anytype) bool {
    const text = std.fmt.allocPrint(c.env.gpa, fmt, args) catch {
        c.emit(.{ .diag = "memory exhausted" });
        return false;
    };
    defer c.env.gpa.free(text);
    c.emit(.{ .diag = text });
    return false;
}

/// `s` without trailing slashes, a root kept as it is.
pub fn stripTrailingSlashes(s: []const u8) []const u8 {
    return winpath.trimKeepingRoot(s);
}
