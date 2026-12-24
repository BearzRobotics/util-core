// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! updatedb: search the file system and write a locate database.
//!
//! Written from the GNU findutils manual (the updatedb invocation and the
//! database formats), locatedb(5), docs/compatibility/updatedb.md and by
//! observing the behaviour of the previous util-core build.

const std = @import("std");
const builtin = @import("builtin");
const numparse = @import("../numparse.zig");
const rx = @import("../regexutil.zig");
const common = @import("common.zig");
const fu = @import("fu_common.zig");
const sys = @import("../sys.zig");
const userdb = @import("../userdb.zig");
const dirat = @import("../dirat.zig");
const regex = @import("regex");
const fnmatch = @import("../fnmatch.zig");
const winpath = @import("../winpath.zig");
const Allocator = std.mem.Allocator;

pub const Env = common.Env;

pub const default_prunepaths = "/afs /amd /proc /sfs /tmp /usr/tmp /var/tmp";

pub const default_prunefs = "9P NFS afs autofs cifs coda devfs devpts ftpfs fuse.s3fs iso9660 mfs ncpfs nfs nfs4 proc shfs smbfs sysfs";

pub const default_output = "/usr/local/var/locatedb";

pub const Format = enum {
    locate02,

    slocate,
};

pub const Options = struct {
    /// Options for the file walk: -xdev -mount -depth -d -maxdepth N
    /// -mindepth N (and the ones that change nothing).
    findoptions: []const u8 = "",

    /// Space-separated directories to index (shell globs are expanded).
    searchpaths: []const u8 = "/",

    netpaths: []const u8 = "",

    prunepaths: []const u8 = default_prunepaths,

    prunefs: []const u8 = default_prunefs,

    /// Walk `searchpaths` as this user; empty: as the caller.
    localuser: []const u8 = "",

    /// Walk `netpaths` as this user when the caller is root (the script's
    /// default); it cannot be empty then.
    netuser: []const u8 = "daemon",

    output: []const u8 = default_output,

    /// The walk runs relative to this directory for relative search paths.
    changecwd: []const u8 = "/",

    format: Format = .locate02,
};

pub const Event = union(enum) {
    /// A problem while walking: stat or readdir of `path` failed.
    find_error: struct { path: []const u8, text: []const u8 },

    /// A -maxdepth/-mindepth value that is not a number; ends the walk.
    find_bad_number: struct { option: []const u8, value: []const u8 },

    /// The pruned paths do not make a regular expression; nothing is walked,
    /// as when GNU's find rejects it, so nothing that should be pruned can
    /// get into the database.
    find_bad_regex: struct { pattern: []const u8, text: []const u8 },

    /// The walk cannot be done as `user`; fatal (status 1, nothing written).
    user_failed: struct { user: []const u8, text: []const u8 },

    /// A -findoptions word that is not understood; ends the walk.
    find_unknown_predicate: []const u8,

    /// A pruned path that ends in a slash; fatal (status 1, nothing written).
    prune_trailing_slash: []const u8,

    /// The temporary database could not be created or completely written;
    /// fatal (status 1). The old database is left as it was.
    create_failed: struct { tmp: []const u8, text: []const u8 },

    /// The finished database could not be moved into place; fatal (status 1).
    move_failed: struct { from: []const u8, to: []const u8, text: []const u8 },

    /// Nothing to write: "new database would be empty" (status stays 0).
    empty_database,
};

pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// What the executable exits with.
    status: u8 = 0,
};

/// Front-code the (already sorted) names as frcode does.
pub fn encode(gpa: std.mem.Allocator, paths: []const []const u8, out: *std.ArrayList(u8), format: Format) error{OutOfMemory}!void {
    // slocate: security level 1, and the first name carries no count.
    try out.appendSlice(gpa, if (format == .slocate) "1\x00" else "\x00LOCATE02\x00");
    var previous: []const u8 = "";
    var shared: i32 = 0;
    for (paths, 0..) |path, index| {
        if (format == .slocate and index == 0) {
            try out.appendSlice(gpa, path);
        } else {
            // Counts are 16-bit, so no longer prefix is ever shared.
            const limit = @min(previous.len, path.len, std.math.maxInt(i16));
            var n: usize = 0;
            while (n < limit and previous[n] == path[n]) n += 1;
            const difference = @as(i32, @intCast(n)) - shared;
            shared = @intCast(n);
            if (difference >= -127 and difference <= 127) {
                try out.append(gpa, @bitCast(@as(i8, @intCast(difference))));
            } else {
                var wide: [3]u8 = .{ 0x80, 0, 0 };
                std.mem.writeInt(i16, wide[1..], @intCast(difference), .big);
                try out.appendSlice(gpa, &wide);
            }
            try out.appendSlice(gpa, path[n..]);
        }
        try out.append(gpa, 0);
        previous = path;
    }
}

/// Walk the search paths and front-code the sorted names. Returns the database
/// bytes (allocated from `env.gpa`; the caller frees), or null when the options
/// are unusable (an event has been emitted and `status` is set).
pub fn buildDatabase(env: Env, options: Options, observer: Observer, status: *u8) error{OutOfMemory}!?[]u8 {
    var arena: std.heap.ArenaAllocator = .init(env.gpa);
    defer arena.deinit();
    var search = Search.prepare(env, arena.allocator(), options, observer) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fatal => {
            status.* = 1;
            return null;
        },
    };
    defer search.deinit();
    return search.collect() catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fatal => {
            status.* = 1;
            return null;
        },
    };
}

/// Search and replace the database `options.output`.
pub fn run(env: Env, options: Options, observer: Observer) error{OutOfMemory}!Result {
    var arena: std.heap.ArenaAllocator = .init(env.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var search = Search.prepare(env, a, options, observer) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fatal => return .{ .status = 1 },
    };
    defer search.deinit();

    // Messages speak of FILE.n, and one left from before is removed.
    const staging = try std.fmt.allocPrint(a, "{s}.n", .{options.output});
    _ = sys.unlinkAt(sys.cwdFd(), staging, false);

    const data = search.collect() catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fatal => return .{ .status = 1 },
    };
    defer env.gpa.free(data);
    // As mv: into the directory, if the output names one.
    var dest = options.output;
    var stat_err: sys.E = .SUCCESS;
    if (sys.fileStat(dest, true, &stat_err)) |st| {
        if (st.isDir()) dest = try std.fs.path.join(a, &.{ dest, std.fs.path.basename(staging) });
    }
    return .{ .status = try replace(env, a, dest, staging, data, observer) };
}

/// Write `data` to a new file of an unguessable name, so that nothing planted
/// in the directory is followed, and rename it over `output`.
fn replace(env: Env, a: Allocator, output: []const u8, staging: []const u8, data: []const u8, observer: Observer) error{OutOfMemory}!u8 {
    var err: sys.E = .SUCCESS;
    var tmp: []const u8 = "";
    var fd: sys.Handle = sys.invalid_handle;
    var tries: usize = 0;
    while (tries < 16) : (tries += 1) {
        var random: u32 = 0;
        env.io.random(std.mem.asBytes(&random));
        tmp = try std.fmt.allocPrint(a, "{s}.{x:0>8}", .{ staging, random });
        fd = sys.openFd(tmp, sys.O.WRONLY | sys.O.CREAT | sys.O.EXCL, 0o600, &err) orelse {
            if (err == .EXIST) continue;
            break;
        };
        break;
    }
    if (fd == sys.invalid_handle) {
        observer.emit(.{ .create_failed = .{ .tmp = staging, .text = sys.errnoText(err) } });
        // The script's status when its shell cannot create the file.
        return 2;
    }
    var failure = sys.writeAllFd(fd, data);
    if (failure == null) failure = sys.fchmodFd(fd, 0o644);
    if (sys.closeFd(fd)) |e| {
        if (failure == null) failure = e;
    }
    if (failure) |e| {
        _ = sys.unlinkAt(sys.cwdFd(), tmp, false);
        observer.emit(.{ .create_failed = .{ .tmp = staging, .text = sys.errnoText(e) } });
        return 1;
    }
    if (sys.renamePath(tmp, output, 0)) |e| {
        _ = sys.unlinkAt(sys.cwdFd(), tmp, false);
        observer.emit(.{ .move_failed = .{ .from = staging, .to = output, .text = sys.errnoText(e) } });
        return 1;
    }
    return 0;
}

const blanks = " \t\n";

const Account = struct {
    name: []const u8,
    uid: u32,
    gid: u32,
    groups: []const u32,
};

const WalkOptions = struct {
    xdev: bool = false,
    ignore_race: bool = false,
    mindepth: i64 = 0,
    maxdepth: i64 = -1,
};

/// A directory being searched. Heap-allocated: `level` must not move.
const Frame = struct {
    level: dirat.Level,
    entries: []sys.RawEntry = &.{},
    index: usize = 0,
    failure: ?sys.E = null,
    path_len: usize,
    depth: i64,
};

const Search = struct {
    env: Env,
    arena: Allocator,
    options: Options,
    observer: Observer,
    walk: WalkOptions = .{},
    /// The options or the pruned paths were rejected.
    broken: bool = false,
    prune: ?regex.Searcher = null,
    local: ?Account = null,
    remote: ?Account = null,
    mounts: fu.Mounts = .{ .list = &.{} },
    found: std.ArrayList([]const u8) = .empty,
    path: std.ArrayList(u8) = .empty,
    stack: std.ArrayList(*Frame) = .empty,
    root_dev: u64 = 0,

    /// Everything that is checked before anything is touched.
    fn prepare(env: Env, arena: Allocator, options: Options, observer: Observer) error{ OutOfMemory, Fatal }!Search {
        var s: Search = .{ .env = env, .arena = arena, .options = options, .observer = observer };
        errdefer s.deinit();
        try s.compilePrune();
        s.parseFindOptions();
        if (hasWords(options.searchpaths) and options.localuser.len > 0) s.local = try s.account(options.localuser);
        if (hasWords(options.netpaths) and builtin.os.tag != .windows and sys.identity().euid == 0) s.remote = try s.account(options.netuser);
        return s;
    }

    fn deinit(s: *Search) void {
        const gpa = s.env.gpa;
        if (s.prune) |*p| p.deinit();
        s.prune = null;
        while (s.stack.pop()) |frame| {
            _ = dirat.leave(&frame.level);
            sys.freeDirEntries(gpa, frame.entries);
            gpa.destroy(frame);
        }
        s.stack.deinit(gpa);
        s.path.deinit(gpa);
    }

    /// The pruned paths become one regular expression, `\(^A$\)\|\(^B$\)`,
    /// as the manual's description of PRUNEPATHS as a regex implies.
    fn compilePrune(s: *Search) error{ OutOfMemory, Fatal }!void {
        var pattern: std.ArrayList(u8) = .empty;
        var words: Words = .{ .search = s, .list = std.mem.tokenizeAny(u8, s.options.prunepaths, blanks) };
        while (try words.next()) |w| {
            if (w.len > 2 and w[0] == '/' and w[w.len - 1] == '/') {
                s.observer.emit(.{ .prune_trailing_slash = w });
                return error.Fatal;
            }
            // A blank inside a matched name separates two expressions too.
            var parts = std.mem.tokenizeAny(u8, w, blanks);
            while (parts.next()) |part| {
                if (pattern.items.len > 0) try pattern.appendSlice(s.arena, "\\|");
                try pattern.print(s.arena, "\\(^{s}$\\)", .{part});
            }
        }
        if (pattern.items.len == 0) return;
        var failure: fu.RegexFailure = .{ .text = "" };
        const re = fu.compileRegex(s.arena, pattern.items, .emacs, false, true, &failure) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.BadRegex => {
                s.observer.emit(.{ .find_bad_regex = .{ .pattern = pattern.items, .text = failure.text } });
                s.broken = true;
                return;
            },
        };
        s.prune = try rx.searcher(re, s.env.gpa);
    }

    fn parseFindOptions(s: *Search) void {
        var words = std.mem.tokenizeAny(u8, s.options.findoptions, blanks);
        const eq = std.mem.eql;
        while (words.next()) |w| {
            if (eq(u8, w, "-xdev") or eq(u8, w, "-mount")) {
                s.walk.xdev = true;
            } else if (eq(u8, w, "-ignore_readdir_race")) {
                s.walk.ignore_race = true;
            } else if (eq(u8, w, "-noignore_readdir_race")) {
                s.walk.ignore_race = false;
            } else if (eq(u8, w, "-maxdepth") or eq(u8, w, "-mindepth")) {
                // With no value left, the word reported is the "(" that would
                // follow the options on a find command line.
                const value = words.next() orelse "(";
                const n = numparse.parseInt(i64, value, 10) catch {
                    s.observer.emit(.{ .find_bad_number = .{ .option = w, .value = value } });
                    s.broken = true;
                    return;
                };
                if (w[2] == 'a') s.walk.maxdepth = n else s.walk.mindepth = n;
            } else if (!(eq(u8, w, "-depth") or eq(u8, w, "-d") or eq(u8, w, "-noleaf") or eq(u8, w, "-warn") or eq(u8, w, "-nowarn"))) {
                // -depth changes the order only, and the names get sorted.
                s.observer.emit(.{ .find_unknown_predicate = w });
                s.broken = true;
                return;
            }
        }
    }

    fn userFailed(s: *Search, user: []const u8, text: []const u8) error{Fatal} {
        s.observer.emit(.{ .user_failed = .{ .user = user, .text = text } });
        return error.Fatal;
    }

    /// Who to search as; null when it is the caller anyway.
    fn account(s: *Search, name: []const u8) error{ OutOfMemory, Fatal }!?Account {
        var db = userdb.Db.load(s.env.gpa, s.env.io);
        defer db.deinit();
        const user = db.userByName(name) orelse return s.userFailed(name, "no such user");
        const me = sys.identity();
        if (user.uid == me.euid) return null;
        if (me.euid != 0) return s.userFailed(name, "only root can search as another user");
        return .{
            .name = name,
            .uid = user.uid,
            .gid = user.gid,
            .groups = try db.groupsOf(s.arena, user.name, user.gid),
        };
    }

    /// Search `paths` with the effective ids and groups of `who`. Linux
    /// changes them for the calling thread only.
    fn searchAs(s: *Search, who: ?Account, paths: []const u8) error{ OutOfMemory, Fatal }!void {
        const account_ = who orelse return s.searchList(paths);
        const me = sys.identity();
        var buf: [65536]u32 = undefined;
        const groups = sys.supplementaryGroups(&buf);
        var failure = sys.setThreadGroups(account_.groups);
        if (failure == null) failure = sys.setThreadEffectiveGid(account_.gid);
        if (failure == null) failure = sys.setThreadEffectiveUid(account_.uid);
        const searched = if (failure == null) s.searchList(paths) else {};
        // The database is written with the caller's own rights again.
        const uid = sys.setThreadEffectiveUid(me.euid);
        const gid = sys.setThreadEffectiveGid(me.egid);
        const restored = sys.setThreadGroups(groups);
        if (failure orelse uid orelse gid orelse restored) |e| return s.userFailed(account_.name, sys.errnoText(e));
        return searched;
    }

    fn collect(s: *Search) error{ OutOfMemory, Fatal }![]u8 {
        const gpa = s.env.gpa;
        if (!s.broken) {
            s.mounts = try fu.Mounts.load(s.arena);
            try s.searchAs(s.local, s.options.searchpaths);
            try s.searchAs(s.remote, s.options.netpaths);
        }
        std.mem.sortUnstable([]const u8, s.found.items, {}, lessThan);
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(gpa);
        try encode(gpa, s.found.items, &out, s.options.format);
        return out.toOwnedSlice(gpa);
    }

    fn searchList(s: *Search, paths: []const u8) error{OutOfMemory}!void {
        var words: Words = .{ .search = s, .list = std.mem.tokenizeAny(u8, paths, blanks) };
        while (try words.next()) |w| try s.searchFrom(w);
    }

    /// Where `path`, as written in the options, is to be found: relative
    /// names start from `changecwd`. Null when that is empty.
    fn locate(s: *Search, path: []const u8) error{OutOfMemory}!?[]const u8 {
        if (path.len > 0 and std.fs.path.isAbsolute(path)) return path;
        const base = s.options.changecwd;
        if (base.len == 0 or path.len == 0) return null;
        const slash: []const u8 = if (winpath.isSep(base[base.len - 1])) "" else "/";
        return try std.mem.concat(s.arena, u8, &.{ base, slash, path });
    }

    /// Pathname expansion as a shell does it for an unquoted word, from the
    /// current directory (not `changecwd`, which only the walk uses).
    fn expand(s: *Search, word: []const u8) error{OutOfMemory}![]const []const u8 {
        const a = s.arena;
        var found: std.ArrayList([]const u8) = .empty;
        try found.append(a, if (word[0] == '/') "/" else "");
        var components = std.mem.tokenizeScalar(u8, word, '/');
        while (components.next()) |component| {
            var next: std.ArrayList([]const u8) = .empty;
            const pattern = std.mem.indexOfAny(u8, component, "*?[") != null;
            for (found.items) |prefix| {
                const slash: []const u8 = if (prefix.len == 0 or prefix[prefix.len - 1] == '/') "" else "/";
                if (!pattern) {
                    try next.append(a, try std.mem.concat(a, u8, &.{ prefix, slash, component }));
                    continue;
                }
                const dir = if (prefix.len == 0) "." else prefix;
                var err: sys.E = .SUCCESS;
                const fd = sys.openFd(dir, sys.O.RDONLY | sys.O.DIRECTORY | sys.O.NONBLOCK, 0, &err) orelse continue;
                defer _ = sys.closeFd(fd);
                const entries = sys.readDirNamesFd(s.env.gpa, fd, &err) orelse continue;
                defer sys.freeDirEntries(s.env.gpa, entries);
                for (entries) |entry| {
                    // A leading period is only matched by one written out.
                    if (entry.name[0] == '.' and component[0] != '.') continue;
                    if (!fnmatch.match(component, entry.name, .{})) continue;
                    try next.append(a, try std.mem.concat(a, u8, &.{ prefix, slash, entry.name }));
                }
            }
            found = next;
        }
        var kept: usize = 0;
        for (found.items) |path| {
            var err: sys.E = .SUCCESS;
            if (sys.fileStat(path, false, &err) == null) continue;
            found.items[kept] = path;
            kept += 1;
        }
        std.mem.sortUnstable([]const u8, found.items[0..kept], {}, lessThan);
        return found.items[0..kept];
    }

    fn walkError(s: *Search, path: []const u8, e: sys.E, depth: i64) void {
        // A starting point that is not there is no race.
        if (s.walk.ignore_race and e == .NOENT and depth > 0) return;
        s.observer.emit(.{ .find_error = .{ .path = path, .text = sys.errnoText(e) } });
    }

    fn searchFrom(s: *Search, start: []const u8) error{OutOfMemory}!void {
        const gpa = s.env.gpa;
        const full = try s.locate(start) orelse return s.walkError(start, .NOENT, 0);
        s.path.clearRetainingCapacity();
        try s.path.appendSlice(gpa, start);
        try s.record(null, full, 0);
        while (s.stack.items.len > 0) {
            const frame = s.stack.items[s.stack.items.len - 1];
            if (frame.index < frame.entries.len) {
                const name = frame.entries[frame.index].name;
                frame.index += 1;
                const root_only = frame.depth == 0 and std.mem.allEqual(u8, start, '/');
                s.path.shrinkRetainingCapacity(if (root_only) 1 else frame.path_len);
                if (!winpath.isSep(s.path.items[s.path.items.len - 1])) try s.path.append(gpa, '/');
                try s.path.appendSlice(gpa, name);
                try s.record(&frame.level, name, frame.depth + 1);
                continue;
            }
            _ = s.stack.pop();
            defer gpa.destroy(frame);
            sys.freeDirEntries(gpa, frame.entries);
            // Children have overwritten the path below it.
            if (frame.depth == 0) {
                s.path.clearRetainingCapacity();
                try s.path.appendSlice(gpa, start);
            } else s.path.shrinkRetainingCapacity(frame.path_len);
            if (frame.failure) |e| s.walkError(s.path.items, e, frame.depth);
            if (dirat.leave(&frame.level)) |e| {
                if (s.stack.items.len > 0) {
                    const above = s.stack.items[s.stack.items.len - 1];
                    above.index = above.entries.len;
                    s.walkError(s.path.items[0..above.path_len], e, above.depth);
                }
            }
        }
    }

    /// Record the entry whose path is in `path`, named `name` in `parent`,
    /// and open it if it is a directory to be searched.
    fn record(s: *Search, parent: ?*dirat.Level, name: []const u8, depth: i64) error{OutOfMemory}!void {
        const gpa = s.env.gpa;
        var err: sys.E = .SUCCESS;
        const st = sys.fileStatAt(dirat.fdOf(parent), name, false, &err) orelse return s.walkError(s.path.items, err, depth);
        if (depth == 0) s.root_dev = dirat.devOf(st);
        if (s.prunedFs(st)) return;
        const is_dir = st.isDir();
        if (is_dir) if (s.prune) |*prune| {
            // A name the matcher gives up on is left out, to be safe.
            const matched = prune.find(s.path.items, 0) catch return;
            if (matched != null) return;
        };
        if (depth >= s.walk.mindepth) try s.found.append(s.arena, try s.arena.dupe(u8, s.path.items));
        if (!is_dir or (s.walk.maxdepth >= 0 and depth >= s.walk.maxdepth)) return;
        if (s.walk.xdev and dirat.devOf(st) != s.root_dev) return;

        try s.stack.ensureUnusedCapacity(gpa, 1);
        const frame = try gpa.create(Frame);
        frame.* = .{ .level = undefined, .path_len = s.path.items.len, .depth = depth };
        if (dirat.enter(&frame.level, parent, name, .{ .expect = st, .same_device = s.walk.xdev })) |e| {
            gpa.destroy(frame);
            // Not subject to -ignore_readdir_race: the directory was there.
            s.observer.emit(.{ .find_error = .{ .path = s.path.items, .text = sys.errnoText(e) } });
            return;
        }
        if (sys.readDirNamesPartialFd(gpa, frame.level.fd, &err)) |listing| {
            frame.entries = listing.entries;
            frame.failure = listing.failure;
        } else {
            frame.failure = err;
        }
        s.stack.appendAssumeCapacity(frame);
    }

    fn prunedFs(s: *Search, st: sys.FileStat) bool {
        const kind = s.mounts.fsType(dirat.devOf(st));
        var words = std.mem.tokenizeAny(u8, s.options.prunefs, blanks);
        while (words.next()) |w| {
            if (std.mem.eql(u8, w, kind)) return true;
        }
        return false;
    }
};

/// The words of a path list, patterns expanded; one that matches nothing
/// stays as written.
const Words = struct {
    search: *Search,
    list: std.mem.TokenIterator(u8, .any),
    matches: []const []const u8 = &.{},

    fn next(w: *Words) error{OutOfMemory}!?[]const u8 {
        if (w.matches.len == 0) {
            const word = w.list.next() orelse return null;
            if (std.mem.indexOfAny(u8, word, "*?[") == null) return word;
            w.matches = try w.search.expand(word);
            if (w.matches.len == 0) return word;
        }
        defer w.matches = w.matches[1..];
        return w.matches[0];
    }
};

fn hasWords(list: []const u8) bool {
    return std.mem.indexOfNone(u8, list, blanks) != null;
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

test "encode front-codes sorted names" {
    const gpa = std.testing.allocator;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try encode(gpa, &.{ "/a", "/a/b", "/c" }, &out, .locate02);
    try std.testing.expectEqualSlices(u8, "\x00LOCATE02\x00" ++ "\x00/a\x00" ++ "\x02/b\x00" ++ "\xffc\x00", out.items);
}

test "encode slocate header and first name" {
    const gpa = std.testing.allocator;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try encode(gpa, &.{"/a"}, &out, .slocate);
    try std.testing.expectEqualSlices(u8, "1\x00/a\x00", out.items);
}

test "buildDatabase reports unusable options through status" {
    var status: u8 = 0;
    const data = try buildDatabase(.{ .io = std.testing.io, .gpa = std.testing.allocator }, .{ .output = "unused", .prunepaths = "/tmp/" }, .{}, &status);
    try std.testing.expectEqual(null, data);
    try std.testing.expectEqual(1, status);
}
