// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! ln library: make links between files.
//! Reference: GNU coreutils manual "ln invocation" (9.7); POSIX.1-2024 ln.
//!
//! The caller decides which operands are sources and what the destination is
//! (`Target`); this module creates the links, handles existing destinations
//! and backups, and reports through the `Observer`.

const std = @import("std");
const winpath = @import("../winpath.zig");
const Io = std.Io;
const common = @import("common.zig");
const paths = @import("../paths.zig");
const sys = @import("../sys.zig");
const replacelink = @import("../replacelink.zig");
const backup = @import("../backup.zig");

pub const Env = common.Env;

/// How backups are named; the same naming as cp, mv and install.
pub const Backup = backup.Type;

pub const Options = struct {
    symbolic: bool = false,
    force: bool = false,
    interactive: bool = false,
    /// -L: hard links follow a symlink source.
    logical: bool = false,
    relative: bool = false,
    verbose: bool = false,
    backup: Backup = .none,
    suffix: []const u8 = "~",
    /// -d: try to hard link a directory and let the system refuse it.
    directory: bool = false,
};

/// Where the links go.
pub const Target = union(enum) {
    /// Each source is linked into this directory under its base name.
    dir: []const u8,
    /// A single source is linked to exactly this name (`sources` has one
    /// entry).
    name: []const u8,
};

pub const Event = union(enum) {
    /// `-v`: `dest` now links to `src`; `backup` is the name the old
    /// destination was moved to.
    linked: struct { dest: []const u8, src: []const u8, symbolic: bool, backup: ?[]const u8 },
    /// Source could not be accessed (hard links).
    cannot_access: struct { path: []const u8, err: anyerror },
    /// Hard link to a directory refused.
    directory_source: []const u8,
    /// The destination exists and none of force/interactive/backup was given.
    exists: struct { dest: []const u8, symbolic: bool },
    same_file: struct { src: []const u8, dest: []const u8 },
    backup_failed: struct { dest: []const u8, errno: sys.E },
    remove_failed: struct { dest: []const u8, err: anyerror },
    link_failed: struct { dest: []const u8, src: []const u8, symbolic: bool, errno: sys.E },
    /// After a failed link, the backup could not be renamed back to `dest`.
    unbackup_failed: struct { dest: []const u8, errno: sys.E },
};
pub const Observer = common.Observer(Event);

/// Asked before replacing `dest` with -i; true means go ahead.
pub const Confirm = struct {
    context: ?*anyopaque = null,
    func: *const fn (context: ?*anyopaque, dest: []const u8) bool,
};

/// Link every source; returns false when any failed.
pub fn run(env: Env, options: Options, sources: []const []const u8, target: Target, observer: Observer, confirm: Confirm) error{OutOfMemory}!bool {
    var ok = true;
    switch (target) {
        .dir => |d| for (sources) |src| {
            const base = baseName(src);
            const dest = if (d.len > 0 and winpath.isSep(d[d.len - 1]))
                try std.fmt.allocPrint(env.gpa, "{s}{s}", .{ d, base })
            else
                try std.fmt.allocPrint(env.gpa, "{s}/{s}", .{ d, base });
            defer env.gpa.free(dest);
            if (!try link(env, options, src, dest, observer, confirm)) ok = false;
        },
        .name => |dest| {
            if (!try link(env, options, sources[0], dest, observer, confirm)) ok = false;
        },
    }
    return ok;
}

pub fn baseName(p: []const u8) []const u8 {
    const s = winpath.trimKeepingRoot(p);
    const idx = winpath.lastSep(s) orelse return s;
    return if (idx + 1 < s.len) s[idx + 1 ..] else s;
}

fn exists(env: Env, path: []const u8) ?Io.File.Stat {
    return Io.Dir.cwd().statFile(env.io, path, .{ .follow_symlinks = false }) catch null;
}

/// Make one link `dest` -> `src`. Returns false after reporting a failure.
pub fn link(env: Env, cfg: Options, src: []const u8, dest: []const u8, observer: Observer, confirm: Confirm) error{OutOfMemory}!bool {
    const cwd = Io.Dir.cwd();

    // Source checks for hard links.
    if (!cfg.symbolic) {
        const st = cwd.statFile(env.io, src, .{ .follow_symlinks = cfg.logical }) catch |e| {
            observer.emit(.{ .cannot_access = .{ .path = src, .err = e } });
            return false;
        };
        if (st.kind == .directory and !cfg.directory) {
            observer.emit(.{ .directory_source = src });
            return false;
        }
    }

    var arena: std.heap.ArenaAllocator = .init(env.gpa); // holds the backup name
    defer arena.deinit();
    var made_backup: ?[]const u8 = null;
    var replacing = false; // -f or -i, without a backup
    if (exists(env, dest)) |dst| {
        if (!cfg.force and !cfg.interactive and cfg.backup == .none) {
            observer.emit(.{ .exists = .{ .dest = dest, .symbolic = cfg.symbolic } });
            return false;
        }
        if (replacingWouldDestroySource(cfg, src, dest)) {
            observer.emit(.{ .same_file = .{ .src = src, .dest = dest } });
            return false;
        }
        if (cfg.interactive) {
            if (!confirm.func(confirm.context, dest)) return false;
        }
        if (cfg.backup != .none) {
            var errno: sys.E = .SUCCESS;
            made_backup = backup.backupRename(env, cfg.suffix, arena.allocator(), sys.cwdFd(), dest, cfg.backup, &errno) orelse {
                if (errno == .NOMEM) return error.OutOfMemory;
                observer.emit(.{ .backup_failed = .{ .dest = dest, .errno = errno } });
                return false;
            };
        } else {
            if (dst.kind == .directory) {
                observer.emit(.{ .remove_failed = .{ .dest = dest, .err = error.IsDir } });
                return false;
            }
            replacing = true;
        }
    }

    var target: []const u8 = src;
    var rel: ?[]u8 = null;
    defer if (rel) |r| env.gpa.free(r);
    if (cfg.symbolic and cfg.relative) {
        rel = relativeSymlinkTarget(env, src, dest);
        if (rel) |r| target = r;
    }
    const kind: replacelink.Kind = if (cfg.symbolic) .symbolic else .{ .hard = .{ .follow = cfg.logical } };
    const failure = if (replacing)
        replacelink.replace(env.io, target, sys.cwdFd(), dest, kind)
    else switch (kind) {
        .symbolic => sys.symlinkPath(target, dest),
        .hard => |h| sys.linkPath(target, dest, h.follow),
    };
    if (failure) |errno| {
        observer.emit(.{ .link_failed = .{ .dest = dest, .src = src, .symbolic = cfg.symbolic, .errno = errno } });
        if (made_backup) |b| {
            if (sys.renamePath(b, dest, 0)) |re| observer.emit(.{ .unbackup_failed = .{ .dest = dest, .errno = re } });
        }
        return false;
    }
    if (cfg.verbose) observer.emit(.{ .linked = .{ .dest = dest, .src = target, .symbolic = cfg.symbolic, .backup = made_backup } });
    return true;
}

/// True when taking `dest` away could take the data of `src` with it: the
/// refusal GNU calls "same file". With a backup only a hard link needs it (the
/// backup keeps the data for a symbolic one).
fn replacingWouldDestroySource(cfg: Options, src: []const u8, dest: []const u8) bool {
    if (cfg.backup != .none and cfg.symbolic) return false;
    // A symbolic link reaches the data through every link in `src`, so `src`
    // is followed; a hard link is made to `src` itself unless -L is given.
    var err: sys.E = .SUCCESS;
    const source = sys.fileStat(src, cfg.symbolic or cfg.logical, &err) orelse return false;
    const destination = sys.fileStat(dest, false, &err) orelse return false;
    if (sameFile(source, destination)) {
        // Two names for one file are fine: the data stays under the other name.
        return source.nlink == 1 or sameEntry(src, dest);
    }
    // A hard link of a symbolic link puts that link at `dest`. If it leads to
    // the file being replaced, and that has no other name, the data is lost
    // and the link points at itself. GNU does not look for this.
    if (cfg.symbolic or cfg.backup != .none or !source.isLink() or destination.nlink != 1) return false;
    const reached = sys.fileStat(src, true, &err) orelse return false;
    return sameFile(reached, destination);
}

fn sameFile(a: sys.FileStat, b: sys.FileStat) bool {
    return a.ino == b.ino and a.dev_major == b.dev_major and a.dev_minor == b.dev_minor;
}

/// True when the two paths name one entry of one directory ("a" and "./a").
fn sameEntry(a: []const u8, b: []const u8) bool {
    if (!std.mem.eql(u8, baseName(a), baseName(b))) return false;
    var err: sys.E = .SUCCESS;
    const first = sys.fileStat(std.fs.path.dirnamePosix(a) orelse ".", true, &err) orelse return false;
    const second = sys.fileStat(std.fs.path.dirnamePosix(b) orelse ".", true, &err) orelse return false;
    return first.ino == second.ino and first.dev_major == second.dev_major and first.dev_minor == second.dev_minor;
}

/// Target of a relative symlink named `dest` pointing at `src`.
fn relativeSymlinkTarget(env: Env, src: []const u8, dest: []const u8) ?[]u8 {
    const src_abs = paths.resolve(env, src, .missing) catch return null;
    defer env.gpa.free(src_abs);
    const dest_dir_part = if (winpath.lastSep(dest)) |i| dest[0..@max(if (i == 0) 1 else i, winpath.driveFloor(dest))] else ".";
    const dir_abs = paths.resolve(env, dest_dir_part, .missing) catch return null;
    defer env.gpa.free(dir_abs);
    return paths.relativeTo(env.gpa, src_abs, dir_abs) catch null;
}
