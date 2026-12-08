// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! `df` as a library: which file systems to report, their figures, and the
//! table or JSON form of them.
//!
//! Written from the GNU coreutils manual ("df invocation"), POSIX df, the
//! Linux man pages proc_pid_mountinfo(5), statfs(2) and statvfs(3), this
//! project's docs, and by observing the installed df and the previous build of
//! this one, given made-up mount tables and statfs(2) results through strace.

const std = @import("std");
const common = @import("common.zig");
const Sink = @import("sink.zig").Sink;
const sys = @import("../sys.zig");
const human = @import("../human.zig");
const localedata = @import("../localedata.zig");
const paths = @import("../paths.zig");
const winpath = @import("../winpath.zig");
const winapi = @import("../sys/windows.zig");
const dirat = @import("../dirat.zig");
const fsusage = @import("../fsusage.zig");
const windows = @import("builtin").os.tag == .windows;
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Env = common.Env;

pub const HeaderMode = enum {
    default,
    inodes,
    human,
    posix,
    output,
};

pub const Field = enum(u8) {
    source,
    fstype,
    size,
    used,
    avail,
    pcent,
    itotal,
    iused,
    iavail,
    ipcent,
    target,
    file,

    /// The field named by a `--output` list element (`size`, `pcent`, ...).
    pub fn parse(text: []const u8) ?Field {
        return std.meta.stringToEnum(Field, text);
    }

    pub fn name(f: Field) []const u8 {
        return @tagName(f);
    }
};

pub const Options = struct {
    /// -a: include dummy and inaccessible file systems.
    show_all: bool = false,
    /// -l: local file systems only.
    show_local: bool = false,
    /// -t / -x: only these types, or all but these (exact type names).
    select_types: []const []const u8 = &.{},
    exclude_types: []const []const u8 = &.{},
    /// Size unit: `human_opts` are the human.zig option bits (autoscale for
    /// -h/-H) and `block_size` the unit in bytes.
    human_opts: u32 = 0,
    block_size: u64 = 1024,
    /// Column set and header wording.
    header_mode: HeaderMode = .default,
    /// With `header_mode == .output`: the columns (empty: all of them).
    output_fields: []const Field = &.{},
    /// -T: add the type column (default/human/inodes/posix layouts).
    print_type: bool = false,
    /// --total: add a "total" row.
    grand_total: bool = false,
    /// Extension (decision 0003): the numeric report as a JSON array.
    json: bool = false,
    /// With `json`: one object per line instead of an array.
    json_lines: bool = false,
};

pub const Event = union(enum) {
    /// An operand or file system that could not be examined ("name: reason").
    cannot_stat: struct { name: []const u8, errno: std.os.linux.E },
    /// A device named as an operand is hidden by another mount.
    over_mounted: []const u8,
    /// /proc/self/mountinfo could not be read. `fatal`: the run stops
    /// (nothing can be listed); otherwise it is only a warning.
    mount_table_unreadable: struct { fatal: bool },
    /// Nothing matched (only reported when no other problem was).
    no_file_systems_processed,
};

pub const Result = struct {
    /// GNU's exit status: 0, or 1 after any problem.
    status: u8,
};

pub const Error = error{ OutOfMemory, WriteFailed };

// ------------------------------------------------------------- mount table

const Mount = struct {
    source: []const u8,
    target: []const u8,
    /// The directory of the file system that is mounted; "/" unless a bind.
    root: []const u8,
    fstype: []const u8,
    major: u32,
    minor: u32,
    remote: bool,
};

const dummy_types = [_][]const u8{
    "autofs",  "debugfs",  "devfs",  "devpts",     "devtmpfs", "fuse.portal",
    "fusectl", "ignore",   "kernfs", "mqueue",     "none",     "proc",
    "subfs",   "squashfs", "sysfs",  "rpc_pipefs",
};

/// Types that are served over a network whatever their source looks like.
const network_types = [_][]const u8{ "acfs", "afs", "auristorfs", "coda", "fhgfs", "gpfs", "ibrix", "ocfs2", "vxfs" };
const smb_types = [_][]const u8{ "cifs", "smb3", "smbfs" };

fn isOneOf(text: []const u8, list: []const []const u8) bool {
    for (list) |item| {
        if (std.mem.eql(u8, text, item)) return true;
    }
    return false;
}

fn isDummy(fstype: []const u8) bool {
    return isOneOf(fstype, &dummy_types);
}

fn isRemote(source: []const u8, fstype: []const u8) bool {
    return std.mem.indexOfScalar(u8, source, ':') != null or
        (std.mem.startsWith(u8, source, "//") and isOneOf(fstype, &smb_types)) or
        std.mem.eql(u8, source, "-hosts") or
        isOneOf(fstype, &network_types);
}

/// The table writes space, tab, newline and backslash as "\ooo".
fn unescape(arena: Allocator, text: []const u8) Allocator.Error![]const u8 {
    if (std.mem.indexOfScalar(u8, text, '\\') == null) return text;
    const out = try arena.alloc(u8, text.len);
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) : (n += 1) {
        if (text[i] == '\\' and i + 3 < text.len and isOctal(text[i + 1 ..][0..3])) {
            var value: u32 = 0;
            for (text[i + 1 ..][0..3]) |digit| value = value * 8 + (digit - '0');
            out[n] = @truncate(value);
            i += 4;
        } else {
            out[n] = text[i];
            i += 1;
        }
    }
    return out[0..n];
}

fn isOctal(digits: []const u8) bool {
    for (digits) |d| {
        if (d < '0' or d > '7') return false;
    }
    return true;
}

/// One line of mountinfo:
/// "id parent major:minor root target options [tags...] - type source ...".
fn parseLine(arena: Allocator, line: []const u8) Allocator.Error!?Mount {
    var it = std.mem.tokenizeScalar(u8, line, ' ');
    _ = it.next() orelse return null;
    _ = it.next() orelse return null;
    const device = it.next() orelse return null;
    const root = it.next() orelse return null;
    const target = it.next() orelse return null;
    while (true) {
        const tag = it.next() orelse return null;
        if (std.mem.eql(u8, tag, "-")) break;
    }
    const fstype = try unescape(arena, it.next() orelse return null);
    const source = try unescape(arena, it.next() orelse return null);
    const colon = std.mem.indexOfScalar(u8, device, ':') orelse return null;
    return .{
        .source = source,
        .target = try unescape(arena, target),
        .root = try unescape(arena, root),
        .fstype = fstype,
        .major = std.fmt.parseInt(u32, device[0..colon], 10) catch return null,
        .minor = std.fmt.parseInt(u32, device[colon + 1 ..], 10) catch return null,
        .remote = isRemote(source, fstype),
    };
}

/// The mounted file systems, in mount order; null when they cannot be listed.
fn readMounts(arena: Allocator) Allocator.Error!?[]const Mount {
    var list: std.ArrayList(Mount) = .empty;
    if (windows) {
        try readDrives(arena, &list);
        return list.items;
    }
    var err: sys.E = .SUCCESS;
    const fd = sys.openFd("/proc/self/mountinfo", sys.O.RDONLY, 0, &err) orelse return null;
    defer _ = sys.closeFd(fd);
    var data: std.ArrayList(u8) = .empty;
    var buf: [16 * 1024]u8 = undefined;
    while (true) {
        const n = sys.readFd(fd, &buf, &err) orelse break;
        if (n == 0) break;
        try data.appendSlice(arena, buf[0..n]);
    }
    var lines = std.mem.splitScalar(u8, data.items, '\n');
    while (lines.next()) |line| {
        if (try parseLine(arena, line)) |m| try list.append(arena, m);
    }
    return list.items;
}

/// Windows has no mount table: the drive letters stand in for it.
fn readDrives(arena: Allocator, list: *std.ArrayList(Mount)) Allocator.Error!void {
    if (!windows) return;
    const present = winapi.GetLogicalDrives();
    for (0..26) |i| {
        if (present & (@as(u32, 1) << @intCast(i)) == 0) continue;
        const letter: u8 = 'A' + @as(u8, @intCast(i));
        var buf: [256]u8 = undefined;
        const volume = winapi.volume(letter, &buf) orelse continue;
        try list.append(arena, .{
            .source = try std.fmt.allocPrint(arena, "{c}:", .{letter}),
            .target = try std.fmt.allocPrint(arena, "{c}:\\", .{letter}),
            .root = "\\",
            .fstype = try arena.dupe(u8, volume.file_system),
            .major = 0,
            .minor = 0,
            .remote = volume.remote,
        });
    }
}

// ----------------------------------------------------------------- figures

/// An unknown count, as statfs(2) gives it (-1) and as it is held here.
const UMAX = std.math.maxInt(u64);

/// statfs(2) uses -1, and some systems -2, for "not known".
fn isKnown(v: u64) bool {
    return v < UMAX - 1;
}

/// A count that may be negative or unknown.
const Amount = struct {
    magnitude: u64 = UMAX,
    negative: bool = false,

    fn of(v: u64) Amount {
        return if (isKnown(v)) .{ .magnitude = v } else .{};
    }

    fn signed(v: u64) Amount {
        const negative = v >> 63 != 0;
        return .{ .magnitude = if (negative) 0 -% v else v, .negative = negative };
    }

    fn difference(a: u64, b: u64) Amount {
        if (!isKnown(a) or !isKnown(b)) return .{};
        return .excess(a, b);
    }

    /// `a` less `b`, negative when `b` is the larger.
    fn excess(a: u64, b: u64) Amount {
        return if (a >= b) .{ .magnitude = a - b } else .{ .magnitude = b - a, .negative = true };
    }

    fn known(a: Amount) bool {
        return a.magnitude != UMAX;
    }

    fn twos(a: Amount) u64 {
        return if (a.negative) 0 -% a.magnitude else a.magnitude;
    }

    /// The value times `unit`, for the JSON form.
    fn times(a: Amount, unit: u64) ?i128 {
        if (!a.known()) return null;
        const product = std.math.mul(i128, a.magnitude, unit) catch return null;
        return if (a.negative) -product else product;
    }
};

/// The figures of one line: block counts in units of `unit` bytes.
const Figures = struct {
    unit: u64 = UMAX,
    size: Amount = .{},
    used: Amount = .{},
    avail: Amount = .{},
    free: Amount = .{},
    itotal: Amount = .{},
    iused: Amount = .{},
    iavail: Amount = .{},

    fn from(fs: sys.StatFs) Figures {
        return .{
            .unit = if (fs.frsize != 0) fs.frsize else fs.bsize,
            .size = .of(fs.blocks),
            .used = .difference(fs.blocks, fs.bfree),
            // Negative when the blocks reserved for root are being used.
            .avail = if (isKnown(fs.bavail)) .signed(fs.bavail) else .{},
            .free = .of(fs.bfree),
            .itotal = .of(fs.files),
            .iused = .difference(fs.files, fs.ffree),
            .iavail = .of(fs.ffree),
        };
    }
};

/// Used space as a share of what an ordinary user could have, rounded up.
/// Null when either is unknown, or the share is meaningless.
fn percent(v: struct { used: u64, available: u64, used_negative: bool = false, available_negative: bool = false }) ?u64 {
    if (v.used == UMAX or v.available == UMAX) return null;
    if (!v.used_negative and !v.available_negative and v.used <= UMAX / 100) {
        if (std.math.add(u64, v.used, v.available)) |all| {
            if (all == 0) return null;
            return std.math.divCeil(u64, v.used * 100, all) catch null;
        } else |_| {}
    }
    var used: f64 = @floatFromInt(v.used);
    if (v.used_negative) used = -used;
    var available: f64 = @floatFromInt(v.available);
    if (v.available_negative) available = -available;
    const all = used + available;
    if (all == 0) return null;
    const share = @ceil(used * 100 / all);
    if (share < 0) return null;
    return std.math.lossyCast(u64, share);
}

fn percentOf(used: Amount, available: Amount) ?u64 {
    // For the share, -1 and -2 mean "not known", as in what statfs(2) gave.
    if (!isKnown(used.twos()) or !isKnown(available.twos())) return null;
    return percent(.{
        .used = used.magnitude,
        .used_negative = used.negative,
        .available = available.magnitude,
        .available_negative = available.negative,
    });
}

/// The grand total, in bytes and inodes. Sums wrap rather than trap on the
/// nonsense a file system may report; unknown values count as nothing.
const Total = struct {
    size: u64 = 0,
    free: u64 = 0,
    avail: Amount = .{ .magnitude = 0 },
    files: u64 = 0,
    ffree: u64 = 0,

    fn add(t: *Total, f: Figures) void {
        if (f.size.known()) t.size +%= f.size.magnitude *% f.unit;
        if (f.free.known()) t.free +%= f.free.magnitude *% f.unit;
        if (f.avail.known()) {
            const more: Amount = .{ .magnitude = f.avail.magnitude *% f.unit, .negative = f.avail.negative };
            const sum = t.avail.twos() +% more.twos();
            if (t.avail.negative or more.negative) {
                const negative = @as(i64, @bitCast(sum)) <= 0;
                t.avail = .{ .magnitude = if (negative) 0 -% sum else sum, .negative = negative };
            } else t.avail.magnitude = sum;
        }
        if (f.itotal.known()) t.files +%= f.itotal.magnitude;
        if (f.iavail.known()) t.ffree +%= f.iavail.magnitude;
    }

    fn figures(t: Total) Figures {
        return .{
            .unit = 1,
            .size = .{ .magnitude = t.size },
            .used = .excess(t.size, t.free),
            .avail = t.avail,
            .free = .{ .magnitude = t.free },
            .itotal = .{ .magnitude = t.files },
            .iused = .excess(t.files, t.ffree),
            .iavail = .{ .magnitude = t.ffree },
        };
    }
};

// --------------------------------------------------------------- selection

/// One line of the report. "-" stands for a source or type not known.
const Row = struct {
    source: []const u8,
    fstype: []const u8,
    target: []const u8,
    /// The operand that asked for it.
    file: ?[]const u8 = null,
    figures: Figures = .{},
    total: bool = false,
};

const Report = struct {
    arena: Allocator,
    env: Env,
    options: Options,
    observer: common.Observer(Event),
    mounts: []const Mount = &.{},
    rows: std.ArrayList(Row) = .empty,
    status: u8 = 0,

    fn fail(r: *Report, name: []const u8, errno: sys.E) void {
        r.status = 1;
        r.observer.emit(.{ .cannot_stat = .{ .name = name, .errno = errno } });
    }

    fn wanted(r: *const Report, m: Mount) bool {
        const o = r.options;
        if (o.show_local and m.remote) return false;
        if (o.select_types.len > 0 and !isOneOf(m.fstype, o.select_types)) return false;
        return !isOneOf(m.fstype, o.exclude_types);
    }

    fn addRow(r: *Report, row: Row) Allocator.Error!void {
        try r.rows.append(r.arena, row);
    }

    /// Add the line for `m`, asking about the file system at `probe`.
    fn examine(r: *Report, m: Mount, probe: []const u8, file: []const u8) Allocator.Error!void {
        if (!r.wanted(m)) return;
        var err: sys.E = .SUCCESS;
        const fs = sys.statfs(probe, &err) orelse return r.fail(probe, err);
        try r.addRow(.{ .source = m.source, .fstype = m.fstype, .target = m.target, .file = file, .figures = .from(fs) });
    }

    // ---- every mounted file system

    fn deviceAt(path: []const u8) ?u64 {
        var err: sys.E = .SUCCESS;
        const st = sys.fileStat(path, true, &err) orelse return null;
        return dirat.devOf(st);
    }

    /// Whether `new`, mounted later on the same device, is the better one to
    /// name the file system by.
    fn replaces(new: Mount, old: Mount) bool {
        // A device path says more than a made-up name.
        if (std.mem.indexOfScalar(u8, new.source, '/') != null and
            std.mem.indexOfScalar(u8, old.source, '/') == null) return true;
        // Mounted over the old one.
        if (std.mem.eql(u8, new.target, old.target)) return true;
        // Nearer the top, unless it shows less of the file system.
        return new.target.len < old.target.len and new.root.len <= old.root.len;
    }

    /// Whether a listing of everything leaves `m` out.
    fn leftOut(r: *const Report, m: Mount) bool {
        return !r.wanted(m) or (!r.options.show_all and isDummy(m.fstype));
    }

    fn listAll(r: *Report) Allocator.Error!void {
        const o = r.options;
        const Candidate = struct { mount: Mount, device: u64 };
        var listed: std.ArrayList(Candidate) = .empty;
        var chosen: std.ArrayList(Mount) = .empty;
        // Device number to the latest entry of `chosen` for it.
        var by_device: std.AutoHashMapUnmanaged(u64, usize) = .empty;
        for (r.mounts) |m| {
            // What is left out is not looked at (that could mount something),
            // and some of the rest cannot be: the table's number serves for
            // those. They still take the device's place, so a later mount is
            // weighed against them, not against what came before.
            const out = r.leftOut(m);
            const seen: ?u64 = if (out) null else deviceAt(m.target);
            const device = seen orelse ((@as(u64, m.major) << 32) | m.minor);
            if (!out) try listed.append(r.arena, .{ .mount = m, .device = device });
            const slot = try by_device.getOrPut(r.arena, device);
            if (slot.found_existing and seen != null) {
                const old = &chosen.items[slot.value_ptr.*];
                // Different exports of one server are worth a line each,
                // except that they must not be added up twice.
                const distinct = !o.grand_total and old.remote and m.remote and !std.mem.eql(u8, old.source, m.source);
                if (!distinct) {
                    if (replaces(m, old.*)) old.* = m;
                    continue;
                }
            }
            slot.value_ptr.* = chosen.items.len;
            try chosen.append(r.arena, m);
        }

        if (!o.show_all) {
            for (chosen.items) |m| {
                if (!r.leftOut(m)) try r.listOne(m, false);
            }
            return;
        }
        for (listed.items) |c| {
            const best = chosen.items[by_device.get(c.device).?];
            // Hidden behind another file system: its figures would be those.
            const hidden = !std.mem.eql(u8, best.source, c.mount.source) and !(best.remote and c.mount.remote);
            try r.listOne(c.mount, hidden);
        }
    }

    fn listOne(r: *Report, m: Mount, hidden: bool) Allocator.Error!void {
        const blank: Row = .{ .source = m.source, .fstype = "-", .target = m.target };
        if (hidden) return r.addRow(blank);
        var err: sys.E = .SUCCESS;
        const fs = sys.statfs(m.target, &err) orelse {
            // Not ours to look at, or gone: only -a mentions it.
            if (err != .NOENT and err != .ACCES) return r.fail(m.target, err);
            if (r.options.show_all) try r.addRow(blank);
            return;
        };
        if (fs.blocks == 0 and !r.options.show_all) return;
        try r.addRow(.{ .source = m.source, .fstype = m.fstype, .target = m.target, .figures = .from(fs) });
    }

    // ---- the file system of an operand

    fn canonical(r: *Report, path: []const u8) Allocator.Error![]const u8 {
        const full = paths.resolve(.{ .gpa = r.arena, .io = r.env.io }, path, .existing) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return path,
        };
        return full;
    }

    /// For an operand that is a device: report what is mounted from it. False
    /// when nothing is, and the node itself is what was meant.
    fn reportDevice(r: *Report, operand: []const u8) Allocator.Error!bool {
        const device = try r.canonical(operand);
        // Where each directory was last mounted on, and from what.
        var on_top: std.StringHashMapUnmanaged([]const u8) = .empty;
        for (r.mounts) |m| try on_top.put(r.arena, m.target, m.source);
        var best: ?Mount = null;
        var over_mounted = false;
        for (r.mounts) |m| {
            if (!std.mem.eql(u8, try r.canonical(m.source), device)) continue;
            if (!std.mem.eql(u8, try r.canonical(on_top.get(m.target).?), device)) {
                over_mounted = true;
            } else if (best == null or m.target.len < best.?.target.len) {
                best = m;
            }
        }
        if (best) |m| {
            try r.examine(m, m.target, operand);
        } else if (over_mounted) {
            r.status = 1;
            r.observer.emit(.{ .over_mounted = operand });
        } else return false;
        return true;
    }

    fn samePath(a: []const u8, b: []const u8) bool {
        return if (windows) std.ascii.eqlIgnoreCase(a, b) else std.mem.eql(u8, a, b);
    }

    fn isWithin(path: []const u8, dir: []const u8) bool {
        if (dir.len > path.len or !samePath(path[0..dir.len], dir)) return false;
        if (dir.len == path.len) return true;
        // A root ends in its separator; any other directory is followed by one.
        const root = std.mem.eql(u8, dir, "/") or (windows and winpath.driveFloor(dir) == dir.len);
        return root or winpath.isSep(path[dir.len]);
    }

    /// May `m` take the place of `best`? A dummy never displaces a real one.
    fn preferable(m: Mount, best: ?Mount) bool {
        const b = best orelse return true;
        return !isDummy(m.fstype) or isDummy(b.fstype);
    }

    /// The mount holding the file `full`, which is on `device`.
    fn mountOf(r: *const Report, full: []const u8, st: sys.FileStat) ?Mount {
        const device = dirat.devOf(st);
        var best: ?Mount = null;
        for (r.mounts) |m| {
            if (!isWithin(full, m.target)) continue;
            if (best) |b| {
                if (m.target.len < b.target.len) continue;
            }
            if (preferable(m, best)) best = m;
        }
        if (best) |b| {
            if (deviceAt(b.target) == device) return b;
        }
        // The path does not tell (the file system is mounted elsewhere, say):
        // look the device up by its number.
        best = null;
        for (r.mounts) |m| {
            if (m.major != st.dev_major or m.minor != st.dev_minor) continue;
            if (preferable(m, best) and deviceAt(m.target) == device) best = m;
        }
        return best;
    }

    fn reportFile(r: *Report, operand: []const u8, st: sys.FileStat) Allocator.Error!void {
        const kind = st.mode & 0o170000;
        if (kind == 0o020000 or kind == 0o060000) {
            if (try r.reportDevice(operand)) return;
        }
        // A pipe reached through /proc, say, has no path to look up.
        var full: []const u8 = paths.resolve(.{ .gpa = r.arena, .io = r.env.io }, operand, .existing) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return,
        };
        if (r.mountOf(full, st)) |m| {
            // Windows can only be asked about a directory.
            return r.examine(m, if (windows) m.target else operand, operand);
        }

        // Not in the table: go up as far as the device stays the same.
        const device = dirat.devOf(st);
        while (std.fs.path.dirname(full)) |up| {
            if (deviceAt(up) != device) break;
            full = up;
        }
        var err: sys.E = .SUCCESS;
        const fs = sys.statfs(full, &err) orelse return r.fail(full, err);
        try r.addRow(.{ .source = "-", .fstype = "-", .target = full, .file = operand, .figures = .from(fs) });
    }

    fn gather(r: *Report, operands: []const []const u8) Allocator.Error!void {
        // Every operand is looked at before anything else, which also mounts
        // what is mounted on demand.
        const stats = try r.arena.alloc(?sys.FileStat, operands.len);
        for (operands, stats) |operand, *st| {
            var err: sys.E = .SUCCESS;
            st.* = sys.fileStat(operand, true, &err);
            if (st.* == null) r.fail(operand, err);
        }

        if (try readMounts(r.arena)) |mounts| {
            r.mounts = mounts;
        } else {
            const o = r.options;
            const fatal = operands.len == 0 or o.show_all or o.show_local or
                o.select_types.len > 0 or o.exclude_types.len > 0;
            r.observer.emit(.{ .mount_table_unreadable = .{ .fatal = fatal } });
            if (fatal) {
                r.status = 1;
                return;
            }
        }

        if (operands.len == 0) {
            try r.listAll();
        } else for (operands, stats) |operand, st| {
            if (st) |s| try r.reportFile(operand, s);
        }

        if (r.rows.items.len == 0) {
            if (r.status == 0) r.observer.emit(.no_file_systems_processed);
            r.status = 1;
        } else if (r.options.grand_total) {
            var total: Total = .{};
            for (r.rows.items) |row| total.add(row.figures);
            try r.addRow(.{ .source = "-", .fstype = "-", .target = "-", .figures = total.figures(), .total = true });
        }
    }
};

// ------------------------------------------------------------------ output

fn jsonEntry(row: Row) fsusage.Entry {
    const f = row.figures;
    const unit: ?u64 = if (isKnown(f.unit)) f.unit else null;
    return .{
        .total = row.total,
        .source = if (std.mem.eql(u8, row.source, "-")) null else row.source,
        .fstype = if (std.mem.eql(u8, row.fstype, "-")) null else row.fstype,
        .target = if (row.total) null else row.target,
        .file = row.file,
        .block_size = unit,
        .size = if (unit) |u| f.size.times(u) else null,
        .used = if (unit) |u| f.used.times(u) else null,
        .avail = if (unit) |u| f.avail.times(u) else null,
        .free = if (unit) |u| f.free.times(u) else null,
        .use_percent = percentOf(f.used, f.avail),
        .inodes = f.itotal.times(1),
        .inodes_used = f.iused.times(1),
        .inodes_avail = f.iavail.times(1),
        .inodes_use_percent = percentOf(f.iused, f.iavail),
    };
}

fn writeJson(r: *const Report, writer: *Io.Writer) Error!void {
    if (r.rows.items.len == 0) return;
    const entries = try r.arena.alloc(fsusage.Entry, r.rows.items.len);
    for (r.rows.items, entries) |row, *e| e.* = jsonEntry(row);
    if (r.options.json_lines) {
        try fsusage.writeJsonLines(writer, entries);
    } else try fsusage.writeJson(writer, entries);
}

/// The columns of a bare `--output`, in the manual's order.
const all_fields = [_]Field{ .source, .fstype, .itotal, .iused, .iavail, .ipcent, .size, .used, .avail, .pcent, .file, .target };

const Table = struct {
    arena: Allocator,
    options: Options,
    numeric: ?localedata.Numeric,
    fields: []const Field,

    fn fieldsOf(arena: Allocator, o: Options) Allocator.Error![]const Field {
        if (o.header_mode == .output) {
            return if (o.output_fields.len > 0) o.output_fields else &all_fields;
        }
        const figures: []const Field = if (o.header_mode == .inodes)
            &.{ .itotal, .iused, .iavail, .ipcent }
        else
            &.{ .size, .used, .avail, .pcent };
        const kind: []const Field = if (o.print_type) &.{.fstype} else &.{};
        return std.mem.concat(arena, Field, &.{ &.{.source}, kind, figures, &.{.target} });
    }

    fn heading(t: *const Table, field: Field) Allocator.Error![]const u8 {
        const mode = t.options.header_mode;
        return switch (field) {
            .source => "Filesystem",
            .fstype => "Type",
            .itotal => "Inodes",
            .iused => "IUsed",
            .iavail => "IFree",
            .ipcent => "IUse%",
            .size => t.sizeHeading(),
            .used => "Used",
            .avail => if (mode == .human or mode == .output) "Avail" else "Available",
            .pcent => if (mode == .posix) "Capacity" else "Use%",
            .file => "File",
            .target => "Mounted on",
        };
    }

    /// "Size", or the unit: in full for POSIX, else as short as it goes.
    fn sizeHeading(t: *const Table) Allocator.Error![]const u8 {
        const o = t.options;
        if (o.header_mode == .human or (o.header_mode == .output and o.human_opts & human.autoscale != 0)) return "Size";
        if (o.header_mode == .posix) return std.fmt.allocPrint(t.arena, "{d}-blocks", .{o.block_size});

        // Count in whichever of 1024 and 1000 divides the unit more often.
        var opts = human.autoscale | human.si | human.suppress_point_zero | (o.human_opts & human.b_suffix);
        opts |= if (timesDivisible(o.block_size, 1024) > timesDivisible(o.block_size, 1000)) human.base_1024 else human.b_suffix;
        var buf: [human.longest]u8 = undefined;
        const unit = human.readable(o.block_size, &buf, opts, 1, 1);
        return std.fmt.allocPrint(t.arena, "{s}-blocks", .{unit});
    }

    fn timesDivisible(value: u64, by: u64) u32 {
        var v = value;
        var n: u32 = 0;
        while (v != 0 and v % by == 0) : (n += 1) v /= by;
        return n;
    }

    fn number(t: *const Table, a: Amount, from: u64, to: u64) Allocator.Error![]const u8 {
        if (!a.known()) return "-";
        var buf: [human.longest]u8 = undefined;
        const text = human.readableIn(a.magnitude, &buf, t.options.human_opts, from, to, t.numeric);
        return std.mem.concat(t.arena, u8, &.{ if (a.negative) "-" else "", text });
    }

    fn share(t: *const Table, value: ?u64) Allocator.Error![]const u8 {
        return if (value) |v| std.fmt.allocPrint(t.arena, "{d}%", .{v}) else "-";
    }

    /// Names must not write control characters to a terminal.
    fn printable(t: *const Table, text: []const u8) Allocator.Error![]const u8 {
        const copy = try t.arena.dupe(u8, text);
        for (copy) |*c| {
            if (std.ascii.isControl(c.*)) c.* = '?';
        }
        return copy;
    }

    fn cell(t: *const Table, row: Row, field: Field) Allocator.Error![]const u8 {
        const f = row.figures;
        const unit = t.options.block_size;
        return switch (field) {
            .source => if (row.total) "total" else t.printable(row.source),
            .fstype => t.printable(row.fstype),
            .itotal => t.number(f.itotal, 1, 1),
            .iused => t.number(f.iused, 1, 1),
            .iavail => t.number(f.iavail, 1, 1),
            .ipcent => t.share(percentOf(f.iused, f.iavail)),
            .size => t.number(f.size, f.unit, unit),
            .used => t.number(f.used, f.unit, unit),
            .avail => t.number(f.avail, f.unit, unit),
            .pcent => t.share(percentOf(f.used, f.avail)),
            .file => t.printable(row.file orelse "-"),
            // With no source column the total is named here.
            .target => if (row.total and std.mem.indexOfScalar(Field, t.fields, .source) == null)
                "total"
            else
                t.printable(row.target),
        };
    }

    fn leftAligned(field: Field) bool {
        return switch (field) {
            .source, .fstype, .file, .target => true,
            else => false,
        };
    }

    fn minimumWidth(field: Field) usize {
        return switch (field) {
            .source => 14,
            .fstype => 4,
            .size, .used, .avail, .itotal, .iused, .iavail => 5,
            else => 0,
        };
    }

    fn write(t: *const Table, rows: []const Row, out: *Sink) Allocator.Error!void {
        const columns = t.fields.len;
        const cells = try t.arena.alloc([]const u8, columns * (rows.len + 1));
        const widths = try t.arena.alloc(usize, columns);
        for (t.fields, 0..) |field, c| {
            widths[c] = minimumWidth(field);
            cells[c] = try t.heading(field);
            for (rows, 1..) |row, line| cells[line * columns + c] = try t.cell(row, field);
        }
        for (cells, 0..) |text, i| widths[i % columns] = @max(widths[i % columns], text.len);

        for (cells, 0..) |text, i| {
            const c = i % columns;
            const last = c + 1 == columns;
            const left = leftAligned(t.fields[c]);
            if (!left) pad(out, widths[c] - text.len);
            out.write(text);
            if (left and !last) pad(out, widths[c] - text.len);
            out.writeByte(if (last) '\n' else ' ');
        }
    }

    fn pad(out: *Sink, count: usize) void {
        for (0..count) |_| out.writeByte(' ');
    }
};

/// Report on the file systems holding `operands`, or on every mounted file
/// system when there are none. The writer is flushed when done.
pub fn run(env: Env, options: Options, operands: []const []const u8, writer: *Io.Writer, observer: common.Observer(Event)) Error!Result {
    var arena_state = std.heap.ArenaAllocator.init(env.gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var report: Report = .{ .arena = arena, .env = env, .options = options, .observer = observer };
    try report.gather(operands);

    if (options.json) {
        try writeJson(&report, writer);
    } else if (report.rows.items.len > 0) {
        const table: Table = .{
            .arena = arena,
            .options = options,
            .numeric = if (options.human_opts & human.group_digits != 0)
                localedata.numeric(env.io, arena, env.environ)
            else
                null,
            .fields = try Table.fieldsOf(arena, options),
        };
        var out = Sink.init(writer);
        try table.write(report.rows.items, &out);
        try out.check();
    }
    try writer.flush();
    return .{ .status = report.status };
}

test "percent rounds up like GNU df" {
    try std.testing.expectEqual(@as(?u64, 34), percent(.{ .used = 1, .available = 2 }));
    try std.testing.expectEqual(@as(?u64, 50), percent(.{ .used = 50, .available = 50 }));
    try std.testing.expectEqual(@as(?u64, null), percent(.{ .used = UMAX, .available = 1 }));
}

test "Field.parse knows the --output names" {
    try std.testing.expectEqual(Field.pcent, Field.parse("pcent").?);
    try std.testing.expect(Field.parse("bogus") == null);
}

test "dummy and remote file system classification" {
    try std.testing.expect(isDummy("proc"));
    try std.testing.expect(!isDummy("ext4"));
    try std.testing.expect(isRemote("host:/export", "nfs"));
    try std.testing.expect(!isRemote("/dev/sda1", "ext4"));
}
