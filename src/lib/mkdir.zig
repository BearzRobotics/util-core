// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! mkdir as a library: create directories, with -p their missing parents, and
//! give them the mode asked for.
//!
//! Written from POSIX mkdir, mkdir(2), the "mkdir invocation" part of the
//! coreutils manual, docs/compatibility/mkdir.md, and from the behaviour and
//! system calls of the installed program and an earlier build.

const std = @import("std");
const winpath = @import("../winpath.zig");
const sys = @import("../sys.zig");
const dirat = @import("../dirat.zig");
const mode_mod = @import("../mode.zig");
const common = @import("common.zig");

pub const Env = common.Env;

pub const Options = struct {
    /// -p: create missing parents, no error for an existing directory.
    parents: bool = false,

    /// Exact final mode (already resolved against the umask), or null for
    /// a=rwx - umask.
    mode: ?u16 = null,

    /// The bits of `mode` that its text decides (the `decided` of mode.zig's
    /// `applyTracked`). Null: as for `mode` written in octal, which leaves an
    /// inherited set-ID bit unless `mode` sets it.
    mode_decided: ?u16 = null,

    /// -v: report each created directory (`Event.created`).
    verbose: bool = false,

    /// The process umask, supplied by the caller (this library never reads or
    /// changes process-wide state).
    umask: u16 = 0o022,
};

pub const Event = union(enum) {
    /// A directory was created (the -v message).
    created: []const u8,

    /// A prefix of the path exists and is not a directory.
    not_a_directory: []const u8,

    /// The final component exists and is not a directory (-p).
    exists: []const u8,

    /// Creating `path` failed.
    create_failed: struct { path: []const u8, errno: sys.E },

    /// Setting the permissions of `path` failed.
    chmod_failed: struct { path: []const u8, errno: sys.E },
};

pub const Observer = common.Observer(Event);

/// Create each directory in turn; problems go to `observer` and the run
/// continues. Returns false when any directory failed.
pub fn run(env: Env, options: Options, dirs: []const []const u8, observer: Observer) bool {
    var ok = true;
    for (dirs) |path| {
        if (!makeOne(env, path, options, observer)) ok = false;
    }
    return ok;
}

/// Create `path` (and with `parents` its missing ancestors). Returns false
/// after reporting an error.
pub fn makeOne(env: Env, path: []const u8, options: Options, observer: Observer) bool {
    _ = env; // only descriptor-level calls are made, through sys
    if (!options.parents) return create(path, path, .final, options, observer);

    const trimmed = trimSlashes(path);
    var from = winpath.rootEnd(trimmed);
    while (winpath.nextSep(trimmed, from)) |sep| {
        const ancestor = trimmed[0..sep];
        var err: sys.E = .SUCCESS;
        if (sys.fileStat(ancestor, true, &err)) |st| {
            if (!st.isDir()) {
                observer.emit(.{ .not_a_directory = ancestor });
                return false;
            }
        } else if (!create(ancestor, ancestor, .ancestor, options, observer)) {
            return false;
        }
        from = sep;
        while (from < trimmed.len and winpath.isSep(trimmed[from])) from += 1;
    }

    var err: sys.E = .SUCCESS;
    if (sys.fileStat(trimmed, true, &err)) |st| {
        if (st.isDir()) return true;
        observer.emit(.{ .exists = path });
        return false;
    }
    // Messages and the call itself keep the trailing separators.
    return create(path, trimmed, .final, options, observer);
}

const Role = enum { ancestor, final };

/// Make one directory. With `parents`, finding it there already is not an
/// error; `lookup` is the name to examine it by then.
fn create(path: []const u8, lookup: []const u8, role: Role, options: Options, observer: Observer) bool {
    var err: sys.E = .SUCCESS;
    // Held open so that the mode is set where the directory was made.
    const spot = dirat.Spot.open(path, &err) orelse {
        observer.emit(.{ .create_failed = .{ .path = path, .errno = err } });
        return false;
    };
    defer spot.close();

    // An ancestor must let us create the next one, whatever the umask says.
    const ancestor_mode: u32 = (0o777 & ~@as(u32, options.umask)) | 0o300;
    const asked: ?Asked = if (role == .final) Asked.of(options) else null;
    const initial: u32 = switch (role) {
        .ancestor => ancestor_mode,
        .final => if (asked) |a| a.initial() else 0o777,
    };

    if (sys.mkdirAt(spot.dir, spot.name, initial)) |e| {
        if (e == .EXIST and options.parents) {
            // Someone else made it, or it is a link. For an ancestor the
            // next step finds out whether it will do.
            var ignored: sys.E = .SUCCESS;
            if (sys.fileStat(lookup, true, &ignored)) |st| {
                if (role == .ancestor or st.isDir()) return true;
            }
            // Otherwise a link that leads nowhere: say that it is in the way.
        }
        observer.emit(.{ .create_failed = .{ .path = path, .errno = e } });
        return false;
    }
    if (options.verbose) observer.emit(.{ .created = path });

    switch (role) {
        // A failure here shows when the next directory cannot be made.
        .ancestor => if (options.umask & 0o300 != 0) {
            _ = spot.setModeKeeping(directory_type, ancestor_mode, mode_mod.set_id_bits);
        },
        .final => if (asked) |a| {
            if (a.apply(spot)) |e| {
                observer.emit(.{ .chmod_failed = .{ .path = path, .errno = e } });
                return false;
            }
        },
    }
    return true;
}

const directory_type: u32 = 0o040000;

/// The mode the caller wants on the final directory.
const Asked = struct {
    mode: u16,
    decided: u16,

    fn of(options: Options) ?Asked {
        const mode = options.mode orelse return null;
        return .{ .mode = mode, .decided = options.mode_decided orelse (mode | ~mode_mod.set_id_bits) };
    }

    /// Set-ID or sticky bits are involved.
    fn special(a: Asked) bool {
        return a.mode & 0o7000 != 0 or a.decided & mode_mod.set_id_bits != 0;
    }

    /// For mkdir(2). While special bits are still to be settled, nobody
    /// else may write.
    fn initial(a: Asked) u32 {
        return if (a.special()) a.mode & 0o1755 else a.mode;
    }

    /// mkdir(2) applies the umask and may drop special bits, so set the mode.
    fn apply(a: Asked, spot: dirat.Spot) ?sys.E {
        var err: sys.E = .SUCCESS;
        const st = sys.fileStatAt(spot.dir, spot.name, false, &err) orelse return err;
        // With special bits, if what was asked of mkdir(2) (plus the special
        // bits the directory got) agrees in every bit the mode text decided,
        // that is the result; the other bits do not come from `mode`.
        if (a.special()) {
            const made: u32 = a.initial() | (st.mode & 0o7000);
            if ((made ^ a.mode) & a.decided & 0o7777 == 0) return spot.setMode(directory_type, made);
        }
        return spot.setModeKeeping(directory_type, a.mode, mode_mod.set_id_bits & ~a.decided);
    }
};

fn trimSlashes(path: []const u8) []const u8 {
    return winpath.trimKeepingRoot(path);
}

test "trimSlashes" {
    try std.testing.expectEqualStrings("a/b", trimSlashes("a/b//"));
    try std.testing.expectEqualStrings("/", trimSlashes("///"));
    try std.testing.expectEqualStrings("a", trimSlashes("a"));
}
