// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! `stat` as a library: the format directives, the default and terse layouts,
//! and the JSON form.
//!
//! Written from the GNU coreutils manual ("stat invocation") and stat(1),
//! printf(3), statx(2), statfs(2), this project's docs, and by observing the
//! installed stat and the previous build of this one.

const std = @import("std");
const builtin = @import("builtin");
const winpath = @import("../winpath.zig");
const quotearg = @import("../quotearg.zig");
const common = @import("common.zig");
const Sink = @import("sink.zig").Sink;
const sys = @import("../sys.zig");
const tzmod = @import("../tz.zig");
const strftime = @import("../strftime.zig");
const userdb = @import("../userdb.zig");
const owners = @import("../owners.zig");
const fileinfo = @import("../fileinfo.zig");
const cli = @import("../cli.zig");
const paths = @import("../paths.zig");
const dirat = @import("../dirat.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const windows = builtin.os.tag == .windows;

pub const Env = common.Env;

pub const quoting_styles = [_][]const u8{ "literal", "shell", "shell-always", "shell-escape", "shell-escape-always", "c", "c-maybe", "escape", "locale", "clocale" };

pub const Options = struct {
    /// -f: report on the file systems holding the names.
    fs_mode: bool = false,
    /// -L.
    follow: bool = false,
    /// -t; a `format` takes precedence.
    terse: bool = false,
    /// -c or --printf.
    format: ?[]const u8 = null,
    /// `format` came from --printf: backslash escapes, no added newline.
    printf_mode: bool = false,
    /// Extension (decision 0003); `format` and `terse` are then ignored.
    json: bool = false,
    /// How %N quotes: one of `quoting_styles`.
    quoting: []const u8 = "literal",
};

pub const Event = union(enum) {
    /// `-` given in file system mode.
    stdin_in_fs_mode: []const u8,

    cannot_statfs: NameErrno,

    cannot_stat_stdin,

    cannot_stat: NameErrno,

    cannot_read_link: struct { name: []const u8, err: anyerror },

    cannot_get_context: NameErrno,

    cannot_canonicalize: []const u8,

    out_of_memory,

    /// A printf escape that GNU does not know (warning only).
    unrecognized_escape: u8,

    backslash_at_end,

    /// The text of a malformed `%` directive; `run` then fails with
    /// `error.InvalidDirective`.
    invalid_directive: []const u8,

    pub const NameErrno = struct {
        name: []const u8,

        errno: std.os.linux.E,
    };

    /// Events that GNU prints after the output produced so far has been
    /// flushed (the file could not be examined at all).
    pub fn isStatFailure(ev: Event) bool {
        return switch (ev) {
            .cannot_statfs, .cannot_stat_stdin, .cannot_stat => true,
            else => false,
        };
    }
};

pub const Result = struct {
    failed: bool,
};

pub const Error = error{ OutOfMemory, WriteFailed, InvalidDirective };

// ------------------------------------------------------- printf conversions

/// The largest width or precision C's printf can be given.
const int_max = std.math.maxInt(i32);

/// The flags, width and precision between "%" and the directive letter.
const Spec = struct {
    left: bool = false,
    zero: bool = false,
    plus: bool = false,
    space: bool = false,
    alternate: bool = false,
    width: u64 = 0,
    precision: ?u64 = null,
    /// A "." with no digits, which for the times in seconds means all nine.
    bare_point: bool = false,

    /// More than printf could take: the directive then prints nothing.
    fn tooLarge(s: Spec) bool {
        return s.width > int_max or (s.precision orelse 0) > int_max;
    }
};

const flag_characters = "'-+ #0I";

/// The length of the flags, width and precision at the start of `text`.
fn specLength(text: []const u8) usize {
    var i: usize = 0;
    while (i < text.len and std.mem.indexOfScalar(u8, flag_characters, text[i]) != null) i += 1;
    while (i < text.len and std.ascii.isDigit(text[i])) i += 1;
    if (i < text.len and text[i] == '.') {
        i += 1;
        while (i < text.len and std.ascii.isDigit(text[i])) i += 1;
    }
    return i;
}

fn readCount(text: []const u8, i: *usize) u64 {
    var n: u64 = 0;
    while (i.* < text.len and std.ascii.isDigit(text[i.*])) : (i.* += 1) {
        n = n *| 10 +| (text[i.*] - '0');
    }
    return n;
}

fn parseFlags(text: []const u8) Spec {
    var spec: Spec = .{};
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        switch (text[i]) {
            '-' => spec.left = true,
            '0' => spec.zero = true,
            '+' => spec.plus = true,
            ' ' => spec.space = true,
            '#' => spec.alternate = true,
            // Grouping and alternative digits are not done.
            '\'', 'I' => {},
            else => break,
        }
    }
    spec.width = readCount(text, &i);
    if (i < text.len and text[i] == '.') {
        i += 1;
        spec.bare_point = i == text.len;
        spec.precision = readCount(text, &i);
    }
    return spec;
}

fn pad(out: *Sink, byte: u8, count: u64) void {
    // Most directives have no width: do not fill a block for nothing.
    if (count == 0) return;
    const block: [64]u8 = @splat(byte);
    var left = count;
    while (left > 0 and !out.failed) {
        const n: usize = @intCast(@min(left, block.len));
        out.write(block[0..n]);
        left -= n;
    }
}

/// %s
fn outString(out: *Sink, spec: Spec, text: []const u8) void {
    if (spec.tooLarge()) return;
    const shown = text[0..@intCast(@min(text.len, spec.precision orelse text.len))];
    const fill = spec.width -| shown.len;
    if (!spec.left) pad(out, ' ', fill);
    out.write(shown);
    if (spec.left) pad(out, ' ', fill);
}

fn integer(out: *Sink, spec: Spec, negative: bool, magnitude: u64, base: u8, takes_sign: bool) void {
    if (spec.tooLarge()) return;
    var buf: [64]u8 = undefined;
    var digits: []const u8 = buf[0..std.fmt.printInt(&buf, magnitude, base, .lower, .{})];
    if (spec.precision == 0 and magnitude == 0) digits = "";
    var zeros: u64 = (spec.precision orelse 0) -| digits.len;
    var prefix: []const u8 = "";
    if (negative) {
        prefix = "-";
    } else if (takes_sign and spec.plus) {
        prefix = "+";
    } else if (takes_sign and spec.space) {
        prefix = " ";
    }
    // Unlike printf, "#" puts the "0" of an octal number before whatever a
    // precision gives, as "0x" goes before a hexadecimal one.
    if (spec.alternate and base != 10 and magnitude != 0) prefix = if (base == 8) "0" else "0x";
    var fill = spec.width -| (prefix.len + zeros + digits.len);
    // "0" pads with zeros after the sign, unless a precision says how many.
    if (spec.zero and !spec.left and spec.precision == null) {
        zeros += fill;
        fill = 0;
    }
    if (!spec.left) pad(out, ' ', fill);
    out.write(prefix);
    pad(out, '0', zeros);
    out.write(digits);
    if (spec.left) pad(out, ' ', fill);
}

/// An unsigned number; `takes_sign` lets "+" and " " apply to it.
fn outNum(out: *Sink, spec: Spec, value: u64, base: u8, takes_sign: bool) void {
    integer(out, spec, false, value, base, takes_sign);
}

/// %X and the like: whole seconds, or with a precision the fraction as well.
fn outSeconds(out: *Sink, given: Spec, seconds: i64, nanoseconds: u32) void {
    var spec = given;
    const places: u64 = if (spec.precision) |p| (if (spec.bare_point) 9 else @min(p, int_max)) else 0;
    if (places == 0) {
        spec.precision = null;
        return integer(out, spec, seconds < 0, @abs(seconds), 10, true);
    }
    const width: u64 = @min(spec.width, int_max);

    // The time is seconds plus a fraction, so before the epoch the digits to
    // show are those of the whole negated. Where the digits asked for would
    // then all be zeros, the seconds are shown as they are.
    const shown: u4 = @intCast(@min(places, 9));
    const unit = std.math.pow(u32, 10, 9 - @as(u32, shown));
    var whole: u64 = @abs(seconds);
    var fraction = nanoseconds;
    if (seconds < 0 and nanoseconds != 0) {
        fraction = std.time.ns_per_s - nanoseconds;
        if (fraction >= unit) {
            whole -= 1;
        } else fraction = 0;
    }
    const sign: []const u8 = if (seconds < 0) "-" else if (spec.plus) "+" else if (spec.space) " " else "";
    var whole_buf: [24]u8 = undefined;
    const digits = whole_buf[0..std.fmt.printInt(&whole_buf, whole, 10, .lower, .{})];
    var fraction_buf: [9]u8 = undefined;
    _ = std.fmt.printInt(&fraction_buf, fraction, 10, .lower, .{ .width = 9, .fill = '0' });

    // What the fraction needs is taken from the width of the integer, and where
    // that leaves less than the integer needs, the shortfall shows up as blanks
    // after the fraction.
    const head = sign.len + digits.len;
    var before: u64 = 0;
    var zeros: u64 = 0;
    var after: u64 = 0;
    if (width > head + 1) {
        const room = width - head - 1;
        if (room < places) {
            if (places <= 9) after = places - room;
        } else if (!spec.left) {
            // "-0" is padded with blanks even when zeros were asked for.
            if (spec.zero and !(seconds < 0 and whole == 0)) zeros = room - places else before = room - places;
        } else if (places <= 9) {
            after = room - places;
        }
    }
    pad(out, ' ', before);
    out.write(sign);
    pad(out, '0', zeros);
    out.write(digits);
    out.writeByte('.');
    out.write(fraction_buf[0..shown]);
    pad(out, '0', places -| 9);
    pad(out, ' ', after);
}

// ---------------------------------------------------------------- the run

const file_terse = "%n %s %b %f %u %g %D %i %h %t %T %X %Y %Z %W %o\n";
const fs_terse = "%n %i %l %t %s %S %b %f %a %c %d\n";

const fs_default =
    \\  File: "%n"
    \\    ID: %-8i Namelen: %-7l Type: %T
    \\Block size: %-10s Fundamental block size: %S
    \\Blocks: Total: %-10b Free: %-10f Available: %a
    \\Inodes: Total: %-10c Free: %d
    \\
;

const file_head = "  File: %N\n  Size: %-10s\tBlocks: %-10b IO Block: %-6o %F\n";
const file_tail = "Access: (%04a/%10.10A)  Uid: (%5u/%8U)   Gid: (%5g/%8G)\n" ++
    "Access: %x\nModify: %y\nChange: %z\n Birth: %w\n";
const file_default = file_head ++ "Device: %Hd,%Ld\tInode: %-10i  Links: %h\n" ++ file_tail;
const device_default = file_head ++ "Device: %Hd,%Ld\tInode: %-10i  Links: %-5h Device type: %Hr,%Lr\n" ++ file_tail;

const Names = struct { user: ?[]const u8, group: ?[]const u8 };

/// One name being reported.
const Subject = struct {
    name: []const u8,
    /// Standard input, named "-".
    stdin: bool,
};

const Printer = struct {
    env: Env,
    options: Options,
    out: Sink,
    observer: common.Observer(Event),
    arena: Allocator,
    failed: bool = false,
    zone: ?tzmod.Zone = null,
    users: ?userdb.Db = null,
    windows_owners: owners.Cache = .{},

    fn deinit(p: *Printer) void {
        if (p.zone) |*z| z.deinit();
        if (p.users) |*db| db.deinit();
        p.windows_owners.deinit();
    }

    fn fail(p: *Printer, ev: Event) void {
        p.failed = true;
        p.observer.emit(ev);
    }

    // The user and the group are separate functions: each lookup is a search of
    // the database, and %U or %G wants only one of them.
    fn userName(p: *Printer, subject: Subject, st: sys.FileStat) ?[]const u8 {
        if (comptime owners.supported) return if (p.windowsOwner(subject)) |o| o.user else null;
        return if (p.database().userByUid(st.uid)) |u| u.name else null;
    }

    fn groupName(p: *Printer, subject: Subject, st: sys.FileStat) ?[]const u8 {
        if (comptime owners.supported) return if (p.windowsOwner(subject)) |o| o.group else null;
        return if (p.database().groupByGid(st.gid)) |g| g.name else null;
    }

    fn windowsOwner(p: *Printer, subject: Subject) ?Names {
        const found = p.windows_owners.lookup(p.env.gpa, subject.name, p.options.follow) orelse return null;
        return .{ .user = found.user, .group = found.group };
    }

    fn database(p: *Printer) *userdb.Db {
        if (p.users == null) p.users = userdb.Db.load(p.env.gpa, p.env.io);
        return &p.users.?;
    }

    fn readLink(p: *Printer, name: []const u8, buf: []u8) anyerror![]const u8 {
        const n = try Io.Dir.cwd().readLink(p.env.io, name, buf);
        return buf[0..n];
    }

    fn quoted(p: *Printer, name: []const u8) Allocator.Error![]const u8 {
        const style = for (quotearg.style_names, quotearg.style_values) |text, value| {
            if (std.mem.eql(u8, text, p.options.quoting)) break value;
        } else quotearg.Style.literal;
        var text: std.ArrayList(u8) = .empty;
        const utf8 = cli.utf8Locale(p.env.environ, windows);
        try quotearg.quoteIn(&text, p.arena, name, style, null, utf8);
        return text.items;
    }

    /// %N: the name, and for a symbolic link what it points to.
    fn quotedName(p: *Printer, spec: Spec, subject: Subject, st: sys.FileStat) Allocator.Error!void {
        if (!st.isLink()) return outString(&p.out, spec, try p.quoted(subject.name));
        var buf: [4096]u8 = undefined;
        const target = p.readLink(subject.name, &buf) catch |e| {
            return p.fail(.{ .cannot_read_link = .{ .name = subject.name, .err = e } });
        };
        outString(&p.out, spec, try p.quoted(subject.name));
        p.out.write(" -> ");
        outString(&p.out, spec, try p.quoted(target));
    }

    /// %C
    fn context(p: *Printer, spec: Spec, subject: Subject) void {
        var buf: [256]u8 = undefined;
        var err: sys.E = .SUCCESS;
        const n = sys.getXattr(subject.name, "security.selinux", p.options.follow, &buf, &err) orelse {
            p.fail(.{ .cannot_get_context = .{ .name = subject.name, .errno = err } });
            return outString(&p.out, spec, "?");
        };
        outString(&p.out, spec, std.mem.sliceTo(buf[0..n], 0));
    }

    /// The full name of the file itself: a symbolic link that is not being
    /// followed is resolved only as far as its directory.
    fn fullName(p: *Printer, name: []const u8, link: bool) ![]const u8 {
        const resolver = .{ .gpa = p.arena, .io = p.env.io };
        if (!link) return paths.resolve(resolver, name, .existing);
        const cut = winpath.lastSep(name);
        const dir = if (cut) |i| (if (i == 0) name[0..1] else name[0..i]) else ".";
        const base = if (cut) |i| name[i + 1 ..] else name;
        const full = try paths.resolve(resolver, dir, .existing);
        const joined = full.len > 0 and winpath.isSep(full[full.len - 1]);
        return std.mem.concat(p.arena, u8, &.{ full, if (joined) "" else std.fs.path.sep_str, base });
    }

    /// %m: the highest directory still on the file's device.
    fn mountPoint(p: *Printer, spec: Spec, subject: Subject, given: sys.FileStat) Allocator.Error!void {
        var name = subject.name;
        var st = given;
        // As GNU: with -L, a link to anything but a directory is placed where
        // the link is, not where its target is.
        if (!windows and p.options.follow and !st.isDir()) {
            var err: sys.E = .SUCCESS;
            if (sys.fileStat(name, false, &err)) |own| if (own.isLink()) {
                const dir = std.fs.path.dirname(name) orelse ".";
                if (sys.fileStat(dir, true, &err)) |above| {
                    name = dir;
                    st = above;
                }
            };
        }
        var full = p.fullName(name, st.isLink()) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            p.fail(.{ .cannot_canonicalize = name });
            return outString(&p.out, spec, "?");
        };
        // Windows gives no device numbers to compare.
        if (windows) return outString(&p.out, spec, full[0..winpath.rootLength(full)]);
        while (std.fs.path.dirname(full)) |up| {
            var err: sys.E = .SUCCESS;
            const above = sys.fileStat(up, true, &err) orelse break;
            if (dirat.devOf(above) != dirat.devOf(st)) break;
            full = up;
        }
        outString(&p.out, spec, full);
    }

    /// %x and the like.
    fn date(p: *Printer, spec: Spec, seconds: i64, nanoseconds: u32) Allocator.Error!void {
        if (p.zone == null) p.zone = tzmod.load(p.env.gpa, p.env.io, p.env.getenv("TZ"));
        const tm = tzmod.localtime(&p.zone.?, seconds);
        var text: std.ArrayList(u8) = .empty;
        if (tzmod.fitsStructTm(&tm)) {
            try strftime.format(&text, p.arena, "%Y-%m-%d %H:%M:%S.%N %z", &tm, seconds, nanoseconds);
        } else {
            try text.print(p.arena, "{d}.{d:0>9}", .{ seconds, nanoseconds });
        }
        outString(&p.out, spec, text.items);
    }

    /// One directive about a file; `part` is 'H' or 'L' for half of a device
    /// number, else 0.
    fn fileDirective(p: *Printer, spec: Spec, part: u8, letter: u8, subject: Subject, st: sys.FileStat) Allocator.Error!void {
        const out = &p.out;
        const born_s = if (st.has_btime) st.btime_s else 0;
        const born_ns = if (st.has_btime) st.btime_ns else 0;
        switch (letter) {
            'a' => outNum(out, spec, st.mode & 0o7777, 8, false),
            'A' => {
                var buf: [10]u8 = undefined;
                outString(out, spec, fileinfo.modeString(st.mode, &buf));
            },
            'b' => outNum(out, spec, st.blocks, 10, false),
            'B' => outNum(out, spec, 512, 10, false),
            'C' => p.context(spec, subject),
            'd' => outNum(out, spec, switch (part) {
                'H' => st.dev_major,
                'L' => st.dev_minor,
                else => fileinfo.makedev(st.dev_major, st.dev_minor),
            }, 10, false),
            'D' => outNum(out, spec, fileinfo.makedev(st.dev_major, st.dev_minor), 16, false),
            'f' => outNum(out, spec, st.mode, 16, false),
            'F' => outString(out, spec, fileinfo.fileType(st.mode, st.size)),
            'g' => outNum(out, spec, st.gid, 10, false),
            'G' => outString(out, spec, p.groupName(subject, st) orelse "UNKNOWN"),
            'h' => outNum(out, spec, st.nlink, 10, false),
            'i' => outNum(out, spec, st.ino, 10, false),
            'm' => try p.mountPoint(spec, subject, st),
            'n' => outString(out, spec, subject.name),
            'N' => try p.quotedName(spec, subject, st),
            'o' => outNum(out, spec, st.blksize, 10, false),
            'r' => outNum(out, spec, switch (part) {
                'H' => st.rdev_major,
                'L' => st.rdev_minor,
                else => fileinfo.makedev(st.rdev_major, st.rdev_minor),
            }, 10, false),
            'R' => outNum(out, spec, fileinfo.makedev(st.rdev_major, st.rdev_minor), 16, false),
            's' => outNum(out, spec, st.size, 10, false),
            't' => outNum(out, spec, st.rdev_major, 16, false),
            'T' => outNum(out, spec, st.rdev_minor, 16, false),
            'u' => outNum(out, spec, st.uid, 10, false),
            'U' => outString(out, spec, p.userName(subject, st) orelse "UNKNOWN"),
            'w' => if (st.has_btime) try p.date(spec, st.btime_s, st.btime_ns) else outString(out, spec, "-"),
            'W' => outSeconds(out, spec, born_s, born_ns),
            'x' => try p.date(spec, st.atime_s, st.atime_ns),
            'X' => outSeconds(out, spec, st.atime_s, st.atime_ns),
            'y' => try p.date(spec, st.mtime_s, st.mtime_ns),
            'Y' => outSeconds(out, spec, st.mtime_s, st.mtime_ns),
            'z' => try p.date(spec, st.ctime_s, st.ctime_ns),
            'Z' => outSeconds(out, spec, st.ctime_s, st.ctime_ns),
            else => out.writeByte('?'),
        }
    }

    /// One directive about a file system.
    fn fsDirective(p: *Printer, spec: Spec, letter: u8, name: []const u8, fs: sys.StatFs) void {
        const out = &p.out;
        switch (letter) {
            'a' => outNum(out, spec, fs.bavail, 10, true),
            'b' => outNum(out, spec, fs.blocks, 10, true),
            'c' => outNum(out, spec, fs.files, 10, false),
            'd' => outNum(out, spec, fs.ffree, 10, true),
            'f' => outNum(out, spec, fs.bfree, 10, true),
            'i' => outNum(out, spec, fs.fsid, 16, false),
            'l' => outNum(out, spec, fs.namelen, 10, true),
            'n' => outString(out, spec, name),
            's' => outNum(out, spec, fs.bsize, 10, false),
            'S' => outNum(out, spec, if (fs.frsize != 0) fs.frsize else fs.bsize, 10, false),
            't' => outNum(out, spec, fs.type, 16, false),
            'T' => if (fileinfo.fsTypeName(fs.type)) |known| {
                outString(out, spec, known);
            } else {
                var buf: [32]u8 = undefined;
                outString(out, spec, std.fmt.bufPrint(&buf, "UNKNOWN (0x{x})", .{fs.type}) catch unreachable);
            },
            else => out.writeByte('?'),
        }
    }

    /// Interpret the escape after the backslash at `format[at]`; returns where
    /// the format goes on.
    fn escape(p: *Printer, format: []const u8, at: usize) usize {
        var i = at + 1;
        if (i == format.len) {
            p.observer.emit(.backslash_at_end);
            p.out.writeByte('\\');
            return i;
        }
        const c = format[i];
        if (c >= '0' and c <= '7') {
            var value: u32 = 0;
            const end = @min(format.len, i + 3);
            while (i < end and format[i] >= '0' and format[i] <= '7') : (i += 1) value = value * 8 + (format[i] - '0');
            p.out.writeByte(@truncate(value));
            return i;
        }
        i += 1;
        if (c == 'x') {
            var value: u8 = 0;
            const start = i;
            const end = @min(format.len, i + 2);
            while (i < end and std.ascii.isHex(format[i])) : (i += 1) {
                value = value * 16 + (std.fmt.charToDigit(format[i], 16) catch unreachable);
            }
            if (i > start) {
                p.out.writeByte(value);
                return i;
            }
        }
        p.out.writeByte(switch (c) {
            'a' => 7,
            'b' => 8,
            'e' => 27,
            'f' => 12,
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            'v' => 11,
            '"', '\\' => c,
            else => unknown: {
                p.observer.emit(.{ .unrecognized_escape = c });
                break :unknown c;
            },
        });
        return i;
    }

    const Data = union(enum) {
        file: struct { subject: Subject, st: sys.FileStat },
        fs: struct { name: []const u8, fs: sys.StatFs },
    };

    fn print(p: *Printer, format: []const u8, escapes: bool, data: Data) Error!void {
        var i: usize = 0;
        while (i < format.len) {
            const c = format[i];
            if (c == '\\' and escapes) {
                i = p.escape(format, i);
                continue;
            }
            if (c != '%') {
                p.out.writeByte(c);
                i += 1;
                continue;
            }
            const start = i + 1;
            var at = start + specLength(format[start..]);
            if (at == format.len or format[at] == '%') {
                // "%%" and a final "%" stand for themselves; nothing may come
                // between the two.
                if (at != start) {
                    p.observer.emit(.{ .invalid_directive = format[i..@min(at + 1, format.len)] });
                    return error.InvalidDirective;
                }
                p.out.writeByte('%');
                i = at + 1;
                continue;
            }
            const spec = parseFlags(format[start..at]);
            var letter = format[at];
            switch (data) {
                .file => |f| {
                    var part: u8 = 0;
                    if ((letter == 'H' or letter == 'L') and at + 1 < format.len and
                        (format[at + 1] == 'd' or format[at + 1] == 'r'))
                    {
                        part = letter;
                        at += 1;
                        letter = format[at];
                    }
                    try p.fileDirective(spec, part, letter, f.subject, f.st);
                },
                .fs => |f| p.fsDirective(spec, letter, f.name, f.fs),
            }
            i = at + 1;
        }
    }

    /// The user's format, else one of the built-in layouts.
    fn show(p: *Printer, data: Data, default: []const u8, terse: []const u8) Error!void {
        const o = p.options;
        if (o.format) |format| {
            try p.print(format, o.printf_mode, data);
            if (!o.printf_mode) p.out.writeByte('\n');
        } else {
            try p.print(if (o.terse) terse else default, false, data);
        }
    }

    fn fileSystem(p: *Printer, name: []const u8) Error!void {
        if (std.mem.eql(u8, name, "-")) return p.fail(.{ .stdin_in_fs_mode = name });
        var err: sys.E = .SUCCESS;
        const fs = sys.statfs(name, &err) orelse
            return p.fail(.{ .cannot_statfs = .{ .name = name, .errno = err } });
        if (p.options.json) {
            fileinfo.writeFsJson(p.out.w, name, &fs) catch {
                p.out.failed = true;
            };
            return;
        }
        try p.show(.{ .fs = .{ .name = name, .fs = fs } }, fs_default, fs_terse);
    }

    fn file(p: *Printer, name: []const u8) Error!void {
        const subject: Subject = .{ .name = name, .stdin = std.mem.eql(u8, name, "-") };
        var err: sys.E = .SUCCESS;
        const st = if (subject.stdin)
            sys.fstatFd(Io.File.stdin().handle, &err) orelse return p.fail(.cannot_stat_stdin)
        else
            sys.fileStat(name, p.options.follow, &err) orelse
                return p.fail(.{ .cannot_stat = .{ .name = name, .errno = err } });
        if (p.options.json) return p.fileJson(subject, st);
        const kind = st.mode & 0o170000;
        const device = kind == 0o020000 or kind == 0o060000;
        try p.show(.{ .file = .{ .subject = subject, .st = st } }, if (device) device_default else file_default, file_terse);
    }

    fn fileJson(p: *Printer, subject: Subject, st: sys.FileStat) void {
        var buf: [4096]u8 = undefined;
        const target: ?[]const u8 = if (st.isLink()) p.readLink(subject.name, &buf) catch null else null;
        // One query gives both on Windows.
        const who: Names = if (comptime owners.supported)
            p.windowsOwner(subject) orelse .{ .user = null, .group = null }
        else
            .{ .user = p.userName(subject, st), .group = p.groupName(subject, st) };
        fileinfo.writeJson(p.out.w, subject.name, &st, target, who.user, who.group) catch {
            p.out.failed = true;
        };
    }
};

/// Display the status of each of `names` (as GNU stat does for its operands).
/// The writer is flushed when done.
pub fn run(env: Env, options: Options, names: []const []const u8, writer: *Io.Writer, observer: common.Observer(Event)) Error!Result {
    var arena = std.heap.ArenaAllocator.init(env.gpa);
    defer arena.deinit();
    var printer: Printer = .{
        .env = env,
        .options = options,
        .out = Sink.init(writer),
        .observer = observer,
        .arena = arena.allocator(),
    };
    defer printer.deinit();
    for (names) |name| {
        // Nothing allocated for one name is needed for the next.
        _ = arena.reset(.retain_capacity);
        const done = if (options.fs_mode) printer.fileSystem(name) else printer.file(name);
        done catch |e| {
            if (e == error.OutOfMemory) observer.emit(.out_of_memory);
            return e;
        };
        try printer.out.check();
    }
    printer.out.flush();
    try printer.out.check();
    return .{ .failed = printer.failed };
}

test "numeric directives honour width, zero padding and radix" {
    var aw: Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();
    var out = Sink.init(&aw.writer);
    outNum(&out, parseFlags("08"), 255, 16, false);
    out.writeByte('|');
    outNum(&out, parseFlags("-5"), 42, 10, false);
    out.writeByte('|');
    try std.testing.expectEqualStrings("000000ff|42   |", aw.written());
}
