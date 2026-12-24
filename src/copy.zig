// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The copy engine behind cp, mv and install.
//!
//! Written from POSIX.1-2024 (cp, mv), the GNU coreutils manual, the Linux man
//! pages and the observed behaviour of the installed and previously built
//! programs. No GNU source code was read while writing it.
//!
//! One source goes through these steps: for a move, try to rename it; look at
//! the source and at what has the destination's name; decide whether anything
//! is to be done (-n, same file, -u, -i, file types); get the old destination
//! out of the way (backup or removal); then link, rename or create, and give
//! the result its attributes.
//!
//! The rule that keeps a move safe: the caller removes the source of every
//! move that returns true without setting `rename_succeeded`, so a path that
//! returns true must either have copied everything or set it.

const std = @import("std");
const winpath = @import("winpath.zig");
const builtin = @import("builtin");
const common = @import("lib/common.zig");
const quote = @import("quote.zig");
const sys = @import("sys.zig");
const posixacl = @import("posixacl.zig");
const dirat = @import("dirat.zig");
const replacelink = @import("replacelink.zig");
const backup = @import("backup.zig");

const Allocator = std.mem.Allocator;
const E = sys.E;

pub const Interactive = enum { unspecified, always_yes, always_skip, ask_user };

pub const Update = enum { all, none, none_fail, older };

pub const Sparse = enum { never, auto, always };

pub const Reflink = enum { auto, always, never };

pub const Deref = enum { undefined, never, command_line, always };

pub const Env = common.Env;

/// What the engine reports. The caller routes it; the text of `diag` is the
/// GNU diagnostic without the program-name prefix.
pub const Event = union(enum) {
    /// Standard output text (the -v / --debug lines), newline included.
    out: []const u8,

    /// Pending standard output must be written before the next prompt or
    /// diagnostic so the streams interleave as GNU's do.
    flush,

    /// A diagnostic (error or warning) for standard error.
    diag: []const u8,
};

pub const Observer = common.Observer(Event);

/// A question the engine needs answered.
pub const Prompt = struct {
    kind: enum {
        /// "overwrite FILE?"
        overwrite,
        /// "replace FILE, overriding mode MMMM (perms)?"
        replace_override,
        /// "unwritable FILE (mode MMMM, perms); try anyway?"
        unwritable,
    },

    path: []const u8,

    /// Permission bits of the existing destination (octal digits are 0o7777).
    mode: u32 = 0,

    /// The nine rwx characters of the mode.
    perms: [9]u8 = undefined,
};

/// Answers prompts; true means yes. Without one every prompt is answered no.
pub const Confirm = struct {
    context: ?*anyopaque = null,

    func: *const fn (context: ?*anyopaque, prompt: Prompt) bool,
};

pub const Sink = struct {
    observer: Observer = .{},

    confirm: ?Confirm = null,
};

pub const Opts = struct {
    /// Names in messages are shown for a UTF-8 locale (`cli.utf8Locale`):
    /// printable characters as they are, not escaped byte by byte.
    utf8: bool = false,

    backup_type: backup.Type = .none,

    dereference: Deref = .undefined,

    interactive: Interactive = .unspecified,

    update: Update = .all,

    sparse: Sparse = .auto,

    reflink: Reflink = .auto,

    move_mode: bool = false,

    /// With `move_mode`: swap the source and the destination (mv --exchange).
    exchange: bool = false,

    install_mode: bool = false,

    no_copy: bool = false,

    recursive: bool = false,

    copy_as_regular: bool = true,

    hard_link: bool = false,

    symbolic_link: bool = false,

    one_file_system: bool = false,

    unlink_dest_before_opening: bool = false,

    unlink_dest_after_failed_open: bool = false,

    preserve_ownership: bool = false,

    preserve_links: bool = false,

    preserve_mode: bool = false,

    preserve_timestamps: bool = false,

    /// Carry over the extended attributes (cp --preserve=xattr, -a; mv).
    preserve_xattr: bool = false,

    explicit_no_preserve_mode: bool = false,

    require_preserve: bool = false,

    data_copy_required: bool = true,

    set_mode: bool = false,

    mode: u32 = 0,

    verbose: bool = false,

    debug: bool = false,

    keep_directory_symlink: bool = false,

    stdin_tty: bool = false,

    /// Process umask, read once by the caller.
    umask: u32 = 0o022,

    /// Simple backup suffix (the caller resolves -S / SIMPLE_BACKUP_SUFFIX).
    backup_suffix: []const u8 = "~",

    open_dangling_dest_symlink: bool = false,

    last_file: bool = false,

    /// Set by `mv`: the rename(2) errno already known (-1 = not tried).
    rename_errno: i32 = -1,

    chown_privileges: bool = false,

    owner_privileges: bool = false,

    track_dest: bool = false,

    track_src: bool = false,
};

/// How the walk reaches a source or a destination: `name` in the open
/// directory `dir`, or, for a command-line operand (null), by its path from
/// the current directory. Every access goes through this, so that renaming
/// directories inside either tree cannot send the copy elsewhere, and so that
/// neither is limited by PATH_MAX. Path strings are for messages and name
/// comparisons.
pub const Entry = struct {
    dir: ?*dirat.Level,

    name: []const u8,

    fn path(name: []const u8) Entry {
        return .{ .dir = null, .name = name };
    }

    // Asked for each time: a level can be closed and reopened while the walk
    // is below it.
    fn fd(e: Entry) sys.Handle {
        return dirat.fdOf(e.dir);
    }

    fn stat(e: Entry, follow: bool, err: *E) ?sys.FileStat {
        return sys.fileStatAt(e.fd(), e.name, follow, err);
    }

    /// The same directory, another name.
    fn sibling(e: Entry, name: []const u8) Entry {
        return .{ .dir = e.dir, .name = name };
    }

    fn spot(e: Entry) dirat.Spot {
        return .{ .dir = e.fd(), .name = e.name };
    }
};

const DevIno = struct { dev: u64, ino: u64 };

fn idOf(st: sys.FileStat) DevIno {
    return .{ .dev = dirat.devOf(st), .ino = st.ino };
}

/// Whether two results describe one file. Windows has inode numbers (file
/// indexes) but gives devices such as NUL the number 0, which matches nothing.
fn sameInode(a: sys.FileStat, b: sys.FileStat) bool {
    if (builtin.os.tag == .windows and a.ino == 0) return false;
    return a.ino == b.ino and dirat.devOf(a) == dirat.devOf(b);
}

/// A source directory the walk is inside.
const Ancestor = struct {
    up: ?*const Ancestor,
    id: DevIno,
    /// Device of the operand, for -x.
    root_dev: u64,
};

/// One thing to be copied or moved.
const Item = struct {
    src: Entry,
    dst: Entry,
    src_name: []const u8,
    dst_name: []const u8,
    /// Null for a command-line operand.
    parent: ?*const Ancestor,

    fn top(it: Item) bool {
        return it.parent == null;
    }
};

/// What has the destination's name.
const Target = struct {
    /// Nothing does: create exclusively.
    new: bool,
    /// What does, as the following steps are to see it. Null when `new`, and
    /// for a looping link that -f is going to remove.
    st: ?sys.FileStat = null,
    /// `st` is the directory a symbolic link leads to, to be copied into.
    through_link: bool = false,
};

const Backup = struct {
    /// Relative to the destination's directory, like `Item.dst.name`.
    name: []const u8,
    /// For messages.
    full: []const u8,
};

const Made = enum {
    ok,
    /// Nothing usable was created: a backup is put back.
    failed,
    /// A directory was created and filled in part: it stays.
    partly,
};

const buffer_size = 128 * 1024;

pub const Copier = struct {
    env: Env,

    sink: Sink,

    x: Opts,

    arena: std.heap.ArenaAllocator,

    gpa: Allocator,

    top_src: []const u8 = "",

    top_dst: []const u8 = "",

    umask: u32 = 0,

    /// Source dev/ino -> the destination it was first copied to, so that later
    /// names of the same file become links to that copy.
    copied: std.AutoHashMap(DevIno, []const u8),

    /// What this run has put at command-line destinations, so that a second
    /// operand does not silently destroy what a first one just made.
    dest_info: std.AutoHashMap(DevIno, std.ArrayList([]const u8)),

    /// Command-line sources seen, with the destinations they were given.
    src_info: std.AutoHashMap(DevIno, std.ArrayList([]const u8)),

    /// The first directory created for each operand: meeting one as a source
    /// means a directory is being copied into itself.
    made_dirs: std.AutoHashMap(DevIno, void),
    /// Whether the current operand has put its one there.
    made_one: bool = false,

    buffer: ?[]u8 = null,

    pub fn init(env: Env, sink: Sink, x: Opts) Copier {
        return .{
            .env = env,
            .sink = sink,
            .x = x,
            .arena = .init(env.gpa),
            .gpa = env.gpa,
            .umask = x.umask,
            .copied = .init(env.gpa),
            .dest_info = .init(env.gpa),
            .src_info = .init(env.gpa),
            .made_dirs = .init(env.gpa),
        };
    }

    pub fn deinit(c: *Copier) void {
        c.copied.deinit();
        c.dest_info.deinit();
        c.src_info.deinit();
        c.made_dirs.deinit();
        if (c.buffer) |b| c.gpa.free(b);
        c.arena.deinit();
    }

    pub fn emit(c: *Copier, ev: Event) void {
        c.sink.observer.emit(ev);
    }

    /// `name` as GNU's quoteaf shows it in this locale.
    pub fn qa(c: *const Copier, name: []const u8) quote.Quoted {
        return .{ .name = name, .always = true, .utf8 = c.x.utf8 };
    }

    /// `name` as GNU's quotef shows it in this locale.
    pub fn qn(c: *const Copier, name: []const u8) quote.Quoted {
        return .{ .name = name, .utf8 = c.x.utf8 };
    }

    pub fn errPrint(c: *Copier, comptime fmt: []const u8, args: anytype) void {
        c.emit(.flush);
        const text = std.fmt.allocPrint(c.gpa, fmt, args) catch return c.emit(.{ .diag = "memory exhausted" });
        defer c.gpa.free(text);
        c.emit(.{ .diag = text });
    }

    /// copy(): one command-line source.
    pub fn copy(c: *Copier, src_name: []const u8, dst_name: []const u8, nonexistent_dst: i32, copy_into_self: *bool, rename_succeeded: *?bool) bool {
        return c.copyAt(src_name, .path(dst_name), dst_name, nonexistent_dst, copy_into_self, rename_succeeded);
    }

    /// `copy` to a destination that is reached at `dst`, for a caller that
    /// holds the destination's directory open (cp --parents). `dst_name` is
    /// its path, for messages.
    pub fn copyAt(c: *Copier, src_name: []const u8, dst: Entry, dst_name: []const u8, nonexistent_dst: i32, copy_into_self: *bool, rename_succeeded: *?bool) bool {
        c.top_src = src_name;
        c.top_dst = dst_name;
        copy_into_self.* = false;
        c.made_one = false;
        var item: Item = .{ .src = .path(src_name), .dst = dst, .src_name = src_name, .dst_name = dst_name, .parent = null };
        // An empty destination operand stands for the current directory,
        // except where a file would be created under it (see openTarget).
        if (builtin.os.tag != .windows and dst.name.len == 0) item.dst.name = ".";
        return c.one(item, nonexistent_dst, copy_into_self, rename_succeeded);
    }

    // ------------------------------------------------------------- reporting

    fn say(c: *Copier, comptime fmt: []const u8, args: anytype) void {
        const text = std.fmt.allocPrint(c.gpa, fmt, args) catch return;
        defer c.gpa.free(text);
        c.emit(.{ .out = text });
    }

    /// "WHAT 'NAME': error", and false for the caller to return.
    fn fail(c: *Copier, what: []const u8, name: []const u8, e: E) bool {
        c.errPrint("{s} {f}: {s}", .{ what, c.qa(name), sys.errnoText(e) });
        return false;
    }

    fn outOfMemory(c: *Copier) bool {
        c.errPrint("memory exhausted", .{});
        return false;
    }

    fn sayCopy(c: *Copier, it: Item, saved: ?Backup) void {
        if (!c.x.verbose) return;
        const verb: []const u8 = if (c.x.move_mode) "copied " else "";
        c.sayPair(verb, it, saved);
    }

    fn sayPair(c: *Copier, verb: []const u8, it: Item, saved: ?Backup) void {
        if (saved) |b| {
            c.say("{s}{f} -> {f} (backup: {f})\n", .{ verb, c.qa(it.src_name), c.qa(it.dst_name), c.qa(b.full) });
        } else c.say("{s}{f} -> {f}\n", .{ verb, c.qa(it.src_name), c.qa(it.dst_name) });
    }

    fn sayRemoved(c: *Copier, name: []const u8) void {
        if (c.x.verbose) c.say("removed {f}\n", .{c.qa(name)});
    }

    /// Nothing is to be done for `it`, and that is not a failure. A move must
    /// then leave the source alone. Below the operand there is no way to say
    /// so, and a move reports failure instead, which keeps the whole source.
    fn leave(c: *Copier, it: Item, rename_succeeded: ?*?bool) bool {
        if (rename_succeeded) |r| r.* = true;
        return it.top() or !c.x.move_mode;
    }

    // ------------------------------------------------------------ one source

    fn one(c: *Copier, it: Item, nonexistent_dst: i32, into_self: *bool, rename_succeeded: ?*?bool) bool {
        const x = &c.x;
        var target: Target = .{ .new = nonexistent_dst > 0 };

        // A move first just tries to rename without replacing anything: then
        // there is nothing to examine. The caller's own attempt answers for
        // the whole tree, so that a move already found to cross file systems
        // does not try again for every file; otherwise each file is tried,
        // which also finds the mounts of the destination's file system.
        var renaming: ?E = .XDEV;
        if (x.move_mode and !x.exchange) {
            if (x.rename_errno >= 0) {
                renaming = if (x.rename_errno == 0) null else @fromBackingInt(@intCast(x.rename_errno));
            } else renaming = sys.renameAt(it.src.fd(), it.src.name, it.dst.fd(), it.dst.name, sys.RENAME_NOREPLACE);
            if (renaming == null) return c.renamed(it, null, rename_succeeded);
            // The empty name was refused; "." is there.
            if (it.dst_name.len == 0 and it.dst.name.len != 0 and renaming == .NOENT) renaming = .EXIST;
        }

        const follow = x.dereference == .always or (it.top() and x.dereference == .command_line);
        var err: E = .SUCCESS;
        const st = it.src.stat(follow, &err) orelse return c.fail("cannot stat", it.src_name, err);

        if (st.isDir() and !x.recursive) {
            const why: []const u8 = if (x.install_mode) "" else "-r not specified; ";
            c.errPrint("{s}omitting directory {f}", .{ why, c.qa(it.src_name) });
            return false;
        }

        // An operand copied twice to one name. A file counts however it fared;
        // a directory, and anything being moved, only once copying starts.
        const noted = it.top() and (st.isDir() or (x.track_src and x.backup_type == .none));
        if (noted) {
            if (listed(&c.src_info, idOf(st), it.dst_name)) {
                const kind: []const u8 = if (st.isDir()) "directory" else "file";
                c.errPrint("warning: source {s} {f} specified more than once", .{ kind, c.qa(it.src_name) });
                return c.leave(it, rename_succeeded);
            }
            if (!x.move_mode and !st.isDir()) c.list(&c.src_info, idOf(st), it.dst_name) catch return c.outOfMemory();
        }

        // Whether data is read from the source, and so whether writing goes
        // through a link at the destination. Every other way of making the
        // destination deals with the name itself.
        const reads = st.isReg() or (x.copy_as_regular and !st.isDir() and !st.isLink());
        const follow_dst = reads and !(x.move_mode or x.symbolic_link or x.hard_link or
            x.backup_type != .none or x.unlink_dest_before_opening);

        // --keep-directory-symlink (heeded with --copy-contents) copies into
        // the directory a link leads to.
        const into_link = st.isDir() and x.keep_directory_symlink and x.copy_as_regular;

        if (!target.new) {
            // The caller saw nothing there; the exclusive create will notice
            // if that is no longer so.
            if (nonexistent_dst < 0 and follow_dst) {
                target.new = true;
            } else if (it.dst.stat(follow_dst or into_link, &err)) |found| {
                target.st = found;
                if (into_link and found.isDir()) {
                    const own = it.dst.stat(false, &err);
                    target.through_link = own != null and own.?.isLink();
                }
            } else if (err == .NOENT) {
                target.new = true;
            } else if (!(err == .LOOP and follow_dst and x.unlink_dest_after_failed_open)) {
                return c.fail("cannot stat", it.dst_name, err);
            }
        }

        if (target.st != null) {
            if (c.decide(it, st, &target, follow, follow_dst, rename_succeeded)) |answer| return answer;
        }

        // A link this run has just made must not decide where data goes.
        if (it.top() and follow_dst and c.dest_info.count() != 0) {
            if (it.dst.stat(false, &err)) |own| {
                if (own.isLink() and listed(&c.dest_info, idOf(own), it.dst_name)) {
                    c.errPrint("will not copy {f} through just-created symlink {f}", .{ c.qa(it.src_name), c.qa(it.dst_name) });
                    return false;
                }
            }
        }

        if (x.move_mode and x.exchange) return c.exchange(it, target.new, rename_succeeded);

        var saved: ?Backup = null;
        if (target.st) |old| {
            // Only a move puts a whole directory aside; a copy merges into it.
            // Nor is anything set aside for a source called "." or "..".
            if (x.backup_type != .none and (x.move_mode or !old.isDir()) and !isDots(baseName(it.src.name))) {
                if (x.backup_type != .numbered and c.backupIsSource(it)) {
                    const verb: []const u8 = if (x.move_mode) "moved" else "copied";
                    c.errPrint("backing up {f} might destroy source;  {f} not {s}", .{ c.qa(it.dst_name), c.qa(it.src_name), verb });
                    return false;
                }
                if (backup.backupRename(c.env, x.backup_suffix, c.arena.allocator(), it.dst.fd(), it.dst.name, x.backup_type, &err)) |name| {
                    const prefix = it.dst_name[0 .. it.dst_name.len - it.dst.name.len];
                    const full = std.mem.concat(c.arena.allocator(), u8, &.{ prefix, name }) catch return c.outOfMemory();
                    saved = .{ .name = name, .full = full };
                    target = .{ .new = true };
                } else if (err != .NOENT) {
                    return c.fail("cannot backup", it.dst_name, err);
                } else target = .{ .new = true };
            } else if (!x.move_mode and !old.isDir() and (x.unlink_dest_before_opening or
                (x.preserve_links and old.nlink > 1) or
                (!follow and !st.isReg() and x.data_copy_required)))
            {
                if (!c.cloneWouldWork(it, st, follow)) return false;
                if (sys.unlinkAt(it.dst.fd(), it.dst.name, false)) |e| {
                    if (e != .NOENT) return c.fail("cannot remove", it.dst_name, e);
                }
                c.sayRemoved(it.dst_name);
                target = .{ .new = true };
            }
        }

        // Another name of a file already copied?
        var earlier: ?[]const u8 = null;
        var recorded = false;
        const several = st.nlink > 1 or follow;
        if (st.isDir()) {
            // Only operands are recorded, but one met again anywhere (as
            // through a bind mount) is noticed.
            if (it.top()) {
                earlier = c.remember(st, it.dst_name, &recorded) catch return c.outOfMemory();
            } else earlier = c.copied.get(idOf(st));
        } else if (x.move_mode and st.nlink == 1) {
            earlier = c.copied.get(idOf(st));
        } else if (x.preserve_links and several) {
            earlier = c.remember(st, it.dst_name, &recorded) catch return c.outOfMemory();
        }

        var made: Made = .ok;
        if (st.isDir() and c.made_dirs.contains(idOf(st))) {
            // The copy has reached its own output.
            c.errPrint("cannot copy a directory, {f}, into itself, {f}", .{ c.qa(c.top_src), c.qa(c.top_dst) });
            into_self.* = true;
            made = .failed;
        } else if (earlier != null and st.isDir() and !follow and !x.hard_link) {
            c.errPrint("will not create hard link {f} to directory {f}", .{ c.qa(it.dst_name), c.qa(earlier.?) });
            made = .failed;
        } else if (earlier != null and !st.isDir() and !x.hard_link) {
            // The linked name gets no line of its own when moving.
            if (!x.move_mode) c.sayCopy(it, saved);
            if (c.linkEarlier(earlier.?, it, follow)) c.noteDestination(it) else made = .failed;
        } else {
            if (x.move_mode) {
                // The name is taken: replace it, which rename does atomically.
                if (renaming == .EXIST) renaming = sys.renameAt(it.src.fd(), it.src.name, it.dst.fd(), it.dst.name, 0);
                const e = renaming orelse return c.renamed(it, saved, rename_succeeded);
                if (e == .INVAL) {
                    c.errPrint("cannot move {f} to a subdirectory of itself, {f}", .{ c.qa(c.top_src), c.qa(c.top_dst) });
                    into_self.* = true;
                    return true;
                }
                if (e != .XDEV or x.no_copy) {
                    if (recorded) _ = c.copied.remove(idOf(st));
                    // These say something about what is there already.
                    switch (e) {
                        .EXIST, .NOTEMPTY, .ISDIR, .DQUOT, .NOSPC, .MLINK, .TXTBSY => return c.fail("cannot overwrite", it.dst_name, e),
                        else => c.errPrint("cannot move {f} to {f}: {s}", .{ c.qa(it.src_name), c.qa(it.dst_name), sys.errnoText(e) }),
                    }
                    return false;
                }
                // Across file systems the destination is removed first and
                // then written afresh; the source stays until all of it has
                // arrived.
                if (sys.unlinkAt(it.dst.fd(), it.dst.name, st.isDir())) |ue| {
                    if (ue != .NOENT) {
                        c.errPrint("inter-device move failed: {f} to {f}; unable to remove target: {s}", .{ c.qa(it.src_name), c.qa(it.dst_name), sys.errnoText(ue) });
                        if (recorded) _ = c.copied.remove(idOf(st));
                        return false;
                    }
                }
                target = .{ .new = true };
            }
            if (noted and (st.isDir() or x.move_mode)) c.list(&c.src_info, idOf(st), it.dst_name) catch return c.outOfMemory();
            if (st.isDir()) {
                made = c.directory(it, st, target, follow, into_self);
            } else {
                c.sayCopy(it, saved);
                made = c.file(it, st, &target, follow, reads, follow_dst);
            }
        }

        if (rename_succeeded) |r| {
            if (x.move_mode) r.* = false;
        }
        if (made == .ok) return true;
        // A directory that arrived in part stays on record, and its backup
        // stays where it is.
        if (made == .failed) {
            if (recorded) _ = c.copied.remove(idOf(st));
            c.restore(it, saved);
        }
        return false;
    }

    fn renamed(c: *Copier, it: Item, saved: ?Backup, rename_succeeded: ?*?bool) bool {
        if (c.x.verbose) c.sayPair("renamed ", it, saved);
        c.noteDestination(it);
        if (rename_succeeded) |r| r.* = true;
        return true;
    }

    fn exchange(c: *Copier, it: Item, nothing_there: bool, rename_succeeded: ?*?bool) bool {
        if (rename_succeeded) |r| r.* = true;
        // Said without asking: across file systems the kernel would not get as
        // far as noticing that there is nothing to exchange with.
        const failure: ?E = if (nothing_there) .NOENT else sys.renameAt(it.src.fd(), it.src.name, it.dst.fd(), it.dst.name, sys.RENAME_EXCHANGE);
        const e = failure orelse {
            if (c.x.verbose) c.say("exchanged {f} <-> {f}\n", .{ c.qa(it.src_name), c.qa(it.dst_name) });
            return true;
        };
        // EINVAL also means a file system that cannot exchange.
        const why: []const u8 = if (e != .INVAL)
            sys.errnoText(e)
        else if (isInside(it.src, it.dst) or isInside(it.dst, it.src))
            "one is inside the other"
        else
            sys.errnoText(.OPNOTSUPP);
        c.errPrint("cannot exchange {f} and {f}: {s}", .{ c.qa(it.src_name), c.qa(it.dst_name), why });
        return false;
    }

    /// The destination exists. Null to go on and replace or merge into it,
    /// else what `one` returns.
    fn decide(c: *Copier, it: Item, st: sys.FileStat, target: *Target, follow: bool, follow_dst: bool, rename_succeeded: ?*?bool) ?bool {
        const x = &c.x;
        // A copied directory merges with an existing one, so the questions of
        // whether to overwrite are asked about its files instead.
        const overwrites = !st.isDir() or x.move_mode;

        if (overwrites and (x.update == .none or x.update == .none_fail)) {
            if (x.update == .none_fail) {
                c.errPrint("not replacing {f}", .{c.qa(it.dst_name)});
                if (rename_succeeded) |r| r.* = true;
                return false;
            }
            if (x.debug) c.say("skipped {f}\n", .{c.qa(it.dst_name)});
            return c.leave(it, rename_succeeded);
        }

        var err: E = .SUCCESS;
        const old = target.st.?;

        // Under -n nothing in a directory is overwritten, so even copying one
        // onto itself is harmless and not remarked on.
        const keeps = !overwrites and (x.update == .none or x.update == .none_fail);

        if (!keeps) switch (c.compare(it, st, old, follow_dst or target.through_link)) {
            .distinct => {},
            .nothing_to_do => return c.leave(it, rename_succeeded),
            .refuse => {
                c.errPrint("{f} and {f} are the same file", .{ c.qa(it.src_name), c.qa(it.dst_name) });
                return false;
            },
        };

        if (x.update == .older and !st.isDir() and !newer(st, old)) {
            if (x.debug) c.say("skipped {f}\n", .{c.qa(it.dst_name)});
            const kept = c.leave(it, rename_succeeded);
            // What is already there stands for this file: another name of it
            // met later is linked here, even without --preserve=links.
            var recorded = false;
            const earlier = c.remember(st, it.dst_name, &recorded) catch return c.outOfMemory();
            if (earlier) |e| return c.linkEarlier(e, it, follow) and kept;
            return kept;
        }

        if (overwrites and !c.confirmed(it, old)) {
            if (rename_succeeded) |r| r.* = true;
            return false;
        }

        if (x.move_mode and x.exchange) return null;

        if (st.isDir() != old.isDir() and x.backup_type == .none) {
            if (st.isDir()) {
                c.errPrint("cannot overwrite non-directory {f} with directory {f}", .{ c.qa(it.dst_name), c.qa(it.src_name) });
            } else c.errPrint("cannot overwrite directory {f} with non-directory {f}", .{ c.qa(it.dst_name), c.qa(it.src_name) });
            return false;
        }

        if (it.top() and !st.isDir() and x.backup_type != .numbered and c.dest_info.count() != 0) {
            if (it.dst.stat(false, &err)) |own| {
                // A just-made link that would be written through is reported
                // by the caller.
                if (!(follow_dst and own.isLink()) and listed(&c.dest_info, idOf(own), it.dst_name)) {
                    c.errPrint("will not overwrite just-created {f} with {f}", .{ c.qa(it.dst_name), c.qa(it.src_name) });
                    return false;
                }
            }
        }
        return null;
    }

    /// -i, and mv's question about a destination that cannot be written.
    fn confirmed(c: *Copier, it: Item, old: sys.FileStat) bool {
        const x = &c.x;
        const asks = x.interactive == .ask_user;
        const may_ask = x.move_mode and x.interactive == .unspecified and x.stdin_tty;
        if (!asks and !may_ask) return true;
        const unwritable = !old.isLink() and sys.accessAt(it.dst.fd(), it.dst.name, 2) != null;
        if (!asks and !unwritable) return true;

        var prompt: Prompt = .{ .kind = .overwrite, .path = it.dst_name, .mode = old.mode & 0o7777 };
        if (unwritable) {
            const replaces = x.move_mode or x.unlink_dest_before_opening or x.unlink_dest_after_failed_open;
            prompt.kind = if (replaces) .replace_override else .unwritable;
        }
        var chars: [10]u8 = undefined;
        modeChars(old.mode, &chars);
        prompt.perms = chars[0..9].*;
        c.emit(.flush);
        const confirm = c.sink.confirm orelse return false;
        return confirm.func(confirm.context, prompt);
    }

    // ------------------------------------------------------------- same file

    const Sameness = enum {
        distinct,
        /// Going on would destroy the source.
        refuse,
        /// The destination already is what was asked for.
        nothing_to_do,
    };

    /// Whether replacing `old` (at the destination) would harm the source.
    /// What counts depends on how the destination is going to be made: writing
    /// into a file reaches every name and link that leads to it, removing or
    /// renaming a name only affects that name.
    fn compare(c: *Copier, it: Item, st: sys.FileStat, old: sys.FileStat, follow_dst: bool) Sameness {
        const x = &c.x;
        var err: E = .SUCCESS;
        // The names themselves.
        const src_own = it.src.stat(false, &err) orelse st;
        const dst_own = if (!follow_dst) old else it.dst.stat(false, &err) orelse old;

        if (x.move_mode) {
            if (sameEntry(it.src, it.dst)) return if (sameInode(src_own, dst_own)) .refuse else .distinct;
            // The old destination survives under its backup name.
            if (x.backup_type != .none) return .distinct;
            // Renaming a link over the very name it leads to would lose the
            // file; another name of that file may be replaced.
            if (st.isLink() and !dst_own.isLink()) {
                return if (leadsToInode(it.src, dst_own) and c.leadsTo(it.src, it.dst)) .refuse else .distinct;
            }
            if (!sameInode(src_own, dst_own)) return .distinct;
            // Windows names that differ in case only are one name, and the
            // move is how it gets respelled.
            if (builtin.os.tag == .windows and src_own.nlink == 1 and differOnlyInCase(it.src.name, it.dst.name)) return .distinct;
            return .refuse;
        }

        if (x.hard_link) {
            if (sameInode(st, dst_own)) return .nothing_to_do;
            if (st.isLink() and !dst_own.isLink() and leadsToInode(it.src, dst_own)) return .nothing_to_do;
            return .distinct;
        }

        if (x.backup_type != .none or x.unlink_dest_before_opening) {
            // Only the name is moved aside or removed. The source is lost if
            // it is that name, or is a link that is read through it.
            if (!st.isLink() and src_own.isLink()) {
                return if (sameInode(st, dst_own)) .refuse else .distinct;
            }
            if (sameEntry(it.src, it.dst)) return if (sameInode(st, dst_own)) .refuse else .distinct;
            if (x.backup_type != .none) return .distinct;
            if (!st.isLink()) {
                // A file with a single link seen under two names is one name
                // reached twice, as through a bind mount.
                return if (sameInode(st, dst_own) and dst_own.nlink == 1) .refuse else .distinct;
            }
            if (!dst_own.isLink()) return if (leadsToInode(it.src, dst_own)) .refuse else .distinct;
            return if (sameInode(src_own, dst_own)) .nothing_to_do else .distinct;
        }

        if (x.symbolic_link) {
            if (st.isLink() and sameEntry(it.src, it.dst)) return .refuse;
            if (dst_own.isLink()) return if (st.isLink() and sameInode(src_own, dst_own)) .nothing_to_do else .distinct;
            if (sameInode(st, dst_own)) return .refuse;
            return if (st.isLink() and leadsToInode(it.src, dst_own)) .refuse else .distinct;
        }

        if (follow_dst) {
            return if (leadsToInode(it.src, old)) .refuse else .distinct;
        }

        // A link, directory or special file made anew at the destination.
        if (sameEntry(it.src, it.dst)) return .refuse;
        if (!old.isLink()) {
            return if (leadsToInode(it.src, old)) .refuse else .distinct;
        }
        if (st.isDir()) {
            const through = it.dst.stat(true, &err) orelse return .distinct;
            return if (sameInode(st, through)) .refuse else .distinct;
        }
        return if (st.isLink() and sameInode(src_own, old)) .nothing_to_do else .distinct;
    }

    /// Whether the links starting at `start` end at the directory entry `dst`.
    fn leadsTo(c: *Copier, start: Entry, dst: Entry) bool {
        const arena = c.arena.allocator();
        var name = start.name;
        var buf: [4096]u8 = undefined;
        // The kernel's own limit on a chain of links.
        for (0..40) |_| {
            var err: E = .SUCCESS;
            const st = sys.fileStatAt(start.fd(), name, false, &err) orelse return false;
            if (!st.isLink()) return sameEntry(start.sibling(name), dst);
            const n = sys.readlinkAt(start.fd(), name, &buf, &err) orelse return false;
            const to = buf[0..n];
            const keep = if (winpath.rootEnd(to) > 0) 0 else dirLength(name);
            // Out of memory counts as leading there: the answer that keeps
            // the file.
            name = std.mem.concat(arena, u8, &.{ name[0..keep], to }) catch return true;
        }
        return false;
    }

    fn backupIsSource(c: *Copier, it: Item) bool {
        const src_base = baseName(it.src.name);
        const dst_base = baseName(it.dst.name);
        const suffix = c.x.backup_suffix;
        if (src_base.len != dst_base.len + suffix.len) return false;
        if (!std.mem.startsWith(u8, src_base, dst_base) or !std.mem.endsWith(u8, src_base, suffix)) return false;
        const name = std.mem.concat(c.arena.allocator(), u8, &.{ winpath.trimKeepingRoot(it.dst.name), suffix }) catch return true;
        var err: E = .SUCCESS;
        const a = it.src.stat(true, &err) orelse return false;
        const b = sys.fileStatAt(it.dst.fd(), name, true, &err) orelse return false;
        return sameInode(a, b);
    }

    // ----------------------------------------------------------- bookkeeping

    fn listed(map: *const std.AutoHashMap(DevIno, std.ArrayList([]const u8)), id: DevIno, name: []const u8) bool {
        const names = map.get(id) orelse return false;
        for (names.items) |n| if (std.mem.eql(u8, n, name)) return true;
        return false;
    }

    fn list(c: *Copier, map: *std.AutoHashMap(DevIno, std.ArrayList([]const u8)), id: DevIno, name: []const u8) !void {
        const entry = try map.getOrPut(id);
        if (!entry.found_existing) entry.value_ptr.* = .empty;
        const arena = c.arena.allocator();
        try entry.value_ptr.append(arena, try arena.dupe(u8, name));
    }

    fn noteDestination(c: *Copier, it: Item) void {
        if (!c.x.track_dest or !it.top()) return;
        var err: E = .SUCCESS;
        const st = it.dst.stat(false, &err) orelse return;
        c.list(&c.dest_info, idOf(st), it.dst_name) catch {
            _ = c.outOfMemory();
        };
    }

    /// The destination `st` was copied to before; else null, and `dst_name` is
    /// recorded (`recorded` is set, to take it back if the copy fails).
    fn remember(c: *Copier, st: sys.FileStat, dst_name: []const u8, recorded: *bool) !?[]const u8 {
        if (builtin.os.tag == .windows and st.ino == 0) return null;
        const entry = try c.copied.getOrPut(idOf(st));
        if (entry.found_existing) return entry.value_ptr.*;
        errdefer _ = c.copied.remove(idOf(st));
        entry.value_ptr.* = try c.arena.allocator().dupe(u8, dst_name);
        recorded.* = true;
        return null;
    }

    /// linkat, replacing an existing destination when `force`; `replaced` says
    /// that one was.
    fn link(c: *Copier, from: Entry, to: Entry, follow: bool, force: bool, replaced: *bool) ?E {
        replaced.* = false;
        const e = sys.linkAt(from.fd(), from.name, to.fd(), to.name, follow) orelse return null;
        if (e != .EXIST or !force) return e;
        var err: E = .SUCCESS;
        if (from.stat(follow, &err)) |a| {
            if (to.stat(false, &err)) |b| {
                if (sameInode(a, b)) return null;
            }
        }
        const kind: replacelink.Kind = .{ .hard = .{ .follow = follow, .source_dir = from.fd() } };
        if (replacelink.replace(c.env.io, from.name, to.fd(), to.name, kind)) |re| return re;
        replaced.* = true;
        return null;
    }

    /// `follow`: the source name was followed if it was a link, and so is the
    /// earlier destination.
    fn linkEarlier(c: *Copier, earlier: []const u8, it: Item, follow: bool) bool {
        var replaced = false;
        if (c.link(.path(earlier), it.dst, follow, true, &replaced)) |e| {
            c.errPrint("cannot create hard link {f} to {f}: {s}", .{ c.qa(it.dst_name), c.qa(earlier), sys.errnoText(e) });
            return false;
        }
        if (replaced) c.sayRemoved(it.dst_name);
        return true;
    }

    fn restore(c: *Copier, it: Item, saved: ?Backup) void {
        const b = saved orelse return;
        if (sys.renameAt(it.dst.fd(), b.name, it.dst.fd(), it.dst.name, 0)) |e| {
            _ = c.fail("cannot un-backup", it.dst_name, e);
        } else if (c.x.verbose) {
            c.say("{f} -> {f} (unbackup)\n", .{ c.qa(b.full), c.qa(it.dst_name) });
        }
    }

    // ------------------------------------------------------------ attributes

    /// The permission bits that wait until the file has its owner (so nobody
    /// else gets at it first) or until a directory has been filled.
    fn withheld(c: *Copier, st: sys.FileStat) u32 {
        const mask: u32 = if (c.x.preserve_ownership) 0o077 else if (st.isDir()) 0o022 else 0;
        return st.mode & mask;
    }

    fn createMode(c: *Copier, st: sys.FileStat) u32 {
        const wanted = if (c.x.set_mode) c.x.mode else st.mode;
        return wanted & 0o7777 & ~c.withheld(st);
    }

    fn times(st: sys.FileStat) [2]sys.TimeSpec {
        return .{ .{ .sec = st.atime_s, .nsec = st.atime_ns }, .{ .sec = st.mtime_s, .nsec = st.mtime_ns } };
    }

    /// False when the copy has to be given up.
    fn timesResult(c: *Copier, result: ?E, dst_name: []const u8) bool {
        const e = result orelse return true;
        _ = c.fail("preserving times for", dst_name, e);
        return !c.mustKeep(e);
    }

    /// Whether a failure to give the copy what the source had ends the copy.
    /// A move must not remove the source for an attribute the file system
    /// refused for another reason than rights or lack of support.
    fn mustKeep(c: *Copier, e: E) bool {
        if (c.x.require_preserve) return true;
        return c.x.move_mode and !refused(e) and e != .OPNOTSUPP;
    }

    fn xattrResult(c: *Copier, result: ?E, dst_name: []const u8) bool {
        const e = result orelse return true;
        _ = c.fail("preserving extended attributes for", dst_name, e);
        return !(c.x.require_preserve or c.x.move_mode);
    }

    const Owner = enum { kept, lost, give_up };

    fn refused(e: E) bool {
        return e == .PERM or e == .INVAL or e == .ACCES;
    }

    /// What a failure to change the owner means. An unprivileged user cannot
    /// give files away, which is expected and silent.
    fn ownerFailure(c: *Copier, e: E, dst_name: []const u8, is_link: bool) Owner {
        if (refused(e) and !c.x.chown_privileges) return .lost;
        if (is_link) {
            c.errPrint("failed to preserve ownership for {f}: {s}", .{ c.qn(dst_name), sys.errnoText(e) });
        } else _ = c.fail("failed to preserve ownership for", dst_name, e);
        return if (c.x.require_preserve) .give_up else .lost;
    }

    fn chownEntry(c: *Copier, it: Item, st: sys.FileStat, is_link: bool) Owner {
        const e = sys.chownAtDir(it.dst.fd(), it.dst.name, st.uid, st.gid, true) orelse return .kept;
        const result = c.ownerFailure(e, it.dst_name, is_link);
        // The group alone may still be allowed.
        if (result == .lost) _ = sys.chownAtDir(it.dst.fd(), it.dst.name, std.math.maxInt(u32), st.gid, true);
        return result;
    }

    fn permissionsResult(c: *Copier, result: ?E, dst_name: []const u8) bool {
        const e = result orelse return true;
        if (refused(e) and !c.x.owner_privileges) return true;
        _ = c.fail("preserving permissions for", dst_name, e);
        return !c.mustKeep(e);
    }

    /// The mode `preserve_mode` gives: set-ID and sticky bits mean something
    /// else on a file whose owner could not be kept.
    fn keptMode(st: sys.FileStat, owner: Owner) u32 {
        return st.mode & (if (owner == .lost) @as(u32, 0o777) else 0o7777);
    }

    /// The mode a new file or directory ends up with when the source's is not
    /// preserved, if it is not the one it was created with.
    const ModeChange = struct { mode: u32, what: []const u8 };

    fn newMode(c: *Copier, st: sys.FileStat, created: u32, force: bool) ?ModeChange {
        if (c.x.explicit_no_preserve_mode) {
            const all: u32 = if (st.isDir()) 0o777 else 0o666;
            return .{ .mode = all & ~c.umask, .what = "setting permissions for" };
        }
        if (c.x.set_mode) return .{ .mode = c.x.mode, .what = "setting permissions for" };
        const back = c.withheld(st) & ~c.umask;
        if (!force and back & ~created == 0) return null;
        return .{ .mode = (created & 0o7777) | back, .what = "preserving permissions for" };
    }

    /// Times, owner and permissions of a directory or special file, which are
    /// reached by name. `made` is what was created, null for a directory that
    /// was there; `widened` says that it was given u+rwx for the copying.
    fn attributes(c: *Copier, it: Item, st: sys.FileStat, follow: bool, made: ?sys.FileStat, through: ?sys.FileStat, widened: bool) bool {
        const x = &c.x;
        if (x.preserve_timestamps) {
            const result = sys.setTimesAt(it.dst.fd(), it.dst.name, times(st), through == null);
            if (!c.timesResult(result, it.dst_name)) return false;
        }
        var owner: Owner = .kept;
        if (x.preserve_ownership) {
            var err: E = .SUCCESS;
            const now = made orelse it.dst.stat(false, &err);
            if (made != null or now == null or now.?.uid != st.uid or now.?.gid != st.gid) {
                owner = c.chownEntry(it, st, false);
                if (owner == .give_up) return false;
            }
        }
        const type_bits = st.mode & 0o170000;
        if (x.preserve_xattr and !c.preserveXattrs(it, st, follow, through)) return false;
        if (x.preserve_mode) {
            return c.preservePermissions(it, st, follow, keptMode(st, owner), through);
        }
        const created = made orelse return true;
        const change = c.newMode(st, created.mode, widened) orelse return true;
        if (it.dst.spot().setMode(type_bits, change.mode)) |e| {
            _ = c.fail(change.what, it.dst_name, e);
            return false;
        }
        return true;
    }

    /// The source of a directory or special file as something its attributes
    /// can be read from; `held` is closed by the caller.
    fn sourcePlace(it: Item, st: sys.FileStat, follow: bool, held: *?sys.Handle, proc: *[32]u8, err: *E) ?posixacl.Place {
        if (builtin.os.tag != .linux) return .{ .path = it.src_name };
        const nofollow: u32 = if (follow) 0 else sys.O.NOFOLLOW;
        var readable = false;
        if (st.isDir()) {
            held.* = sys.openFdAt(it.src.fd(), it.src.name, sys.O.RDONLY | sys.O.DIRECTORY | sys.O.NONBLOCK | nofollow, 0, err);
            readable = held.* != null;
        }
        // What may not be (or must not be) opened for reading is only
        // named; its attributes can still be read through /proc.
        if (held.* == null) held.* = sys.openFdAt(it.src.fd(), it.src.name, sys.O.PATH | nofollow, 0, err);
        const h = held.* orelse return null;
        const now = sys.fstatFd(h, err) orelse return null;
        if (!sameInode(now, st)) {
            err.* = .NOENT;
            return null;
        }
        return if (readable) .{ .fd = h } else .{ .path = std.fmt.bufPrint(proc, "/proc/self/fd/{d}", .{h}) catch unreachable };
    }

    fn destinationPlace(it: Item, st: sys.FileStat, through: ?sys.FileStat) posixacl.Place {
        return .{ .entry = .{ .spot = it.dst.spot(), .type_bits = st.mode & 0o170000, .through = through } };
    }

    /// The extended attributes of a directory or special file.
    fn preserveXattrs(c: *Copier, it: Item, st: sys.FileStat, follow: bool, through: ?sys.FileStat) bool {
        var held: ?sys.Handle = null;
        defer if (held) |h| {
            _ = sys.closeFd(h);
        };
        var proc: [32]u8 = undefined;
        var err: E = .SUCCESS;
        const from = sourcePlace(it, st, follow, &held, &proc, &err) orelse return c.xattrResult(err, it.dst_name);
        return c.xattrResult(posixacl.copyAttributes(from, destinationPlace(it, st, through)), it.dst_name);
    }

    /// The mode and ACLs of a directory or special file.
    fn preservePermissions(c: *Copier, it: Item, st: sys.FileStat, follow: bool, mode: u32, through: ?sys.FileStat) bool {
        var held: ?sys.Handle = null;
        defer if (held) |h| {
            _ = sys.closeFd(h);
        };
        var proc: [32]u8 = undefined;
        var err: E = .SUCCESS;
        const from = sourcePlace(it, st, follow, &held, &proc, &err) orelse return c.permissionsResult(err, it.dst_name);
        return c.permissionsResult(posixacl.preserve(from, destinationPlace(it, st, through), mode, st.isDir()), it.dst_name);
    }

    // ----------------------------------------------------------- directories

    fn directory(c: *Copier, it: Item, st: sys.FileStat, target: Target, follow: bool, into_self: *bool) Made {
        const x = &c.x;
        var up = it.parent;
        while (up) |a| : (up = a.up) {
            if (std.meta.eql(a.id, idOf(st))) {
                c.errPrint("cannot copy cyclic symbolic link {f}", .{c.qa(it.src_name)});
                return .failed;
            }
        }
        var err: E = .SUCCESS;
        var made: ?sys.FileStat = null;
        var widened = false;
        var dst_st = target.st;
        if (target.new or !target.st.?.isDir()) {
            if (sys.mkdirAt(it.dst.fd(), it.dst.name, c.createMode(st))) |e| {
                _ = c.fail("cannot create directory", it.dst_name, e);
                return .failed;
            }
            const now = it.dst.stat(false, &err) orelse {
                _ = c.fail("cannot stat", it.dst_name, err);
                return .failed;
            };
            made = now;
            dst_st = now;
            if (now.mode & 0o700 != 0o700) {
                widened = true;
                if (it.dst.spot().setMode(0o040000, (now.mode & 0o7777) | 0o700)) |e| {
                    _ = c.fail("setting permissions for", it.dst_name, e);
                    return .partly;
                }
            }
            if (x.verbose) {
                if (x.move_mode) c.say("created directory {f}\n", .{c.qa(it.dst_name)}) else c.sayPair("", it, null);
            }
        }
        c.noteDestination(it);
        // The first directory made for an operand holds everything made after
        // it, so a copy that is reading its own output comes upon this one.
        if (made != null and !c.made_one) {
            c.made_dirs.put(idOf(made.?), {}) catch {
                _ = c.outOfMemory();
                return .partly;
            };
            c.made_one = true;
        }

        // A name ending in a slash goes through a link just as the option does.
        const slashed = made == null and std.mem.endsWith(u8, it.dst.name, "/");
        const through: ?sys.FileStat = if (target.through_link or slashed) dst_st else null;
        var ok = true;
        const here: Ancestor = .{ .up = it.parent, .id = idOf(st), .root_dev = if (it.parent) |p| p.root_dev else dirat.devOf(st) };
        // -x copies a mount point as an empty directory.
        if (!(x.one_file_system and dirat.devOf(st) != here.root_dev)) {
            ok = c.contents(it, &here, st, dst_st.?, follow, target.through_link, made != null, into_self);
        }

        if (!c.attributes(it, st, follow, made, through, widened)) ok = false;
        return if (ok) .ok else .partly;
    }

    const Walk = struct { src: dirat.Level, dst: dirat.Level };

    fn contents(c: *Copier, it: Item, here: *const Ancestor, st: sys.FileStat, dst_st: sys.FileStat, follow: bool, through_link: bool, new: bool, into_self: *bool) bool {
        // Not on the stack: the recursion is as deep as the tree.
        const walk = c.gpa.create(Walk) catch return c.outOfMemory();
        defer c.gpa.destroy(walk);
        if (dirat.enter(&walk.src, it.src.dir, it.src.name, .{ .follow = follow, .expect = st })) |e| {
            return c.fail("cannot access", it.src_name, e);
        }
        if (dirat.enter(&walk.dst, it.dst.dir, it.dst.name, .{ .follow = through_link, .expect = dst_st, .path_only = true })) |e| {
            _ = dirat.leave(&walk.src);
            return c.fail("cannot access", it.dst_name, e);
        }
        var ok = c.entries(it, here, walk, new, into_self);
        if (dirat.leave(&walk.dst)) |e| ok = c.fail("cannot access", it.dst_name, e);
        if (dirat.leave(&walk.src)) |e| ok = c.fail("cannot access", it.src_name, e);
        return ok;
    }

    fn entries(c: *Copier, it: Item, here: *const Ancestor, walk: *Walk, new: bool, into_self: *bool) bool {
        var err: E = .SUCCESS;
        const names = sys.readDirNamesFd(c.gpa, walk.src.fd, &err) orelse return c.fail("cannot access", it.src_name, err);
        defer sys.freeDirEntries(c.gpa, names);
        // Inode order reads the files roughly in the order they lie on disk.
        std.mem.sort(sys.RawEntry, names, {}, struct {
            fn less(_: void, a: sys.RawEntry, b: sys.RawEntry) bool {
                return a.ino < b.ino;
            }
        }.less);

        var ok = true;
        for (names) |entry| {
            // A level that could not be reopened has been reported.
            if (!walk.src.open or !walk.dst.open) return false;
            const src_name = joinName(c.gpa, it.src_name, entry.name) catch return c.outOfMemory();
            defer c.gpa.free(src_name);
            const dst_name = joinName(c.gpa, it.dst_name, entry.name) catch return c.outOfMemory();
            defer c.gpa.free(dst_name);
            const child: Item = .{
                .src = .{ .dir = &walk.src, .name = entry.name },
                .dst = .{ .dir = &walk.dst, .name = entry.name },
                .src_name = src_name,
                .dst_name = dst_name,
                .parent = here,
            };
            if (!c.one(child, @intFromBool(new), into_self, null)) ok = false;
            if (into_self.*) return false;
        }
        return ok;
    }

    // ----------------------------------------------------------------- files

    /// Make the destination of anything but a directory.
    fn file(c: *Copier, it: Item, st: sys.FileStat, target: *Target, follow: bool, reads: bool, follow_dst: bool) Made {
        const x = &c.x;
        if (x.symbolic_link) {
            if (!c.symbolicLink(it)) return .failed;
        } else if (x.hard_link) {
            var replaced = false;
            if (c.link(it.src, it.dst, follow, x.unlink_dest_after_failed_open, &replaced)) |e| {
                c.errPrint("cannot create hard link {f} to {f}: {s}", .{ c.qa(it.dst_name), c.qa(it.src_name), sys.errnoText(e) });
                return .failed;
            }
            // The link shares the source's inode: there is nothing to set.
            c.noteDestination(it);
            return .ok;
        } else if (reads) {
            if (!c.regular(it, st, target, follow, follow_dst)) return .failed;
            c.noteDestination(it);
            return .ok;
        } else if (st.isLink()) {
            if (!c.copyLink(it)) return .failed;
        } else {
            return c.special(it, st, follow);
        }

        // A symbolic link: it has an owner and times, but no mode.
        c.noteDestination(it);
        if (x.symbolic_link) return .ok;
        if (x.preserve_ownership and c.chownEntry(it, st, true) == .give_up) return .failed;
        // A link that only lacks its times is kept rather than the backup.
        if (x.preserve_timestamps and !c.timesResult(sys.setTimesAt(it.dst.fd(), it.dst.name, times(st), true), it.dst_name)) return .partly;
        return .ok;
    }

    fn symbolicLink(c: *Copier, it: Item) bool {
        // A relative name means the same from the link only if the link is
        // made in the current directory.
        if (winpath.rootEnd(it.src_name) == 0) {
            var err: E = .SUCCESS;
            const prefix = it.dst.name[0..dirLength(it.dst.name)];
            if (sys.fileStat(".", true, &err)) |cwd| {
                if (sys.fileStatAt(it.dst.fd(), if (prefix.len == 0) "." else prefix, true, &err)) |dir| {
                    if (!sameInode(cwd, dir)) {
                        c.errPrint("{f}: can make relative symbolic links only in current directory", .{c.qn(it.dst_name)});
                        return false;
                    }
                }
            }
        }
        var e = sys.symlinkAt(it.src_name, it.dst.fd(), it.dst.name) orelse return true;
        if (e == .EXIST and c.x.unlink_dest_after_failed_open) {
            e = replacelink.replace(c.env.io, it.src_name, it.dst.fd(), it.dst.name, .symbolic) orelse return true;
        }
        c.errPrint("cannot create symbolic link {f} to {f}: {s}", .{ c.qa(it.dst_name), c.qa(it.src_name), sys.errnoText(e) });
        return false;
    }

    fn copyLink(c: *Copier, it: Item) bool {
        var err: E = .SUCCESS;
        var buf: [4096]u8 = undefined;
        const n = sys.readlinkAt(it.src.fd(), it.src.name, &buf, &err) orelse return c.fail("cannot read symbolic link", it.src_name, err);
        // A full buffer may have cut the text short.
        if (n == buf.len) return c.fail("cannot read symbolic link", it.src_name, .NAMETOOLONG);
        const e = sys.symlinkAt(buf[0..n], it.dst.fd(), it.dst.name) orelse return true;
        return c.fail("cannot create symbolic link", it.dst_name, e);
    }

    /// A FIFO, device or socket, made anew.
    fn special(c: *Copier, it: Item, st: sys.FileStat, follow: bool) Made {
        const type_bits = st.mode & 0o170000;
        const fifo = type_bits == 0o010000;
        switch (type_bits) {
            0o010000, 0o020000, 0o060000, 0o140000 => {},
            else => {
                c.errPrint("{f} has unknown file type", .{c.qa(it.src_name)});
                return .failed;
            },
        }
        const device = if (fifo) 0 else sys.makedev(st.rdev_major, st.rdev_minor);
        if (sys.mknodAt(it.dst.fd(), it.dst.name, type_bits | c.createMode(st), device)) |e| {
            _ = c.fail(if (fifo) "cannot create fifo" else "cannot create special file", it.dst_name, e);
            return .failed;
        }
        c.noteDestination(it);
        var err: E = .SUCCESS;
        const made = it.dst.stat(false, &err) orelse {
            _ = c.fail("cannot stat", it.dst_name, err);
            return .failed;
        };
        // The file is there; failing to dress it up does not bring a backup back.
        return if (c.attributes(it, st, follow, made, null, false)) .ok else .partly;
    }

    // ------------------------------------------------------------- file data

    fn cannotCreate(c: *Copier, it: Item, e: E) bool {
        // "name/" where there is nothing is a missing directory.
        const slash = it.dst_name.len > 0 and winpath.isSep(it.dst_name[it.dst_name.len - 1]);
        return c.fail("cannot create regular file", it.dst_name, if (e == .ISDIR and slash) .NOTDIR else e);
    }

    /// Open what is going to receive the data. `target.new` is updated.
    fn openTarget(c: *Copier, it: Item, st: sys.FileStat, target: *Target, follow_dst: bool) ?sys.Handle {
        var err: E = .SUCCESS;
        const name = if (it.dst_name.len == 0) it.dst_name else it.dst.name;
        if (!target.new) {
            // Write through a link only if it was one when we looked. Not
            // truncated here: first see what was opened.
            const was_link = if (target.st) |old| blk: {
                const own = if (follow_dst) it.dst.stat(false, &err) else old;
                break :blk own != null and own.?.isLink();
            } else true;
            const nofollow: u32 = if (was_link) 0 else sys.O.NOFOLLOW;
            if (sys.openFdAt(it.dst.fd(), name, sys.O.WRONLY | nofollow, 0, &err)) |fd| return fd;
            if (c.x.unlink_dest_after_failed_open and err != .NOENT) {
                if (sys.unlinkAt(it.dst.fd(), name, false)) |e| {
                    _ = c.fail("cannot remove", it.dst_name, e);
                    return null;
                }
                c.sayRemoved(it.dst_name);
            } else if (err == .LOOP and !was_link) {
                c.errPrint("cannot create regular file {f}: it was replaced by a symbolic link while being copied", .{c.qa(it.dst_name)});
                return null;
            } else if (err != .NOENT) {
                _ = c.cannotCreate(it, err);
                return null;
            }
            target.new = true;
        }
        const flags = sys.O.WRONLY | sys.O.CREAT;
        const mode = c.createMode(st) & 0o777;
        if (sys.openFdAt(it.dst.fd(), name, flags | sys.O.EXCL, mode, &err)) |fd| return fd;
        if (err == .EXIST) {
            var buf: [1]u8 = undefined;
            var le: E = .SUCCESS;
            if (sys.readlinkAt(it.dst.fd(), name, &buf, &le) != null) {
                if (!c.x.open_dangling_dest_symlink) {
                    c.errPrint("not writing through dangling symlink {f}", .{c.qa(it.dst_name)});
                    return null;
                }
                if (sys.openFdAt(it.dst.fd(), name, flags, mode, &err)) |fd| return fd;
            }
        }
        _ = c.cannotCreate(it, err);
        return null;
    }

    fn cloneFailed(c: *Copier, it: Item, e: E) bool {
        c.errPrint("failed to clone {f} from {f}: {s}", .{ c.qa(it.dst_name), c.qa(it.src_name), sys.errnoText(e) });
        return false;
    }

    /// Before --reflink=always removes a destination: do not lose it to a
    /// clone that cannot happen.
    fn cloneWouldWork(c: *Copier, it: Item, st: sys.FileStat, follow: bool) bool {
        if (c.x.reflink != .always or !st.isReg() or !c.x.data_copy_required or c.x.symbolic_link or c.x.hard_link) return true;
        var err: E = .SUCCESS;
        const nofollow: u32 = if (follow) 0 else sys.O.NOFOLLOW;
        // If it cannot be opened the copy will say so.
        const fd = sys.openFdAt(it.src.fd(), it.src.name, sys.O.RDONLY | sys.O.NONBLOCK | nofollow, 0, &err) orelse return true;
        defer _ = sys.closeFd(fd);
        const e = sys.cloneProbe(it.dst.fd(), dirOf(it.dst.name), fd) orelse return true;
        return c.cloneFailed(it, e);
    }

    /// Copy the data of a file (or of whatever is read as one).
    fn regular(c: *Copier, it: Item, st: sys.FileStat, target: *Target, follow: bool, follow_dst: bool) bool {
        var err: E = .SUCCESS;
        const nofollow: u32 = if (follow) 0 else sys.O.NOFOLLOW;
        const in = sys.openFdAt(it.src.fd(), it.src.name, sys.O.RDONLY | nofollow, 0, &err) orelse {
            c.errPrint("cannot open {f} for reading: {s}", .{ c.qa(it.src_name), sys.errnoText(err) });
            return false;
        };
        defer _ = sys.closeFd(in);
        const opened = sys.fstatFd(in, &err) orelse return c.fail("cannot fstat", it.src_name, err);
        if (!std.meta.eql(idOf(opened), idOf(st))) {
            c.errPrint("skipping file {f}, as it was replaced while being copied", .{c.qa(it.src_name)});
            return false;
        }

        const out = c.openTarget(it, st, target, follow_dst) orelse return false;
        var ok = c.fill(it, opened, target.new, in, out);
        if (sys.closeFd(out)) |e| ok = c.fail("failed to close", it.dst_name, e);
        return ok;
    }

    /// Data and attributes, through the two open files.
    fn fill(c: *Copier, it: Item, st: sys.FileStat, new: bool, in: sys.Handle, out: sys.Handle) bool {
        const x = &c.x;
        var err: E = .SUCCESS;
        const made = sys.fstatFd(out, &err) orelse return c.fail("cannot fstat", it.dst_name, err);
        // Whatever happened to the names meanwhile, never write a file onto
        // itself.
        if (sameInode(st, made) and made.isReg()) {
            c.errPrint("{f} and {f} are the same file", .{ c.qa(it.src_name), c.qa(it.dst_name) });
            return false;
        }

        if (!new and made.isReg() and x.data_copy_required and x.reflink != .always) {
            if (sys.ftruncateFd(out, 0)) |e| return c.cannotCreate(it, e);
        }

        var cloned = false;
        if (x.data_copy_required) {
            if (x.reflink == .always) {
                if (!c.clone(it, st, made, new, in, out)) return false;
                cloned = true;
            } else if (x.reflink == .auto) {
                cloned = sys.cloneFile(out, in) == null;
            }
        }
        const holes = x.sparse == .auto and st.isReg() and st.blocks < (st.size + 511) / 512;
        if (x.data_copy_required and !cloned) {
            if (!c.data(it, st, made, holes, in, out)) return false;
        }
        if (x.debug) {
            if (cloned) {
                c.say("copy offload: unknown, reflink: yes, sparse detection: unknown\n", .{});
            } else {
                const offload: []const u8 = if (x.reflink == .never or x.sparse == .always) "avoided" else "yes";
                const reflink: []const u8 = if (x.reflink == .never) "no" else "unsupported";
                const sparse: []const u8 = if (!x.data_copy_required) "no" else if (x.sparse == .always) "zeros" else if (holes) "SEEK_HOLE" else "no";
                c.say("copy offload: {s}, reflink: {s}, sparse detection: {s}\n", .{ offload, reflink, sparse });
            }
        }

        if (x.preserve_timestamps) {
            if (!c.timesResult(sys.setTimes(null, out, times(st), false), it.dst_name)) return false;
        }
        if (x.preserve_xattr and !c.xattrResult(posixacl.copyAttributes(.{ .fd = in }, .{ .fd = out }), it.dst_name)) return false;
        var owner: Owner = .kept;
        if (x.preserve_ownership and (made.uid != st.uid or made.gid != st.gid)) {
            if (sys.fchownFd(out, st.uid, st.gid)) |e| {
                owner = c.ownerFailure(e, it.dst_name, false);
                if (owner == .give_up) return false;
                _ = sys.fchownFd(out, std.math.maxInt(u32), st.gid);
            }
        }
        if (x.preserve_mode) {
            return c.permissionsResult(posixacl.preserve(.{ .fd = in }, .{ .fd = out }, keptMode(st, owner), false), it.dst_name);
        }
        // A file that was there keeps its mode, except that install sets it.
        if (!new and !x.set_mode) return true;
        const change = c.newMode(st, made.mode, false) orelse return true;
        if (sys.fchmodFd(out, change.mode)) |e| return c.fail(change.what, it.dst_name, e);
        return true;
    }

    /// --reflink=always. A destination that was there was not truncated, so
    /// that it survives a failure.
    fn clone(c: *Copier, it: Item, st: sys.FileStat, made: sys.FileStat, new: bool, in: sys.Handle, out: sys.Handle) bool {
        var failure = sys.cloneFile(out, in);
        if (failure != null and !new and made.isReg() and sys.cloneProbe(it.dst.fd(), dirOf(it.dst.name), in) == null) {
            // It can be done here, so the old contents are what is in the way.
            if (sys.ftruncateFd(out, 0)) |e| return c.cannotCreate(it, e);
            failure = sys.cloneFile(out, in);
        }
        if (failure) |e| {
            if (new) _ = sys.unlinkAt(it.dst.fd(), it.dst.name, false);
            return c.cloneFailed(it, e);
        }
        // A clone does not shorten a longer file.
        if (!new) {
            if (sys.ftruncateFd(out, st.size)) |e| return c.fail("failed to extend", it.dst_name, e);
        }
        return true;
    }

    const Stream = struct {
        it: Item,
        in: sys.Handle,
        out: sys.Handle,
        buf: []u8,
        /// Turn blocks of zeros of this size into holes; 0 writes them.
        block: usize,
        /// Bytes of the destination accounted for.
        length: u64 = 0,
        /// Of those, skipped and not yet seeked over.
        hole: u64 = 0,
    };

    fn data(c: *Copier, it: Item, st: sys.FileStat, made: sys.FileStat, holes: bool, in: sys.Handle, out: sys.Handle) bool {
        const buf = c.buffer orelse blk: {
            c.buffer = c.gpa.alloc(u8, buffer_size) catch return c.outOfMemory();
            break :blk c.buffer.?;
        };
        // Only a file can have holes (a pipe cannot even be seeked), and
        // Windows has none to make: elsewhere the zeros are written.
        const block: usize = if (c.x.sparse == .always and made.isReg() and builtin.os.tag != .windows)
            std.math.clamp(made.blksize, 512, buffer_size)
        else
            0;
        var s: Stream = .{ .it = it, .in = in, .out = out, .buf = buf, .block = block };
        if (holes and made.isReg()) return c.extents(&s, st.size);
        if (!c.span(&s, std.math.maxInt(u64))) return false;
        return c.finish(&s, s.length);
    }

    /// Copy the data between the holes the file system reports.
    fn extents(c: *Copier, s: *Stream, size: u64) bool {
        var err: E = .SUCCESS;
        var at: i64 = 0;
        while (true) {
            const start = sys.seekFd(s.in, at, 3, &err) orelse {
                if (err == .NXIO) break;
                // No hole reporting here: read it all.
                if (at == 0) {
                    if (!c.span(s, std.math.maxInt(u64))) return false;
                    return c.finish(s, s.length);
                }
                return c.fail("cannot lseek", s.it.src_name, err);
            };
            const end = sys.seekFd(s.in, start, 4, &err) orelse return c.fail("cannot lseek", s.it.src_name, err);
            if (sys.seekFd(s.in, start, 0, &err) == null) return c.fail("cannot lseek", s.it.src_name, err);
            const gap: u64 = @intCast(start - at);
            s.length += gap;
            s.hole += gap;
            const before = s.length;
            const want: u64 = @intCast(end - start);
            if (!c.span(s, want)) return false;
            // The file got shorter while being read.
            if (s.length - before < want) return c.finish(s, s.length);
            at = end;
        }
        return c.finish(s, @max(size, s.length));
    }

    /// Copy up to `limit` bytes, less only at the end of the input.
    fn span(c: *Copier, s: *Stream, limit: u64) bool {
        var left = limit;
        var err: E = .SUCCESS;
        while (left > 0) {
            const want: usize = @intCast(@min(left, s.buf.len));
            const n = sys.readFd(s.in, s.buf[0..want], &err) orelse return c.fail("error reading", s.it.src_name, err);
            if (n == 0) break;
            left -= n;
            var rest: []const u8 = s.buf[0..n];
            while (rest.len > 0) {
                const piece = rest[0..if (s.block == 0) rest.len else @min(s.block, rest.len)];
                rest = rest[piece.len..];
                s.length += piece.len;
                if (s.block != 0 and std.mem.allEqual(u8, piece, 0)) {
                    s.hole += piece.len;
                    continue;
                }
                if (!c.skipHole(s)) return false;
                if (sys.writeAllFd(s.out, piece)) |e| return c.fail("error writing", s.it.dst_name, e);
            }
        }
        return true;
    }

    fn skipHole(c: *Copier, s: *Stream) bool {
        if (s.hole == 0) return true;
        var err: E = .SUCCESS;
        if (sys.seekFd(s.out, @intCast(s.hole), 1, &err) == null) return c.fail("cannot lseek", s.it.dst_name, err);
        s.hole = 0;
        return true;
    }

    /// Give the destination its length when it ends in a hole.
    fn finish(c: *Copier, s: *Stream, length: u64) bool {
        if (s.hole == 0 and length <= s.length) return true;
        if (sys.ftruncateFd(s.out, length)) |e| return c.fail("failed to extend", s.it.dst_name, e);
        return true;
    }
};

// --------------------------------------------------------------------- names

/// How much of `path` names the directory its last component is in, the
/// separator included.
fn dirLength(path: []const u8) usize {
    const trimmed = winpath.trimKeepingRoot(path);
    if (winpath.lastSep(trimmed)) |s| return s + 1;
    return if (winpath.hasDrive(path)) 2 else 0;
}

fn dirOf(path: []const u8) []const u8 {
    const n = dirLength(path);
    return if (n == 0) "." else path[0..n];
}

fn baseName(path: []const u8) []const u8 {
    return winpath.trimKeepingRoot(path)[dirLength(path)..];
}

/// Whether `inner` lies somewhere below the directory `outer`.
fn isInside(inner: Entry, outer: Entry) bool {
    var err: E = .SUCCESS;
    const sought = outer.stat(false, &err) orelse return false;
    if (!sought.isDir()) return false;
    var up: [std.fs.max_path_bytes]u8 = undefined;
    const start = dirOf(inner.name);
    if (start.len > up.len) return false;
    @memcpy(up[0..start.len], start);
    var len = start.len;
    var below: ?DevIno = null;
    while (true) {
        const st = sys.fileStatAt(inner.fd(), up[0..len], true, &err) orelse return false;
        if (sameInode(st, sought)) return true;
        // The root is its own parent.
        if (below != null and std.meta.eql(below.?, idOf(st))) return false;
        below = idOf(st);
        if (len + 3 > up.len) return false;
        @memcpy(up[len..][0..3], "/..");
        len += 3;
    }
}

fn isDots(name: []const u8) bool {
    return std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..");
}

/// Whether the source, following links, is the file `st` describes. Asked
/// only when needed: following a link changes its access time.
fn leadsToInode(src: Entry, st: sys.FileStat) bool {
    var err: E = .SUCCESS;
    const end = src.stat(true, &err) orelse return false;
    return sameInode(end, st);
}

/// Whether the two are one name in one directory, however that is reached.
fn sameEntry(a: Entry, b: Entry) bool {
    if (!std.mem.eql(u8, baseName(a.name), baseName(b.name))) return false;
    var err: E = .SUCCESS;
    const x = sys.fileStatAt(a.fd(), dirOf(a.name), true, &err) orelse return false;
    const y = sys.fileStatAt(b.fd(), dirOf(b.name), true, &err) orelse return false;
    return sameInode(x, y);
}

fn differOnlyInCase(a: []const u8, b: []const u8) bool {
    const x = baseName(a);
    const y = baseName(b);
    return !std.mem.eql(u8, x, y) and std.ascii.eqlIgnoreCase(x, y);
}

fn newer(a: sys.FileStat, b: sys.FileStat) bool {
    return a.mtime_s > b.mtime_s or (a.mtime_s == b.mtime_s and a.mtime_ns > b.mtime_ns);
}

/// "rw-r--r--" style permission text (strmode without the type letter).
pub fn modeChars(mode: u32, out: *[10]u8) void {
    for (0..9) |i| {
        const bit = @as(u32, 0o400) >> @intCast(i);
        out[i] = if (mode & bit != 0) "rwxrwxrwx"[i] else '-';
    }
    // Set-user-ID, set-group-ID and sticky share the execute positions.
    for ([_]struct { u32, usize, u8 }{ .{ 0o4000, 2, 's' }, .{ 0o2000, 5, 's' }, .{ 0o1000, 8, 't' } }) |special| {
        const bit, const at, const letter = special;
        if (mode & bit != 0) out[at] = if (out[at] == 'x') letter else std.ascii.toUpper(letter);
    }
    out[9] = ' ';
}

/// `dir` and `name` with one separator at the end of `dir`, however many it had.
/// `name` is taken as given: with `cp --parents` that keeps the slash an
/// absolute source begins with.
pub fn joinName(gpa: Allocator, dir: []const u8, name: []const u8) ![]u8 {
    var head = dir;
    while (head.len > 1 and winpath.isSep(head[head.len - 1]) and winpath.isSep(head[head.len - 2])) head = head[0 .. head.len - 1];
    // "C:" is the current directory of a drive; "C:/" would be its root.
    const bare_drive = winpath.hasDrive(head) and head.len == 2;
    const joined = head.len == 0 or bare_drive or winpath.isSep(head[head.len - 1]);
    return std.mem.concat(gpa, u8, &.{ head, if (joined) "" else "/", name });
}

test "modeChars" {
    var out: [10]u8 = undefined;
    for ([_]struct { u32, []const u8 }{
        .{ 0o644, "rw-r--r-- " },
        .{ 0o4000, "--S------ " },
        .{ 0o1111, "--x--x--t " },
        .{ 0o6755, "rwsr-sr-x " },
    }) |case| {
        modeChars(case[0], &out);
        try std.testing.expectEqualStrings(case[1], &out);
    }
}

test "joinName adds a separator only where there is none" {
    const gpa = std.testing.allocator;
    for ([_][3][]const u8{
        .{ "z", "a", "z/a" },
        .{ "z/", "a", "z/a" },
        .{ "z//", "a", "z/a" },
        .{ "z", "/tmp/a", "z//tmp/a" },
        .{ "z", "", "z/" },
        .{ "/", "a", "/a" },
        .{ "d/.", "e", "d/./e" },
    }) |case| {
        const got = try joinName(gpa, case[0], case[1]);
        defer gpa.free(got);
        try std.testing.expectEqualStrings(case[2], got);
    }
}
