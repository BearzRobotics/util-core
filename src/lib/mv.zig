// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The operand handling of `mv`: where each source goes, and removing the
//! sources that had to be copied to get there. Renaming and copying are
//! `copy.zig`'s.
//!
//! Written from the GNU coreutils manual ("mv invocation"), POSIX, the Linux
//! manual pages and the observed behaviour of the previously built program.

const std = @import("std");
const builtin = @import("builtin");
const winpath = @import("../winpath.zig");
const common = @import("common.zig");
const copy = @import("../copy.zig");
const quote = @import("../quote.zig");
const sys = @import("../sys.zig");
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
    /// Move every source into this directory.
    directory: []const u8,

    /// `sources` is [source, dest].
    file,
};

pub const Params = struct {
    destination: Destination,

    /// --strip-trailing-slashes.
    strip_trailing_slashes: bool = false,
};

/// Windows would rename the directory that "." or ".." stands for, from under
/// whoever is in it; Linux refuses with this errno.
fn refusedHere(path: []const u8) bool {
    return builtin.os.tag == .windows and winpath.endsInDots(path);
}

/// The rename(2) errno GNU mv tries before analysing the operands
/// (RENAME_NOREPLACE; 0 on success). Pass the result as `rename_errno` in
/// `Options` (-1 means not tried).
pub fn probeRename(source: []const u8, dest: []const u8) i32 {
    if (refusedHere(source) or refusedHere(dest)) return @backingInt(sys.E.BUSY);
    const e = sys.renameAt(sys.cwdFd(), source, sys.cwdFd(), dest, sys.RENAME_NOREPLACE) orelse return 0;
    return @intCast(@backingInt(e));
}

/// Move `sources` as `params` says. Returns false when any move failed.
pub fn run(env: Env, x: Options, sources: []const []const u8, params: Params, sink: Sink) error{OutOfMemory}!bool {
    var arena: std.heap.ArenaAllocator = .init(env.gpa);
    defer arena.deinit();

    var options = x;
    // Two sources of one name must not end up as one file. A source named
    // twice needs no note of its own: the first move takes it away.
    options.track_dest = true;
    options.track_src = false;
    var copier: copy.Copier = .init(env, sink, options);
    defer copier.deinit();

    switch (params.destination) {
        .directory => |target| {
            var ok = true;
            for (sources) |given| {
                const source = if (params.strip_trailing_slashes) winpath.trimKeepingRoot(given) else given;
                const trimmed = std.mem.trimEnd(u8, source, winpath.separators);
                const base = trimmed[if (winpath.lastSep(trimmed)) |s| s + 1 else if (winpath.hasDrive(trimmed)) @as(usize, 2) else 0..];
                // "/" has no name to give; it cannot be moved anyway.
                const dest = if (base.len == 0 and source.len != 0) target else try copy.joinName(arena.allocator(), target, base);
                if (!try move(&copier, source, dest)) ok = false;
            }
            return ok;
        },
        .file => {
            const source = if (params.strip_trailing_slashes) winpath.trimKeepingRoot(sources[0]) else sources[0];
            // Stripping applies to the destination too when it names the file.
            const dest = if (params.strip_trailing_slashes) winpath.trimKeepingRoot(sources[1]) else sources[1];
            return move(&copier, source, dest);
        },
    }
}

fn move(c: *copy.Copier, source: []const u8, dest: []const u8) error{OutOfMemory}!bool {
    const asked = c.x.rename_errno;
    defer c.x.rename_errno = asked;
    if (refusedHere(source)) c.x.rename_errno = @intCast(@backingInt(sys.E.BUSY));

    var into_self = false;
    var renamed: ?bool = null;
    const ok = c.copy(source, dest, 0, &into_self, &renamed);
    // A source that was being moved into itself stays, and that is a failure.
    if (into_self) return false;
    // Only a source that was copied in full is removed: not one that was
    // renamed or left alone.
    if (!ok or renamed != false) return ok;

    var arena: std.heap.ArenaAllocator = .init(c.env.gpa);
    defer arena.deinit();
    var remover: Remover = .{ .c = c, .scratch = &arena };
    return remover.remove(null, source, source);
}

/// Removes a tree through the directories it holds open, so that nothing put
/// in a directory's place meanwhile is gone into.
const Remover = struct {
    c: *copy.Copier,
    scratch: *std.heap.ArenaAllocator,

    /// `name` in `parent`, shown as `path`. False when something stayed.
    fn remove(r: *Remover, parent: ?*dirat.Level, name: []const u8, path: []const u8) bool {
        var err: sys.E = .SUCCESS;
        const st = sys.fileStatAt(dirat.fdOf(parent), name, false, &err) orelse return r.fail(path, err);
        if (!st.isDir()) {
            if (sys.unlinkAt(dirat.fdOf(parent), name, false)) |e| return r.fail(path, e);
            r.say("removed", path);
            return true;
        }

        var level: dirat.Level = undefined;
        if (dirat.enter(&level, parent, name, .{ .expect = st })) |e| {
            // An empty directory can go without being read.
            if (sys.unlinkAt(dirat.fdOf(parent), name, true) != null) return r.fail(path, e);
            r.say("removed directory", path);
            return true;
        }
        var emptied = r.empty(&level, path);
        if (dirat.leave(&level)) |e| {
            // The directory above has been moved; stay out of it.
            return r.fail(path, e);
        }
        if (!emptied) return false;
        if (sys.unlinkAt(dirat.fdOf(parent), name, true)) |e| {
            emptied = r.fail(path, e);
        } else r.say("removed directory", path);
        return emptied;
    }

    fn empty(r: *Remover, level: *dirat.Level, path: []const u8) bool {
        const gpa = r.c.env.gpa;
        var err: sys.E = .SUCCESS;
        const entries = sys.readDirNamesFd(gpa, level.fd, &err) orelse return r.fail(path, err);
        defer sys.freeDirEntries(gpa, entries);
        var ok = true;
        for (entries) |entry| {
            // A failed `leave` below has closed the way back here.
            if (!level.open) return false;
            const child = copy.joinName(gpa, path, entry.name) catch return r.fail(path, .NOMEM);
            defer gpa.free(child);
            if (!r.remove(level, entry.name, child)) ok = false;
        }
        return ok;
    }

    fn fail(r: *Remover, path: []const u8, e: sys.E) bool {
        r.c.errPrint("cannot remove {f}: {s}", .{ quote.quoteA(path), sys.errnoText(e) });
        return false;
    }

    fn say(r: *Remover, what: []const u8, path: []const u8) void {
        if (!r.c.x.verbose) return;
        _ = r.scratch.reset(.retain_capacity);
        const line = std.fmt.allocPrint(r.scratch.allocator(), "{s} {f}\n", .{ what, quote.quoteA(path) }) catch return;
        r.c.emit(.{ .out = line });
    }
};
