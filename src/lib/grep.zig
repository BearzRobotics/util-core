// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! grep: pattern lists, line selection and the report.
//!
//! Written from POSIX, the GNU grep manual and man page, ripgrep's published
//! JSON message format, the project's docs and tests, the interfaces of its
//! helper modules and of the regex package, and the observed behaviour of the
//! installed grep and of the previous build.

const std = @import("std");
const winpath = @import("../winpath.zig");
const common = @import("common.zig");
const posixre = @import("../posixre.zig");
const regex = @import("regex");
const rx = @import("../regexutil.zig");
const sys = @import("../sys.zig");
const dirat = @import("../dirat.zig");
const unicode = @import("../unicode.zig");
const fnmatch = @import("../fnmatch.zig");
const ign = @import("grep_ignore.zig");
const scan = @import("grep_scan.zig");
const checks = @import("grep_checks.zig");
const vec = @import("../bytes.zig");
const msearch = @import("../multisearch.zig");
const Io = std.Io;
const LX = std.os.linux;
const Allocator = std.mem.Allocator;
const flate = std.compress.flate;
const zstd = std.compress.zstd;
const xz = std.compress.xz;

pub const Env = common.Env;

pub const Input = common.Input;

/// Pattern syntax: -G, -E, -F, -P.
pub const Syntax = enum {
    basic,
    extended,
    fixed,
    perl,
};

pub const Binary = enum {
    binary,
    text,
    without_match,
};

pub const Dirs = enum {
    read,
    recurse,
    skip,
};

pub const Devs = enum {
    read_cmdline,
    read,
    skip,
};

pub const ListFiles = enum {
    none,
    matching,
    nonmatching,
};

pub const Span = struct {
    start: usize,
    end: usize,
};

/// SGR colour capabilities (GREP_COLORS).
pub const Colors = struct {
    ms: []const u8 = "01;31",
    mc: []const u8 = "01;31",
    sl: []const u8 = "",
    cx: []const u8 = "",
    fn_: []const u8 = "35",
    ln: []const u8 = "32",
    bn: []const u8 = "32",
    se: []const u8 = "36",
    rv: bool = false,
    ne: bool = false,

    /// GREP_COLOR / GREP_COLORS from `env`. The returned slices point into
    /// the environment map. A deprecated GREP_COLOR is reported through
    /// `observer` as `.deprecated_grep_color`.
    pub fn fromEnv(env: Env, observer: Observer) Colors {
        var c: Colors = .{};
        if (env.getenv("GREP_COLOR")) |v| if (v.len > 0) {
            observer.emit(.{ .deprecated_grep_color = v });
            c.ms = v;
            c.mc = v;
        };
        var it = std.mem.splitScalar(u8, env.getenv("GREP_COLORS") orelse "", ':');
        while (it.next()) |item| {
            const eq = std.mem.indexOfScalar(u8, item, '=');
            const name = item[0 .. eq orelse item.len];
            if (std.mem.eql(u8, name, "rv")) c.rv = true;
            if (std.mem.eql(u8, name, "ne")) c.ne = true;
            const value = item[(eq orelse continue) + 1 ..];
            if (std.mem.eql(u8, name, "mt")) {
                c.ms = value;
                c.mc = value;
            }
            inline for (.{ "ms", "mc", "sl", "cx", "ln", "bn", "se" }) |f| {
                if (std.mem.eql(u8, name, f)) @field(c, f) = value;
            }
            if (std.mem.eql(u8, name, "fn")) c.fn_ = value;
        }
        return c;
    }
};

pub const Glob = struct {
    pat: []const u8,
    include: bool,
};

/// How recursion treats symbolic links (FreeBSD -O, -p, -S).
pub const Symlinks = enum {
    /// GNU: -r follows command-line links only and skips links met while
    /// walking; -R (`deref_recursive`) follows all.
    gnu,

    /// -O: directory links are followed only on the command line; links to
    /// files met while walking are read.
    cmdline,

    /// -p: directory links are never followed; links to files are read.
    none,
};

/// `--sort` / `--sortr` keys.
pub const SortKey = enum {
    none,
    path,
    modified,
    accessed,
    created,
    size,
};

/// One term of a boolean query (--and, --not, --andnot): patterns separated
/// by newlines, ORed with each other.
pub const BoolTerm = struct {
    keys: []const u8,
    negate: bool = false,
    and_next: bool = false,
};

pub const Options = struct {
    syntax: Syntax = .basic,
    icase: bool = false,
    invert: bool = false,
    word: bool = false,
    line: bool = false,
    count: bool = false,
    list: ListFiles = .none,
    /// -q: stop at the first selected line, print nothing.
    quiet: bool = false,
    only: bool = false,
    byte_offset: bool = false,
    line_number: bool = false,
    /// -H (true) / -h (false); null: decided by the number of inputs.
    with_filename: ?bool = null,
    null_after_name: bool = false,
    null_data: bool = false,
    initial_tab: bool = false,
    max_count: i64 = std.math.maxInt(i64),
    before: i64 = -1,
    after: i64 = -1,
    binary_files: Binary = .binary,
    directories: Dirs = .read,
    devices: Devs = .read_cmdline,
    deref_recursive: bool = false,
    color: bool = false,
    colors: Colors = .{},
    line_buffered: bool = false,
    /// Name of standard input in output.
    label: []const u8 = "(standard input)",
    group_sep: ?[]const u8 = "--",
    utf8: bool = false,
    /// --include / --exclude, in command-line order.
    globs: []const Glob = &.{},
    exclude_dirs: []const []const u8 = &.{},
    /// The file standard output is writing to, for the "input file is also
    /// the output" check; null disables it.
    output_file: ?Io.File = null,
    /// The directory walk started from an implicit "." (no operands with -r):
    /// names are printed without the "./" prefix.
    implicit_dot: bool = false,
    /// --smart-case: ignore case when no pattern has an uppercase letter.
    smart_case: bool = false,
    /// --json: ripgrep's JSON Lines messages instead of text. Nothing else is
    /// written, so `count`, `count_matches`, `list`, `stats` and `group_sep`
    /// have no effect with it (the messages carry the numbers).
    json: bool = false,
    /// --stats: print search statistics after the results.
    stats: bool = false,
    /// --count-matches: per file, the number of matches (not lines); files
    /// without matches are not listed.
    count_matches: bool = false,
    /// --replace: output with every match replaced (groups `$1`, `${name}`).
    replace: ?[]const u8 = null,
    /// --max-columns: omit longer lines (0 = off); --max-columns-preview
    /// shows their start.
    max_columns: usize = 0,
    max_columns_preview: bool = false,
    /// GNU grep -r searches hidden files; --no-hidden skips them.
    search_hidden: bool = true,
    /// --ignore-vcs: honour .gitignore and .ignore files while recursing.
    ignore_vcs: bool = false,
    /// --glob (ripgrep rules: later globs win, `!` excludes).
    rg_globs: []const ign.Pattern = &.{},
    /// --type / --type-not: glob lists (file names).
    type_include: []const []const u8 = &.{},
    type_exclude: []const []const u8 = &.{},
    sort: SortKey = .none,
    sort_reverse: bool = false,
    symlinks: Symlinks = .gnu,
    /// --include-dir (FreeBSD): descend only into directories matching.
    include_dirs: []const []const u8 = &.{},
    /// --decompress: read gzip, zlib, xz and zstd input decompressed.
    decompress: bool = false,

    /// Fold an empty pattern list into the options the way GNU does and
    /// report whether nothing can possibly match (the caller then skips the
    /// search and exits 1). `keys_len` is the length of the pattern list
    /// (patterns joined with newlines, without the trailing newline);
    /// `no_keys` is true when -e/-f were given but supplied no pattern at all
    /// (-f /dev/null), which is different from one empty pattern (-e '').
    pub fn prepare(o: *Options, keys_len: usize, no_keys: bool) bool {
        if (no_keys) {
            // The empty list is searched as the empty pattern, negated.
            o.invert = !o.invert;
            o.word = false;
            o.line = false;
        }
        const nothing = o.invert and keys_len == 0 and !o.word and !o.line;
        return o.list != .nonmatching and (o.max_count == 0 or nothing);
    }
};

/// Non-fatal problems and warnings; the caller words them.
pub const Event = union(enum) {
    /// `name` could not be opened, read or listed.
    read_error: struct { name: []const u8, errno: LX.E },

    is_directory: []const u8,

    input_is_output: []const u8,

    /// A directory that is also one of those being searched (a symbolic link
    /// leads back up); it is not entered again.
    directory_loop: []const u8,

    /// Matches were found in a file with binary data and not printed.
    binary_matches: []const u8,

    /// "warning: X at start of expression" (a '{' is reported as '{').
    leading_operator: u8,

    /// GREP_COLOR is set (deprecated); the payload is its value.
    deprecated_grep_color: []const u8,

    /// --decompress met a format it cannot read (bzip2); the file is searched
    /// as is.
    unsupported_compression: struct { name: []const u8, format: []const u8 },

    /// --decompress: the compressed data is damaged.
    decompress_failed: []const u8,

    /// --decompress: what follows the compressed data is not more of it and
    /// was not searched.
    decompress_trailing: []const u8,

    /// --ignore-vcs: the ignore file `file` of the directory `dir` was not
    /// used; its patterns hide nothing.
    ignore_file_skipped: struct { dir: []const u8, file: []const u8, reason: IgnoreSkip },

    /// A regex search gave up on a line (backtracking or stack limit). GNU
    /// -P reports this as an error; the line counts as not matching.
    search_limit: struct { name: []const u8, line: u64 },
};

pub const Observer = common.Observer(Event);

pub const IgnoreSkip = enum {
    symbolic_link,
    not_regular,
    too_large,
};

/// The largest ignore file that is read. Such files come with the tree being
/// searched and are held in memory while it is walked.
pub const max_ignore_file = 4 << 20;

pub const CompileError = struct {
    kind: Kind = .syntax,
    /// The offending pattern.
    pattern: []const u8 = "",
    /// Was it compiled as an ERE (for posixre.diagnoseGrep).
    extended: bool = false,
    /// regex-zig's explanation and its position in the pattern (-P).
    detail: []const u8 = "",
    offset: usize = 0,
    /// Which line of the pattern list it was, from 0 (`compile` only).
    line: usize = 0,

    pub const Kind = enum {
        /// Invalid regular expression syntax; use `posixre.diagnoseGrep`.
        syntax,

        /// "[:space:]" outside a bracket expression.
        bare_class,

        /// -P pattern regex-zig rejects (`detail` says why).
        invalid_perl,

        /// Malformed --bool query; `offset` is where parsing stopped.
        bool_syntax,
    };
};

pub fn localeIsUtf8(env: Env) bool {
    for ([_][]const u8{ "LC_ALL", "LC_CTYPE", "LANG" }) |name| {
        const v = env.getenv(name) orelse continue;
        if (v.len == 0) continue;
        return std.ascii.findIgnoreCase(v, "utf-8") != null or std.ascii.findIgnoreCase(v, "utf8") != null;
    }
    return false;
}

// ------------------------------------------------------------------- words

fn asciiWord(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

fn unicodeWord(cp: u32) bool {
    if (cp < 0x80) return asciiWord(@intCast(cp));
    const ranges = unicode.classRanges(.alnum);
    var lo: usize = 0;
    var hi: usize = ranges.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (cp < ranges[mid][0]) hi = mid else if (cp > ranges[mid][1]) lo = mid + 1 else return true;
    }
    return false;
}

/// Whether the character that ends at `at` is a word constituent.
fn wordBefore(line: []const u8, at: usize, utf8: bool) bool {
    if (at == 0) return false;
    if (!utf8 or line[at - 1] < 0x80) return asciiWord(line[at - 1]);
    var s = at - 1;
    while (s > 0 and at - s < 4 and line[s] & 0xC0 == 0x80) s -= 1;
    const d = unicode.decode(line, s);
    return d.valid and s + d.len == at and unicodeWord(d.cp);
}

fn wordAfter(line: []const u8, at: usize, utf8: bool) bool {
    if (at >= line.len) return false;
    if (!utf8 or line[at] < 0x80) return asciiWord(line[at]);
    const d = unicode.decode(line, at);
    return d.valid and unicodeWord(d.cp);
}

// ----------------------------------------------------------- literal tables

const FoldContext = struct {
    fold: bool,

    pub fn hash(c: FoldContext, s: []const u8) u64 {
        var h: u64 = 0xcbf29ce484222325;
        for (s) |b| h = (h ^ (if (c.fold) std.ascii.toLower(b) else b)) *% 0x100000001b3;
        return h;
    }

    pub fn eql(c: FoldContext, a: []const u8, b: []const u8) bool {
        return if (c.fold) std.ascii.eqlIgnoreCase(a, b) else std.mem.eql(u8, a, b);
    }
};

/// A set of strings, for deciding -w and -x and for finding where one of many
/// fixed strings matches.
const Table = struct {
    /// One bit for each pair of bytes. (Reached through the pointer, so that
    /// testing a bit never copies the set.)
    const Pairs = [(1 << 16) / 64]u64;

    map: std.HashMapUnmanaged([]const u8, void, FoldContext, 80) = .empty,
    /// The distinct lengths, longest first.
    lens: []usize = &.{},
    /// Which bytes, and pairs of bytes, can begin a string.
    first: [256]bool = @splat(false),
    pairs: ?*Pairs = null,
    fold: bool = false,

    fn build(arena: Allocator, strings: []const []const u8, fold: bool) Allocator.Error!Table {
        var t: Table = .{ .fold = fold };
        var lens: std.ArrayList(usize) = .empty;
        var seen: std.AutoHashMapUnmanaged(usize, void) = .empty;
        t.pairs = try arena.create(Pairs);
        t.pairs.?.* = @splat(0);
        for (strings) |s| {
            if (s.len == 0) continue;
            try t.map.putContext(arena, s, {}, .{ .fold = fold });
            if (!(try seen.getOrPut(arena, s.len)).found_existing) try lens.append(arena, s.len);
            for (variants(s[0], fold)) |a| {
                t.first[a] = true;
                if (s.len == 1) {
                    for (0..256) |b| t.addPair(a, @intCast(b));
                } else for (variants(s[1], fold)) |b| t.addPair(a, b);
            }
        }
        std.mem.sort(usize, lens.items, {}, std.sort.desc(usize));
        t.lens = lens.items;
        return t;
    }

    fn addPair(t: *Table, a: u8, b: u8) void {
        const i = @as(usize, a) << 8 | b;
        t.pairs.?[i / 64] |= @as(u64, 1) << @intCast(i % 64);
    }

    fn variants(c: u8, fold: bool) [2]u8 {
        return if (fold) .{ std.ascii.toLower(c), std.ascii.toUpper(c) } else .{ c, c };
    }

    fn contains(t: *const Table, s: []const u8) bool {
        return t.map.containsContext(s, .{ .fold = t.fold });
    }

    /// The leftmost, then longest, string of the table in `line` at or after
    /// `from` that `mode` accepts.
    fn find(t: *const Table, line: []const u8, from: usize, mode: msearch.Mode, utf8: bool) ?Span {
        if (mode == .line) {
            return if (from == 0 and line.len > 0 and t.contains(line)) .{ .start = 0, .end = line.len } else null;
        }
        const pairs: *const Pairs = t.pairs orelse return null;
        var p = from;
        while (p < line.len) : (p += 1) {
            if (p + 1 < line.len) {
                const i = @as(usize, line[p]) << 8 | line[p + 1];
                if (pairs[i / 64] & (@as(u64, 1) << @intCast(i % 64)) == 0) continue;
            } else if (!t.first[line[p]]) continue;
            if (mode == .word and wordBefore(line, p, utf8)) continue;
            for (t.lens) |n| {
                if (n > line.len - p or !t.contains(line[p..][0..n])) continue;
                if (mode == .word and wordAfter(line, p + n, utf8)) continue;
                return .{ .start = p, .end = p + n };
            }
        }
        return null;
    }
};

// ------------------------------------------------------------- compilation

/// A translated pattern that has not been compiled yet. The wrapping is added
/// only then: in a UTF-8 locale that of -w is long.
const Staged = struct {
    pattern: []const u8,
    /// Which line of the pattern list.
    line: usize = 0,
    /// The translation without the -w / -x wrapping.
    body: []const u8,
    flags: posixre.Flags = .{},
    /// Where matches are shown from another reading of the pattern than the
    /// one lines are selected by; null there means none are shown.
    shown: ?[]const u8 = null,
};

/// One compiled pattern with its search state.
const Pat = struct {
    re: regex.Regex,
    longest: ?posixre.Longest = null,
    finder: posixre.Finder,
    /// The byte-wise fallback of -P was not needed.
    native: bool = false,
    /// For -o and colour, where those read the pattern differently.
    shown: ?struct { re: regex.Regex, finder: posixre.Finder } = null,
    hidden: bool = false,

    fn destroy(p: *Pat, gpa: Allocator) void {
        if (p.shown) |*x| {
            x.finder.deinit();
            x.re.deinit(gpa);
        }
        p.finder.deinit();
        if (p.longest) |*l| l.deinit(gpa);
        p.re.deinit(gpa);
        gpa.destroy(p);
    }
};

const dot_all = "(?s)";
const c_not_before = "(?<![0-9A-Za-z_])";
const c_not_after = "(?![0-9A-Za-z_])";
/// "Not after a word character" for the package's UTF-8 mode, where each
/// alternative of a look-behind must have one width in bytes.
const native_word_behind = "[0-9A-Za-z_]|[^\\W\\x00-\\x7f\\x{800}-\\x{10ffff}]|[^\\W\\x00-\\x{7ff}\\x{10000}-\\x{10ffff}]|[^\\W\\x00-\\x{ffff}]";
/// Case folding would give some of its ASCII letters partners of another
/// width, so under -i it is switched off inside the look-behind.
const exact_case = "(?-i)";
const multibyte_char = "[\\xc2-\\xdf][\\x80-\\xbf]|[\\xe0-\\xef][\\x80-\\xbf][\\x80-\\xbf]|[\\xf0-\\xf4][\\x80-\\xbf][\\x80-\\xbf][\\x80-\\xbf]";

const Wrap = struct {
    before: []const u8 = "",
    after: []const u8 = "",
};

fn wrapping(arena: Allocator, o: Options) Allocator.Error!Wrap {
    if (o.line) return .{ .before = "\\A(?:", .after = ")\\z" };
    if (!o.word) return .{};
    if (!o.utf8) return .{ .before = c_not_before ++ "(?:", .after = ")" ++ c_not_after };
    var set: unicode.Set = .{};
    try set.addAll(arena, unicode.classRanges(.alnum));
    try set.add(arena, '_', '_');
    var before: std.ArrayList(u8) = .empty;
    try before.appendSlice(arena, unicode.not_inside_char ++ "(?<!");
    try unicode.appendSetFlat(arena, &before, &set);
    try before.appendSlice(arena, ")(?:");
    var after: std.ArrayList(u8) = .empty;
    try after.appendSlice(arena, ")(?!");
    try unicode.appendSetRegex(arena, &after, &set);
    try after.append(arena, ')');
    return .{ .before = before.items, .after = after.items };
}

fn compiles(gpa: Allocator, body: []const u8) Allocator.Error!bool {
    var re = regex.Regex.compile(gpa, body, .{ .limits = posixre.big_limits }, null) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return false,
    };
    re.deinit(gpa);
    return true;
}

/// Where the bracket expression opened at `i` ends (past its `]`), in a Perl
/// pattern; the length of `p` when it is not closed.
fn classEnd(p: []const u8, i: usize) usize {
    var j = i + 1;
    if (j < p.len and p[j] == '^') j += 1;
    if (j < p.len and p[j] == ']') j += 1;
    while (j < p.len) {
        if (p[j] == '\\') {
            j += 2;
        } else if (p[j] == '[' and j + 1 < p.len and p[j + 1] == ':') {
            j = if (std.mem.indexOfPos(u8, p, j + 2, ":]")) |k| k + 2 else j + 1;
        } else if (p[j] == ']') {
            return j + 1;
        } else j += 1;
    }
    return p.len;
}

/// Past the `\E` that ends the quoting begun by the `\Q` at `i`.
fn quoteEnd(p: []const u8, i: usize) usize {
    return if (std.mem.indexOfPos(u8, p, i + 2, "\\E")) |k| k + 2 else p.len;
}

/// A -P pattern for the package's UTF-8 mode. Its classes are Unicode-aware,
/// but `\d` stays ASCII, and a look-behind for `\w` needs a fixed width.
fn perlNative(arena: Allocator, p: []const u8, icase: bool) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    var in_class_until: usize = 0;
    while (i < p.len) {
        const in_class = i < in_class_until;
        const rest = p[i..];
        if (rest[0] == '\\' and rest.len > 1) {
            switch (rest[1]) {
                'd' => try out.appendSlice(arena, if (in_class) "0-9" else "[0-9]"),
                'D' => try out.appendSlice(arena, if (in_class) "\\x00-\\x2f\\x3a-\\x{10ffff}" else "[^0-9]"),
                'Q' => if (!in_class) {
                    const end = quoteEnd(p, i);
                    try out.appendSlice(arena, p[i..end]);
                    i = end;
                    continue;
                } else try out.appendSlice(arena, rest[0..2]),
                else => try out.appendSlice(arena, rest[0..2]),
            }
            i += 2;
            continue;
        }
        if (!in_class) {
            if (rest[0] == '[') in_class_until = classEnd(p, i);
            if (std.mem.startsWith(u8, rest, "(?<=\\w)") or std.mem.startsWith(u8, rest, "(?<!\\w)")) {
                try out.appendSlice(arena, rest[0..4]);
                if (icase) try out.appendSlice(arena, exact_case);
                try out.appendSlice(arena, native_word_behind);
                try out.append(arena, ')');
                i += 7;
                continue;
            }
        }
        try out.append(arena, rest[0]);
        i += 1;
    }
    return out.items;
}

/// A -P pattern matched byte by byte in a UTF-8 locale: `.` and negated
/// classes still take a whole character.
fn perlBytes(arena: Allocator, p: []const u8) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < p.len) {
        if (p[i] == '\\' and i + 1 < p.len) {
            const end = if (p[i + 1] == 'Q') quoteEnd(p, i) else i + 2;
            try out.appendSlice(arena, p[i..end]);
            i = end;
        } else if (p[i] == '.') {
            try out.appendSlice(arena, unicode.any_char);
            i += 1;
        } else if (p[i] == '[') {
            const end = classEnd(p, i);
            const class = p[i..end];
            if (class.len > 2 and class[1] == '^' and class[class.len - 1] == ']') {
                try out.appendSlice(arena, "(?:");
                try out.appendSlice(arena, class[0 .. class.len - 1]);
                try out.appendSlice(arena, "\\x80-\\xff]|" ++ multibyte_char ++ ")");
            } else try out.appendSlice(arena, class);
            i = end;
        } else {
            try out.append(arena, p[i]);
            i += 1;
        }
    }
    return out.items;
}

/// A fixed string as a Perl pattern.
fn fixedSource(arena: Allocator, p: []const u8, o: Options) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < p.len) {
        const c = p[i];
        if ((c >= 0x80 or unicode.hasWideCase(c)) and o.utf8 and o.icase) {
            const d = unicode.decode(p, i);
            if (d.valid) {
                try posixre.utf8Literal(arena, &out, d.cp, true);
                i += d.len;
                continue;
            }
        }
        if (asciiWord(c)) {
            try out.append(arena, c);
        } else if (c > ' ' and c < 0x7f) {
            try out.appendSlice(arena, &.{ '\\', c });
        } else {
            const hex = "0123456789abcdef";
            try out.appendSlice(arena, &.{ '\\', 'x', hex[c >> 4], hex[c & 15] });
        }
        i += 1;
    }
    return out.items;
}

/// Above this many patterns, -i looks for ASCII letters in their two ASCII
/// cases only: trying U+0131 and U+017F as well would cost too much.
const max_wide_patterns = 1000;

/// The pattern means exactly its own bytes (ASCII case aside).
fn isPlain(p: []const u8, o: Options, patterns: usize) bool {
    if (o.icase and o.utf8) for (p) |c| {
        if (c >= 0x80 or (patterns <= max_wide_patterns and unicode.hasWideCase(c))) return false;
    };
    const special = switch (o.syntax) {
        .fixed => return true,
        .basic => ".[*^$\\",
        .extended => ".[*^$\\+?(){}|",
        .perl => return false,
    };
    return std.mem.indexOfAny(u8, p, special) == null;
}

fn hasBackref(body: []const u8) bool {
    var i: usize = 0;
    while (i + 1 < body.len) : (i += 1) {
        if (body[i] != '\\') continue;
        if (body[i + 1] >= '1' and body[i + 1] <= '9') return true;
        i += 1;
    }
    return false;
}

/// --smart-case: whether any pattern asks for case by having a capital.
fn hasUpper(keys: []const u8, o: Options) bool {
    var i: usize = 0;
    while (i < keys.len) {
        if (keys[i] == '\\' and o.syntax != .fixed) {
            // \W, \S and friends are operators, not letters.
            i += 2;
            continue;
        }
        if (keys[i] < 0x80 or !o.utf8) {
            if (std.ascii.isUpper(keys[i])) return true;
            i += 1;
        } else {
            const d = unicode.decode(keys, i);
            if (d.valid and unicode.toLower(d.cp) != d.cp) return true;
            i += d.len;
        }
    }
    return false;
}

/// A table this large still builds quickly; beyond it the regex does the work.
const max_ac_bytes = 96 << 20;
const max_ac_strings = 1 << 20;

/// A compiled pattern list. Safe to use on many buffers; not thread-safe
/// (searchers keep scratch state).
pub const BoolNode = union(enum) {
    leaf: usize,
    not: usize,
    both: [2]usize,
    either: [2]usize,
};

pub const Matcher = struct {
    gpa: std.mem.Allocator,
    pats: std.ArrayList(*Pat) = .empty,
    utf8: bool = false,
    /// Translated patterns, compiled one by one only when a match position
    /// is needed (see `ensure`).
    staged: std.ArrayList(Staged) = .empty,
    /// All patterns as one DFA-backed search: answers "does any pattern match
    /// this line" without trying each pattern (large -f lists).
    set: ?*regex.Regex = null,
    set_sr: ?regex.Searcher = null,
    options: Options = .{},
    /// Searches that hit a regex limit (the line was treated as no match).
    limit_hits: u64 = 0,
    /// Boolean query (--and, --not, --bool): leaves and expression.
    bool_nodes: []BoolNode = &.{},
    bool_root: usize = 0,
    bool_subs: std.ArrayList(*Matcher) = .empty,
    /// Buffer-wide pre-filter (see `candidate`): a required literal, or a DFA
    /// over the patterns, finds the next line worth running the regex on.
    pre_kind: enum { none, lit, multi, scan, ac } = .none,
    pre_needle: vec.Needle = undefined,
    pre_text: []u8 = &.{},
    /// Several required literals (an alternation or a short -F list): the
    /// nearest hit of any of them.
    pre_multi: std.ArrayList(vec.Needle) = .empty,
    pre_multi_mem: std.ArrayList([]u8) = .empty,
    pre_store: []u8 = &.{},
    pre_re: ?*regex.Regex = null,
    pre_sr: ?regex.Searcher = null,
    /// The scan DFA is the combined `set`.
    pre_use_set: bool = false,
    /// A candidate line is certainly selected (the pattern is just the
    /// literal(s)); no regex run is needed.
    pre_exact: bool = false,
    /// The only pattern is one literal and -w / -x applies: `isMatch` checks
    /// the literal's neighbours (or the line length) without a regex.
    lit_mode: enum { none, word, line, start, end, both } = .none,
    /// Aho-Corasick automaton over many literals (`pre_kind == .ac`).
    ac: ?msearch.Ac = null,
    /// The literals are the whole pattern language, so `ac.check` decides a
    /// line without a regex (under `ac_mode` for -w / -x).
    ac_exact: bool = false,
    ac_mode: msearch.Mode = .any,
    /// Owns the strings of a compiled pattern list.
    arena: ?*std.heap.ArenaAllocator = null,
    /// `pre_needle` alone decides a line (with `lit_mode`).
    lit_decides: bool = false,
    table: Table = .{},
    /// Every pattern is a fixed string, so match positions come from
    /// `table` too.
    literal_only: bool = false,
    /// Some pattern has a `shown` of its own.
    two_readings: bool = false,
    wrap: Wrap = .{},
    /// How a doubtful pre-filter has been doing: hits, and bytes passed over.
    scan_hits: u32 = 0,
    scan_passed: u64 = 0,

    pub const Error = error{ OutOfMemory, BadPattern };

    /// Compile `keys` (patterns separated by '\n') under `options` (syntax,
    /// icase, word, line, utf8). On `error.BadPattern`, `diag` says why.
    pub fn compile(gpa: std.mem.Allocator, options: Options, keys: []const u8, observer: Observer, diag: *CompileError) Error!Matcher {
        var m: Matcher = .{ .gpa = gpa, .options = options, .utf8 = options.utf8 };
        errdefer m.deinit();
        if (options.smart_case and !hasUpper(keys, options)) m.options.icase = true;
        const holder = try gpa.create(std.heap.ArenaAllocator);
        holder.* = .init(gpa);
        m.arena = holder;
        m.wrap = try wrapping(holder.allocator(), m.options);
        try m.translate(keys, observer, diag);
        // Fixed strings cannot be wrong, so they are compiled only when a
        // group is wanted.
        if (m.plainLiterals()) {
            try m.useLiterals();
        } else {
            try m.build(diag);
            try m.prefilter();
        }
        return m;
    }

    fn translate(m: *Matcher, keys: []const u8, observer: Observer, diag: *CompileError) Error!void {
        const arena = m.arena.?.allocator();
        const o = m.options;
        var it = std.mem.splitScalar(u8, keys, '\n');
        var line: usize = 0;
        while (it.next()) |pattern| : (line += 1) {
            var st: Staged = .{ .pattern = pattern, .body = pattern, .line = line };
            switch (o.syntax) {
                .basic, .extended => {
                    const ere = o.syntax == .extended;
                    diag.* = .{ .pattern = pattern, .extended = ere, .line = line };
                    st.body = try posixre.translateFlags(arena, pattern, ere, .{ .utf8 = o.utf8, .icase = o.icase, .lenient_brace = true }, &st.flags);
                    if (posixre.bareClass(pattern)) {
                        diag.kind = .bare_class;
                        return error.BadPattern;
                    }
                    // No warnings about a pattern that is about to be refused.
                    if (st.flags.leading_op != 0 and try compiles(m.gpa, st.body)) {
                        observer.emit(.{ .leading_operator = st.flags.leading_op });
                        for (st.flags.more_ops) |op| if (op != 0) observer.emit(.{ .leading_operator = op });
                    }
                    if (st.flags.reads_twice) {
                        m.two_readings = true;
                        var other: posixre.Flags = .{};
                        st.shown = posixre.translateFlags(arena, pattern, ere, .{ .utf8 = o.utf8, .icase = o.icase, .lenient_brace = true, .glibc_brace = true }, &other) catch |e| switch (e) {
                            error.OutOfMemory => return error.OutOfMemory,
                            error.BadPattern => null,
                        };
                    }
                },
                .fixed => st.body = try fixedSource(arena, pattern, o),
                .perl => if (o.utf8) {
                    st.body = try perlNative(arena, pattern, o.icase);
                },
            }
            try m.staged.append(arena, st);
        }
    }

    /// Compile what `translate` staged: together when there are many, which
    /// is both faster to search and to build.
    fn build(m: *Matcher, diag: *CompileError) Error!void {
        const o = m.options;
        if (m.staged.items.len >= 4 and o.syntax != .perl and try m.buildSet()) return;
        for (m.staged.items) |st| try m.addPat(st, diag);
    }

    fn buildSet(m: *Matcher) Allocator.Error!bool {
        const arena = m.arena.?.allocator();
        for (m.staged.items) |st| if (hasBackref(st.body)) return false;
        const wrap = m.wrap;
        var src: std.ArrayList(u8) = .empty;
        try src.appendSlice(arena, dot_all);
        try src.appendSlice(arena, wrap.before);
        for (m.staged.items, 0..) |st, i| {
            try src.appendSlice(arena, if (i == 0) "(?:" else "|(?:");
            try src.appendSlice(arena, st.body);
            try src.append(arena, ')');
        }
        try src.appendSlice(arena, wrap.after);
        var limits = posixre.big_limits;
        limits.max_pattern_len = @max(limits.max_pattern_len, src.items.len);
        var re = regex.Regex.compile(m.gpa, src.items, .{ .ignore_case = m.options.icase, .limits = limits }, null) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            // One by one, the pattern at fault is found.
            else => return false,
        };
        errdefer re.deinit(m.gpa);
        const kept = try m.gpa.create(regex.Regex);
        errdefer m.gpa.destroy(kept);
        kept.* = re;
        m.set_sr = try rx.searcher(kept, m.gpa);
        m.set = kept;
        return true;
    }

    fn addPat(m: *Matcher, st: Staged, diag: *CompileError) Error!void {
        const gpa = m.gpa;
        const o = m.options;
        const perl = o.syntax == .perl;
        var scratch: std.heap.ArenaAllocator = .init(gpa);
        defer scratch.deinit();
        const temp = scratch.allocator();
        const source = try std.mem.concat(temp, u8, &.{ dot_all, m.wrap.before, st.body, m.wrap.after });
        var d: regex.Diagnostic = .{};
        var native = false;
        var re: regex.Regex = compiled: {
            if (!perl or !o.utf8) break :compiled regex.Regex.compile(gpa, source, .{ .ignore_case = o.icase, .limits = posixre.big_limits }, &d);
            // In UTF-8 mode if the package can, byte by byte if not.
            const as_text = if (o.word and !o.line)
                try std.mem.concat(temp, u8, &.{ dot_all, "(?<!", if (o.icase) exact_case else "", native_word_behind, ")(?:", st.body, ")(?!\\w)" })
            else
                source;
            if (regex.Regex.compile(gpa, as_text, .{ .ignore_case = o.icase, .utf8 = true, .limits = posixre.big_limits }, null)) |r| {
                native = true;
                break :compiled r;
            } else |e| if (e == error.OutOfMemory) return error.OutOfMemory;
            const bytewise = try std.mem.concat(temp, u8, &.{ dot_all, m.wrap.before, try perlBytes(temp, st.pattern), m.wrap.after });
            break :compiled regex.Regex.compile(gpa, bytewise, .{ .ignore_case = o.icase, .limits = posixre.big_limits }, &d);
        } catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                diag.* = .{ .pattern = st.pattern, .extended = o.syntax == .extended, .line = st.line };
                if (perl) {
                    diag.kind = .invalid_perl;
                    diag.detail = d.message;
                    diag.offset = d.pos -| dot_all.len;
                }
                return error.BadPattern;
            },
        };
        errdefer re.deinit(gpa);
        var longest: ?posixre.Longest = null;
        // -w and -x look at what follows the match, where cutting the text
        // short would change the answer.
        if ((o.syntax == .basic or o.syntax == .extended) and !o.word and !o.line)
            longest = try posixre.Longest.compile(gpa, .{ .pattern = st.pattern, .ere = o.syntax == .extended, .body = st.body, .prefix = dot_all, .flags = st.flags, .ignore_case = o.icase, .utf8 = o.utf8 });
        errdefer if (longest) |*l| l.deinit(gpa);
        const p = try gpa.create(Pat);
        errdefer gpa.destroy(p);
        p.* = .{ .re = re, .longest = longest, .finder = undefined, .native = native };
        p.finder = try posixre.Finder.initParts(gpa, &p.re, if (p.longest) |*l| l else null);
        errdefer p.finder.deinit();
        if (st.flags.reads_twice) {
            p.hidden = true;
            if (st.shown) |body| {
                const other = try std.mem.concat(temp, u8, &.{ dot_all, m.wrap.before, body, m.wrap.after });
                if (regex.Regex.compile(gpa, other, .{ .ignore_case = o.icase, .limits = posixre.big_limits }, null)) |r| {
                    p.shown = .{ .re = r, .finder = undefined };
                    p.shown.?.finder = try posixre.Finder.initParts(gpa, &p.shown.?.re, null);
                } else |e| if (e == error.OutOfMemory) return error.OutOfMemory;
            }
        }
        try m.pats.append(gpa, p);
    }

    /// Compile the patterns one by one, for positions and groups.
    fn ensure(m: *Matcher) bool {
        var diag: CompileError = .{};
        while (m.pats.items.len < m.staged.items.len) m.addPat(m.staged.items[m.pats.items.len], &diag) catch return false;
        return true;
    }

    fn plainLiterals(m: *const Matcher) bool {
        for (m.staged.items) |st| {
            if (st.pattern.len == 0 or !isPlain(st.pattern, m.options, m.staged.items.len)) return false;
        }
        return true;
    }

    fn mode(m: *const Matcher) msearch.Mode {
        return if (m.options.line) .line else if (m.options.word) .word else .any;
    }

    fn useLiterals(m: *Matcher) Allocator.Error!void {
        const arena = m.arena.?.allocator();
        const strings = try arena.alloc([]const u8, m.staged.items.len);
        for (strings, m.staged.items) |*s, st| s.* = st.pattern;
        m.literal_only = true;
        m.table = try .build(arena, strings, m.options.icase);
        if (strings.len == 1) {
            try m.useLiteral(strings[0]);
            m.lit_decides = true;
            m.lit_mode = if (m.options.line) .line else if (m.options.word) .word else .none;
            m.pre_exact = m.lit_mode == .none;
            return;
        }
        m.ac = msearch.Ac.build(m.gpa, strings, m.options.icase, max_ac_bytes);
        if (m.ac != null) {
            m.pre_kind = .ac;
            m.ac_exact = true;
            m.ac_mode = m.mode();
            m.pre_exact = m.ac_mode == .any;
        } else {
            // Too many to tabulate: the table still answers for each line.
            m.ac_exact = true;
            m.ac_mode = m.mode();
        }
    }

    fn useLiteral(m: *Matcher, text: []const u8) Allocator.Error!void {
        const arena = m.arena.?.allocator();
        m.pre_text = try arena.dupe(u8, text);
        m.pre_store = try arena.alloc(u8, text.len);
        m.pre_needle = .init(m.pre_text, m.options.icase, m.pre_store);
        m.pre_kind = .lit;
    }

    /// Work out how to pass over lines that cannot match.
    fn prefilter(m: *Matcher) Allocator.Error!void {
        const arena = m.arena.?.allocator();
        const o = m.options;
        const perl = o.syntax == .perl;
        const eol: u8 = if (o.null_data) 0 else '\n';
        var single_lit: []const u8 = "";
        var scannable = true;
        if (m.staged.items.len == 1) {
            const st = m.staged.items[0];
            const native = perl and m.pats.items.len == 1 and m.pats.items[0].native;
            const info = try scan.analyze(arena, if (perl and !native) st.pattern else st.body, .{ .icase = o.icase, .utf8 = o.utf8, .native = native, .eol = eol });
            scannable = info.scannable;
            single_lit = info.lit;
            const anchored = info.anchor_start or info.anchor_end;
            // A literal that is the whole pattern needs no regex at all.
            // For -P, words are the package's, not ours.
            if (info.exact and info.lit.len > 0 and !(perl and (o.word or o.utf8))) {
                if (!anchored) {
                    try m.useLiteral(info.lit);
                    m.lit_decides = true;
                    m.lit_mode = if (o.line) .line else if (o.word) .word else .none;
                    m.pre_exact = m.lit_mode == .none;
                    return;
                }
                if (!o.word and !o.line and !o.null_data) {
                    try m.useLiteral(info.lit);
                    m.lit_decides = true;
                    m.lit_mode = if (info.anchor_start and info.anchor_end) .both else if (info.anchor_start) .start else .end;
                    return;
                }
            }
            if (info.lit.len >= 3) return m.useLiteral(info.lit);
        }
        if (!perl and try m.finiteLanguage(eol)) return;
        if (single_lit.len > 0) {
            // One byte may turn out to be everywhere; keep the DFA in reserve.
            if (single_lit.len == 1 and scannable) try m.bufferScan(scannable, eol);
            return m.useLiteral(single_lit);
        }
        if (try m.requiredLiterals(eol)) return;
        try m.bufferScan(scannable, eol);
    }

    /// A DFA may run over the whole buffer when nothing in the pattern looks
    /// at line boundaries.
    fn bufferScan(m: *Matcher, first_scannable: bool, eol: u8) Allocator.Error!void {
        const arena = m.arena.?.allocator();
        const o = m.options;
        var scannable = first_scannable;
        if (o.word or o.line or o.null_data or o.syntax == .perl) return;
        if (m.staged.items.len > 1) {
            for (m.staged.items) |st| {
                const info = try scan.analyze(arena, st.body, .{ .icase = o.icase, .utf8 = o.utf8, .eol = eol });
                scannable = scannable and info.scannable;
            }
        }
        if (!scannable) return;
        var src: std.ArrayList(u8) = .empty;
        for (m.staged.items, 0..) |st, i| {
            if (hasBackref(st.body)) return;
            try src.appendSlice(arena, if (i == 0) "(?:" else "|(?:");
            try src.appendSlice(arena, st.body);
            try src.append(arena, ')');
        }
        var limits = posixre.big_limits;
        limits.max_pattern_len = @max(limits.max_pattern_len, src.items.len);
        var re = regex.Regex.compile(m.gpa, src.items, .{ .ignore_case = o.icase, .limits = limits }, null) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return,
        };
        // Backtracking over a whole buffer would run into the limits.
        if (!re.isLinearTime()) return re.deinit(m.gpa);
        errdefer re.deinit(m.gpa);
        const kept = try m.gpa.create(regex.Regex);
        errdefer m.gpa.destroy(kept);
        kept.* = re;
        m.pre_sr = try rx.searcher(kept, m.gpa);
        m.pre_re = kept;
        m.pre_kind = .scan;
    }

    /// Patterns that only match a handful of strings are those strings.
    fn finiteLanguage(m: *Matcher, eol: u8) Allocator.Error!bool {
        const arena = m.arena.?.allocator();
        const o = m.options;
        var strings: std.ArrayList([]u8) = .empty;
        for (m.staged.items) |st| {
            if (!try scan.language(arena, st.body, .{ .icase = o.icase, .utf8 = o.utf8, .eol = eol }, &strings)) return false;
            if (strings.items.len > max_ac_strings) return false;
        }
        if (strings.items.len == 0) return false;
        for (strings.items) |s| if (s.len == 0) return false;
        m.ac = msearch.Ac.build(m.gpa, strings.items, o.icase, max_ac_bytes);
        if (m.ac == null) return false;
        m.table = try .build(arena, strings.items, o.icase);
        m.pre_kind = .ac;
        m.ac_exact = true;
        m.ac_mode = m.mode();
        m.pre_exact = m.ac_mode == .any;
        return true;
    }

    /// Every match holds one of a few (or many) literals.
    fn requiredLiterals(m: *Matcher, eol: u8) Allocator.Error!bool {
        const arena = m.arena.?.allocator();
        const o = m.options;
        var lits: std.ArrayList(scan.Lit) = .empty;
        for (m.staged.items, 0..) |st, i| {
            const native = o.syntax == .perl and i < m.pats.items.len and m.pats.items[i].native;
            const body = if (o.syntax == .perl and !native) st.pattern else st.body;
            if (!try scan.literals(arena, body, .{ .icase = o.icase, .utf8 = o.utf8, .native = native, .eol = eol }, &lits)) return false;
            if (lits.items.len > max_ac_strings) return false;
        }
        if (lits.items.len == 0) return false;
        for (lits.items) |l| if (l.text.len == 0) return false;
        if (lits.items.len <= 8) {
            for (lits.items) |l| {
                const store = try arena.alloc(u8, l.text.len);
                try m.pre_multi_mem.append(arena, store);
                try m.pre_multi.append(arena, .init(l.text, o.icase, store));
            }
            m.pre_kind = .multi;
            return true;
        }
        const strings = try arena.alloc([]const u8, lits.items.len);
        for (strings, lits.items) |*s, l| s.* = l.text;
        m.ac = msearch.Ac.build(m.gpa, strings, o.icase, max_ac_bytes);
        if (m.ac == null) return false;
        m.pre_kind = .ac;
        return true;
    }

    /// Where the next line that can match starts, looking at `hay[from..]`
    /// (`hay` ends at a line boundary or at end of input). `.none`: no line
    /// there matches; `.at(i)`: the lines before the one holding byte `i`
    /// do not match; `.unknown`: no pre-filter, look at every line.
    pub const Cand = union(enum) {
        none,
        at: usize,
        unknown,
    };

    pub fn candidate(m: *Matcher, hay: []const u8, from: usize) Cand {
        if (m.bool_nodes.len != 0) return .unknown;
        switch (m.pre_kind) {
            .none => return .unknown,
            .lit => {
                const i = m.pre_needle.find(hay, from) orelse return .none;
                // One byte that the regex still has to check may be in
                // nearly every line.
                if (!m.lit_decides and m.pre_text.len == 1) m.weigh(i - from);
                return .{ .at = i };
            },
            .ac => return if (m.ac.?.firstEnd(hay, from)) |end| .{ .at = end - 1 } else .none,
            .multi => {
                // Window by window, so that a literal that is rare or absent
                // is not searched for to the end at every hit of another.
                var start = from;
                var window: usize = 256;
                while (start < hay.len) {
                    var limit = start +| window;
                    var best: ?usize = null;
                    for (m.pre_multi.items) |*n| {
                        const stop = @min(hay.len, (best orelse limit) +| n.bytes.len);
                        if (n.find(hay[0..stop], start)) |i| {
                            if (best == null or i < best.?) best = i;
                        }
                    }
                    if (best) |i| if (i <= limit) return .{ .at = i };
                    limit = @min(limit, hay.len);
                    start = limit;
                    window *|= 2;
                }
                return .none;
            },
            .scan => {
                const found = m.pre_sr.?.find(hay, from) catch return .unknown;
                const match = found orelse return .none;
                // A pattern that runs on into later lines would be searched
                // for again from each of them; give up on the buffer search.
                const eol: u8 = if (m.options.null_data) 0 else '\n';
                const text = hay[match.start()..match.end()];
                if (std.mem.indexOfScalar(u8, text, eol)) |k| if (k + 1 < text.len) {
                    m.pre_kind = .none;
                };
                m.weigh(match.start() - from);
                return .{ .at = match.start() };
            },
        }
    }

    /// Give up a pre-filter whose hits are so close together that looking
    /// at each line is cheaper.
    fn weigh(m: *Matcher, passed: usize) void {
        m.scan_hits += 1;
        m.scan_passed += passed;
        if (m.scan_hits < 32) return;
        if (m.scan_passed < 32 * 200) m.pre_kind = if (m.pre_kind == .lit and m.pre_sr != null) .scan else .none;
        m.scan_hits = 0;
        m.scan_passed = 0;
    }

    pub fn deinit(m: *Matcher) void {
        const gpa = m.gpa;
        for (m.bool_subs.items) |sub| {
            sub.deinit();
            gpa.destroy(sub);
        }
        m.bool_subs.deinit(gpa);
        gpa.free(m.bool_nodes);
        for (m.pats.items) |p| p.destroy(gpa);
        m.pats.deinit(gpa);
        if (m.set_sr) |*s| s.deinit();
        if (m.set) |r| {
            r.deinit(gpa);
            gpa.destroy(r);
        }
        if (m.pre_sr) |*s| s.deinit();
        if (m.pre_re) |r| {
            r.deinit(gpa);
            gpa.destroy(r);
        }
        if (m.ac) |*a| a.deinit();
        if (m.arena) |a| {
            a.deinit();
            gpa.destroy(a);
        }
        m.* = .{ .gpa = gpa };
    }

    /// A boolean query from --and/--not/--andnot terms: the groups (a term
    /// with `and_next` starts a new one) are ANDed, the terms inside a group
    /// are ORed.
    pub fn compileTerms(gpa: std.mem.Allocator, options: Options, terms: []const BoolTerm, observer: Observer, diag: *CompileError) Error!Matcher {
        var m: Matcher = .{ .gpa = gpa, .options = options, .utf8 = options.utf8 };
        errdefer m.deinit();
        var nodes: std.ArrayList(BoolNode) = .empty;
        defer nodes.deinit(gpa);
        var all: ?usize = null;
        var group: ?usize = null;
        for (terms) |term| {
            var node = try m.addLeaf(&nodes, options, term.keys, observer, diag);
            if (term.negate) node = try addNode(gpa, &nodes, .{ .not = node });
            if (term.and_next) if (group) |g| {
                all = if (all) |a| try addNode(gpa, &nodes, .{ .both = .{ a, g } }) else g;
                group = null;
            };
            group = if (group) |g| try addNode(gpa, &nodes, .{ .either = .{ g, node } }) else node;
        }
        if (group) |g| all = if (all) |a| try addNode(gpa, &nodes, .{ .both = .{ a, g } }) else g;
        m.bool_root = all orelse try m.addLeaf(&nodes, options, "", observer, diag);
        m.bool_nodes = try nodes.toOwnedSlice(gpa);
        return m;
    }

    fn addNode(gpa: Allocator, nodes: *std.ArrayList(BoolNode), node: BoolNode) Allocator.Error!usize {
        try nodes.append(gpa, node);
        return nodes.items.len - 1;
    }

    fn addLeaf(m: *Matcher, nodes: *std.ArrayList(BoolNode), options: Options, keys: []const u8, observer: Observer, diag: *CompileError) Error!usize {
        const gpa = m.gpa;
        var sub = try compile(gpa, options, keys, observer, diag);
        errdefer sub.deinit();
        const kept = try gpa.create(Matcher);
        errdefer gpa.destroy(kept);
        kept.* = sub;
        try m.bool_subs.append(gpa, kept);
        // From here the list owns it; the errdefers above must not fire.
        return addNode(gpa, nodes, .{ .leaf = m.bool_subs.items.len - 1 }) catch |e| {
            _ = m.bool_subs.pop();
            return e;
        };
    }

    const QueryParser = struct {
        m: *Matcher,
        nodes: std.ArrayList(BoolNode) = .empty,
        options: Options,
        q: []const u8,
        i: usize = 0,
        depth: usize = 0,
        observer: Observer,
        diag: *CompileError,

        fn fail(p: *QueryParser, at: usize) Error {
            p.diag.* = .{ .kind = .bool_syntax, .pattern = p.q, .offset = at };
            return error.BadPattern;
        }

        fn space(p: *QueryParser) void {
            while (p.i < p.q.len and (p.q[p.i] == ' ' or p.q[p.i] == '\t')) p.i += 1;
        }

        /// AND, OR and NOT are words unless something can follow them.
        fn keyword(p: *QueryParser, word: []const u8) bool {
            const end = p.i + word.len;
            if (end >= p.q.len or !std.mem.eql(u8, p.q[p.i..end], word)) return false;
            if (p.q[end] != ' ' and p.q[end] != '\t' and p.q[end] != '(') return false;
            p.i = end;
            return true;
        }

        fn conjunction(p: *QueryParser) Error!usize {
            var left = try p.disjunction();
            while (true) {
                p.space();
                if (p.i == p.q.len or p.q[p.i] == ')') return left;
                _ = p.keyword("AND");
                const right = try p.disjunction();
                left = try addNode(p.m.gpa, &p.nodes, .{ .both = .{ left, right } });
            }
        }

        fn disjunction(p: *QueryParser) Error!usize {
            var left = try p.unary();
            while (true) {
                p.space();
                if (p.i < p.q.len and p.q[p.i] == '|') p.i += 1 else if (!p.keyword("OR")) return left;
                const right = try p.unary();
                left = try addNode(p.m.gpa, &p.nodes, .{ .either = .{ left, right } });
            }
        }

        fn unary(p: *QueryParser) Error!usize {
            p.space();
            const q = p.q;
            if (p.i == q.len or q[p.i] == ')' or q[p.i] == '|') return p.fail(p.i);
            // Bounds the recursion on a made-up query.
            if (p.depth == 1000) return p.fail(p.i);
            p.depth += 1;
            defer p.depth -= 1;
            // "- " is a word; any other leading '-' negates.
            const minus = q[p.i] == '-' and !(p.i + 1 < q.len and q[p.i + 1] == ' ');
            if (minus) p.i += 1;
            if (minus or p.keyword("NOT")) {
                const inner = try p.unary();
                return addNode(p.m.gpa, &p.nodes, .{ .not = inner });
            }
            if (q[p.i] == '(') {
                p.i += 1;
                const inner = try p.conjunction();
                if (p.i == q.len or q[p.i] != ')') return p.fail(p.i);
                p.i += 1;
                return inner;
            }
            var options = p.options;
            var text: []const u8 = undefined;
            if (q[p.i] == '"') {
                const close = std.mem.indexOfScalarPos(u8, q, p.i + 1, '"') orelse return p.fail(p.i);
                text = q[p.i + 1 .. close];
                options.syntax = .fixed;
                p.i = close + 1;
            } else {
                const start = p.i;
                while (p.i < q.len and std.mem.indexOfScalar(u8, " \t()|", q[p.i]) == null) p.i += 1;
                text = q[start..p.i];
            }
            return p.m.addLeaf(&p.nodes, options, text, p.observer, p.diag);
        }
    };

    /// A --bool query: terms separated by spaces (AND), `|` or OR, `-` or
    /// NOT, parentheses, and "quoted" literals. A syntax error is reported
    /// as `error.BadPattern` with `diag.kind == .bool_syntax`.
    pub fn compileQuery(gpa: std.mem.Allocator, options: Options, query: []const u8, observer: Observer, diag: *CompileError) Error!Matcher {
        var m: Matcher = .{ .gpa = gpa, .options = options, .utf8 = options.utf8 };
        errdefer m.deinit();
        var p: QueryParser = .{ .m = &m, .options = options, .q = query, .observer = observer, .diag = diag };
        defer p.nodes.deinit(gpa);
        m.bool_root = try p.conjunction();
        if (p.i != query.len) return p.fail(p.i);
        m.bool_nodes = try p.nodes.toOwnedSlice(gpa);
        return m;
    }

    fn evaluate(m: *Matcher, node: usize, line: []const u8) bool {
        return switch (m.bool_nodes[node]) {
            .leaf => |i| m.bool_subs.items[i].isMatch(line),
            .not => |n| !m.evaluate(n, line),
            .both => |n| m.evaluate(n[0], line) and m.evaluate(n[1], line),
            .either => |n| m.evaluate(n[0], line) or m.evaluate(n[1], line),
        };
    }

    fn better(best: ?Span, sp: Span) bool {
        const b = best orelse return true;
        return sp.start < b.start or (sp.start == b.start and sp.end > b.end);
    }

    /// The best match of the terms that are not negated: only those say where
    /// in a line something was found.
    fn findTerms(m: *Matcher, node: usize, negated: bool, line: []const u8, from: usize, best: *?Span) void {
        switch (m.bool_nodes[node]) {
            .leaf => |i| if (!negated) {
                if (m.bool_subs.items[i].find(line, from)) |sp| if (better(best.*, sp)) {
                    best.* = sp;
                };
            },
            .not => |n| m.findTerms(n, !negated, line, from, best),
            .both, .either => |n| for (n) |child| m.findTerms(child, negated, line, from, best),
        }
    }

    fn findOne(m: *Matcher, p: *Pat, line: []const u8, from: usize) ?regex.Match {
        const finder = if (p.shown) |*x| &x.finder else if (p.hidden) return null else &p.finder;
        return finder.find(line, from) catch {
            m.limit_hits += 1;
            return null;
        };
    }

    /// Leftmost-longest match over all patterns starting at or after `from`.
    pub fn find(m: *Matcher, line: []const u8, from: usize) ?Span {
        if (from > line.len) return null;
        var best: ?Span = null;
        if (m.bool_nodes.len != 0) {
            m.findTerms(m.bool_root, false, line, from, &best);
            return best;
        }
        // One literal is found faster by itself than through the table.
        if (m.lit_decides and !m.two_readings) switch (m.lit_mode) {
            .none, .word, .line => return m.litFind(line, from),
            .start, .end, .both => {},
        };
        if (m.literal_only and !m.two_readings) return m.table.find(line, from, m.mode(), m.utf8);
        if (!m.ensure()) return null;
        for (m.pats.items) |p| {
            const found = m.findOne(p, line, from) orelse continue;
            const sp: Span = .{ .start = found.start(), .end = found.end() };
            if (better(best, sp)) best = sp;
        }
        return best;
    }

    fn litFind(m: *const Matcher, line: []const u8, from: usize) ?Span {
        const len = m.pre_text.len;
        var at = from;
        while (m.pre_needle.find(line, at)) |i| : (at = i + 1) {
            const fits = switch (m.lit_mode) {
                .line => i == 0 and len == line.len,
                .word => !wordBefore(line, i, m.utf8) and !wordAfter(line, i + len, m.utf8),
                else => true,
            };
            if (fits) return .{ .start = i, .end = i + len };
        }
        return null;
    }

    fn litMatch(m: *const Matcher, line: []const u8) bool {
        const n = &m.pre_needle;
        const len = m.pre_text.len;
        if (len > line.len) return false;
        switch (m.lit_mode) {
            .none, .word => return m.litFind(line, 0) != null,
            .line, .both => return len == line.len and n.matchesAt(line, 0),
            .start => return n.matchesAt(line, 0),
            .end => return n.matchesAt(line, line.len - len),
        }
    }

    /// Does any pattern match somewhere in `line`?
    pub fn isMatch(m: *Matcher, line: []const u8) bool {
        if (m.bool_nodes.len != 0) return m.evaluate(m.bool_root, line);
        if (m.lit_decides) return m.litMatch(line);
        if (m.ac_exact) {
            if (m.ac_mode != .line) if (m.ac) |*a| if (a.check(line, m.ac_mode, m.utf8)) |answer| return answer;
            // An empty line is not one of the strings.
            return m.table.find(line, 0, m.ac_mode, m.utf8) != null;
        }
        if (m.set_sr) |*sr| return sr.matchesAnywhere(line) catch {
            m.limit_hits += 1;
            return false;
        };
        for (m.pats.items) |p| {
            const hit = p.finder.sr.matchesAnywhere(line) catch {
                m.limit_hits += 1;
                continue;
            };
            if (hit) return true;
        }
        return false;
    }

    /// Find the leftmost-longest match at or after `at` (it must start at
    /// `at`) and append the --replace template expanded for it to `out`.
    /// Returns the matched span.
    pub fn replaceAt(m: *Matcher, gpa: std.mem.Allocator, line: []const u8, at: usize, tmpl: []const u8, out: *std.ArrayList(u8)) ?Span {
        if (at > line.len) return null;
        if (m.bool_nodes.len != 0) {
            // The groups are those of the term that matched.
            const want = m.find(line, at) orelse return null;
            if (want.start != at) return null;
            for (m.bool_subs.items) |sub| {
                const got = sub.find(line, at) orelse continue;
                if (got.start == want.start and got.end == want.end) return sub.replaceAt(gpa, line, at, tmpl, out);
            }
            return null;
        }
        if (!m.ensure()) return null;
        var best: ?Span = null;
        var which: *Pat = undefined;
        for (m.pats.items) |p| {
            const found = m.findOne(p, line, at) orelse continue;
            const sp: Span = .{ .start = found.start(), .end = found.end() };
            if (better(best, sp)) {
                best = sp;
                which = p;
            }
        }
        const sp = best orelse return null;
        if (sp.start != at) return null;
        const found = m.findOne(which, line, at) orelse return null;
        expand(gpa, out, tmpl, line, found, &which.re) catch return null;
        return sp;
    }

    /// Total limit hits including sub-matchers of a boolean query.
    pub fn limitHits(m: *const Matcher) u64 {
        var n = m.limit_hits;
        for (m.bool_subs.items) |sub| n += sub.limitHits();
        return n;
    }

    /// Whether any search can hit a limit at all (it backtracks).
    fn canHitLimits(m: *const Matcher) bool {
        for (m.bool_subs.items) |sub| if (sub.canHitLimits()) return true;
        if (m.set) |r| if (!r.isLinearTime()) return true;
        for (m.pats.items) |p| if (!p.re.isLinearTime()) return true;
        return false;
    }
};

/// `$1`, `$name`, `${name}` and `$$`; a group that does not exist or did not
/// take part is empty, and any other `$` is itself.
fn expand(gpa: Allocator, out: *std.ArrayList(u8), tmpl: []const u8, line: []const u8, found: regex.Match, re: *const regex.Regex) Allocator.Error!void {
    var i: usize = 0;
    while (i < tmpl.len) {
        if (tmpl[i] != '$' or i + 1 == tmpl.len) {
            try out.append(gpa, tmpl[i]);
            i += 1;
            continue;
        }
        if (tmpl[i + 1] == '$') {
            try out.append(gpa, '$');
            i += 2;
            continue;
        }
        var name: []const u8 = "";
        var next = i + 1;
        if (tmpl[i + 1] == '{') {
            if (std.mem.indexOfScalarPos(u8, tmpl, i + 2, '}')) |close| if (close > i + 2) {
                name = tmpl[i + 2 .. close];
                next = close + 1;
            };
        } else {
            while (next < tmpl.len and asciiWord(tmpl[next])) next += 1;
            name = tmpl[i + 1 .. next];
        }
        if (next == i + 1) {
            try out.append(gpa, '$');
            i += 1;
            continue;
        }
        i = next;
        var group: ?u32 = std.fmt.parseInt(u32, name, 10) catch null;
        if (group == null) for (re.prog.names) |n| {
            if (std.mem.eql(u8, n.name, name)) group = n.index;
        };
        const g = group orelse continue;
        if (g > re.groupCount()) continue;
        if (found.group(g)) |span| try out.appendSlice(gpa, line[span[0]..span[1]]);
    }
}

pub const Result = struct {
    /// At least one selected line (the wrapper exits 0, else 1).
    matched: bool = false,
    /// A file could not be read or listed (the wrapper exits 2).
    errors: bool = false,
    /// -q found a match and stopped the whole run: exit 0 regardless of
    /// errors.
    early_exit: bool = false,
};

pub const RunError = error{ OutOfMemory, WriteFailed };

// ----------------------------------------------------------- decompression

const Format = enum { none, gzip, zlib, xz, zstd, bzip2 };

const xz_magic = "\xfd7zXZ\x00";

fn formatOf(head: []const u8) Format {
    if (std.mem.startsWith(u8, head, "\x1f\x8b")) return .gzip;
    if (head.len >= 2 and head[0] == 0x78 and std.mem.indexOfScalar(u8, "\x01\x5e\x9c\xda", head[1]) != null) return .zlib;
    if (std.mem.startsWith(u8, head, xz_magic)) return .xz;
    if (std.mem.startsWith(u8, head, "\x28\xb5\x2f\xfd")) return .zstd;
    if (std.mem.startsWith(u8, head, "BZh")) return .bzip2;
    return .none;
}

/// Decodes gzip, zlib or zstd data held in memory, member by member, and
/// checks each against its trailer. Must not move while in use.
const Unpack = struct {
    data: []const u8,
    format: Format,
    pos: usize = 0,
    window: []u8,
    in: Io.Reader = undefined,
    inflate: flate.Decompress = undefined,
    unzstd: zstd.Decompress = undefined,
    active: bool = false,
    members: usize = 0,
    frame: checks.ZstdFrame = undefined,
    running: checks.Running = .{},
    damaged: bool = false,
    trailing: bool = false,

    fn init(gpa: Allocator, data: []const u8, format: Format) Allocator.Error!Unpack {
        const size: usize = if (format == .zstd) zstd.default_window_len + zstd.block_size_max else flate.max_window_len;
        return .{ .data = data, .format = format, .window = try gpa.alloc(u8, size) };
    }

    fn rewind(u: *Unpack) void {
        u.pos = 0;
        u.active = false;
        u.members = 0;
    }

    fn begin(u: *Unpack) bool {
        const rest = u.data[u.pos..];
        if (rest.len == 0) return false;
        switch (u.format) {
            .gzip => {
                if (u.members > 0 and !std.mem.startsWith(u8, rest, "\x1f\x8b")) {
                    // Padding with zeros is usual; anything else is not data.
                    u.trailing = !std.mem.allEqual(u8, rest, 0);
                    return false;
                }
                u.in = .fixed(rest);
                u.inflate = .init(&u.in, .gzip, u.window);
            },
            .zlib => {
                if (u.members > 0) {
                    u.trailing = true;
                    return false;
                }
                u.in = .fixed(rest);
                u.inflate = .init(&u.in, .zlib, u.window);
            },
            else => {
                u.frame = checks.zstdFrame(rest) orelse {
                    u.damaged = true;
                    return false;
                };
                u.in = .fixed(rest[0..u.frame.len]);
                u.unzstd = .init(&u.in, u.window, .{});
            },
        }
        u.running = .{};
        u.members += 1;
        u.active = true;
        return true;
    }

    /// The next bytes of the decoded data; 0 at its end (see `damaged`).
    fn read(u: *Unpack, buf: []u8) usize {
        while (!u.damaged) {
            if (!u.active) {
                if (!u.begin()) break;
                // A skippable frame holds nothing for us.
                if (u.format == .zstd and u.frame.len >= 8 and u.data[u.pos] & 0xf0 == 0x50 and std.mem.eql(u8, u.data[u.pos + 1 ..][0..3], "\x2a\x4d\x18")) {
                    u.pos += u.frame.len;
                    u.active = false;
                    continue;
                }
            }
            const reader = if (u.format == .zstd) &u.unzstd.reader else &u.inflate.reader;
            const n = reader.readSliceShort(buf) catch {
                u.damaged = true;
                break;
            };
            if (n > 0) {
                u.running.update(buf[0..n]);
                return n;
            }
            if (u.format == .zstd) {
                u.damaged = !checks.zstdOk(u.frame, &u.running);
                u.pos += u.frame.len;
            } else {
                u.damaged = !checks.flateOk(u.inflate.container_metadata, &u.running);
                u.pos += u.in.seek;
            }
            u.active = false;
        }
        return 0;
    }
};

/// All of the xz streams in `data`, appended to `out`.
fn unxz(gpa: Allocator, data: []const u8, out: *std.ArrayList(u8), trailing: *bool) Allocator.Error!bool {
    var pos: usize = 0;
    while (true) {
        var in: Io.Reader = .fixed(data[pos..]);
        const window = try gpa.alloc(u8, 4096);
        var d = xz.Decompress.init(&in, gpa, window) catch {
            gpa.free(window);
            return false;
        };
        defer d.deinit();
        const start = out.items.len;
        while (true) {
            try out.ensureUnusedCapacity(gpa, 1 << 16);
            const n = d.reader.readSliceShort(out.unusedCapacitySlice()) catch {
                if (d.err) |e| if (e == error.OutOfMemory) return error.OutOfMemory;
                return false;
            };
            if (n == 0) break;
            out.items.len += n;
        }
        if (!checks.xzOk(data[pos..][0..in.seek], out.items[start..])) return false;
        pos += in.seek;
        // Streams may be followed by zeros, four at a time, and more streams.
        var zeros: usize = 0;
        while (pos + zeros < data.len and data[pos + zeros] == 0) zeros += 1;
        if (zeros % 4 == 0) {
            pos += zeros;
            if (pos == data.len) return true;
            if (std.mem.startsWith(u8, data[pos..], xz_magic)) continue;
        }
        trailing.* = true;
        return true;
    }
}

/// Decoded data up to this size is kept; larger is decoded twice.
const max_held = 32 << 20;

// ------------------------------------------------------------------ search

const read_size = 96 * 1024;
const flush_size = 64 * 1024;

const Source = union(enum) {
    fd: sys.Handle,
    memory: []const u8,
    unpack: *Unpack,

    fn read(s: *Source, buf: []u8, err: *LX.E) ?usize {
        switch (s.*) {
            .fd => |fd| return sys.readFd(fd, buf, err),
            .memory => |data| {
                const n = @min(data.len, buf.len);
                @memcpy(buf[0..n], data[0..n]);
                s.* = .{ .memory = data[n..] };
                return n;
            },
            .unpack => |u| return u.read(buf),
        }
    }
};

/// What is known about the input being searched.
const FileState = struct {
    name: []const u8,
    show_name: bool,
    /// -T: the width numbers are padded to.
    width: usize = 0,
    count: u64 = 0,
    matches: u64 = 0,
    after_left: i64 = 0,
    /// Offset just past the last line printed.
    printed_end: ?u64 = null,
    /// Offset just past the last line given to the output, held back or not:
    /// -B context does not go back beyond it.
    shown_end: u64 = 0,
    binary: bool = false,
    /// A line was held back because it is not valid text.
    undecodable: bool = false,
    /// Nothing more of this input is wanted.
    done: bool = false,
    /// -I: a binary file, to be treated as having no matches, and the lines
    /// it had already selected (--stats still counts those).
    rejected: bool = false,
    taken_back: u64 = 0,
    /// Done because enough has been selected: a seekable standard input is
    /// left just after the last line used.
    satisfied: bool = false,
    json_bytes: u64 = 0,
    json_begun: bool = false,

    /// The buffer: `data[pos..len]` is not yet looked at, and `data[0]` is at
    /// offset `base` of the input.
    pos: usize = 0,
    base: u64 = 0,
    /// Lines before `counted` (an index into the buffer).
    lines: u64 = 0,
    counted: usize = 0,
};

const Totals = struct {
    matches: u64 = 0,
    matched_lines: u64 = 0,
    files_matched: u64 = 0,
    searches: u64 = 0,
    bytes_searched: u64 = 0,
    json_bytes: u64 = 0,
    ns: u64 = 0,
};

const IgnoreScope = struct {
    parent: ?*const IgnoreScope,
    /// Length of the directory's own path, with its separator.
    prefix: usize,
    dot_ignore: ign.PatternList,
    gitignore: ign.PatternList,
};

fn digits(n: u64) usize {
    var d: usize = 1;
    var v = n;
    while (v >= 10) : (v /= 10) d += 1;
    return d;
}

const Searching = struct {
    gpa: Allocator,
    o: Options,
    m: *Matcher,
    writer: *Io.Writer,
    observer: Observer,
    out: Io.Writer.Allocating,
    flushed: u64 = 0,
    result: Result = .{},
    totals: Totals = .{},
    /// -q, or output that goes nowhere.
    quiet: bool,
    /// Selected lines are written out.
    printing: bool,
    need_lines: bool,
    eol: u8,
    out_stat: ?sys.FileStat = null,
    /// Something was printed, so the next group needs a separator.
    any_printed: bool = false,
    buf: []u8 = &.{},
    scratch: std.ArrayList(u8) = .empty,

    // --------------------------------------------------------------- output

    fn put(s: *Searching, bytes: []const u8) Allocator.Error!void {
        s.out.writer.writeAll(bytes) catch return error.OutOfMemory;
    }

    fn print(s: *Searching, comptime fmt: []const u8, args: anytype) Allocator.Error!void {
        s.out.writer.print(fmt, args) catch return error.OutOfMemory;
    }

    fn written(s: *const Searching) u64 {
        return s.flushed + s.out.writer.end;
    }

    fn flush(s: *Searching) RunError!void {
        if (s.out.writer.end == 0) return;
        try s.writer.writeAll(s.out.written());
        try s.writer.flush();
        s.flushed += s.out.writer.end;
        s.out.clearRetainingCapacity();
    }

    fn lineWritten(s: *Searching) RunError!void {
        if (s.o.line_buffered or s.out.writer.end >= flush_size) try s.flush();
    }

    fn sgr(s: *Searching, seq: []const u8) Allocator.Error!void {
        if (!s.o.color or seq.len == 0) return;
        try s.put("\x1b[");
        try s.put(seq);
        try s.put(if (s.o.colors.ne) "m" else "m\x1b[K");
    }

    fn sgrEnd(s: *Searching, seq: []const u8) Allocator.Error!void {
        if (!s.o.color or seq.len == 0) return;
        try s.put(if (s.o.colors.ne) "\x1b[m" else "\x1b[m\x1b[K");
    }

    fn painted(s: *Searching, seq: []const u8, text: []const u8) Allocator.Error!void {
        try s.sgr(seq);
        try s.put(text);
        try s.sgrEnd(seq);
    }

    fn separator(s: *Searching, c: u8) Allocator.Error!void {
        try s.painted(s.o.colors.se, &.{c});
    }

    fn putName(s: *Searching, f: *const FileState) Allocator.Error!void {
        try s.painted(s.o.colors.fn_, f.name);
    }

    fn nameAndSeparator(s: *Searching, f: *const FileState, c: u8) Allocator.Error!void {
        try s.putName(f);
        if (s.o.null_after_name) try s.put("\x00") else try s.separator(c);
    }

    fn number(s: *Searching, f: *const FileState, seq: []const u8, n: u64, c: u8) Allocator.Error!void {
        try s.sgr(seq);
        if (s.o.initial_tab) {
            var pad = f.width -| digits(n);
            while (pad > 0) : (pad -= 1) try s.put(" ");
        }
        try s.print("{d}", .{n});
        try s.sgrEnd(seq);
        try s.separator(c);
    }

    fn prefix(s: *Searching, f: *const FileState, line_no: u64, offset: u64, c: u8, empty: bool) Allocator.Error!void {
        if (f.show_name) try s.nameAndSeparator(f, c);
        if (s.o.line_number) try s.number(f, s.o.colors.ln, line_no, c);
        if (s.o.byte_offset) try s.number(f, s.o.colors.bn, offset, c);
        if (s.o.initial_tab and !empty and (f.show_name or s.o.line_number or s.o.byte_offset)) try s.put("\t");
    }

    /// The next non-empty match at or after `from`.
    fn nextMatch(s: *Searching, line: []const u8, from: usize) ?Span {
        var at = from;
        while (at < line.len) {
            const sp = s.m.find(line, at) orelse return null;
            if (sp.end > sp.start) return sp;
            at = sp.start + 1;
        }
        return null;
    }

    fn countMatches(s: *Searching, line: []const u8) u64 {
        var n: u64 = 0;
        var at: usize = 0;
        while (s.nextMatch(line, at)) |sp| : (at = sp.end) n += 1;
        return n;
    }

    /// The replacement for the match `sp`, in `scratch`.
    fn replacement(s: *Searching, line: []const u8, sp: Span) []const u8 {
        s.scratch.clearRetainingCapacity();
        _ = s.m.replaceAt(s.gpa, line, sp.start, s.o.replace.?, &s.scratch);
        return s.scratch.items;
    }

    fn undecodable(s: *const Searching, text: []const u8) bool {
        return s.o.utf8 and s.o.binary_files == .binary and !std.unicode.utf8ValidateSlice(text);
    }

    /// Write the line `data[start..end]`; `terminated` says whether the input
    /// had its terminator.
    fn emitLine(s: *Searching, f: *FileState, start: usize, end: usize, terminated: bool, selected: bool) RunError!void {
        const o = &s.o;
        const line = s.buf[start..end];
        const offset = f.base + start;
        const next = f.base + end + @intFromBool(terminated);
        f.shown_end = next;
        var line_no: u64 = 0;
        if (o.line_number or o.json) line_no = s.lineNumber(f, start);
        // Matches are shown in what was selected by matching: not in lines
        // selected by -v, but in the context of such lines.
        const has_matches = selected != o.invert;
        if (o.json) {
            try s.jsonLine(f, s.buf[start .. end + @intFromBool(terminated)], line, line_no, offset, selected);
            f.printed_end = next;
            return s.lineWritten();
        }
        if (o.only) {
            var at: usize = 0;
            while (has_matches) {
                const sp = s.nextMatch(line, at) orelse break;
                at = sp.end;
                const text = line[sp.start..sp.end];
                if (s.undecodable(text)) {
                    f.undecodable = true;
                    continue;
                }
                try s.prefix(f, line_no, offset + sp.start, if (selected) ':' else '-', false);
                if (o.max_columns > 0 and text.len >= o.max_columns) {
                    try s.put("[Omitted long matching line]");
                } else {
                    if (o.replace != null) {
                        try s.put(s.replacement(line, sp));
                    } else try s.painted(if (selected) o.colors.ms else o.colors.mc, text);
                }
                try s.put(&.{s.eol});
                try s.lineWritten();
            }
        } else {
            if (s.undecodable(line)) {
                f.undecodable = true;
                return;
            }
            try s.prefix(f, line_no, offset, if (selected) ':' else '-', line.len == 0);
            try s.body(line, selected, has_matches);
            try s.put(&.{s.eol});
        }
        f.printed_end = next;
        try s.lineWritten();
    }

    /// A group of output starts at `offset`: separate it from the one before,
    /// unless it carries straight on. Held back lines count as a group too.
    fn groupStart(s: *Searching, f: *const FileState, offset: u64) Allocator.Error!void {
        const o = &s.o;
        if (o.json or (o.before < 0 and o.after < 0)) return;
        if (s.any_printed and f.printed_end != offset) {
            if (o.group_sep) |sep| {
                try s.painted(o.colors.se, sep);
                try s.put("\n");
            }
        }
        s.any_printed = true;
    }

    fn body(s: *Searching, line: []const u8, selected: bool, has_matches: bool) Allocator.Error!void {
        const o = &s.o;
        // The original line is measured, and shown cut, whatever --replace
        // and --color would do with it.
        if (o.max_columns > 0 and line.len >= o.max_columns) {
            if (!o.max_columns_preview)
                return s.put(if (selected) "[Omitted long matching line]" else "[Omitted long context line]");
            var cut = o.max_columns;
            while (cut > 0 and cut < line.len and line[cut] & 0xC0 == 0x80) cut -= 1;
            try s.put(line[0..cut]);
            return s.put(" [... omitted end of long line]");
        }
        var shown = line;
        var rebuilt: std.ArrayList(u8) = .empty;
        defer rebuilt.deinit(s.gpa);
        if (o.replace != null and has_matches) {
            var at: usize = 0;
            while (s.nextMatch(line, at)) |sp| {
                try rebuilt.appendSlice(s.gpa, line[at..sp.start]);
                try rebuilt.appendSlice(s.gpa, s.replacement(line, sp));
                at = sp.end;
            }
            try rebuilt.appendSlice(s.gpa, line[at..]);
            shown = rebuilt.items;
        }
        if (!o.color or (o.replace != null and has_matches)) return s.put(shown);

        const c = &o.colors;
        const line_seq = if (selected != (c.rv and o.invert)) c.sl else c.cx;
        const match_seq = if (selected) c.ms else c.mc;
        var at: usize = 0;
        if (has_matches and match_seq.len > 0) {
            while (s.nextMatch(line, at)) |sp| {
                try s.sgr(line_seq);
                try s.put(line[at..sp.start]);
                try s.painted(match_seq, line[sp.start..sp.end]);
                at = sp.end;
            }
        }
        // A carriage return stays outside the colour, for CRLF files.
        var rest = line[at..];
        const cr = rest.len > 0 and rest[rest.len - 1] == '\r';
        if (cr) rest = rest[0 .. rest.len - 1];
        if (rest.len > 0) try s.painted(line_seq, rest);
        if (cr) try s.put("\r");
    }

    // ----------------------------------------------------------------- JSON

    fn jsonData(s: *Searching, bytes: []const u8) Allocator.Error!void {
        ign.jsonData(&s.out.writer, bytes) catch return error.OutOfMemory;
    }

    fn jsonLine(s: *Searching, f: *FileState, whole: []const u8, line: []const u8, line_no: u64, offset: u64, selected: bool) Allocator.Error!void {
        const mark = s.written();
        if (!f.json_begun) {
            f.json_begun = true;
            try s.put("{\"type\":\"begin\",\"data\":{\"path\":");
            try s.jsonData(f.name);
            try s.put("}}\n");
        }
        try s.put(if (selected) "{\"type\":\"match\",\"data\":{\"path\":" else "{\"type\":\"context\",\"data\":{\"path\":");
        try s.jsonData(f.name);
        try s.put(",\"lines\":");
        try s.jsonData(whole);
        try s.print(",\"line_number\":{d},\"absolute_offset\":{d},\"submatches\":[", .{ line_no, offset });
        if (selected and !s.o.invert) {
            var at: usize = 0;
            var first = true;
            while (s.nextMatch(line, at)) |sp| : (at = sp.end) {
                if (!first) try s.put(",");
                first = false;
                try s.put("{\"match\":");
                try s.jsonData(line[sp.start..sp.end]);
                try s.print(",\"start\":{d},\"end\":{d}}}", .{ sp.start, sp.end });
            }
        }
        try s.put("]}}\n");
        f.json_bytes += s.written() - mark;
    }

    fn jsonEnd(s: *Searching, f: *const FileState, bytes: u64, ns: u64) Allocator.Error!void {
        try s.put("{\"type\":\"end\",\"data\":{\"path\":");
        try s.jsonData(f.name);
        const secs = ns / std.time.ns_per_s;
        const nanos = ns % std.time.ns_per_s;
        try s.print(",\"binary_offset\":null,\"stats\":{{\"elapsed\":{{\"secs\":{d},\"nanos\":{d},\"human\":\"{d}.{d:0>6}s\"}},\"searches\":1,\"searches_with_match\":{d},\"bytes_searched\":{d},\"bytes_printed\":{d},\"matched_lines\":{d},\"matches\":{d}}}}}}}\n", .{
            secs, nanos, secs, nanos / 1000, @intFromBool(f.count > 0), bytes, f.json_bytes, f.count, f.matches,
        });
    }

    fn jsonSummary(s: *Searching, total_ns: u64) Allocator.Error!void {
        const t = &s.totals;
        const per = std.time.ns_per_s;
        try s.print("{{\"data\":{{\"elapsed_total\":{{\"human\":\"{d}.{d:0>6}s\",\"nanos\":{d},\"secs\":{d}}},", .{ total_ns / per, total_ns % per / 1000, total_ns % per, total_ns / per });
        try s.print("\"stats\":{{\"bytes_printed\":{d},\"bytes_searched\":{d},\"elapsed\":{{\"human\":\"{d}.{d:0>6}s\",\"nanos\":{d},\"secs\":{d}}},", .{ t.json_bytes, t.bytes_searched, t.ns / per, t.ns % per / 1000, t.ns % per, t.ns / per });
        try s.print("\"matched_lines\":{d},\"matches\":{d},\"searches\":{d},\"searches_with_match\":{d}}}}},\"type\":\"summary\"}}\n", .{ t.matched_lines, t.matches, t.searches, t.files_matched });
    }

    // ------------------------------------------------------------- scanning

    /// The number of the line that starts at `at` in the buffer.
    fn lineNumber(s: *Searching, f: *FileState, at: usize) u64 {
        if (at >= f.counted) {
            f.lines += vec.count(s.buf[f.counted..at], s.eol);
        } else f.lines -= vec.count(s.buf[at..f.counted], s.eol);
        f.counted = at;
        return f.lines + 1;
    }

    /// Print the -B lines before the selected line at `start`.
    fn beforeContext(s: *Searching, f: *FileState, start: usize) RunError!void {
        if (s.o.before <= 0) return s.groupStart(f, f.base + start);
        // Not what was dealt with already.
        const floor: usize = @intCast(f.shown_end -| f.base);
        var at = start;
        var n: i64 = 0;
        while (n < s.o.before and at > floor) : (n += 1) {
            at = if (vec.lastIndexOf(s.buf[0 .. at - 1], s.eol)) |k| k + 1 else 0;
        }
        try s.groupStart(f, f.base + at);
        while (at < start) {
            const end = vec.indexOf(s.buf[0..start], s.eol, at) orelse start - 1;
            try s.emitLine(f, at, end, true, false);
            at = end + 1;
        }
    }

    fn handleLine(s: *Searching, f: *FileState, start: usize, end: usize, terminated: bool, matched: bool) RunError!void {
        const o = &s.o;
        const selected = matched != o.invert;
        if (selected and f.count < o.max_count) {
            f.count += 1;
            if ((o.stats or o.count_matches or o.json) and !o.invert) f.matches += s.countMatches(s.buf[start..end]);
            if (s.quiet) {
                s.result.early_exit = true;
                f.done = true;
                f.satisfied = true;
                return;
            }
            if (o.list != .none and !o.json) {
                f.done = true;
                f.satisfied = true;
                return;
            }
            if (s.printing) {
                if (f.binary) {
                    try s.flush();
                    s.observer.emit(.{ .binary_matches = f.name });
                    f.undecodable = false;
                    f.done = true;
                    // The next file's context is set off from this one.
                    s.any_printed = true;
                    return;
                }
                try s.beforeContext(f, start);
                try s.emitLine(f, start, end, terminated, true);
                f.after_left = @max(o.after, 0);
            }
        } else if (f.after_left > 0) {
            try s.emitLine(f, start, end, terminated, false);
            f.after_left -= 1;
        }
        if (f.count >= o.max_count and f.after_left == 0) {
            f.done = true;
            f.satisfied = true;
        }
    }

    /// Look at the lines of `buf[f.pos..limit]`.
    fn lines(s: *Searching, f: *FileState, limit: usize) RunError!void {
        const o = &s.o;
        const m = s.m;
        var filtering = true;
        var cand: usize = 0;
        var known = false;
        while (f.pos < limit and !f.done) {
            const pos = f.pos;
            if (filtering and (!known or cand < pos)) {
                switch (m.candidate(s.buf[0..limit], pos)) {
                    .none => cand = std.math.maxInt(usize),
                    .at => |i| cand = i,
                    .unknown => filtering = false,
                }
                known = true;
            }
            if (filtering and cand > pos and f.after_left == 0 and f.count < o.max_count) {
                // The lines up to the candidate's do not match.
                const stop = if (cand >= limit) limit else if (vec.lastIndexOf(s.buf[pos..cand], s.eol)) |k| pos + k + 1 else pos;
                if (stop > pos) {
                    if (!o.invert) {
                        f.pos = stop;
                        continue;
                    }
                    if (!s.printing and !s.quiet and o.list == .none) {
                        var n = vec.count(s.buf[pos..stop], s.eol);
                        if (s.buf[stop - 1] != s.eol) n += 1;
                        if (n < o.max_count - @as(i64, @intCast(f.count))) {
                            f.count += n;
                            f.pos = stop;
                            continue;
                        }
                    }
                }
            }
            const found = vec.indexOf(s.buf[0..limit], s.eol, pos);
            const end = found orelse limit;
            const next = end + @intFromBool(found != null);
            const matched = if (filtering and cand > end) false else if (filtering and m.pre_exact) true else m.isMatch(s.buf[pos..end]);
            f.pos = next;
            try s.handleLine(f, pos, end, found != null, matched);
        }
    }

    /// Make room for another read, keeping what is still needed.
    fn makeRoom(s: *Searching, f: *FileState, len: *usize, kept: *Kept) Allocator.Error!void {
        if (s.buf.len - len.* >= read_size) return;
        var keep = f.pos;
        if (s.printing and s.o.before > 0) {
            // Move the start of the -B window forward over the lines that
            // have gone by since last time.
            kept.lines += @intCast(vec.count(s.buf[kept.upto..f.pos], s.eol));
            kept.upto = f.pos;
            while (kept.lines > s.o.before) : (kept.lines -= 1) {
                kept.start = (vec.indexOf(s.buf[0..f.pos], s.eol, kept.start) orelse f.pos - 1) + 1;
            }
            keep = kept.start;
        }
        // Moving is only worth it when it frees as much as it copies.
        if (keep > 0 and keep >= len.* - keep) {
            if (s.need_lines) {
                _ = s.lineNumber(f, keep);
                f.counted = 0;
            }
            std.mem.copyForwards(u8, s.buf[0 .. len.* - keep], s.buf[keep..len.*]);
            len.* -= keep;
            f.pos -= keep;
            f.base += keep;
            kept.start -|= keep;
            kept.upto -|= keep;
        }
        if (s.buf.len - len.* < read_size) {
            // Half as much again: a line as long as the file should not cost
            // twice its size.
            s.buf = try s.gpa.realloc(s.buf, @max(s.buf.len + s.buf.len / 2, len.* + read_size));
        }
    }

    const Kept = struct { start: usize = 0, upto: usize = 0, lines: i64 = 0 };

    fn scanSource(s: *Searching, f: *FileState, source: *Source) RunError!void {
        const o = &s.o;
        var len: usize = 0;
        var kept: Kept = .{};
        while (!f.done) {
            try s.makeRoom(f, &len, &kept);
            var err: LX.E = .SUCCESS;
            const n = source.read(s.buf[len..][0..read_size], &err) orelse {
                try s.warn(.{ .read_error = .{ .name = f.name, .errno = err } });
                s.result.errors = true;
                return;
            };
            const chunk = s.buf[len..][0..n];
            if (!f.binary and o.binary_files != .text and !o.null_data and !o.json and std.mem.indexOfScalar(u8, chunk, 0) != null) {
                if (o.binary_files == .without_match) {
                    f.taken_back = f.count;
                    f.count = 0;
                    f.rejected = true;
                    return;
                }
                f.binary = true;
            }
            // In a binary file a NUL ends a line too, which keeps lines of
            // zeros from filling memory.
            if (f.binary) std.mem.replaceScalar(u8, chunk, 0, s.eol);
            len += n;
            if (n == 0) {
                try s.lines(f, len);
                return;
            }
            if (vec.lastIndexOf(chunk, s.eol)) |k| try s.lines(f, len - n + k + 1);
        }
    }

    /// Search one input and write what its end calls for.
    fn searchInput(s: *Searching, f: *FileState, source: *Source) RunError!void {
        const o = &s.o;
        const started = sys.monotonicNs();
        const hits = s.m.limitHits();
        try s.scanSource(f, source);
        // Not before: -I takes back what a file matched when it turns out
        // to be binary.
        if (f.count > 0) s.result.matched = true;
        const bytes = if (f.rejected) 0 else f.base + f.pos;
        const ns: u64 = @intCast(@max(sys.monotonicNs() - started, 0));
        if (f.undecodable) {
            try s.flush();
            s.observer.emit(.{ .binary_matches = f.name });
        }
        if (s.m.limitHits() != hits) {
            var total = s.lineNumber(f, f.pos) - 1;
            if (f.pos > 0 and s.buf[f.pos - 1] != s.eol) total += 1;
            try s.warn(.{ .search_limit = .{ .name = f.name, .line = total } });
            s.result.errors = true;
        }
        const t = &s.totals;
        t.searches += 1;
        t.bytes_searched += bytes;
        t.ns += ns;
        t.matched_lines += f.count + f.taken_back;
        t.matches += f.matches;
        t.files_matched += @intFromBool(f.count > 0);
        if (o.json) {
            if (f.json_begun) {
                t.json_bytes += f.json_bytes;
                try s.jsonEnd(f, bytes, ns);
            }
        } else {
            // -l and -L say which files, and no more.
            if (o.count and o.list == .none and !s.quiet) {
                if (f.show_name) try s.nameAndSeparator(f, ':');
                try s.print("{d}\n", .{f.count});
            }
            if (o.count_matches and f.matches > 0) {
                if (f.show_name) try s.nameAndSeparator(f, ':');
                try s.print("{d}\n", .{f.matches});
            }
            const listed = switch (o.list) {
                .none => false,
                .matching => f.count > 0,
                .nonmatching => f.count == 0,
            };
            if (listed and !s.quiet) {
                try s.putName(f);
                try s.put(if (o.null_after_name) "\x00" else "\n");
            }
        }
        try s.lineWritten();
    }

    // ---------------------------------------------------------------- files

    fn readError(s: *Searching, name: []const u8, errno: LX.E) RunError!void {
        try s.warn(.{ .read_error = .{ .name = name, .errno = errno } });
        s.result.errors = true;
    }

    /// Search the open file `fd`; `st` describes it.
    fn searchFd(s: *Searching, name: []const u8, fd: sys.Handle, st: ?sys.FileStat, show_name: bool, stdin: bool) RunError!void {
        const o = &s.o;
        var f: FileState = .{ .name = name, .show_name = o.with_filename orelse show_name };
        // As wide as the file's size, or as the largest offset there can be.
        if (o.initial_tab) f.width = if (st) |v| if (v.isReg()) digits(@intCast(v.size)) else 19 else 19;
        // Writing into what is being read could go on for ever.
        if (!stdin and !s.quiet and !o.count and !o.count_matches and o.list == .none and o.max_count > 1) {
            if (st) |in| if (s.out_stat) |out| if (in.isReg() and sys.isSameFile(in, out)) {
                try s.warn(.{ .input_is_output = name });
                s.result.errors = true;
                return;
            };
        }
        if (o.decompress and !stdin) if (st) |v| if (v.isReg()) return s.searchCompressed(&f, fd);
        var source: Source = .{ .fd = fd };
        const origin: ?u64 = if (stdin) sys.filePosition(fd) else null;
        try s.searchInput(&f, &source);
        if (f.satisfied) if (origin) |start| {
            var err: LX.E = .SUCCESS;
            _ = sys.seekFd(fd, @intCast(start + f.base + f.pos), 0, &err);
        };
    }

    fn searchCompressed(s: *Searching, f: *FileState, fd: sys.Handle) RunError!void {
        const gpa = s.gpa;
        var err: LX.E = .SUCCESS;
        var head: [6]u8 = undefined;
        var have: usize = 0;
        while (have < head.len) {
            const n = sys.readFd(fd, head[have..], &err) orelse return s.readError(f.name, err);
            if (n == 0) break;
            have += n;
        }
        const format = formatOf(head[0..have]);
        var data: std.ArrayList(u8) = .empty;
        defer data.deinit(gpa);
        try data.appendSlice(gpa, head[0..have]);
        if (format == .none or format == .bzip2) {
            if (format == .bzip2) try s.warn(.{ .unsupported_compression = .{ .name = f.name, .format = "bzip2" } });
            // What was read to look at goes first.
            if (sys.seekFd(fd, 0, 0, &err) == null) return s.readError(f.name, err);
            var source: Source = .{ .fd = fd };
            return s.searchInput(f, &source);
        }
        while (true) {
            try data.ensureUnusedCapacity(gpa, read_size);
            const n = sys.readFd(fd, data.unusedCapacitySlice(), &err) orelse return s.readError(f.name, err);
            if (n == 0) break;
            data.items.len += n;
        }

        var decoded: std.ArrayList(u8) = .empty;
        defer decoded.deinit(gpa);
        var trailing = false;
        var damaged = false;
        var unpack: ?Unpack = null;
        defer if (unpack) |u| gpa.free(u.window);
        var held = true;
        if (format == .xz) {
            damaged = !try unxz(gpa, data.items, &decoded, &trailing);
        } else {
            unpack = try .init(gpa, data.items, format);
            const u = &unpack.?;
            const chunk = try gpa.alloc(u8, read_size);
            defer gpa.free(chunk);
            while (true) {
                const n = u.read(chunk);
                if (n == 0) break;
                if (held and decoded.items.len + n > max_held) {
                    held = false;
                    decoded.clearAndFree(gpa);
                }
                if (held) try decoded.appendSlice(gpa, chunk[0..n]);
            }
            damaged = u.damaged;
            trailing = u.trailing;
        }
        if (damaged) {
            try s.warn(.{ .decompress_failed = f.name });
            s.result.errors = true;
            return;
        }
        if (trailing) {
            try s.warn(.{ .decompress_trailing = f.name });
            s.result.errors = true;
        }
        var source: Source = .{ .memory = decoded.items };
        if (!held) {
            unpack.?.rewind();
            source = .{ .unpack = &unpack.? };
        }
        try s.searchInput(f, &source);
    }

    fn nameMatches(pattern: []const u8, name: []const u8) bool {
        return fnmatch.match(pattern, name, .{});
    }

    /// A command-line name is matched whole and by every trailing part.
    fn operandMatches(pattern: []const u8, name: []const u8) bool {
        if (nameMatches(pattern, name)) return true;
        for (name, 0..) |c, i| {
            if (winpath.isSep(c) and nameMatches(pattern, name[i + 1 ..])) return true;
        }
        return false;
    }

    /// --include and --exclude.
    fn excluded(s: *const Searching, name: []const u8, given: bool) bool {
        var wanted = false;
        var found = false;
        for (s.o.globs) |g| {
            const hit = if (given) operandMatches(g.pat, name) else nameMatches(g.pat, name);
            if (g.include) {
                wanted = true;
                found = found or hit;
            } else if (hit) return true;
        }
        return wanted and !found;
    }

    /// --exclude-dir and --include-dir.
    fn directoryExcluded(s: *const Searching, name_in: []const u8, given: bool) bool {
        const trimmed = std.mem.trimEnd(u8, name_in, winpath.separators);
        const name = if (trimmed.len == 0) name_in else trimmed;
        const one = struct {
            fn match(pattern_in: []const u8, n: []const u8, op: bool) bool {
                const t = std.mem.trimEnd(u8, pattern_in, "/");
                const pattern = if (t.len == 0) pattern_in else t;
                return if (op) operandMatches(pattern, n) else nameMatches(pattern, n);
            }
        }.match;
        for (s.o.exclude_dirs) |p| if (one(p, name, given)) return true;
        if (s.o.include_dirs.len == 0) return false;
        for (s.o.include_dirs) |p| if (one(p, name, given)) return false;
        return true;
    }

    fn isDirectory(s: *Searching, name: []const u8) RunError!void {
        try s.warn(.{ .is_directory = name });
        s.result.errors = true;
    }

    /// A directory named as a file still counts, as one with no lines, for
    /// -c and -L.
    fn emptyDirectory(s: *Searching, name: []const u8, show_name: bool) RunError!void {
        const o = &s.o;
        if (s.quiet or o.json) return;
        var f: FileState = .{ .name = name, .show_name = o.with_filename orelse show_name };
        if (o.count and o.list == .none) {
            if (f.show_name) try s.nameAndSeparator(&f, ':');
            try s.put("0\n");
        }
        if (o.list == .nonmatching) {
            try s.putName(&f);
            try s.put(if (o.null_after_name) "\x00" else "\n");
        }
        try s.lineWritten();
    }

    /// What was found before a message comes out before it.
    fn warn(s: *Searching, ev: Event) RunError!void {
        try s.flush();
        s.observer.emit(ev);
    }

    fn operand(s: *Searching, path: []const u8, many: bool) RunError!void {
        const o = &s.o;
        var err: LX.E = .SUCCESS;
        const seen = sys.fileStat(path, true, &err) orelse return s.readError(path, err);
        if (seen.isDir()) {
            if (o.directories == .skip) return;
            if (o.directories == .recurse) {
                if (s.directoryExcluded(path, true)) return;
                // -p follows no link to a directory, named or not.
                if (o.symlinks == .none) {
                    const own = sys.fileStat(path, false, &err);
                    if (own != null and own.?.isLink()) return;
                }
                var shown: std.ArrayList(u8) = .empty;
                defer shown.deinit(s.gpa);
                if (!(o.implicit_dot and std.mem.eql(u8, path, "."))) try shown.appendSlice(s.gpa, path);
                return s.directory(null, path, &shown, true, seen, null);
            }
            try s.isDirectory(path);
            return s.emptyDirectory(path, many);
        } else {
            if (!seen.isReg() and o.devices == .skip) return;
            if (s.excluded(path, true)) return;
        }
        const fd = sys.openFd(path, sys.O.RDONLY | sys.O.NOCTTY | sys.O.CLOEXEC, 0, &err) orelse return s.readError(path, err);
        defer _ = sys.closeFd(fd);
        const st = sys.fstatFd(fd, &err);
        if (st != null and st.?.isDir()) {
            try s.isDirectory(path);
            return s.emptyDirectory(path, many);
        }
        try s.searchFd(path, fd, st, many, false);
    }

    /// The patterns of one ignore file in the directory `level`.
    fn ignoreFile(s: *Searching, arena: Allocator, level: *dirat.Level, dir: []const u8, name: []const u8, follow: bool) Allocator.Error!ign.PatternList {
        const none: ign.PatternList = .{ .items = &.{} };
        var err: LX.E = .SUCCESS;
        var st = sys.fileStatAt(dirat.fdOf(level), name, false, &err) orelse return none;
        if (st.isLink()) {
            if (!follow) return s.ignoreSkipped(dir, name, .symbolic_link);
            st = sys.fileStatAt(dirat.fdOf(level), name, true, &err) orelse return none;
        }
        if (!st.isReg()) return s.ignoreSkipped(dir, name, .not_regular);
        if (st.size > max_ignore_file) return s.ignoreSkipped(dir, name, .too_large);
        const nofollow: u32 = if (follow) 0 else sys.O.NOFOLLOW;
        // One that cannot be read is passed over: the walk says so when it
        // comes to search the file.
        const fd = sys.openFdAt(dirat.fdOf(level), name, sys.O.RDONLY | sys.O.NOCTTY | sys.O.NONBLOCK | sys.O.CLOEXEC | nofollow, 0, &err) orelse return none;
        defer _ = sys.closeFd(fd);
        var text: std.ArrayList(u8) = .empty;
        while (text.items.len <= max_ignore_file) {
            try text.ensureUnusedCapacity(arena, 4096);
            const n = sys.readFd(fd, text.unusedCapacitySlice(), &err) orelse return none;
            if (n == 0) break;
            text.items.len += n;
        }
        if (text.items.len > max_ignore_file) return s.ignoreSkipped(dir, name, .too_large);
        var patterns: std.ArrayList(ign.Pattern) = .empty;
        var it = std.mem.splitScalar(u8, text.items, '\n');
        while (it.next()) |line| if (ign.Pattern.parse(line, true)) |p| try patterns.append(arena, p);
        return .{ .items = patterns.items };
    }

    fn ignoreSkipped(s: *Searching, dir: []const u8, file: []const u8, reason: IgnoreSkip) ign.PatternList {
        s.observer.emit(.{ .ignore_file_skipped = .{ .dir = dir, .file = file, .reason = reason } });
        return .{ .items = &.{} };
    }

    fn hidden(s: *const Searching, name: []const u8) bool {
        return !s.o.search_hidden and name.len > 0 and name[0] == '.';
    }

    /// --ignore-vcs: the nearest directory that has a word to say decides.
    fn ignored(scope: ?*const IgnoreScope, path: []const u8, is_dir: bool) bool {
        var at = scope;
        while (at) |sc| : (at = sc.parent) {
            const rel = path[sc.prefix..];
            if (sc.dot_ignore.verdict(rel, is_dir) orelse sc.gitignore.verdict(rel, is_dir)) |answer| return answer;
        }
        return false;
    }

    /// Whether the walk leaves out the entry `name`, shown as `path`.
    fn skipped(s: *const Searching, scope: ?*const IgnoreScope, name: []const u8, path: []const u8, is_dir: bool) bool {
        const o = &s.o;
        if (s.hidden(name)) return true;
        if (is_dir) {
            if (s.directoryExcluded(name, false)) return true;
        } else {
            if (s.excluded(name, false)) return true;
            if (o.type_include.len > 0 and !ign.nameHasGlob(name, o.type_include)) return true;
            if (ign.nameHasGlob(name, o.type_exclude)) return true;
        }
        if (o.rg_globs.len > 0) {
            const rel = if (std.mem.startsWith(u8, path, "./")) path[2..] else path;
            if ((ign.PatternList{ .items = o.rg_globs }).verdict(rel, is_dir)) |wanted| {
                if (!wanted) return true;
            } else if (!is_dir) {
                for (o.rg_globs) |g| if (!g.negate) return true;
            }
        }
        return ignored(scope, path, is_dir);
    }

    const Order = struct {
        entry: sys.RawEntry,
        key: i128 = 0,

        fn before(_: void, a: Order, b: Order) bool {
            if (a.key != b.key) return a.key < b.key;
            return std.mem.lessThan(u8, a.entry.name, b.entry.name);
        }
    };

    fn sortEntries(s: *Searching, level: *dirat.Level, entries: []sys.RawEntry) Allocator.Error!void {
        const list = try s.gpa.alloc(Order, entries.len);
        defer s.gpa.free(list);
        for (list, entries) |*item, entry| {
            item.* = .{ .entry = entry };
            if (s.o.sort == .path) continue;
            var err: LX.E = .SUCCESS;
            const st = sys.fileStatAt(dirat.fdOf(level), entry.name, true, &err) orelse continue;
            const ns = std.time.ns_per_s;
            item.key = switch (s.o.sort) {
                .size => @intCast(st.size),
                .modified => @as(i128, st.mtime_s) * ns + st.mtime_ns,
                .accessed => @as(i128, st.atime_s) * ns + st.atime_ns,
                .created => if (st.has_btime) @as(i128, st.btime_s) * ns + st.btime_ns else 0,
                .none, .path => 0,
            };
        }
        std.mem.sort(Order, list, {}, Order.before);
        if (s.o.sort_reverse) std.mem.reverse(Order, list);
        for (entries, list) |*entry, item| entry.* = item.entry;
    }

    /// Search the tree under `name` (relative to `parent`), shown as `path`.
    fn directory(s: *Searching, parent: ?*dirat.Level, name: []const u8, path: *std.ArrayList(u8), follow: bool, expect: sys.FileStat, scope: ?*const IgnoreScope) RunError!void {
        const o = &s.o;
        const gpa = s.gpa;
        // For messages; "" is the implicit ".".
        const shown = if (path.items.len == 0) "." else path.items;
        var level: dirat.Level = undefined;
        if (dirat.enter(&level, parent, name, .{ .follow = follow, .expect = expect })) |e| return s.readError(shown, e);
        // A parent that cannot be reopened is noticed by the caller.
        defer _ = dirat.leave(&level);
        var up = level.parent;
        while (up) |l| : (up = l.parent) {
            if (l.dev == level.dev and l.ino == level.ino) {
                try s.warn(.{ .directory_loop = shown });
                return;
            }
        }
        var err: LX.E = .SUCCESS;
        const entries = sys.readDirNamesFd(gpa, level.fd, &err) orelse return s.readError(shown, err);
        defer sys.freeDirEntries(gpa, entries);

        const base = path.items.len;
        // The names below: "dir/name", or just "name" under the implicit ".".
        const bare = base == 0;
        while (path.items.len > 0 and winpath.isSep(path.items[path.items.len - 1])) path.items.len -= 1;
        const stem = path.items.len;
        const prefix_len = if (bare) 0 else stem + 1;

        var arena_state: std.heap.ArenaAllocator = .init(gpa);
        defer arena_state.deinit();
        var own: IgnoreScope = undefined;
        var inner = scope;
        if (o.ignore_vcs) {
            const dir = try arena_state.allocator().dupe(u8, if (bare) "." else path.items.ptr[0..base]);
            own = .{
                .parent = scope,
                .prefix = prefix_len,
                .gitignore = try s.ignoreFile(arena_state.allocator(), &level, dir, ".gitignore", false),
                .dot_ignore = try s.ignoreFile(arena_state.allocator(), &level, dir, ".ignore", true),
            };
            inner = &own;
        }
        if (o.sort != .none) try s.sortEntries(&level, entries);

        for (entries) |entry| {
            if (s.result.early_exit) break;
            // The parent was closed to save descriptors and has moved.
            if (!level.open) break;
            path.items.len = stem;
            if (!bare) try path.append(gpa, '/');
            try path.appendSlice(gpa, entry.name);
            // A file that --include turns down need not be examined.
            if (entry.dtype == LX.DT.REG and s.excluded(entry.name, false)) continue;
            var st = sys.fileStatAt(dirat.fdOf(&level), entry.name, false, &err) orelse {
                try s.readError(path.items, err);
                continue;
            };
            var through_link = false;
            if (st.isLink()) {
                if (!o.deref_recursive and o.symlinks == .gnu) continue;
                st = sys.fileStatAt(dirat.fdOf(&level), entry.name, true, &err) orelse {
                    // Only -R minds a link that leads nowhere. What it would
                    // have been is unknown, so the file filters do not apply.
                    if (o.deref_recursive and !s.hidden(entry.name) and !ignored(inner, path.items, false)) try s.readError(path.items, err);
                    continue;
                };
                if (st.isDir() and !o.deref_recursive) continue;
                through_link = true;
            }
            if (s.skipped(inner, entry.name, path.items, st.isDir())) continue;
            if (st.isDir()) {
                try s.directory(&level, entry.name, path, through_link, st, inner);
                continue;
            }
            if (!st.isReg() and o.devices != .read) continue;
            const nofollow: u32 = if (through_link) 0 else sys.O.NOFOLLOW;
            // A FIFO that -D read asks for is waited for; a file that turned
            // into one meanwhile is not.
            const nonblock: u32 = if (st.isReg()) sys.O.NONBLOCK else 0;
            const fd = sys.openFdAt(dirat.fdOf(&level), entry.name, sys.O.RDONLY | sys.O.NOCTTY | sys.O.CLOEXEC | nonblock | nofollow, 0, &err) orelse {
                try s.readError(path.items, err);
                continue;
            };
            defer _ = sys.closeFd(fd);
            try s.searchFd(path.items, fd, sys.fstatFd(fd, &err), true, false);
        }
        path.items.len = base;
        // Trimmed separators were only overwritten when there were entries.
        if (stem < base) @memset(path.items[stem..], '/');
    }

    // -------------------------------------------------------------- summary

    fn finish(s: *Searching, total_ns: u64) RunError!void {
        const o = &s.o;
        const t = &s.totals;
        if (o.json) {
            try s.jsonSummary(total_ns);
        } else if (o.stats and !s.quiet) {
            const printed = s.written();
            const per: f64 = std.time.ns_per_s;
            try s.print("\n{d} matches\n{d} matched lines\n{d} files contained matches\n{d} files searched\n{d} bytes printed\n{d} bytes searched\n{d:.6} seconds spent searching\n{d:.6} seconds total\n", .{
                t.matches,                           t.matched_lines,                         t.files_matched, t.searches, printed, t.bytes_searched,
                @as(f64, @floatFromInt(t.ns)) / per, @as(f64, @floatFromInt(total_ns)) / per,
            });
        }
        try s.flush();
        try s.writer.flush();
    }
};

/// Search `inputs` for lines selected by `matcher` under `options` and write
/// grep's report to `writer`. `inputs` is never empty: with no operands the
/// caller passes standard input (or "." with `implicit_dot` for -r). A path
/// is opened relative to the current directory; an `Input` holding an open
/// file (standard input) is read through its descriptor and named by
/// `options.label`.
pub fn run(env: Env, options: Options, matcher: *Matcher, inputs: []const Input, writer: *Io.Writer, observer: Observer) RunError!Result {
    const started = sys.monotonicNs();
    var s: Searching = .{
        .gpa = env.gpa,
        .o = options,
        .m = matcher,
        .writer = writer,
        .observer = observer,
        .out = .init(env.gpa),
        .quiet = options.quiet,
        .printing = false,
        .need_lines = false,
        .eol = if (options.null_data) 0 else '\n',
    };
    defer s.out.deinit();
    defer env.gpa.free(s.buf);
    defer s.scratch.deinit(env.gpa);
    if (options.output_file) |file| {
        var err: LX.E = .SUCCESS;
        if (sys.fstatFd(file.handle, &err)) |st| {
            s.out_stat = st;
            // Nobody can see what goes to the null device, so the first
            // selected line settles everything, as with -q.
            if (!st.isReg() and !st.isDir()) {
                if (sys.fileStat("/dev/null", true, &err)) |null_st| {
                    if (sys.isSameFile(st, null_st)) s.quiet = true;
                }
            }
        }
    }
    s.printing = !s.quiet and (options.json or (!options.count and !options.count_matches and options.list == .none));
    s.need_lines = options.line_number or options.json or matcher.canHitLimits();
    s.buf = try env.gpa.alloc(u8, 2 * read_size);

    for (inputs) |input| {
        if (s.result.early_exit) break;
        switch (input.source) {
            .path => |p| try s.operand(p, inputs.len > 1),
            .file => |file| {
                var err: LX.E = .SUCCESS;
                const st = sys.fstatFd(file.handle, &err);
                const name = if (options.json) "<stdin>" else options.label;
                if (st) |v| if (v.isDir()) {
                    if (options.directories == .skip) continue;
                    try s.isDirectory(options.label);
                    try s.emptyDirectory(name, inputs.len > 1);
                    continue;
                };
                try s.searchFd(name, file.handle, st, inputs.len > 1, true);
            },
        }
    }
    try s.finish(@intCast(@max(sys.monotonicNs() - started, 0)));
    return s.result;
}

test "matcher on a buffer" {
    var diag: CompileError = .{};
    var m = try Matcher.compile(std.testing.allocator, .{ .syntax = .extended }, "fo+\nba[rz]", .none, &diag);
    defer m.deinit();
    try std.testing.expect(m.isMatch("xxfooyy"));
    try std.testing.expect(m.isMatch("bar"));
    try std.testing.expect(!m.isMatch("bat"));
    const sp = m.find("a fooo b", 0).?;
    try std.testing.expectEqual(@as(usize, 2), sp.start);
    try std.testing.expectEqual(@as(usize, 6), sp.end);
}

test "bad pattern reports a structured error" {
    var diag: CompileError = .{};
    try std.testing.expectError(error.BadPattern, Matcher.compile(std.testing.allocator, .{ .syntax = .extended }, "a(", .none, &diag));
    try std.testing.expectEqual(CompileError.Kind.syntax, diag.kind);
    try std.testing.expect(diag.extended);
}
