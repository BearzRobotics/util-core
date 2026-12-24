// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! What `install` does around the copying (`copy.zig`): making directories,
//! leaving an unchanged destination alone, stripping, and giving the result its
//! owner and mode.
//!
//! Written from the GNU coreutils manual ("install invocation"), POSIX, the
//! Linux manual pages and the observed behaviour of the previously built
//! program.

const std = @import("std");
const winpath = @import("../winpath.zig");
const common = @import("common.zig");
const copy = @import("../copy.zig");
const quote = @import("../quote.zig");
const sys = @import("../sys.zig");
const dirat = @import("../dirat.zig");

const Allocator = std.mem.Allocator;

pub const Env = common.Env;

pub const Event = copy.Event;

pub const Observer = copy.Observer;

pub const Prompt = copy.Prompt;

pub const Confirm = copy.Confirm;

pub const Sink = copy.Sink;

pub const unset: u32 = std.math.maxInt(u32);

pub const Options = struct {
    /// Program name used in the -v "creating directory" lines.
    name: []const u8 = "install",

    /// Engine options (backups, preserve_timestamps, verbose, ...); the
    /// caller preconfigures the install defaults.
    x: copy.Opts = .{},

    mode: u32 = 0o755,

    dir_mode: u32 = 0o755,

    /// The bits `dir_mode` decides (mode.zig `applyTracked`), all of them
    /// unless -m was given. -d leaves the others of an existing directory as
    /// they are, and a new one the set-ID bits it inherits.
    dir_mode_decided: u32 = 0o7777,

    /// `unset` keeps the current owner/group.
    owner_id: u32 = unset,

    group_id: u32 = unset,

    strip_files: bool = false,

    strip_program: []const u8 = "strip",

    /// -C: skip the copy when the destination already matches.
    copy_only_if_needed: bool = false,
};

pub const Plan = union(enum) {
    /// -d: create each operand as a directory.
    directories,

    /// operands = [from, to]; with `make_ancestors` (-D) the leading
    /// directories of `to` are created.
    file: struct { make_ancestors: bool },

    /// Install every operand into `target`. `target_exists` is false when it
    /// is to be created by -D (`make_ancestors`).
    into_directory: struct { target: []const u8, target_exists: bool, make_ancestors: bool },
};

pub const Error = error{
    OutOfMemory,
    /// GNU exits at once (after the diagnostic) without flushing pending
    /// standard output; the caller should do the same.
    Fatal,
};

/// Run the installation. Returns false when anything failed.
pub fn run(env: Env, options: Options, operands: []const []const u8, plan: Plan, sink: Sink) Error!bool {
    var x = options.x;
    // Two sources of one name must not silently end up as one file.
    x.track_dest = true;
    x.track_src = false;
    var copier: copy.Copier = .init(env, sink, x);
    defer copier.deinit();
    var arena: std.heap.ArenaAllocator = .init(env.gpa);
    defer arena.deinit();
    var job: Job = .{ .c = &copier, .o = &options, .arena = arena.allocator() };

    var ok = true;
    switch (plan) {
        .directories => for (operands) |operand| {
            if (!try job.directory(operand)) ok = false;
        },
        .file => |file| return job.file(operands[0], operands[1], file.make_ancestors),
        .into_directory => |into| for (operands, 0..) |from, i| {
            const trimmed = std.mem.trimEnd(u8, from, winpath.separators);
            const base = trimmed[if (winpath.lastSep(trimmed)) |s| s + 1 else if (winpath.hasDrive(trimmed)) @as(usize, 2) else 0..];
            const to = try copy.joinName(job.arena, into.target, base);
            // The target's directories are made once, for the first source.
            if (!try job.file(from, to, into.make_ancestors and i == 0)) ok = false;
        },
    }
    return ok;
}

const Job = struct {
    c: *copy.Copier,
    o: *const Options,
    arena: Allocator,

    // -------------------------------------------------------- directories

    fn say(job: *Job, path: []const u8) Error!void {
        if (!job.c.x.verbose) return;
        const line = try std.fmt.allocPrint(job.arena, "{s}: creating directory {f}\n", .{ job.o.name, quote.quoteA(path) });
        job.c.emit(.{ .out = line });
    }

    fn fail(job: *Job, what: []const u8, path: []const u8, e: sys.E) bool {
        job.c.errPrint("{s} {f}: {s}", .{ what, quote.quoteA(path), sys.errnoText(e) });
        return false;
    }

    /// Make the missing directories of `path` that something follows, with
    /// mode 0755 (the umask is the caller's to clear).
    fn ancestors(job: *Job, given: []const u8) Error!bool {
        // A trailing separator does not make the last name a directory to make.
        const path = winpath.trimKeepingRoot(given);
        var i = winpath.rootEnd(path);
        while (winpath.nextSep(path, i)) |sep| {
            const prefix = path[0..sep];
            var err: sys.E = .SUCCESS;
            if (sys.fileStatAt(sys.cwdFd(), prefix, true, &err)) |st| {
                if (!st.isDir()) return job.fail("cannot create directory", prefix, .NOTDIR);
            } else if (sys.mkdirAt(sys.cwdFd(), prefix, 0o755)) |e| {
                // Someone else may have made it meanwhile.
                if (e != .EXIST or !isDirectory(prefix)) return job.fail("cannot create directory", path, e);
            } else try job.say(prefix);
            i = sep;
            while (i < path.len and winpath.isSep(path[i])) i += 1;
        }
        return true;
    }

    /// One operand of -d.
    fn directory(job: *Job, operand: []const u8) Error!bool {
        const o = job.o;
        const path = winpath.trimKeepingRoot(operand);
        if (!try job.ancestors(path)) return false;

        var err: sys.E = .SUCCESS;
        if (sys.fileStatAt(sys.cwdFd(), path, true, &err)) |st| {
            if (!st.isDir()) return job.fail("cannot create directory", operand, .EXIST);
        } else {
            // A directory meant for someone else is not open to others
            // before it is theirs.
            const mode = if (o.owner_id != unset or o.group_id != unset) o.dir_mode & 0o700 else o.dir_mode;
            if (sys.mkdirAt(sys.cwdFd(), path, mode)) |e| {
                // GNU's wording when the directory may not be written to.
                if (e == .ACCES) return job.fail("cannot change permissions of", operand, .NOENT);
                if (e != .EXIST or !isDirectory(path)) return job.fail("cannot create directory", operand, e);
            } else try job.say(operand);
        }

        const spot = dirat.Spot.open(path, &err) orelse return job.fail("cannot change permissions of", operand, err);
        defer spot.close();
        const entry = sys.fileStatAt(spot.dir, spot.name, false, &err) orelse return job.fail("cannot change permissions of", operand, err);
        if (job.giveAway(spot)) |e| return job.fail("cannot change owner and permissions of", operand, e);

        const keep = 0o7777 & ~o.dir_mode_decided;
        const failed = if (entry.isLink()) through: {
            const seen = sys.fileStatAt(spot.dir, spot.name, true, &err) orelse break :through err;
            break :through spot.setModeThroughLink(o.dir_mode | (seen.mode & keep), seen);
        } else spot.setModeKeeping(0o040000, o.dir_mode, keep);
        if (failed) |e| return job.fail("cannot change permissions of", operand, e);
        return true;
    }

    /// Set the owner and group asked for, if any, on the name itself.
    fn giveAway(job: *Job, spot: dirat.Spot) ?sys.E {
        const o = job.o;
        if (o.owner_id == unset and o.group_id == unset) return null;
        return sys.chownAtDir(spot.dir, spot.name, o.owner_id, o.group_id, true);
    }

    // --------------------------------------------------------------- files

    fn file(job: *Job, from: []const u8, to: []const u8, make_ancestors: bool) Error!bool {
        const o = job.o;
        if (make_ancestors and !try job.ancestors(to)) return false;
        if (o.copy_only_if_needed and job.unchanged(from, to)) return true;

        // Stripping changes the times again; these are the ones to restore.
        var source: ?sys.FileStat = null;
        if (o.strip_files and job.c.x.preserve_timestamps) {
            var err: sys.E = .SUCCESS;
            source = sys.fileStatAt(sys.cwdFd(), from, true, &err);
        }

        var into_self = false;
        var renamed: ?bool = null;
        if (!job.c.copy(from, to, 0, &into_self, &renamed)) return false;

        if (o.strip_files and !try job.strip(to)) {
            _ = sys.unlinkAt(sys.cwdFd(), to, false);
            return false;
        }

        var err: sys.E = .SUCCESS;
        const spot = dirat.Spot.open(to, &err) orelse return job.fail("cannot change permissions of", to, err);
        defer spot.close();
        if (source) |st| {
            const times: [2]sys.TimeSpec = .{ .{ .sec = st.atime_s, .nsec = st.atime_ns }, .{ .sec = st.mtime_s, .nsec = st.mtime_ns } };
            if (sys.setTimesAt(spot.dir, spot.name, times, true)) |e| return job.fail("cannot set timestamps for", to, e);
        }
        // The owner first: changing it clears set-ID bits.
        if (job.giveAway(spot)) |e| return job.fail("cannot change ownership of", to, e);
        if (spot.setMode(0o100000, o.mode)) |e| return job.fail("cannot change permissions of", to, e);
        return true;
    }

    fn strip(job: *Job, to: []const u8) Error!bool {
        // Not to be taken for an option.
        const name = if (std.mem.startsWith(u8, to, "-")) try std.mem.concat(job.arena, u8, &.{ "./", to }) else to;
        const program = job.o.strip_program;
        // The program writes to the same streams.
        job.c.emit(.flush);
        const succeeded = run_it: {
            const io = job.c.env.io;
            var child = std.process.spawn(io, .{ .argv = &.{ program, name } }) catch {
                job.c.errPrint("cannot run {f}: {s}", .{ quote.quoteA(program), sys.errnoText(.NOENT) });
                break :run_it false;
            };
            const term = child.wait(io) catch break :run_it false;
            break :run_it term == .exited and term.exited == 0;
        };
        if (!succeeded) job.c.errPrint("strip process terminated abnormally", .{});
        return succeeded;
    }

    /// -C: `to` already is what installing `from` would make it.
    fn unchanged(job: *Job, from: []const u8, to: []const u8) bool {
        const o = job.o;
        // A mode with set-ID or sticky bits is always installed anew.
        if (o.mode & ~@as(u32, 0o777) != 0) return false;
        var err: sys.E = .SUCCESS;
        const src = sys.fileStatAt(sys.cwdFd(), from, true, &err) orelse return false;
        const dst = sys.fileStatAt(sys.cwdFd(), to, false, &err) orelse return false;
        if (!src.isReg() or !dst.isReg()) return false;
        if (src.mode & 0o7000 != 0 or dst.mode & 0o7000 != 0) return false;
        if (src.size != dst.size or dst.mode & 0o7777 != o.mode) return false;
        const me = sys.identity();
        if (dst.uid != (if (o.owner_id == unset) me.euid else o.owner_id)) return false;
        if (dst.gid != (if (o.group_id == unset) me.egid else o.group_id)) return false;
        return sameContent(from, to);
    }
};

fn isDirectory(path: []const u8) bool {
    var err: sys.E = .SUCCESS;
    const st = sys.fileStatAt(sys.cwdFd(), path, true, &err) orelse return false;
    return st.isDir();
}

fn sameContent(a: []const u8, b: []const u8) bool {
    var err: sys.E = .SUCCESS;
    const fa = sys.openFd(a, sys.O.RDONLY, 0, &err) orelse return false;
    defer _ = sys.closeFd(fa);
    const fb = sys.openFd(b, sys.O.RDONLY, 0, &err) orelse return false;
    defer _ = sys.closeFd(fb);
    var buf_a: [16 * 1024]u8 = undefined;
    var buf_b: [16 * 1024]u8 = undefined;
    while (true) {
        const na = fill(fa, &buf_a) orelse return false;
        const nb = fill(fb, &buf_b) orelse return false;
        if (!std.mem.eql(u8, buf_a[0..na], buf_b[0..nb])) return false;
        if (na < buf_a.len) return true;
    }
}

/// Read until `buf` is full or the file ends. Null when reading fails.
fn fill(fd: sys.Handle, buf: []u8) ?usize {
    var n: usize = 0;
    var err: sys.E = .SUCCESS;
    while (n < buf.len) {
        const got = sys.readFd(fd, buf[n..], &err) orelse return null;
        if (got == 0) break;
        n += got;
    }
    return n;
}
