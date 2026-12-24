// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! rm library: remove files or directories.
//! References: GNU coreutils manual "rm invocation" (9.7); POSIX.1-2024 rm.
//!
//! The walk is descriptor-relative (dirat.zig): each directory is opened in
//! its parent without following a symbolic link, checked to be the one that
//! was examined, and everything in it is examined and removed through that
//! descriptor. Renaming things in the tree while rm runs cannot send it
//! outside, and the depth is not limited by PATH_MAX. Path strings are only
//! for prompts and messages.
//!
//! The library never prompts or prints: confirmation goes through a
//! caller-supplied `Confirm` callback, and everything that is reported
//! (failures, refusals, the -v "removed" lines) through the `Observer`.

const std = @import("std");
const winpath = @import("../winpath.zig");
const builtin = @import("builtin");
const Io = std.Io;
const common = @import("common.zig");
const sys = @import("../sys.zig");
const dirat = @import("../dirat.zig");

pub const Env = common.Env;

pub const Interactive = enum { never, once, always, default };

pub const Options = struct {
    force: bool = false,
    /// `.once` is one prompt before `run`, which is the caller's business; the
    /// library then treats it like `.default`.
    interactive: Interactive = .default,
    recursive: bool = false,
    /// -d: remove empty directories.
    dirs: bool = false,
    verbose: bool = false,
    preserve_root: bool = true,
    /// Also leave an operand directory that is on another device than its
    /// parent (--preserve-root=all).
    preserve_root_all: bool = false,
    one_file_system: bool = false,
    /// Standard input is a terminal (enables the default write-protect prompt).
    stdin_tty: bool = false,
};

pub const Event = union(enum) {
    /// Removed `path` (the -v message); `dir` is true for a directory.
    removed: struct { path: []const u8, dir: bool },
    /// Could not remove `path`.
    failed: struct { path: []const u8, errno: sys.E },
    /// The directory `path` could not be listed; nothing in it was touched.
    unreadable: struct { path: []const u8, errno: sys.E },
    /// "." or ".." given as an operand with -r.
    refuse_dot: []const u8,
    /// An operand that is "/" (the same file, however it is named) with
    /// preserve_root.
    refuse_root: struct { path: []const u8, literal: bool },
    /// preserve_root could not examine "/", so nothing is removed.
    unknown_root: sys.E,
    /// A directory on another device with --one-file-system.
    other_device: []const u8,
    /// An operand on another device than its parent with preserve_root_all.
    preserve_all: []const u8,
};
pub const Observer = common.Observer(Event);

/// What the user is asked. Wording is the caller's.
pub const Prompt = struct {
    path: []const u8,
    kind: Io.File.Kind,
    size: u64,
    action: enum { descend, remove },
    /// The file is not writable.
    write_protected: bool = false,
    /// For `.remove`: a directory that cannot be read, so whether it is empty
    /// is not known (-d).
    inaccessible: bool = false,
};

/// Returns true to proceed.
pub const Confirm = struct {
    context: ?*anyopaque = null,
    func: *const fn (context: ?*anyopaque, prompt: Prompt) bool,

    fn ask(c: Confirm, p: Prompt) bool {
        return c.func(c.context, p);
    }
};

const State = struct {
    env: Env,
    opts: Options,
    observer: Observer,
    confirm: Confirm,
    ok: bool = true,
    root_dev: u64 = 0, // device of the current operand (--one-file-system)
    nerr: usize = 0, // hard failures so far (declined prompts do not count)
    /// What "/" is, with recursive and preserve_root.
    root: ?sys.FileStat = null,

    fn fail(st: *State) void {
        st.ok = false;
        st.nerr += 1;
    }
};

/// Remove each operand. Returns false when anything failed.
pub fn run(env: Env, options: Options, paths: []const []const u8, observer: Observer, confirm: Confirm) bool {
    var st: State = .{ .env = env, .opts = options, .observer = observer, .confirm = confirm };
    if (options.recursive and options.preserve_root) {
        var e: sys.E = .SUCCESS;
        st.root = sys.fileStat("/", false, &e) orelse {
            observer.emit(.{ .unknown_root = e });
            return false;
        };
    }
    for (paths) |p| removeArg(&st, p);
    return st.ok;
}

fn removeArg(st: *State, path: []const u8) void {
    const cfg = st.opts;
    // "." and ".." as the last component are never removed.
    if (cfg.recursive and winpath.endsInDots(path)) {
        st.observer.emit(.{ .refuse_dot = path });
        st.fail();
        return;
    }
    // Every drive and share has a root of its own to preserve.
    if (cfg.recursive and cfg.preserve_root and winpath.isVolumeRoot(path)) {
        st.observer.emit(.{ .refuse_root = .{ .path = path, .literal = false } });
        st.fail();
        return;
    }
    _ = remove(st, null, path, path, true);
}

/// What became of one file, and so what to do about the directory holding it.
const Fate = enum {
    gone,
    /// It is still there, but the directory is still to be removed (and will
    /// say that it is not empty): a declined file, a directory declined after
    /// it was emptied, or a file that could not be examined.
    left,
    /// The directories above are left without a word: a failure, or a
    /// directory declined before anything in it was touched.
    skip,
};

/// Whether `a` and `b` are the same file: so is "/" under any name, such as
/// a bind mount of it or a symbolic link to it followed by a slash.
fn sameFile(a: sys.FileStat, b: sys.FileStat) bool {
    return a.ino == b.ino and dirat.devOf(a) == dirat.devOf(b);
}

/// How `remove` reaches one file: `name` in the open directory `parent` (an
/// operand is named by its path, from the current directory). `path` is what
/// prompts and messages call it.
const Target = struct {
    parent: ?*dirat.Level,
    name: []const u8,
    path: []const u8,
};

/// Report that `path` could not be removed. With -f a file that turns out not
/// to exist, as with a trailing slash on a non-directory, is no failure.
fn failed(st: *State, path: []const u8, errno: sys.E) Fate {
    if (st.opts.force and (errno == .NOENT or errno == .NOTDIR)) return .gone;
    st.observer.emit(.{ .failed = .{ .path = path, .errno = errno } });
    st.fail();
    return .skip;
}

/// No Windows file has "*" or "?" in its name, and asking for one fails as
/// invalid, not as missing. It is what a wildcard that matched nothing leaves
/// behind, which `rm -f` must not mind.
fn namesNothing(path: []const u8, errno: sys.E) bool {
    return builtin.os.tag == .windows and errno == .INVAL and std.mem.indexOfAny(u8, path, "*?") != null;
}

/// Remove one file (recursively when asked).
fn remove(st: *State, parent: ?*dirat.Level, name: []const u8, path: []const u8, is_arg: bool) Fate {
    const cfg = st.opts;
    const file: Target = .{ .parent = parent, .name = name, .path = path };
    var le: sys.E = .SUCCESS;
    const lst = sys.fileStatAt(dirat.fdOf(parent), name, false, &le) orelse {
        if (cfg.force and namesNothing(path, le)) return .gone;
        // GNU examines the file first only when it may have to ask about it,
        // and then still tries the directory holding it; otherwise the
        // failure is one to remove it, like any other.
        const may_ask = cfg.interactive == .always or (cfg.interactive != .never and cfg.stdin_tty);
        const fate = failed(st, path, if (!may_ask and le == .NOENT and slashedLink(file)) .NOTDIR else le);
        return if (fate == .skip and may_ask) .left else fate;
    };

    if (lst.isDir()) {
        // Decided on the examination the walk is then bound to (`lst`).
        if (is_arg and cfg.recursive) if (st.root) |root| if (sameFile(lst, root)) {
            st.observer.emit(.{ .refuse_root = .{ .path = path, .literal = std.mem.eql(u8, path, "/") } });
            st.fail();
            return .skip;
        };
        if (!cfg.recursive and !cfg.dirs) return failed(st, path, .ISDIR);
        if (is_arg and cfg.preserve_root and cfg.preserve_root_all and otherThanParent(st, path, lst)) {
            st.observer.emit(.{ .preserve_all = path });
            st.fail();
            return .skip;
        }
        if (!cfg.recursive) return removeDirOnly(st, file, lst);
        if (cfg.one_file_system) {
            const dev = dirat.devOf(lst);
            if (is_arg) {
                st.root_dev = dev;
            } else if (dev != st.root_dev) {
                st.observer.emit(.{ .other_device = path });
                st.fail();
                return .skip;
            }
        }
        return removeTree(st, file, lst);
    }

    // Anything that is not a directory.
    const kind = kindOf(lst.mode);
    const protected = kind != .sym_link and (cfg.interactive == .always or (cfg.interactive != .never and cfg.stdin_tty)) and !writable(file);
    if (cfg.interactive == .always or protected) {
        if (!st.confirm.ask(.{ .path = path, .kind = kind, .size = lst.size, .action = .remove, .write_protected = protected })) return .left;
    }
    if (sys.unlinkAt(dirat.fdOf(parent), name, false)) |e| return failed(st, path, e);
    if (cfg.verbose) st.observer.emit(.{ .removed = .{ .path = path, .dir = false } });
    return .gone;
}

/// Whether the name is a symbolic link followed by a slash, which removing it
/// refuses as not a directory even when the link leads nowhere.
fn slashedLink(file: Target) bool {
    const bare = std.mem.trimEnd(u8, file.name, "/");
    if (bare.len == file.name.len or bare.len == 0) return false;
    var err: sys.E = .SUCCESS;
    const st = sys.fileStatAt(dirat.fdOf(file.parent), bare, false, &err) orelse return false;
    return st.isLink();
}

/// Whether the directory `path` is on another device than its parent.
fn otherThanParent(st: *State, path: []const u8, lst: sys.FileStat) bool {
    const up = std.fmt.allocPrint(st.env.gpa, "{s}/..", .{path}) catch return true;
    defer st.env.gpa.free(up);
    var err: sys.E = .SUCCESS;
    const above = sys.fileStat(up, true, &err) orelse return false;
    return dirat.devOf(above) != dirat.devOf(lst);
}

/// Whether removing the directory `dir` is something to ask about.
fn asksAbout(st: *const State, dir: Target) bool {
    return switch (st.opts.interactive) {
        .always => true,
        .never => false,
        .default, .once => st.opts.stdin_tty and !writable(dir),
    };
}

/// Ask (if this is something to ask about) before removing the directory
/// itself. True to go on.
fn askRemoveDir(st: *State, dir: Target, size: u64, inaccessible: bool) bool {
    if (!asksAbout(st, dir)) return true;
    return st.confirm.ask(.{ .path = dir.path, .kind = .directory, .size = size, .action = .remove, .write_protected = !writable(dir), .inaccessible = inaccessible });
}

/// Remove the directory itself, already agreed to.
fn unlinkDir(st: *State, dir: Target) ?sys.E {
    if (sys.unlinkAt(dirat.fdOf(dir.parent), dir.name, true)) |e| return e;
    if (st.opts.verbose) st.observer.emit(.{ .removed = .{ .path = dir.path, .dir = true } });
    return null;
}

/// Remove a directory that could not be listed (`why`): it goes if it is
/// empty, and otherwise the reason it could not be listed is reported.
fn removeUnlisted(st: *State, dir: Target, why: sys.E) Fate {
    if (unlinkDir(st, dir) == null) return .gone;
    st.observer.emit(.{ .unreadable = .{ .path = dir.path, .errno = why } });
    st.fail();
    return .skip;
}

/// rm -d without -r.
fn removeDirOnly(st: *State, dir: Target, seen: sys.FileStat) Fate {
    var level: dirat.Level = undefined;
    var err: sys.E = dirat.enter(&level, dir.parent, dir.name, .{ .expect = seen }) orelse .SUCCESS;
    var nonempty = false;
    if (err == .SUCCESS) {
        if (sys.readDirNamesFd(st.env.gpa, level.fd, &err)) |names| {
            nonempty = names.len != 0;
            sys.freeDirEntries(st.env.gpa, names);
        }
        _ = dirat.leave(&level);
    }
    if (nonempty) return failed(st, dir.path, .NOTEMPTY);
    if (!askRemoveDir(st, dir, seen.size, err == .ACCES)) return .skip;
    if (err == .ACCES) return removeUnlisted(st, dir, err);
    return removeEmptyDir(st, dir, seen);
}

/// Remove the directory `dir` and everything in it.
/// On return `dir.parent` is open again, or a failure has been reported.
fn removeTree(st: *State, dir: Target, seen: sys.FileStat) Fate {
    const env = st.env;
    var level: dirat.Level = undefined;
    if (dirat.enter(&level, dir.parent, dir.name, .{ .expect = seen, .same_device = st.opts.one_file_system })) |e| {
        // A directory that cannot be read can be removed if it is empty. As
        // GNU, not when that is something to ask about, unless -d allows it.
        if (e == .ACCES) {
            if (st.opts.dirs) {
                if (!askRemoveDir(st, dir, seen.size, false)) return .left;
                return removeUnlisted(st, dir, e);
            }
            if (!asksAbout(st, dir)) return removeUnlisted(st, dir, e);
        }
        st.observer.emit(.{ .unreadable = .{ .path = dir.path, .errno = e } });
        st.fail();
        return .skip;
    }
    var fate: Fate = .gone;
    var empty = false;
    var de: sys.E = .SUCCESS;
    if (sys.readDirNamesFd(env.gpa, level.fd, &de)) |names| {
        defer sys.freeDirEntries(env.gpa, names);
        empty = names.len == 0;
        if (!empty and asksAbout(st, dir)) {
            if (!st.confirm.ask(.{ .path = dir.path, .kind = .directory, .size = seen.size, .action = .descend, .write_protected = !writable(dir) })) fate = .skip;
        }
        if (fate != .skip) for (names) |n| {
            // A level that could not be reopened cannot be worked in further.
            if (!level.open) break;
            const separator = if (std.mem.endsWith(u8, dir.path, "/")) "" else "/";
            const child = std.fmt.allocPrint(env.gpa, "{s}{s}{s}", .{ dir.path, separator, n.name }) catch {
                fate = failed(st, dir.path, .NOMEM);
                break;
            };
            defer env.gpa.free(child);
            if (remove(st, &level, n.name, child, false) == .skip) fate = .skip;
        };
    } else {
        st.observer.emit(.{ .unreadable = .{ .path = dir.path, .errno = de } });
        st.fail();
        fate = .skip;
    }
    if (dirat.leave(&level)) |e| {
        // The way back is gone: someone moved this directory meanwhile.
        _ = failed(st, dir.path, e);
        return .skip;
    }
    if (fate == .skip) return .skip;
    if (!askRemoveDir(st, dir, seen.size, false)) return if (empty) .skip else .left;
    return removeEmptyDir(st, dir, seen);
}

fn kindOf(mode: u32) Io.File.Kind {
    return switch (mode & 0o170000) {
        0o100000 => .file,
        0o040000 => .directory,
        0o120000 => .sym_link,
        0o060000 => .block_device,
        0o020000 => .character_device,
        0o010000 => .named_pipe,
        0o140000 => .unix_domain_socket,
        else => .unknown,
    };
}

fn writable(file: Target) bool {
    return sys.accessAt(dirat.fdOf(file.parent), file.name, 2) == null;
}

fn removeEmptyDir(st: *State, dir: Target, lst: sys.FileStat) Fate {
    const path = dir.path;
    const e = unlinkDir(st, dir) orelse return .gone;
    // rmdir("/") says EBUSY; GNU's message is the one for a non-empty directory.
    // Likewise "." (EINVAL) is reported as a non-empty directory.
    var root_err: sys.E = .SUCCESS;
    const root = sys.fileStat("/", false, &root_err);
    const busy_root = (e == .BUSY and root != null and sameFile(lst, root.?)) or (e == .INVAL and std.mem.endsWith(u8, std.mem.trimEnd(u8, path, "/"), "."));
    return failed(st, path, if (busy_root) .NOTEMPTY else e);
}
