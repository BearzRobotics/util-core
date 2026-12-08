// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Directory listings: `ls`, `dir` and `vdir`, and the same listing as data.
//!
//! Written from the GNU coreutils manual ("ls invocation"), POSIX.1-2024 ls,
//! ls(1) and dir_colors(5), this project's docs and decisions, and the output
//! and system calls of the installed programs and of the previous build.
//!
//! One `Lister` serves a call. It collects the files of one batch (the
//! operands, or one directory) with the column widths they need, sorts them,
//! and then prints them, hands them to a collector or writes them as JSON.

const std = @import("std");
const winpath = @import("../winpath.zig");
const common = @import("common.zig");
const Sink = @import("sink.zig").Sink;
const sys = @import("../sys.zig");
const tzmod = @import("../tz.zig");
const strftime = @import("../strftime.zig");
const localedata = @import("../localedata.zig");
const userdb = @import("../userdb.zig");
const owners = @import("../owners.zig");
const quotearg = @import("../quotearg.zig");
const unicode = @import("../unicode.zig");
const human = @import("../human.zig");
const filevercmp = @import("../filevercmp.zig");
const fnmatch = @import("../fnmatch.zig");
const paths = @import("../paths.zig");
const fileinfo = @import("../fileinfo.zig");
const builtin = @import("builtin");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const OOM = Allocator.Error;

pub const Env = common.Env;

pub const Format = enum { long, one_per_line, many_per_line, horizontal, with_commas };

pub const IndicatorStyle = enum(u8) { none, slash, file_type, classify };

pub const SortType = enum(u8) { name, extension, width, size, version, time, none };

pub const TimeType = enum(u8) { mtime, ctime, atime, btime };

pub const Deref = enum { undefined, never, command_line_args, command_line_symlink_to_dir, always };

pub const IgnoreMode = enum { default, dot_and_dotdot, minimal };

/// What sort of file an entry is.
pub const Kind = enum { unknown, file, directory, symlink, fifo, socket, char_device, block_device, whiteout };

/// What to list and how. The defaults are those of `ls` writing to a pipe;
/// the command sets what depends on its options, terminal and environment.
pub const Options = struct {
    format: Format = .one_per_line,
    indicator_style: IndicatorStyle = .none,
    /// Null until `normalize` chooses.
    sort_type: ?SortType = null,
    sort_reverse: bool = false,
    directories_first: bool = false,
    time_type: TimeType = .mtime,
    /// A time was asked for by name (-c, -u, --time).
    explicit_time: bool = false,
    dereference: Deref = .undefined,
    ignore_mode: IgnoreMode = .default,
    /// Shell patterns (-I, -B).
    ignore_patterns: []const []const u8 = &.{},
    /// Shell patterns that -a and -A override (--hide).
    hide_patterns: []const []const u8 = &.{},
    recursive: bool = false,
    immediate_dirs: bool = false,
    print_inode: bool = false,
    print_block_size: bool = false,
    print_owner: bool = true,
    print_group: bool = true,
    print_author: bool = false,
    print_scontext: bool = false,
    numeric_ids: bool = false,
    /// `human` options and unit for allocation counts.
    human_output_opts: u32 = 0,
    output_block_size: u64 = 1024,
    /// The same for file sizes.
    file_human_output_opts: u32 = 0,
    file_output_block_size: u64 = 1,
    /// For files that are not recent, and for recent ones.
    long_time_format: [2][]const u8 = .{ "%b %e  %Y", "%b %e %H:%M" },
    /// 0 is unlimited.
    line_length: usize = 80,
    /// 0 pads with spaces only.
    tabsize: usize = 8,
    filename_style: quotearg.Style = .literal,
    qmark_funny_chars: bool = false,
    /// Names are UTF-8: printable characters are shown and measured.
    utf8: bool = false,
    print_with_color: bool = false,
    print_hyperlink: bool = false,
    dired: bool = false,
    json: bool = false,
    /// With `json`: one object per line instead of an array.
    json_lines: bool = false,
    eolbyte: u8 = '\n',
    /// Catch the signals that end or stop the process, to reset the colour
    /// first. Process-wide, so only for the command.
    restore_color_on_signal: bool = false,

    /// Settle what follows from other settings.
    pub fn normalize(o: *Options) void {
        if (o.json) {
            // JSON has every field, as the long format does, and no markup.
            o.format = .long;
            o.dired = false;
            o.print_hyperlink = false;
        }
        // Offsets into hyperlinked output would be of no use.
        if (o.format != .long or o.print_hyperlink) o.dired = false;
        if (o.sort_type == null)
            o.sort_type = if (o.format != .long and o.explicit_time) .time else .name;
    }
};

/// The LS_COLORS class of an entry (the two-letter code in parentheses).
pub const ColorClass = enum(u8) {
    normal = C_NORM,

    file = C_FILE,

    directory = C_DIR,

    symlink = C_LINK,

    fifo = C_FIFO,

    socket = C_SOCK,

    block_device = C_BLK,

    char_device = C_CHR,

    missing = C_MISSING,

    orphan = C_ORPHAN,

    executable = C_EXEC,

    door = C_DOOR,

    setuid = C_SETUID,

    setgid = C_SETGID,

    sticky = C_STICKY,

    other_writable = C_OTHER_WRITABLE,

    sticky_other_writable = C_STICKY_OTHER_WRITABLE,

    capability = C_CAP,

    multi_hardlink = C_MULTIHARDLINK,
};

pub const Time = struct { sec: i64, nsec: u32 };

/// One listed file. All fields are plain data: nothing here depends on a
/// terminal, a width or the column layout. Strings are valid as documented on
/// `walk` and `Listing`.
pub const Entry = struct {
    /// The name as the file system reports it (the operand for a command-line
    /// argument), unquoted.
    name: []const u8,

    /// The directory the entry was listed in, as given to `ls` or reached by
    /// -R (a symbolic link operand shows the link's name); null for an operand
    /// that is itself listed (a file, or a directory with `immediate_dirs`).
    dir: ?[]const u8 = null,

    /// `name` quoted or escaped as the text listing would show it
    /// (`filename_style`, `qmark_funny_chars`, -F characters), without colour.
    display_name: []const u8 = "",

    kind: Kind = .unknown,

    /// False when the metadata could not be read; the fields below are then
    /// zero or null and only `name`, `dir`, `display_name` and `kind` (from
    /// the directory entry, may be .unknown) are meaningful.
    stat: ?sys.FileStat = null,

    /// File size in bytes.
    size: u64 = 0,

    /// Allocated size in 512-byte units.
    blocks: u64 = 0,

    /// st_mode: file type and permission bits.
    mode: u32 = 0,

    nlink: u32 = 0,

    uid: u32 = 0,

    gid: u32 = 0,

    /// Resolved names; null when unknown or when `numeric_ids` is set.
    owner: ?[]const u8 = null,

    group: ?[]const u8 = null,

    inode: u64 = 0,

    /// Device holding the file, and the device number of a device node
    /// (major, minor).
    dev: [2]u32 = .{ 0, 0 },

    rdev: [2]u32 = .{ 0, 0 },

    atime: ?Time = null,

    mtime: ?Time = null,

    ctime: ?Time = null,

    /// Birth time, when the file system records one.
    btime: ?Time = null,

    /// The one selected by `Options.time_type` (-c, -u, --time).
    time: ?Time = null,

    /// Where a symbolic link points (as stored); null for other files.
    link_target: ?[]const u8 = null,

    /// True when the link target exists. Only determined with an indicator
    /// style or colour; false otherwise.
    link_target_ok: bool = false,

    /// SELinux context (`security.selinux`), null when the file has none.
    security_context: ?[]const u8 = null,

    /// An ACL attribute is present (the `+` of the long format).
    has_acl: bool = false,

    /// File capabilities are set (`security.capability`); only checked when
    /// `print_with_color` is set and LS_COLORS gives `ca` a colour.
    has_capability: bool = false,

    /// The type indicator `-F`/`-p`/`--file-type` would append (`/`, `*`, `@`,
    /// `|`, `=`), or 0 for none or when `indicator_style` is `.none`.
    indicator: u8 = 0,

    /// Colour class and the SGR parameters from LS_COLORS (for example
    /// "01;34"); only when `print_with_color` is set. The sequence is null when
    /// LS_COLORS gives the class no colour; an extension rule (`*.tar`) can
    /// replace the sequence of a plain file.
    color_class: ?ColorClass = null,

    color_sequence: ?[]const u8 = null,
};

/// Callback for `walk`: `func` is called once per entry, in the order the
/// text listing prints them.
pub const Collector = struct {
    context: ?*anyopaque = null,

    func: *const fn (context: ?*anyopaque, entry: *const Entry) void,
};

/// An owned, collected listing (see `list`).
pub const Listing = struct {
    arena: std.heap.ArenaAllocator,

    /// Every entry in print order: command-line operands that are not
    /// descended into first, then each directory's contents (sorted as
    /// requested); `Entry.dir` tells the groups apart.
    entries: []const Entry,

    result: Result,

    pub fn deinit(l: *Listing) void {
        l.arena.deinit();
    }
};

pub const FailureKind = enum { canonicalize, cannot_access, cannot_read_link, cannot_open_dir, cannot_determine_dev_ino, reading_directory };

pub const Reason = union(enum) { errno: std.os.linux.E, err: anyerror };

/// Problems that do not stop the listing.
pub const Event = union(enum) {
    /// A file or directory could not be examined or read; `ls` carries on and
    /// the exit status becomes 1 (2 for command-line arguments).
    failure: struct { kind: FailureKind, name: []const u8, reason: Reason },

    /// A directory that contains itself (with -R).
    already_listed: []const u8,

    /// An allocation failed, so the listing is incomplete (exit status 2).
    out_of_memory,

    /// LS_COLORS holds an unknown two-letter code.
    unrecognized_prefix: [2]u8,

    /// LS_COLORS could not be parsed; colour is turned off.
    unparsable_ls_colors,
};

pub const Result = struct {
    /// GNU's exit status: 0, 1 (a problem below a directory) or 2 (a problem
    /// with a command-line argument).
    exit_status: u8,

    /// Writing to the output failed (the listing is incomplete).
    write_failed: bool,
};

/// List `operands` (the current directory when empty) as GNU ls does. The
/// writer is flushed when done.
pub fn run(env: Env, options: Options, operands: []const []const u8, writer: *Io.Writer, observer: common.Observer(Event)) Result {
    var o = options;
    o.normalize();
    var sink = Sink.init(writer);
    var lister = Lister.init(env, o, observer);
    defer lister.deinit();
    lister.sink = &sink;
    lister.listAll(operands);
    sink.flush();
    if (lister.catching) lister.stopCatching();
    return .{ .exit_status = lister.status, .write_failed = sink.failed };
}

/// Produce the listing `run` would print, as data, and call `collector.func`
/// for each entry instead of writing text. The same collection and sorting code
/// as `run` is used, so `Options` mean the same: `sort_type`, `sort_reverse`,
/// `ignore_mode` (-a/-A), `recursive`, `immediate_dirs`, `ignore_patterns`,
/// `hide_patterns`, `dereference` (-L/-H), `time_type`, `numeric_ids`,
/// `indicator_style`, `filename_style`, `print_with_color` (LS_COLORS from
/// `env`). Layout options (`format`, widths, `human_output_opts`, `dired`,
/// `json`, `print_hyperlink`, `eolbyte`) have no effect: every entry carries
/// its full metadata, as with -l. A symbolic link operand is followed or not
/// as the same options would do for the text listing of the format given.
///
/// The strings of an `Entry` are valid only during the call; copy what you
/// keep (`list` does). Failures arrive through `observer`, the status in
/// the result. Nothing is written to any stream and no signal handlers are
/// installed.
pub fn walk(env: Env, options: Options, operands: []const []const u8, observer: common.Observer(Event), collector: Collector) Result {
    var o = options;
    o.json = false;
    o.normalize();
    // The sort and the treatment of link operands follow the format asked
    // for; what is collected is what the long format needs.
    if (o.dereference == .undefined) o.dereference = defaultDereference(o);
    o.format = .long;
    o.dired = false;
    o.print_hyperlink = false;
    o.restore_color_on_signal = false;
    var lister = Lister.init(env, o, observer);
    defer lister.deinit();
    lister.collector = collector;
    lister.listAll(operands);
    return .{ .exit_status = lister.status, .write_failed = false };
}

/// `walk` into memory. Usage:
///
///     var l = try ls.list(env, .{ .ignore_mode = .minimal, .sort_type = .size,
///         .sort_reverse = true }, &.{"/etc"}, .none);
///     defer l.deinit();
///     for (l.entries) |e| std.debug.print("{s} {d} {s}\n", .{ e.name, e.size, @tagName(e.kind) });
pub fn list(env: Env, options: Options, operands: []const []const u8, observer: common.Observer(Event)) error{OutOfMemory}!Listing {
    var arena = std.heap.ArenaAllocator.init(env.gpa);
    errdefer arena.deinit();
    var keeper: Keeper = .{ .arena = arena.allocator() };
    const result = walk(env, options, operands, observer, .{ .context = &keeper, .func = Keeper.add });
    if (keeper.failed) return error.OutOfMemory;
    // `arena` is copied only now, after the last allocation through it.
    const entries = try keeper.entries.toOwnedSlice(keeper.arena);
    return .{ .arena = arena, .entries = entries, .result = result };
}

/// Copies what `walk` shows into the arena of a `Listing`.
const Keeper = struct {
    arena: Allocator,
    entries: std.ArrayList(Entry) = .empty,
    failed: bool = false,

    fn add(context: ?*anyopaque, entry: *const Entry) void {
        const k: *Keeper = @ptrCast(@alignCast(context.?));
        if (k.failed) return;
        k.keep(entry) catch {
            k.failed = true;
        };
    }

    fn keep(k: *Keeper, entry: *const Entry) OOM!void {
        var e = entry.*;
        inline for (.{ "name", "display_name" }) |field| @field(e, field) = try k.arena.dupe(u8, @field(e, field));
        inline for (.{ "dir", "owner", "group", "link_target", "security_context", "color_sequence" }) |field| {
            if (@field(e, field)) |s| @field(e, field) = try k.arena.dupe(u8, s);
        }
        try k.entries.append(k.arena, e);
    }
};

// The indicators of LS_COLORS: the framing sequences, then the classes in the
// order of `ColorClass`, then the one that clears to the end of the line.
const codes = [_]*const [2]u8{
    "lc", "rc", "ec", "rs", "no", "fi", "di", "ln", "pi", "so", "bd", "cd",
    "mi", "or", "ex", "do", "su", "sg", "st", "ow", "tw", "ca", "mh", "cl",
};
const C_LEFT = 0;
const C_RIGHT = 1;
const C_END = 2;
const C_RESET = 3;
const C_NORM = 4;
const C_FILE = 5;
const C_DIR = 6;
const C_LINK = 7;
const C_FIFO = 8;
const C_SOCK = 9;
const C_BLK = 10;
const C_CHR = 11;
const C_MISSING = 12;
const C_ORPHAN = 13;
const C_EXEC = 14;
const C_DOOR = 15;
const C_SETUID = 16;
const C_SETGID = 17;
const C_STICKY = 18;
const C_OTHER_WRITABLE = 19;
const C_STICKY_OTHER_WRITABLE = 20;
const C_CAP = 21;
const C_MULTIHARDLINK = 22;
const C_CLEAR = 23;

const default_sequences = blk: {
    var s: [codes.len]?[]const u8 = @splat(null);
    s[C_LEFT] = "\x1b[";
    s[C_RIGHT] = "m";
    s[C_RESET] = "0";
    s[C_DIR] = "01;34";
    s[C_LINK] = "01;36";
    s[C_FIFO] = "33";
    s[C_SOCK] = "01;35";
    s[C_BLK] = "01;33";
    s[C_CHR] = "01;33";
    s[C_EXEC] = "01;32";
    s[C_DOOR] = "01;35";
    s[C_SETUID] = "37;41";
    s[C_SETGID] = "30;43";
    s[C_STICKY] = "37;44";
    s[C_OTHER_WRITABLE] = "34;42";
    s[C_STICKY_OTHER_WRITABLE] = "30;42";
    s[C_CLEAR] = "\x1b[K";
    break :blk s;
};

/// A `*suffix=sequence` of LS_COLORS.
const Extension = struct {
    suffix: []const u8,
    sequence: []const u8,
    /// Not replaced by another definition.
    live: bool = true,
    /// Another case of the suffix has another colour.
    exact: bool = false,
};

const Colors = struct {
    sequences: [codes.len]?[]const u8 = default_sequences,
    extensions: std.ArrayList(Extension) = .empty,
    /// `ln=target`: a link looks like what it points to.
    link_as_target: bool = false,

    /// Defined, and something other than "no attributes".
    fn colored(c: *const Colors, indicator: usize) bool {
        const s = c.sequences[indicator] orelse return false;
        return !(s.len == 0 or std.mem.eql(u8, s, "0") or std.mem.eql(u8, s, "00"));
    }

    const ParseError = OOM || error{ Unparsable, BadLabel };

    /// Decode backslash and caret escapes up to ':' (or '=' in a suffix).
    fn decode(arena: Allocator, text: []const u8, at: *usize, in_suffix: bool) (OOM || error{Unparsable})![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        var i = at.*;
        while (i < text.len and text[i] != ':' and !(in_suffix and text[i] == '=')) {
            const c = text[i];
            i += 1;
            if (c == '\\') {
                if (i == text.len) return error.Unparsable;
                const e = text[i];
                i += 1;
                const byte: u8 = switch (e) {
                    '0'...'7', 'x', 'X' => number: {
                        const base: u8 = if (e >= '0' and e <= '7') 8 else 16;
                        var value: u8 = if (base == 8) e - '0' else 0;
                        while (i < text.len) : (i += 1) {
                            const digit = std.fmt.charToDigit(text[i], base) catch break;
                            value = value *% base +% digit;
                        }
                        break :number value;
                    },
                    'a' => 7,
                    'b' => 8,
                    'e' => 27,
                    'f' => 12,
                    'n' => '\n',
                    'r' => '\r',
                    't' => '\t',
                    'v' => 11,
                    '?' => 127,
                    '_' => ' ',
                    else => e,
                };
                try out.append(arena, byte);
            } else if (c == '^') {
                if (i == text.len) return error.Unparsable;
                switch (text[i]) {
                    '@'...'~' => |k| {
                        try out.append(arena, k & 0o37);
                        i += 1;
                    },
                    // The '?' stays and is read again, as the installed ls does.
                    '?' => try out.append(arena, 127),
                    else => return error.Unparsable,
                }
            } else try out.append(arena, c);
        }
        at.* = i;
        return out.items;
    }

    /// Apply LS_COLORS. `label` receives the code at fault with BadLabel.
    fn parse(c: *Colors, arena: Allocator, text: []const u8, label: *[2]u8) ParseError!void {
        var i: usize = 0;
        while (i < text.len) {
            if (text[i] == ':') {
                i += 1;
            } else if (text[i] == '*') {
                i += 1;
                const suffix = try decode(arena, text, &i, true);
                if (i == text.len or text[i] != '=') return error.Unparsable;
                i += 1;
                const sequence = try decode(arena, text, &i, false);
                try c.extensions.append(arena, .{ .suffix = suffix, .sequence = sequence });
            } else {
                if (text.len - i < 3 or text[i + 2] != '=') return error.Unparsable;
                label.* = text[i..][0..2].*;
                i += 3;
                const index = for (codes, 0..) |code, k| {
                    if (std.mem.eql(u8, code, label)) break k;
                } else return error.BadLabel;
                c.sequences[index] = decode(arena, text, &i, false) catch |e| switch (e) {
                    error.Unparsable => return error.BadLabel,
                    error.OutOfMemory => return error.OutOfMemory,
                };
            }
        }
        c.link_as_target = if (c.sequences[C_LINK]) |s| std.mem.eql(u8, s, "target") else false;
        c.settleCases();
    }

    /// Suffixes match whatever their case, unless two spellings were given
    /// different colours. Later definitions are looked at first, and one that
    /// has itself been replaced still has its say about older spellings.
    fn settleCases(c: *Colors) void {
        const all = c.extensions.items;
        var i = all.len;
        while (i > 0) {
            i -= 1;
            const newer = &all[i];
            var merged = false;
            var j = i;
            while (j > 0) {
                j -= 1;
                const older = &all[j];
                if (!older.live) continue;
                if (std.mem.eql(u8, newer.suffix, older.suffix)) {
                    older.live = false;
                } else if (std.ascii.eqlIgnoreCase(newer.suffix, older.suffix)) {
                    if (merged) {
                        older.live = false;
                    } else if (std.mem.eql(u8, newer.sequence, older.sequence)) {
                        older.live = false;
                        merged = true;
                    } else {
                        newer.exact = true;
                        older.exact = true;
                    }
                }
            }
        }
    }

    fn extensionFor(c: *const Colors, name: []const u8) ?[]const u8 {
        var i = c.extensions.items.len;
        while (i > 0) {
            i -= 1;
            const x = &c.extensions.items[i];
            if (!x.live or x.suffix.len > name.len) continue;
            const end = name[name.len - x.suffix.len ..];
            const same = if (x.exact) std.mem.eql(u8, end, x.suffix) else std.ascii.eqlIgnoreCase(end, x.suffix);
            if (same) return x.sequence;
        }
        return null;
    }
};

/// Whether the terminal is one the colour database knows, for when LS_COLORS
/// says nothing.
fn knownTerminal(env: Env) bool {
    if (env.getenv("COLORTERM")) |c| if (c.len > 0) return true;
    const term = env.getenv("TERM") orelse return false;
    if (term.len == 0) return false;
    var lines = std.mem.splitScalar(u8, @embedFile("dircolors.db"), '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "TERM ")) continue;
        if (fnmatch.match(std.mem.trim(u8, line[5..], " \t\r"), term, .{})) return true;
    }
    return false;
}

const format_mask = 0o170000;

fn kindOfMode(mode: u32) Kind {
    return switch (mode & format_mask) {
        0o010000 => .fifo,
        0o020000 => .char_device,
        0o040000 => .directory,
        0o060000 => .block_device,
        0o100000 => .file,
        0o120000 => .symlink,
        0o140000 => .socket,
        else => .unknown,
    };
}

/// The d_type of a directory entry.
fn kindOfEntry(dtype: u8) Kind {
    return switch (dtype) {
        1 => .fifo,
        2 => .char_device,
        4 => .directory,
        6 => .block_device,
        8 => .file,
        10 => .symlink,
        12 => .socket,
        14 => .whiteout,
        else => .unknown,
    };
}

/// One file of a batch. All but the name and kind is filled in only when
/// something asks for it.
const File = struct {
    name: []const u8,
    kind: Kind,
    /// Columns the quoted name takes.
    width: u32 = 0,
    /// Quoting changed the name.
    quoted: bool = false,
    has_acl: bool = false,
    has_capability: bool = false,
    st: ?sys.FileStat = null,
    link: ?[]const u8 = null,
    /// Mode of what a link points to; 0 when it was not looked at.
    link_mode: u32 = 0,
    context: ?[]const u8 = null,
    /// Canonical name, for hyperlinks.
    absolute: ?[]const u8 = null,
    /// Windows account names.
    owner: ?[]const u8 = null,
    group: ?[]const u8 = null,

    fn stat(f: *const File) ?*const sys.FileStat {
        return if (f.st) |*s| s else null;
    }

    fn mode(f: *const File) u32 {
        return if (f.st) |s| s.mode else 0;
    }

    fn leadsToDirectory(f: *const File) bool {
        return f.kind == .directory or kindOfMode(f.link_mode) == .directory;
    }
};

/// Column widths and totals of one batch of files.
const Widths = struct {
    inode: usize = 0,
    blocks: usize = 0,
    context: usize = 0,
    nlink: usize = 0,
    owner: usize = 0,
    group: usize = 0,
    size: usize = 0,
    major: usize = 0,
    minor: usize = 0,
    total_blocks: u64 = 0,
    any_acl: bool = false,
    any_quoted: bool = false,
};

const DirId = struct { major: u32, minor: u32, ino: u64 };

const Pending = union(enum) {
    list: struct { path: []u8, operand: bool },
    /// The directory and all below it are done.
    leave: DirId,
};

/// An owner or group as shown: a name, or a number set to the right.
const Account = struct {
    text: []const u8,
    numeric: bool = false,
};

fn defaultDereference(o: Options) Deref {
    return if (o.immediate_dirs or o.indicator_style == .classify or o.format == .long)
        .never
    else
        .command_line_symlink_to_dir;
}

fn isDotOrDotDot(name: []const u8) bool {
    return std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..");
}

fn asciiWidth(text: []const u8) usize {
    var n: usize = 0;
    for (text) |c| n += @intFromBool(std.ascii.isPrint(c));
    return n;
}

fn digits(n: u64) usize {
    var buf: [20]u8 = undefined;
    return std.fmt.printInt(&buf, n, 10, .lower, .{});
}

const spaces: [64]u8 = @splat(' ');

/// Seconds in half a Gregorian year: older times are shown with the year.
const recent_span = 31556952 / 2;

const Lister = struct {
    env: Env,
    opts: Options,
    observer: common.Observer(Event),
    sink: ?*Sink = null,
    collector: ?Collector = null,
    status: u8 = 0,
    reported_oom: bool = false,

    /// Strings and records of the current batch.
    batch: std.heap.ArenaAllocator,
    /// What lives as long as the call.
    keep: std.heap.ArenaAllocator,
    files: std.ArrayList(File) = .empty,
    widths: Widths = .{},
    pending: std.ArrayList(Pending) = .empty,
    active: std.AutoHashMapUnmanaged(DirId, void) = .empty,

    quoted: std.ArrayList(u8) = .empty,
    path: std.ArrayList(u8) = .empty,
    scratch: std.ArrayList(u8) = .empty,
    extra_chars: quotearg.ExtraSet = .{},
    dir_extra_chars: quotearg.ExtraSet = .{},

    colors: ?Colors = null,
    used_color: bool = false,
    catching: bool = false,

    /// Bytes written, for --dired.
    position: u64 = 0,
    dired: std.ArrayList(u64) = .empty,
    subdired: std.ArrayList(u64) = .empty,
    printed_block: bool = false,
    json_count: usize = 0,

    users: ?userdb.Db = null,
    user_names: std.AutoHashMapUnmanaged(u32, ?[]const u8) = .empty,
    group_names: std.AutoHashMapUnmanaged(u32, ?[]const u8) = .empty,
    windows_names: owners.Cache = .{},
    zone: ?tzmod.Zone = null,
    time_locale: ?*const localedata.Time = null,
    /// Month names of the locale padded to one width.
    months: ?[12][]const u8 = null,
    numeric: ?localedata.Numeric = null,
    now: ?Time = null,
    unknown_time_width: ?usize = null,
    host: ?[]const u8 = null,

    fn init(env: Env, options: Options, observer: common.Observer(Event)) Lister {
        var l: Lister = .{
            .env = env,
            .opts = options,
            .observer = observer,
            .batch = .init(env.gpa),
            .keep = .init(env.gpa),
        };
        if (l.opts.dereference == .undefined) l.opts.dereference = defaultDereference(l.opts);
        const marks: []const u8 = switch (l.opts.indicator_style) {
            .none, .slash => "",
            .file_type => "*=>@|",
            .classify => "=>@|",
        };
        for (marks) |c| l.extra_chars.add(c);
        l.dir_extra_chars = l.extra_chars;
        l.dir_extra_chars.add(':');
        // A name ends at a space when read back; a header ends at its colon.
        if (l.opts.filename_style == .escape) l.extra_chars.add(' ');
        return l;
    }

    fn deinit(l: *Lister) void {
        const gpa = l.env.gpa;
        for (l.pending.items) |p| switch (p) {
            .list => |d| gpa.free(d.path),
            .leave => {},
        };
        l.pending.deinit(gpa);
        l.active.deinit(gpa);
        l.files.deinit(gpa);
        l.quoted.deinit(gpa);
        l.path.deinit(gpa);
        l.scratch.deinit(gpa);
        l.dired.deinit(gpa);
        l.subdired.deinit(gpa);
        l.user_names.deinit(gpa);
        l.group_names.deinit(gpa);
        l.windows_names.deinit();
        if (l.users) |*u| u.deinit();
        if (l.zone) |*z| z.deinit();
        l.batch.deinit();
        l.keep.deinit();
    }

    // ------------------------------------------------------------ problems

    fn raise(l: *Lister, serious: bool) void {
        l.status = if (serious) 2 else @max(l.status, 1);
    }

    fn fail(l: *Lister, kind: FailureKind, name: []const u8, reason: Reason, operand: bool) void {
        l.observer.emit(.{ .failure = .{ .kind = kind, .name = name, .reason = reason } });
        l.raise(operand);
    }

    fn outOfMemory(l: *Lister) void {
        l.raise(true);
        if (l.reported_oom) return;
        l.reported_oom = true;
        l.observer.emit(.out_of_memory);
    }

    // --------------------------------------------------------------- setup

    fn setUpColors(l: *Lister) void {
        if (!l.opts.print_with_color) return;
        if (l.opts.restore_color_on_signal) {
            sys.catchSignals();
            l.catching = true;
        }
        const spec = l.env.getenv("LS_COLORS") orelse "";
        var colors: Colors = .{};
        var label: [2]u8 = undefined;
        if (spec.len == 0 and !knownTerminal(l.env)) {
            l.opts.print_with_color = false;
            return;
        }
        colors.parse(l.keep.allocator(), spec, &label) catch |e| {
            switch (e) {
                error.OutOfMemory => l.outOfMemory(),
                error.BadLabel => l.observer.emit(.{ .unrecognized_prefix = label }),
                error.Unparsable => {},
            }
            if (e != error.OutOfMemory) l.observer.emit(.unparsable_ls_colors);
            l.opts.print_with_color = false;
            return;
        };
        // Terminals disagree on the colour of what a TAB skips over.
        l.opts.tabsize = 0;
        l.colors = colors;
    }

    fn stopCatching(l: *Lister) void {
        const caught = sys.takeCaughtSignal();
        sys.restoreCaughtSignals();
        l.catching = false;
        if (caught) |sig| sys.deliverCaughtSignal(sig);
    }

    /// Act on a caught signal, with the terminal's colour put back first.
    fn checkSignal(l: *Lister) void {
        if (!l.catching) return;
        const sig = sys.takeCaughtSignal() orelse return;
        if (l.used_color) {
            l.indicator(C_LEFT);
            l.indicator(C_RIGHT);
        }
        if (l.sink) |s| s.flush();
        sys.deliverCaughtSignal(sig);
    }

    // ------------------------------------------------------------- the walk

    fn listAll(l: *Lister, operands: []const []const u8) void {
        l.setUpColors();
        const gpa = l.env.gpa;
        // Room to finish what has been collected if memory runs out.
        l.quoted.ensureTotalCapacity(gpa, 16 * 1024) catch {};
        l.path.ensureTotalCapacity(gpa, 8 * 1024) catch {};

        const dot = [_][]const u8{"."};
        for (if (operands.len == 0) &dot else operands) |name| {
            l.collect(name, .unknown, null) catch {
                l.outOfMemory();
                break;
            };
        }
        l.sort();
        if (!l.opts.immediate_dirs) l.takeDirectories(null);
        l.show(null);
        // A blank line parts the files from the directories that follow.
        if (l.files.items.len > 0 and l.pending.items.len > 0 and l.text()) l.write("\n");

        const headers = l.opts.recursive or operands.len > 1;
        while (l.pending.pop()) |next| switch (next) {
            .leave => |id| _ = l.active.remove(id),
            .list => |d| {
                l.listDirectory(d.path, d.operand, headers);
                gpa.free(d.path);
            },
        };
        l.finish();
    }

    fn push(l: *Lister, path: []const u8, operand: bool) OOM!void {
        const copy = try l.env.gpa.dupe(u8, path);
        errdefer l.env.gpa.free(copy);
        try l.pending.append(l.env.gpa, .{ .list = .{ .path = copy, .operand = operand } });
    }

    /// Queue the directories of the sorted batch, the first on top. Those
    /// among the operands leave the batch; below a directory they stay.
    fn takeDirectories(l: *Lister, dir: ?[]const u8) void {
        var i = l.files.items.len;
        while (i > 0) {
            i -= 1;
            const f = l.files.items[i];
            if (f.kind != .directory) continue;
            if (dir) |d| {
                if (isDotOrDotDot(f.name)) continue;
                const joined = l.join(d, f.name) catch return l.outOfMemory();
                l.push(joined, false) catch return l.outOfMemory();
            } else l.push(f.name, true) catch return l.outOfMemory();
        }
        if (dir != null) return;
        var kept: usize = 0;
        for (l.files.items) |f| {
            if (f.kind == .directory) continue;
            l.files.items[kept] = f;
            kept += 1;
        }
        l.files.shrinkRetainingCapacity(kept);
    }

    /// `dir`/`name` in the path buffer.
    fn join(l: *Lister, dir: []const u8, name: []const u8) OOM![]const u8 {
        l.path.clearRetainingCapacity();
        try l.path.appendSlice(l.env.gpa, dir);
        if (dir.len > 0 and !winpath.isSep(dir[dir.len - 1])) try l.path.append(l.env.gpa, '/');
        try l.path.appendSlice(l.env.gpa, name);
        return l.path.items;
    }

    /// The path by which to reach a listed file.
    fn accessPath(l: *Lister, dir: ?[]const u8, name: []const u8) OOM![]const u8 {
        const d = dir orelse return name;
        if (std.mem.eql(u8, d, ".")) return name;
        return l.join(d, name);
    }

    fn ignored(l: *const Lister, name: []const u8) bool {
        const o = &l.opts;
        if (name.len > 0 and name[0] == '.') switch (o.ignore_mode) {
            .default => return true,
            .dot_and_dotdot => if (isDotOrDotDot(name)) return true,
            .minimal => {},
        };
        if (o.ignore_mode == .default) {
            for (o.hide_patterns) |p| if (fnmatch.match(p, name, .{ .period = true })) return true;
        }
        for (o.ignore_patterns) |p| if (fnmatch.match(p, name, .{ .period = true })) return true;
        return false;
    }

    fn newBatch(l: *Lister) void {
        l.files.clearRetainingCapacity();
        _ = l.batch.reset(.retain_capacity);
        l.widths = .{};
    }

    fn listDirectory(l: *Lister, path: []const u8, operand: bool, header: bool) void {
        // Directories with nothing to print must not hold a signal back.
        l.checkSignal();
        l.newBatch();
        var err: sys.E = .SUCCESS;
        const fd = sys.openFd(path, sys.O.RDONLY | sys.O.DIRECTORY, 0, &err) orelse
            return l.fail(.cannot_open_dir, path, .{ .errno = err }, operand);
        var open = true;
        defer if (open) {
            _ = sys.closeFd(fd);
        };

        if (l.opts.recursive) {
            const st = sys.fileStat(path, true, &err) orelse
                return l.fail(.cannot_determine_dev_ino, path, .{ .errno = err }, operand);
            const id: DirId = .{ .major = st.dev_major, .minor = st.dev_minor, .ino = st.ino };
            // Without inode numbers there is nothing to tell directories by.
            if (st.ino != 0) {
                const slot = l.active.getOrPut(l.env.gpa, id) catch return l.outOfMemory();
                if (slot.found_existing) {
                    l.observer.emit(.{ .already_listed = path });
                    return l.raise(true);
                }
                l.pending.append(l.env.gpa, .{ .leave = id }) catch return l.outOfMemory();
            }
        }

        if (header and l.text()) l.writeHeader(path, operand);

        const entries: []sys.RawEntry = sys.readDirFd(l.env.gpa, fd, &err) orelse none: {
            if (err == .NOMEM) l.outOfMemory() else l.fail(.reading_directory, path, .{ .errno = err }, operand);
            break :none &.{};
        };
        defer sys.freeDirEntries(l.env.gpa, entries);
        _ = sys.closeFd(fd);
        open = false;

        // Unsorted names one per line need not be held back.
        const o = &l.opts;
        const at_once = o.format == .one_per_line and o.sort_type.? == .none and
            !o.print_block_size and !o.recursive;
        for (entries) |e| {
            if (l.ignored(e.name)) continue;
            l.collect(e.name, kindOfEntry(e.dtype), path) catch {
                l.outOfMemory();
                break;
            };
            if (at_once) {
                l.widths = .{};
                l.show(path);
                l.files.clearRetainingCapacity();
                _ = l.batch.reset(.retain_capacity);
            }
        }
        l.sort();
        if (l.opts.recursive) l.takeDirectories(path);
        if ((o.format == .long or o.print_block_size) and !at_once and l.text()) l.writeTotal();
        l.show(path);
        l.printed_block = true;
    }

    // ----------------------------------------------------------- collecting

    /// Whether symbolic links have to be looked through.
    fn checksLinks(l: *const Lister) bool {
        if (l.opts.directories_first) return true;
        const c = if (l.colors) |*c| c else return false;
        return c.colored(C_ORPHAN) or (c.colored(C_EXEC) and c.link_as_target) or
            (c.colored(C_MISSING) and l.opts.format == .long);
    }

    fn anyColored(l: *const Lister, which: []const usize) bool {
        const c = if (l.colors) |*c| c else return false;
        for (which) |i| if (c.colored(i)) return true;
        return false;
    }

    /// Whether a directory entry of this kind must be stat'ed.
    fn needsStat(l: *const Lister, kind: Kind) bool {
        const o = &l.opts;
        const sort_by = o.sort_type.?;
        if (o.format == .long or o.print_hyperlink or o.print_inode or o.print_block_size or
            sort_by == .time or sort_by == .size) return true;
        const needs_type = o.recursive or l.colors != null or o.print_scontext or
            o.directories_first or o.indicator_style != .none;
        if (kind == .unknown and needs_type) return true;
        return switch (kind) {
            .directory => l.anyColored(&.{ C_OTHER_WRITABLE, C_STICKY, C_STICKY_OTHER_WRITABLE }),
            .symlink => needs_type and (o.dereference == .always or l.checksLinks() or
                (if (l.colors) |*c| c.link_as_target else false)),
            .file => o.indicator_style == .classify or
                l.anyColored(&.{ C_EXEC, C_SETUID, C_SETGID, C_CAP, C_MULTIHARDLINK }),
            else => false,
        };
    }

    /// Add one file to the batch. `dir` is null for an operand. An operand
    /// that cannot be examined is left out.
    fn collect(l: *Lister, name: []const u8, entry_kind: Kind, dir: ?[]const u8) OOM!void {
        const o = &l.opts;
        const operand = dir == null;
        const path = try l.accessPath(dir, name);
        var f: File = .{ .name = name, .kind = entry_kind };

        if (o.print_hyperlink) f.absolute = try l.canonical(path, operand);

        // Whether what is said about the file is about what a link points to.
        var follow = o.dereference == .always;
        var failed = false;
        if (operand or l.needsStat(entry_kind)) {
            var err: sys.E = .SUCCESS;
            var st: ?sys.FileStat = null;
            if (!operand or o.dereference == .never or o.dereference == .always) {
                st = sys.fileStat(path, follow, &err);
            } else {
                follow = true;
                st = sys.fileStat(path, true, &err);
                if (o.dereference == .command_line_symlink_to_dir) {
                    const retry = if (st) |s| !s.isDir() else err == .NOENT or err == .LOOP;
                    if (retry) {
                        follow = false;
                        st = sys.fileStat(path, false, &err);
                    }
                }
            }
            if (st) |s| {
                f.st = s;
                f.kind = kindOfMode(s.mode);
            } else {
                l.fail(.cannot_access, path, .{ .errno = err }, operand);
                if (operand) return;
                failed = true;
            }
        }

        if (!failed) {
            if (o.format == .long or o.print_scontext) try l.readAttributes(&f, path, follow);
            if (f.kind == .file and f.stat() != null and l.anyColored(&.{C_CAP})) {
                var value: [64]u8 = undefined;
                var err: sys.E = .SUCCESS;
                f.has_capability = sys.getXattr(path, "security.capability", follow, &value, &err) != null;
            }
            if (f.stat() != null and f.kind == .symlink and (o.format == .long or l.checksLinks()))
                try l.readTarget(&f, path, operand);
        }
        if (owners.supported and o.format == .long and !o.numeric_ids and f.stat() != null) {
            if (l.windows_names.lookup(l.env.gpa, path, follow)) |names| {
                f.owner = names.user;
                f.group = names.group;
            }
        }

        try l.measure(&f);
        try l.files.append(l.env.gpa, f);
    }

    fn canonical(l: *Lister, path: []const u8, operand: bool) OOM!?[]const u8 {
        const full = paths.resolve(l.env, path, .missing) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            // Under the names the error texts are known by.
            const reason: anyerror = switch (e) {
                error.NotFound => error.FileNotFound,
                error.Loop => error.SymLinkLoop,
                else => e,
            };
            l.fail(.canonicalize, path, .{ .err = reason }, operand);
            return null;
        };
        defer l.env.gpa.free(full);
        return try l.batch.allocator().dupe(u8, full);
    }

    /// The ACL and security context attributes.
    fn readAttributes(l: *Lister, f: *File, path: []const u8, follow: bool) OOM!void {
        var value: [256]u8 = undefined;
        var err: sys.E = .SUCCESS;
        f.has_acl = sys.getXattr(path, "system.posix_acl_access", follow, &value, &err) != null or
            (f.kind == .directory and sys.getXattr(path, "system.posix_acl_default", follow, &value, &err) != null);
        if (sys.getXattr(path, "security.selinux", follow, &value, &err)) |n| {
            var context: []const u8 = value[0..n];
            if (context.len > 0 and context[context.len - 1] == 0) context = context[0 .. context.len - 1];
            f.context = try l.batch.allocator().dupe(u8, context);
        }
    }

    fn readTarget(l: *Lister, f: *File, path: []const u8, operand: bool) OOM!void {
        var buf: [4096]u8 = undefined;
        const n = Io.Dir.cwd().readLink(l.env.io, path, &buf) catch |e|
            return l.fail(.cannot_read_link, path, .{ .err = e }, operand);
        f.link = try l.batch.allocator().dupe(u8, buf[0..n]);
        const marked = l.opts.indicator_style == .file_type or l.opts.indicator_style == .classify;
        if (!marked and !l.checksLinks()) return;
        var err: sys.E = .SUCCESS;
        if (sys.fileStat(path, true, &err)) |target| f.link_mode = target.mode;
    }

    // -------------------------------------------------------------- measures

    /// Quote `name` into `l.quoted`. True when quoting changed it.
    fn quote(l: *Lister, name: []const u8, extra: *const quotearg.ExtraSet) bool {
        l.quoted.clearRetainingCapacity();
        quotearg.quoteIn(&l.quoted, l.env.gpa, name, l.opts.filename_style, extra, l.opts.utf8) catch {
            l.outOfMemory();
            l.quoted.clearRetainingCapacity();
            l.quoted.appendSliceBounded(name[0..@min(name.len, l.quoted.capacity)]) catch {};
        };
        const q = l.quoted.items;
        const changed = q.len != name.len or (q.len > 0 and q[0] != name[0]);
        if (l.opts.qmark_funny_chars) l.hideUnprintable();
        return changed;
    }

    /// Put '?' for what a terminal would not show.
    fn hideUnprintable(l: *Lister) void {
        const q = l.quoted.items;
        if (!l.opts.utf8) {
            for (q) |*c| if (!std.ascii.isPrint(c.*)) {
                c.* = '?';
            };
            return;
        }
        var from: usize = 0;
        var to: usize = 0;
        while (from < q.len) {
            const d = unicode.decode(q, from);
            const len: usize = if (d.valid) d.len else 1;
            if (d.valid and unicode.isPrint(d.cp)) {
                std.mem.copyForwards(u8, q[to..][0..len], q[from..][0..len]);
                to += len;
            } else {
                q[to] = '?';
                to += 1;
            }
            from += len;
        }
        l.quoted.shrinkRetainingCapacity(to);
    }

    /// Columns taken by `text`. In UTF-8 a name with anything unprintable has
    /// no known width and counts as none.
    fn columns(l: *const Lister, shown: []const u8) usize {
        return if (l.opts.utf8) utf8Width(shown) else asciiWidth(shown);
    }

    fn utf8Width(shown: []const u8) usize {
        var i: usize = 0;
        var n: usize = 0;
        while (i < shown.len) {
            const d = unicode.decode(shown, i);
            if (!d.valid or !unicode.isPrint(d.cp)) return 0;
            n += unicode.width(d.cp);
            i += d.len;
        }
        return n;
    }

    /// Whether unquoted names are indented to line up with quoted ones.
    fn aligns(l: *const Lister) bool {
        const o = &l.opts;
        const layout = o.format == .long or
            ((o.format == .many_per_line or o.format == .horizontal) and o.line_length != 0);
        return layout and switch (o.filename_style) {
            .shell, .shell_escape, .c_maybe => true,
            else => false,
        };
    }

    fn padded(l: *const Lister, f: File) bool {
        return l.widths.any_quoted and !f.quoted and l.aligns();
    }

    fn sizeText(l: *Lister, buf: *[human.longest]u8, size: u64) []const u8 {
        return human.readableIn(size, buf, l.opts.file_human_output_opts, 1, l.opts.file_output_block_size, l.numeric);
    }

    fn blockText(l: *Lister, buf: *[human.longest]u8, blocks: u64) []const u8 {
        return human.readableIn(blocks, buf, l.opts.human_output_opts, 512, l.opts.output_block_size, l.numeric);
    }

    /// Account for one more file of the batch.
    fn measure(l: *Lister, f: *File) OOM!void {
        const o = &l.opts;
        const w = &l.widths;
        if (l.text() or o.sort_type.? == .width) {
            f.quoted = l.quote(f.name, &l.extra_chars);
            f.width = std.math.cast(u32, l.columns(l.quoted.items)) orelse std.math.maxInt(u32);
            w.any_quoted = w.any_quoted or f.quoted;
        }
        if (!l.text()) return;
        if ((o.human_output_opts | o.file_human_output_opts) & human.group_digits != 0 and l.numeric == null)
            l.numeric = localedata.numeric(l.env.io, l.keep.allocator(), l.env.environ);

        const st = f.stat();
        var buf: [human.longest]u8 = undefined;
        // A file that could not be examined adds nothing to these two, even
        // though a "?" is then printed for it.
        if (o.print_inode) w.inode = @max(w.inode, if (st) |s| digits(s.ino) else 0);
        if (o.print_block_size or o.format == .long) {
            const blocks = if (st) |s| s.blocks else 0;
            w.total_blocks +|= blocks;
            if (o.print_block_size)
                w.blocks = @max(w.blocks, if (st != null) l.blockText(&buf, blocks).len else 0);
        }
        if (o.print_scontext or o.format == .long) w.context = @max(w.context, l.contextOf(f.*).len);
        if (o.format != .long) return;
        w.any_acl = w.any_acl or f.has_acl or f.context != null;
        w.nlink = @max(w.nlink, if (st) |s| digits(s.nlink) else 1);
        var id_buf: [20]u8 = undefined;
        if (o.print_owner or o.print_author)
            // Account names are measured in bytes.
            w.owner = @max(w.owner, l.account(f.*, .user, &id_buf).text.len);
        if (o.print_group) w.group = @max(w.group, l.account(f.*, .group, &id_buf).text.len);
        if (st) |s| {
            if (f.kind == .char_device or f.kind == .block_device) {
                w.major = @max(w.major, digits(s.rdev_major));
                w.minor = @max(w.minor, digits(s.rdev_minor));
                w.size = @max(w.size, w.major + 2 + w.minor);
            } else w.size = @max(w.size, l.sizeText(&buf, s.size).len);
        } else w.size = @max(w.size, 1);
    }

    fn contextOf(l: *const Lister, f: File) []const u8 {
        _ = l;
        return f.context orelse "?";
    }

    const Who = enum { user, group };

    fn nameOf(l: *Lister, who: Who, id: u32) ?[]const u8 {
        const map = if (who == .user) &l.user_names else &l.group_names;
        if (map.get(id)) |known| return known;
        if (l.users == null) l.users = userdb.Db.load(l.env.gpa, l.env.io);
        const db = &l.users.?;
        const found: ?[]const u8 = switch (who) {
            .user => if (db.userByUid(id)) |u| u.name else null,
            .group => if (db.groupByGid(id)) |g| g.name else null,
        };
        map.put(l.env.gpa, id, found) catch {};
        return found;
    }

    /// The resolved name, or null with `numeric_ids` and when there is none.
    fn accountName(l: *Lister, f: File, who: Who, st: *const sys.FileStat) ?[]const u8 {
        if (l.opts.numeric_ids) return null;
        if (owners.supported) {
            return if (who == .user) f.owner else f.group;
        }
        return l.nameOf(who, if (who == .user) st.uid else st.gid);
    }

    fn account(l: *Lister, f: File, who: Who, buf: *[20]u8) Account {
        const st = f.stat() orelse return .{ .text = "?" };
        if (l.accountName(f, who, st)) |name| return .{ .text = name };
        if (owners.supported and !l.opts.numeric_ids) return .{ .text = "?" };
        const n = std.fmt.printInt(buf, if (who == .user) st.uid else st.gid, 10, .lower, .{});
        return .{ .text = buf[0..n], .numeric = true };
    }

    // --------------------------------------------------------------- sorting

    fn timeOf(l: *const Lister, st: *const sys.FileStat) ?Time {
        return switch (l.opts.time_type) {
            .mtime => .{ .sec = st.mtime_s, .nsec = st.mtime_ns },
            .ctime => .{ .sec = st.ctime_s, .nsec = st.ctime_ns },
            .atime => .{ .sec = st.atime_s, .nsec = st.atime_ns },
            .btime => if (st.has_btime) .{ .sec = st.btime_s, .nsec = st.btime_ns } else null,
        };
    }

    fn sortTime(l: *const Lister, f: File) Time {
        const st = f.stat() orelse return .{ .sec = 0, .nsec = 0 };
        // A time the file system does not record counts as the oldest.
        return l.timeOf(st) orelse .{ .sec = std.math.minInt(i64), .nsec = 0 };
    }

    fn extension(name: []const u8) []const u8 {
        const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return "";
        return name[dot..];
    }

    fn compare(l: *const Lister, a: File, b: File) std.math.Order {
        const by_name = std.mem.order(u8, a.name, b.name);
        const first: std.math.Order = switch (l.opts.sort_type.?) {
            .name, .none => .eq,
            .extension => std.mem.order(u8, extension(a.name), extension(b.name)),
            .width => std.math.order(
                @as(u64, a.width) + @intFromBool(l.padded(a)),
                @as(u64, b.width) + @intFromBool(l.padded(b)),
            ),
            // Largest and newest first.
            .size => std.math.order(
                if (b.stat()) |s| s.size else 0,
                if (a.stat()) |s| s.size else 0,
            ),
            .time => newer: {
                const x = l.sortTime(a);
                const y = l.sortTime(b);
                const sec = std.math.order(y.sec, x.sec);
                break :newer if (sec != .eq) sec else std.math.order(y.nsec, x.nsec);
            },
            .version => std.math.order(filevercmp.cmp(a.name, b.name), 0),
        };
        return if (first != .eq) first else by_name;
    }

    fn before(l: *const Lister, a: File, b: File) bool {
        if (l.opts.directories_first) {
            const x = a.leadsToDirectory();
            if (x != b.leadsToDirectory()) return x;
        }
        return l.compare(a, b) == if (l.opts.sort_reverse) std.math.Order.gt else .lt;
    }

    fn indexBefore(l: *const Lister, a: u32, b: u32) bool {
        return l.before(l.files.items[a], l.files.items[b]);
    }

    /// Sort indices and then move each file once: the records are large.
    fn sort(l: *Lister) void {
        if (l.opts.sort_type.? == .none) return;
        const files = l.files.items;
        const from = l.batch.allocator().alloc(u32, files.len) catch
            return std.mem.sort(File, files, @as(*const Lister, l), before);
        for (from, 0..) |*index, i| index.* = @intCast(i);
        std.mem.sort(u32, from, @as(*const Lister, l), indexBefore);
        // Follow each cycle of the permutation, marking places as filled.
        for (0..files.len) |start| {
            if (from[start] == start) continue;
            const first = files[start];
            var to = start;
            while (from[to] != start) {
                const next = from[to];
                files[to] = files[next];
                from[to] = @intCast(to);
                to = next;
            }
            files[to] = first;
            from[to] = @intCast(to);
        }
    }

    // ---------------------------------------------------------------- output

    /// Whether this call produces the text listing.
    fn text(l: *const Lister) bool {
        return l.sink != null and !l.opts.json;
    }

    fn write(l: *Lister, bytes: []const u8) void {
        const s = l.sink orelse return;
        s.write(bytes);
        l.position += bytes.len;
    }

    fn writeByte(l: *Lister, byte: u8) void {
        l.write(&.{byte});
    }

    fn pad(l: *Lister, n: usize) void {
        var left = n;
        while (left > 0) {
            const k = @min(left, spaces.len);
            l.write(spaces[0..k]);
            left -= k;
        }
    }

    /// A number, or the "?" standing for one. Measured in bytes, as account
    /// names are, even where a locale groups digits with a wider character.
    fn right(l: *Lister, value: []const u8, width: usize) void {
        l.pad(width -| value.len);
        l.write(value);
    }

    fn number(l: *Lister, n: u64, width: usize) void {
        var buf: [20]u8 = undefined;
        l.right(buf[0..std.fmt.printInt(&buf, n, 10, .lower, .{})], width);
    }

    fn indent(l: *Lister) void {
        if (l.opts.dired) l.write("  ");
    }

    fn mark(l: *Lister, offsets: *std.ArrayList(u64)) void {
        if (l.opts.dired) offsets.append(l.env.gpa, l.position) catch l.outOfMemory();
    }

    fn writeHeader(l: *Lister, path: []const u8, operand: bool) void {
        if (l.printed_block) l.write("\n");
        l.printed_block = true;
        const link = if (l.opts.print_hyperlink)
            l.canonical(path, operand) catch null
        else
            null;
        _ = l.quote(path, &l.dir_extra_chars);
        l.indent();
        l.mark(&l.subdired);
        l.writeLinked(l.quoted.items, link, false);
        l.mark(&l.subdired);
        l.write(":\n");
    }

    fn writeTotal(l: *Lister) void {
        var buf: [human.longest]u8 = undefined;
        l.indent();
        l.write("total ");
        l.write(l.blockText(&buf, l.widths.total_blocks));
        l.writeByte(l.opts.eolbyte);
    }

    fn finish(l: *Lister) void {
        if (l.sink == null) return;
        if (l.opts.json) {
            if (!l.opts.json_lines) l.write(if (l.json_count == 0) "[]\n" else "\n]\n");
            return;
        }
        if (l.used_color) {
            const c = &l.colors.?;
            const plain = std.mem.eql(u8, c.sequences[C_LEFT] orelse "", default_sequences[C_LEFT].?) and
                std.mem.eql(u8, c.sequences[C_RIGHT] orelse "", default_sequences[C_RIGHT].?);
            if (!plain) {
                l.indicator(C_LEFT);
                l.indicator(C_RIGHT);
            }
        }
        if (l.opts.dired) {
            l.writeOffsets("//DIRED//", l.dired.items);
            l.writeOffsets("//SUBDIRED//", l.subdired.items);
            const style = for (quotearg.style_values, quotearg.style_names) |v, n| {
                if (v == l.opts.filename_style) break n;
            } else unreachable;
            l.write("//DIRED-OPTIONS// --quoting-style=");
            l.write(style);
            l.write("\n");
        }
    }

    fn writeOffsets(l: *Lister, title: []const u8, offsets: []const u64) void {
        if (offsets.len == 0) return;
        l.write(title);
        for (offsets) |n| {
            l.write(" ");
            l.number(n, 0);
        }
        l.write("\n");
    }

    /// Print, hand over or encode the sorted batch.
    fn show(l: *Lister, dir: ?[]const u8) void {
        if (l.files.items.len == 0) return;
        if (!l.text()) {
            for (l.files.items) |f| {
                l.checkSignal();
                const e = l.entry(f, dir);
                if (l.collector) |c| c.func(c.context, &e) else l.writeJson(f, &e);
            }
            return;
        }
        switch (l.opts.format) {
            .one_per_line => l.onePerLine(),
            .long => for (l.files.items) |f| l.longLine(f),
            .many_per_line => l.inColumns(true),
            .horizontal => l.inColumns(false),
            .with_commas => l.separated(','),
        }
    }

    fn onePerLine(l: *Lister) void {
        for (l.files.items) |f| {
            l.writeItem(f, 0);
            l.writeByte(l.opts.eolbyte);
        }
    }

    // ----------------------------------------------------------------- data

    fn entry(l: *Lister, f: File, dir: ?[]const u8) Entry {
        var e: Entry = .{ .name = f.name, .dir = dir, .kind = f.kind };
        if (l.collector != null) {
            _ = l.quote(f.name, &l.extra_chars);
            e.display_name = l.quoted.items;
            e.indicator = l.indicatorChar(f.kind, f.mode());
        }
        e.link_target = f.link;
        e.link_target_ok = f.link_mode != 0;
        e.security_context = f.context;
        e.has_acl = f.has_acl;
        e.has_capability = f.has_capability;
        if (f.stat()) |st| {
            e.stat = st.*;
            e.size = st.size;
            e.blocks = st.blocks;
            e.mode = st.mode;
            e.nlink = st.nlink;
            e.uid = st.uid;
            e.gid = st.gid;
            e.owner = l.accountName(f, .user, st);
            e.group = l.accountName(f, .group, st);
            e.inode = st.ino;
            e.dev = .{ st.dev_major, st.dev_minor };
            e.rdev = .{ st.rdev_major, st.rdev_minor };
            e.atime = .{ .sec = st.atime_s, .nsec = st.atime_ns };
            e.mtime = .{ .sec = st.mtime_s, .nsec = st.mtime_ns };
            e.ctime = .{ .sec = st.ctime_s, .nsec = st.ctime_ns };
            if (st.has_btime) e.btime = .{ .sec = st.btime_s, .nsec = st.btime_ns };
            e.time = l.timeOf(st);
        }
        if (l.collector != null and l.colors != null) {
            const paint = l.paintOf(f, false);
            e.color_class = paint.class;
            e.color_sequence = paint.sequence;
        }
        return e;
    }

    fn writeJson(l: *Lister, f: File, e: *const Entry) void {
        const s = l.sink.?;
        if (!l.opts.json_lines) s.write(if (l.json_count == 0) "[\n" else ",\n");
        l.json_count += 1;
        if (!s.failed) {
            const written = if (f.stat()) |st|
                fileinfo.writeJsonIn(s.w, e.dir, e.name, st, e.link_target, e.owner, e.group)
            else
                fileinfo.writeJsonUnknownIn(s.w, e.dir, e.name);
            written catch {
                s.failed = true;
            };
        }
        if (l.opts.json_lines) s.write("\n");
    }

    // --------------------------------------------------------------- colours

    const Paint = struct { class: ColorClass, sequence: ?[]const u8 };

    /// The colour of a file's name, or of the target shown after it.
    fn paintOf(l: *const Lister, f: File, target: bool) Paint {
        const c = &l.colors.?;
        const link_ok = f.link_mode != 0;
        const name = if (target) f.link.? else f.name;
        if (target and !link_ok and c.colored(C_MISSING))
            return .{ .class = .missing, .sequence = c.sequences[C_MISSING] };
        const st = f.stat();
        const mode = if (target) f.link_mode else if (c.link_as_target and link_ok) f.link_mode else f.mode();
        const kind = if (!target and st == null) f.kind else kindOfMode(mode);
        var class: ColorClass = switch (kind) {
            .file => regular: {
                if (st == null) break :regular .file;
                if (mode & 0o4000 != 0 and c.colored(C_SETUID)) break :regular .setuid;
                if (mode & 0o2000 != 0 and c.colored(C_SETGID)) break :regular .setgid;
                if (f.has_capability and c.colored(C_CAP)) break :regular .capability;
                if (mode & 0o111 != 0 and c.colored(C_EXEC)) break :regular .executable;
                if (st.?.nlink > 1 and c.colored(C_MULTIHARDLINK)) break :regular .multi_hardlink;
                break :regular .file;
            },
            .directory => directory: {
                const sticky = mode & 0o1000 != 0;
                const writable = mode & 0o002 != 0;
                if (sticky and writable and c.colored(C_STICKY_OTHER_WRITABLE)) break :directory .sticky_other_writable;
                if (writable and c.colored(C_OTHER_WRITABLE)) break :directory .other_writable;
                if (sticky and c.colored(C_STICKY)) break :directory .sticky;
                break :directory .directory;
            },
            .symlink => .symlink,
            .fifo => .fifo,
            .socket => .socket,
            .block_device => .block_device,
            .char_device => .char_device,
            .unknown => .orphan,
            .whiteout => .file,
        };
        if (class == .file) {
            if (c.extensionFor(name)) |s| return .{ .class = class, .sequence = s };
        }
        if (class == .symlink and !link_ok and (c.link_as_target or c.colored(C_ORPHAN))) class = .orphan;
        return .{ .class = class, .sequence = c.sequences[@backingInt(class)] };
    }

    /// Write one of the sequences as it is.
    fn indicator(l: *Lister, which: usize) void {
        if (l.colors.?.sequences[which]) |s| l.control(s);
    }

    /// Terminal control: not part of the text whose offsets --dired reports.
    fn control(l: *Lister, bytes: []const u8) void {
        if (l.sink) |s| s.write(bytes);
    }

    /// Back to the terminal's own colour.
    fn resetColor(l: *Lister) void {
        if (l.colors.?.sequences[C_END] != null) return l.indicator(C_END);
        l.indicator(C_LEFT);
        l.indicator(C_RESET);
        l.indicator(C_RIGHT);
    }

    fn startColor(l: *Lister, sequence: []const u8) void {
        // Clear whatever was in effect before the first colour of all.
        if (!l.used_color) {
            l.used_color = true;
            l.resetColor();
        }
        l.indicator(C_LEFT);
        l.control(sequence);
        l.indicator(C_RIGHT);
    }

    /// The `no=` sequence, if it does anything.
    fn normalColor(l: *const Lister) ?[]const u8 {
        const c = if (l.colors) |*c| c else return null;
        return if (c.colored(C_NORM)) c.sequences[C_NORM] else null;
    }

    // ----------------------------------------------------------------- names

    /// Write a quoted name, as a hyperlink when there is a target for one.
    /// With `outside`, its quote marks are left out of the link.
    fn writeLinked(l: *Lister, name: []const u8, link: ?[]const u8, outside: bool) void {
        const target = link orelse return l.write(name);
        const skip: usize = @intFromBool(outside and name.len >= 2);
        l.write(name[0..skip]);
        l.write("\x1b]8;;file://");
        l.write(l.host orelse host: {
            const u = sys.uname();
            l.host = l.keep.allocator().dupe(u8, u.nodename()) catch "";
            break :host l.host.?;
        });
        if (target.len == 0 or !winpath.isSep(target[0])) l.write("/");
        for (target) |ch| {
            if (std.ascii.isAlphanumeric(ch) or std.mem.indexOfScalar(u8, "-._~/", ch) != null) {
                l.writeByte(ch);
            } else if (builtin.os.tag == .windows and ch == '\\') {
                l.writeByte('/');
            } else {
                const hex = "0123456789abcdef";
                l.write(&.{ '%', hex[ch >> 4], hex[ch & 15] });
            }
        }
        l.write("\x07");
        l.write(name[skip .. name.len - skip]);
        l.write("\x1b]8;;\x07");
        l.write(name[name.len - skip ..]);
    }

    /// The name of `f`, or with `target` what it links to, coloured and
    /// linked. `column` is where it is taken to start, for telling whether
    /// it wraps. Returns the length written.
    fn writeName(l: *Lister, f: File, target: bool, column: u64) usize {
        l.checkSignal();
        const link = f.absolute;
        const changed = l.quote(if (target) f.link.? else f.name, &l.extra_chars);
        // A target is never indented, but where its own quoting would have
        // had it indented the space still counts towards its length.
        const indent_due = l.widths.any_quoted and l.aligns() and !(if (target) changed else f.quoted);
        if (indent_due and !target) l.write(" ");

        var sequence: ?[]const u8 = null;
        const normal = l.normalColor();
        if (l.colors != null) {
            sequence = l.paintOf(f, target).sequence;
            if (sequence) |s| {
                if (normal != null) {
                    l.indicator(C_LEFT);
                    l.indicator(C_RIGHT);
                }
                l.startColor(s);
            }
        }
        const outside = changed and l.widths.any_quoted and l.aligns();
        if (!target) l.mark(&l.dired);
        l.writeLinked(l.quoted.items, link, outside);
        if (!target) l.mark(&l.dired);

        // Wrapping is judged on bytes, not columns.
        const taken = l.quoted.items.len + @intFromBool(indent_due);
        if (sequence != null or normal != null) {
            l.resetColor();
            // A coloured name that wrapped leaves its background on the rest
            // of the screen line.
            const width = l.opts.line_length;
            if (width != 0 and column / width != (column +| taken -| 1) / width)
                l.indicator(C_CLEAR);
        }
        return taken;
    }

    fn indicatorChar(l: *const Lister, kind: Kind, mode: u32) u8 {
        const style = l.opts.indicator_style;
        if (style == .none) return 0;
        if (kind == .directory) return '/';
        if (style == .slash) return 0;
        return switch (kind) {
            .file => if (style == .classify and mode & 0o111 != 0) '*' else 0,
            .symlink => '@',
            .fifo => '|',
            .socket => '=',
            else => 0,
        };
    }

    // ---------------------------------------------------------- short formats

    const Frills = struct { inode: usize, blocks: usize, context: usize };

    /// Widths of what precedes a name; the comma format does not pad.
    fn frills(l: *Lister, f: File) Frills {
        const o = &l.opts;
        const st = f.stat();
        const tight = o.format == .with_commas;
        var buf: [human.longest]u8 = undefined;
        var r: Frills = .{ .inode = l.widths.inode, .blocks = l.widths.blocks, .context = l.widths.context };
        if (tight) r = .{
            .inode = if (st) |s| digits(s.ino) else 1,
            .blocks = if (!o.print_block_size) 0 else if (st) |s| l.blockText(&buf, s.blocks).len else 1,
            .context = l.contextOf(f).len,
        };
        return r;
    }

    /// Columns the whole item takes.
    fn itemWidth(l: *Lister, f: File) usize {
        const o = &l.opts;
        const x = l.frills(f);
        var n: usize = f.width;
        if (o.print_inode) n += x.inode + 1;
        if (o.print_block_size) n += x.blocks + 1;
        if (o.print_scontext) n += x.context + 1;
        n += @intFromBool(l.padded(f));
        n += @intFromBool(l.indicatorChar(f.kind, f.mode()) != 0);
        return n;
    }

    fn writeInodeAndBlocks(l: *Lister, f: File, x: Frills) void {
        const o = &l.opts;
        const st = f.stat();
        var buf: [human.longest]u8 = undefined;
        if (o.print_inode) {
            if (st) |s| l.number(s.ino, x.inode) else l.right("?", x.inode);
            l.write(" ");
        }
        if (o.print_block_size) {
            l.right(if (st) |s| l.blockText(&buf, s.blocks) else "?", x.blocks);
            l.write(" ");
        }
    }

    /// One name with its frills, starting at `column`.
    fn writeItem(l: *Lister, f: File, column: usize) void {
        if (l.normalColor()) |s| l.startColor(s);
        const x = l.frills(f);
        l.writeInodeAndBlocks(f, x);
        if (l.opts.print_scontext) {
            const context = l.contextOf(f);
            l.pad(x.context -| context.len);
            l.write(context);
            l.write(" ");
        }
        // Wrapping is judged from where the item starts, without its frills.
        _ = l.writeName(f, false, column);
        const c = l.indicatorChar(f.kind, f.mode());
        if (c != 0) l.writeByte(c);
    }

    /// Commas (or, for columns with no width limit, spaces), wrapping lines.
    fn separated(l: *Lister, separator: u8) void {
        const limit = l.opts.line_length;
        var at: usize = 0;
        for (l.files.items, 0..) |f, i| {
            const n = l.itemWidth(f);
            if (i > 0) {
                l.writeByte(separator);
                if (limit == 0 or at +| n +| 2 < limit) {
                    l.write(" ");
                    at += 2;
                } else {
                    l.writeByte(l.opts.eolbyte);
                    at = 0;
                }
            }
            l.writeItem(f, at);
            at +|= n;
        }
        l.writeByte(l.opts.eolbyte);
    }

    /// Move from column `from` to column `to`.
    fn advance(l: *Lister, from: usize, to: usize) void {
        var at = from;
        const tab = l.opts.tabsize;
        while (at < to) {
            if (tab != 0 and to / tab > (at + 1) / tab) {
                l.write("\t");
                at += tab - at % tab;
            } else {
                l.write(" ");
                at += 1;
            }
        }
    }

    /// No column is narrower than a one-letter name and its gap.
    const narrowest = 3;

    const Layout = struct { rows: usize, columns: []const usize };

    /// The most columns that fit the line, filled downwards or across.
    fn fit(l: *Lister, down: bool) OOM!Layout {
        const n = l.files.items.len;
        const limit = l.opts.line_length;
        const arena = l.batch.allocator();
        const lengths = try arena.alloc(usize, n);
        var sum: u64 = 0;
        for (lengths, l.files.items) |*len, f| {
            len.* = l.itemWidth(f);
            sum += len.* + 2;
        }
        var count = @min(n, limit / narrowest + @intFromBool(limit % narrowest != 0));
        count = @max(count, 1);
        const widths = try arena.alloc(usize, count);
        while (count > 1) : (count -= 1) {
            const rows = (n + count - 1) / count;
            // Even evenly spread these names would be too wide.
            if (sum / rows > @as(u64, limit) + 2) continue;
            const trial = widths[0..count];
            @memset(trial, narrowest);
            var line = count * narrowest;
            for (lengths, 0..) |len, i| {
                const col = if (down) i / rows else i % count;
                const need = len + @as(usize, if (col == count - 1) 0 else 2);
                if (need <= trial[col]) continue;
                line += need - trial[col];
                trial[col] = need;
                if (line >= limit) break;
            }
            if (line < limit) return .{ .rows = rows, .columns = trial };
        }
        widths[0] = 0;
        return .{ .rows = n, .columns = widths[0..1] };
    }

    fn inColumns(l: *Lister, down: bool) void {
        if (l.opts.line_length == 0) return l.separated(' ');
        const files = l.files.items;
        const layout = l.fit(down) catch {
            l.outOfMemory();
            return l.onePerLine();
        };
        const count = layout.columns.len;
        const lines = if (down) layout.rows else (files.len + count - 1) / count;
        for (0..lines) |row| {
            var at: usize = 0;
            var col: usize = 0;
            var i = if (down) row else row * count;
            while (true) {
                const f = files[i];
                const n = l.itemWidth(f);
                l.writeItem(f, at);
                if (down) i += layout.rows else i += 1;
                if (i >= files.len or (!down and col + 1 == count)) break;
                l.advance(at + n, at + layout.columns[col]);
                at += layout.columns[col];
                col += 1;
            }
            l.writeByte(l.opts.eolbyte);
        }
    }

    // ------------------------------------------------------------ long format

    fn writeAccount(l: *Lister, a: Account, width: usize) void {
        if (a.numeric) l.pad(width -| a.text.len);
        l.write(a.text);
        if (!a.numeric) l.pad(width -| a.text.len);
        l.write(" ");
    }

    fn longLine(l: *Lister, f: File) void {
        const o = &l.opts;
        const w = l.widths;
        const st = f.stat();
        var buf: [human.longest]u8 = undefined;
        if (l.normalColor()) |s| l.startColor(s);
        l.indent();
        l.writeInodeAndBlocks(f, .{ .inode = w.inode, .blocks = w.blocks, .context = w.context });

        var mode: [10]u8 = "??????????".*;
        if (st) |s| {
            _ = fileinfo.modeString(s.mode, &mode);
        } else mode[0] = switch (f.kind) {
            .unknown => '?',
            .fifo => 'p',
            .char_device => 'c',
            .directory => 'd',
            .block_device => 'b',
            .file => '-',
            .symlink => 'l',
            .socket => 's',
            .whiteout => 'w',
        };
        l.write(&mode);
        if (w.any_acl) {
            l.write(if (f.has_acl) "+" else if (f.context != null) "." else " ");
        }
        l.write(" ");
        if (st) |s| l.number(s.nlink, w.nlink) else l.right("?", w.nlink);
        l.write(" ");

        var id: [20]u8 = undefined;
        if (o.print_owner) l.writeAccount(l.account(f, .user, &id), w.owner);
        if (o.print_group) l.writeAccount(l.account(f, .group, &id), w.group);
        if (o.print_author) l.writeAccount(l.account(f, .user, &id), w.owner);
        if (o.print_scontext) {
            const context = l.contextOf(f);
            l.write(context);
            l.pad(w.context -| context.len);
            l.write(" ");
        }

        // As the installed ls does, wrapping is judged as if the line began
        // at the size.
        const from_size = l.position;
        if (st != null and (f.kind == .char_device or f.kind == .block_device)) {
            l.number(st.?.rdev_major, w.size -| (2 + w.minor));
            l.write(", ");
            l.number(st.?.rdev_minor, w.minor);
        } else l.right(if (st) |s| l.sizeText(&buf, s.size) else "?", w.size);
        l.write(" ");

        l.writeTime(if (st) |s| l.timeOf(s) else null);
        l.write(" ");

        var column = l.position - from_size;
        column += l.writeName(f, false, column);
        const target = f.link;
        var c: u8 = 0;
        if (target != null) {
            l.write(" -> ");
            _ = l.writeName(f, true, column + 4);
            c = l.indicatorChar(kindOfMode(f.link_mode), f.link_mode);
        } else if (f.kind != .symlink) {
            // A link whose target is not shown gets no mark: in this format
            // the mark is the target's.
            c = l.indicatorChar(f.kind, f.mode());
        }
        if (c != 0) l.writeByte(c);
        l.writeByte(o.eolbyte);
    }

    // ------------------------------------------------------------------ times

    fn clock(l: *const Lister) Time {
        const ns = Io.Clock.now(.real, l.env.io).nanoseconds;
        return .{
            .sec = @intCast(@divFloor(ns, std.time.ns_per_s)),
            .nsec = @intCast(@mod(ns, std.time.ns_per_s)),
        };
    }

    fn earlier(a: Time, b: Time) bool {
        return a.sec < b.sec or (a.sec == b.sec and a.nsec < b.nsec);
    }

    /// Less than half a year old and not in the future.
    fn isRecent(l: *Lister, when: Time) bool {
        var now = l.now orelse l.clock();
        // The file may have been written since the clock was read.
        if (earlier(now, when)) now = l.clock();
        l.now = now;
        return earlier(.{ .sec = now.sec - recent_span, .nsec = now.nsec }, when) and earlier(when, now);
    }

    fn loadZone(l: *Lister) *const tzmod.Zone {
        if (l.zone == null) {
            l.zone = tzmod.load(l.env.gpa, l.env.io, l.env.getenv("TZ"));
            l.time_locale = localedata.time(l.env.io, l.keep.allocator(), l.env.environ);
            if (l.time_locale) |t| l.months = l.padMonths(t) catch null;
        }
        return &l.zone.?;
    }

    fn padMonths(l: *Lister, t: *const localedata.Time) OOM![12][]const u8 {
        // Locale data is UTF-8, whatever the character type in force.
        var widest: usize = 0;
        for (t.abmon) |m| widest = @max(widest, utf8Width(m));
        var months: [12][]const u8 = undefined;
        for (&months, t.abmon) |*out, m| {
            const n = widest - utf8Width(m);
            const month = try l.keep.allocator().alloc(u8, m.len + n);
            @memcpy(month[0..m.len], m);
            @memset(month[m.len..], ' ');
            out.* = month;
        }
        return months;
    }

    /// strftime into `l.scratch`, with a bare %b taking the padded month.
    fn formatTime(l: *Lister, format: []const u8, tm: *const tzmod.Tm, when: Time) OOM!void {
        const gpa = l.env.gpa;
        l.scratch.clearRetainingCapacity();
        var done: usize = 0;
        if (l.months) |months| {
            var i: usize = 0;
            while (i + 1 < format.len) {
                if (format[i] != '%') {
                    i += 1;
                    continue;
                }
                if (format[i + 1] == 'b') {
                    try strftime.format(&l.scratch, gpa, format[done..i], tm, when.sec, when.nsec);
                    try l.scratch.appendSlice(gpa, months[tm.mon - 1]);
                    done = i + 2;
                }
                i += 2;
            }
        }
        try strftime.format(&l.scratch, gpa, format[done..], tm, when.sec, when.nsec);
    }

    /// The width given to a time that cannot be formatted: that of 1970.
    fn unknownTimeWidth(l: *Lister) usize {
        if (l.unknown_time_width) |w| return w;
        var tm = tzmod.localtime(l.loadZone(), 0);
        tm.locale = l.time_locale;
        l.formatTime(l.opts.long_time_format[0], &tm, .{ .sec = 0, .nsec = 0 }) catch l.outOfMemory();
        l.unknown_time_width = asciiWidth(l.scratch.items);
        return l.unknown_time_width.?;
    }

    fn writeTime(l: *Lister, time: ?Time) void {
        const when = time orelse return l.right("?", l.unknownTimeWidth());
        var tm = tzmod.localtime(l.loadZone(), when.sec);
        if (!tzmod.fitsStructTm(&tm)) {
            var buf: [24]u8 = undefined;
            const seconds = std.fmt.bufPrint(&buf, "{d}", .{when.sec}) catch unreachable;
            return l.right(seconds, l.unknownTimeWidth());
        }
        tm.locale = l.time_locale;
        const format = l.opts.long_time_format[@intFromBool(l.isRecent(when))];
        l.formatTime(format, &tm, when) catch l.outOfMemory();
        l.write(l.scratch.items);
    }
};

fn mkfile(tmp: *std.testing.TmpDir, env: Env, name: []const u8, data: []const u8) !void {
    try tmp.dir.writeFile(env.io, .{ .sub_path = name, .data = data });
}

fn testDir(tmp: *std.testing.TmpDir, buf: []u8, env: Env) ![]const u8 {
    return buf[0..try tmp.dir.realPath(env.io, buf)];
}

test "normalize resolves the default sort and json overrides" {
    var o: Options = .{ .explicit_time = true };
    o.normalize();
    try std.testing.expectEqual(SortType.time, o.sort_type.?);
    var j: Options = .{ .json = true, .dired = true, .print_hyperlink = true };
    j.normalize();
    try std.testing.expectEqual(Format.long, j.format);
    try std.testing.expect(!j.dired and !j.print_hyperlink);
    var l: Options = .{ .format = .long, .explicit_time = true };
    l.normalize();
    try std.testing.expectEqual(SortType.name, l.sort_type.?);
}

test "run lists a directory in name order" {
    const gpa = std.testing.allocator;
    const env: Env = .{ .io = std.testing.io, .gpa = gpa };
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_][]const u8{ "b", "a", ".hid" }) |n| {
        const f = try tmp.dir.createFile(env.io, n, .{});
        f.close(env.io);
    }
    var path_buf: [4096]u8 = undefined;
    const n = try tmp.dir.realPath(env.io, &path_buf);
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    const r = run(env, .{}, &.{path_buf[0..n]}, &aw.writer, .none);
    try std.testing.expectEqual(@as(u8, 0), r.exit_status);
    try std.testing.expectEqualStrings("a\nb\n", aw.written());
}

test "list returns entries as data in sorted order" {
    const gpa = std.testing.allocator;
    const env: Env = .{ .io = std.testing.io, .gpa = gpa };
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try mkfile(&tmp, env, "b", "12345");
    try mkfile(&tmp, env, "a", "");
    try mkfile(&tmp, env, ".hid", "x");
    try mkfile(&tmp, env, "sp ace", "x");
    try tmp.dir.createDir(env.io, "sub", .default_dir);
    try tmp.dir.symLink(env.io, "b", "lnk", .{});
    var pb: [4096]u8 = undefined;
    const root = try testDir(&tmp, &pb, env);

    var l = try list(env, .{ .indicator_style = .classify, .filename_style = .shell_escape }, &.{root}, .none);
    defer l.deinit();
    try std.testing.expectEqual(@as(u8, 0), l.result.exit_status);
    const names = [_][]const u8{ "a", "b", "lnk", "sp ace", "sub" };
    try std.testing.expectEqual(names.len, l.entries.len);
    for (names, l.entries) |n, e| {
        try std.testing.expectEqualStrings(n, e.name);
        try std.testing.expectEqualStrings(root, e.dir.?);
    }
    const b = l.entries[1];
    try std.testing.expectEqual(Kind.file, b.kind);
    try std.testing.expectEqual(@as(u64, 5), b.size);
    try std.testing.expectEqual(@as(u32, 1), b.nlink);
    try std.testing.expect(b.mtime != null and b.time.?.sec == b.mtime.?.sec);
    try std.testing.expectEqual(@as(u8, 0), b.indicator);
    try std.testing.expect(b.color_class == null);
    const lnk = l.entries[2];
    try std.testing.expectEqual(Kind.symlink, lnk.kind);
    try std.testing.expectEqualStrings("b", lnk.link_target.?);
    try std.testing.expectEqual(@as(u8, '@'), lnk.indicator);
    try std.testing.expect(lnk.link_target_ok);
    try std.testing.expectEqualStrings("'sp ace'", l.entries[3].display_name);
    try std.testing.expectEqual(Kind.directory, l.entries[4].kind);
    try std.testing.expectEqual(@as(u8, '/'), l.entries[4].indicator);
}

test "list honours -a, -r, sort by size, -d and ignore patterns" {
    const gpa = std.testing.allocator;
    const env: Env = .{ .io = std.testing.io, .gpa = gpa };
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try mkfile(&tmp, env, "small", "1");
    try mkfile(&tmp, env, "big", "123456");
    try mkfile(&tmp, env, ".hid", "12");
    try mkfile(&tmp, env, "skip.o", "1234");
    var pb: [4096]u8 = undefined;
    const root = try testDir(&tmp, &pb, env);

    {
        // -a: --hide does not apply, "." and ".." are listed.
        var l = try list(env, .{ .ignore_mode = .minimal, .sort_type = .size, .hide_patterns = &.{"*.o"} }, &.{root}, .none);
        defer l.deinit();
        try std.testing.expectEqual(@as(usize, 6), l.entries.len);
        var pos: [4]usize = undefined;
        for ([_][]const u8{ "big", "skip.o", ".hid", "small" }, 0..) |n, k| {
            pos[k] = for (l.entries, 0..) |e, i| {
                if (std.mem.eql(u8, e.name, n)) break i;
            } else return error.TestUnexpectedResult;
        }
        try std.testing.expect(pos[0] < pos[1] and pos[1] < pos[2] and pos[2] < pos[3]);
    }
    {
        var l = try list(env, .{ .ignore_mode = .dot_and_dotdot, .sort_type = .size, .sort_reverse = true, .ignore_patterns = &.{"*.o"} }, &.{root}, .none);
        defer l.deinit();
        try std.testing.expectEqual(@as(usize, 3), l.entries.len);
        try std.testing.expectEqualStrings("small", l.entries[0].name);
        try std.testing.expectEqualStrings(".hid", l.entries[1].name);
        try std.testing.expectEqualStrings("big", l.entries[2].name);
    }
    {
        var l = try list(env, .{ .immediate_dirs = true }, &.{root}, .none);
        defer l.deinit();
        try std.testing.expectEqual(@as(usize, 1), l.entries.len);
        try std.testing.expect(l.entries[0].dir == null);
        try std.testing.expectEqual(Kind.directory, l.entries[0].kind);
    }
}

test "list recurses and reports failures through the observer" {
    const gpa = std.testing.allocator;
    const env: Env = .{ .io = std.testing.io, .gpa = gpa };
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(env.io, "d", .default_dir);
    try tmp.dir.createDir(env.io, "d/e", .default_dir);
    try mkfile(&tmp, env, "d/e/leaf", "x");
    try mkfile(&tmp, env, "d/top", "x");
    var pb: [4096]u8 = undefined;
    const root = try testDir(&tmp, &pb, env);
    var dpath: [4200]u8 = undefined;
    const d = try std.fmt.bufPrint(&dpath, "{s}/d", .{root});

    var l = try list(env, .{ .recursive = true }, &.{d}, .none);
    defer l.deinit();
    try std.testing.expectEqual(@as(usize, 3), l.entries.len); // e, top, then e's leaf
    try std.testing.expectEqualStrings("e", l.entries[0].name);
    try std.testing.expectEqualStrings("top", l.entries[1].name);
    try std.testing.expectEqualStrings("leaf", l.entries[2].name);
    try std.testing.expect(std.mem.endsWith(u8, l.entries[2].dir.?, "d/e"));

    const Seen = struct {
        n: usize = 0,
        fn f(ctx: ?*anyopaque, ev: Event) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (ev == .failure) self.n += 1;
        }
    };
    var seen: Seen = .{};
    var m = try list(env, .{}, &.{"/nonexistent-util-core-test"}, .{ .context = &seen, .func = Seen.f });
    defer m.deinit();
    try std.testing.expectEqual(@as(usize, 0), m.entries.len);
    try std.testing.expectEqual(@as(u8, 2), m.result.exit_status);
    try std.testing.expectEqual(@as(usize, 1), seen.n);
}

test "text output is unchanged by the model code" {
    const gpa = std.testing.allocator;
    const env: Env = .{ .io = std.testing.io, .gpa = gpa };
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try mkfile(&tmp, env, "x y", "1");
    var pb: [4096]u8 = undefined;
    const root = try testDir(&tmp, &pb, env);
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    _ = run(env, .{ .filename_style = .shell }, &.{root}, &aw.writer, .none);
    try std.testing.expectEqualStrings("'x y'\n", aw.written());
}

test "colour class and sequence come from LS_COLORS" {
    const gpa = std.testing.allocator;
    var environ: std.process.Environ.Map = .init(gpa);
    defer environ.deinit();
    try environ.put("LS_COLORS", "di=01;34:*.txt=31:ex=01;32");
    try environ.put("TERM", "xterm");
    const env: Env = .{ .io = std.testing.io, .gpa = gpa, .environ = &environ };
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try mkfile(&tmp, env, "a.txt", "x");
    try mkfile(&tmp, env, "plain", "x");
    try tmp.dir.createDir(env.io, "dd", .default_dir);
    var pb: [4096]u8 = undefined;
    const root = try testDir(&tmp, &pb, env);
    var l = try list(env, .{ .print_with_color = true }, &.{root}, .none);
    defer l.deinit();
    try std.testing.expectEqualStrings("a.txt", l.entries[0].name);
    try std.testing.expectEqualStrings("31", l.entries[0].color_sequence.?);
    try std.testing.expectEqual(ColorClass.file, l.entries[0].color_class.?);
    try std.testing.expectEqual(ColorClass.directory, l.entries[1].color_class.?);
    try std.testing.expectEqualStrings("01;34", l.entries[1].color_sequence.?);
}
