// SPDX-License-Identifier: GPL-2.0-or-later
//! sort library — sort, merge, or check lines of text (decision 0004). The
//! option grammar (key specifications, obsolete +POS keys, --files0-from, the
//! validation of -S/--parallel/...) and the GNU diagnostics are in
//! src/commands/sort.zig; this module is the ordering engine and the three
//! run modes.
//! References: GNU coreutils manual "sort invocation" (9.7); POSIX.1-2024 sort.
//!
//! Scope of this implementation (see docs/compatibility/sort.md):
//!   * modes: sort, -m merge, -c/-C check; -o, -u, -s, -z;
//!   * keys: -k F[.C][OPTS][,F[.C][OPTS]], -t, -b, global options inherited by
//!     keys that carry no ordering letters of their own;
//!   * orderings: lexicographic (-d -f -i), -n, -g, -h, -M, -V, -R, -r.
//!   * --debug (C locale), obsolete +POS1 -POS2 keys. -S -T --parallel --batch-size --compress-program
//!     are validated and then ignored: all input is held in memory.
//!
//! Design: every input is read into one byte buffer; the lines are slices of
//! it; a stable merge sort orders the slice array. Keys are located on every
//! comparison, like GNU, rather than precomputed. Bytes are compared as
//! unsigned values (C locale); LC_COLLATE/LC_CTYPE/LC_NUMERIC are not
//! consulted. "Blank" for field splitting is space, tab or newline (GNU's
//! field_sep(), so -z records containing newlines split sensibly).

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const common = @import("common.zig");
const wsink = @import("wsink.zig");
const sys = @import("../sys.zig");
const linereader = @import("../lines.zig");

pub const Env = common.Env;

pub const no_field = std.math.maxInt(usize);

pub const Mode = enum { lex, numeric, general, human, month, version, random };

/// -R: 16 bytes drawn from --random-source (or the system RNG), prepended to
/// every key before hashing. `nul`: GNU hashes the strxfrm form
/// (NUL-terminated) when the collation locale is not C/POSIX.
pub const Rand = struct {
    seed: [16]u8 = @splat(0),
    nul: bool = false,
};

pub const Check = enum { none, diagnose, quiet };

/// Everything a run needs once the command line is parsed. `keys` is the
/// final key list (global options already inherited, a synthetic key added
/// when only global options were given).
pub const Options = struct {
    gkey: Ordering = .{},
    keys: []const Key = &.{},
    tab: ?u8 = null,
    unique: bool = false,
    stable: bool = false,
    merge: bool = false,
    check: Check = .none,
    term: u8 = '\n',
    /// -o: write here instead of the writer given to `run`.
    output: ?[]const u8 = null,
    debug: bool = false,
    /// Seed for -R; see `seedRandom`.
    rand: Rand = .{},
    /// -S: about this many bytes of lines are sorted in memory; more goes to
    /// temporary files. 0 picks a size from the memory of the machine.
    buffer_size: usize = 0,
    /// -T: where temporary files go, used in turn. Empty for $TMPDIR or /tmp.
    temporary_directories: []const []const u8 = &.{},
    /// --batch-size: how many runs are merged at once.
    batch_size: usize = 16,
    /// --compress-program: temporary files are written through it and read
    /// back through it with -d.
    compress_program: ?[]const u8 = null,
    /// --parallel: threads for sorting; 0 for one per processor, up to 8.
    parallel: usize = 0,
};

pub const Event = union(enum) {
    // --debug notes (stderr, C locale); `debugNotes` sends these.
    note_simple_byte_comparison,
    note_obsolescent_key: struct { old: []const u8, new: []const u8 },
    note_zero_width: usize,
    note_leading_blanks: usize,
    note_numeric_multi_field: usize,
    note_decimal_point,
    /// One letter: "option '-x' is ignored", several: "options '-xy' are ignored".
    note_options_ignored: []const u8,
    note_r_last_resort,
    // Failures; `run` returns status 2 (1 for a disorder) after one of these.
    /// The random source could not be opened.
    random_open_failed: struct { path: []const u8, err: anyerror },
    /// The random source is too short.
    random_eof: []const u8,
    random_read_failed: struct { path: []const u8, err: anyerror },
    /// An input could not be opened; `checking` is true for -c/-C.
    open_failed: struct { name: []const u8, err: anyerror, checking: bool },
    read_failed: struct { name: []const u8, err: anyerror },
    /// -c: the first line out of order (or duplicate with -u).
    disorder: struct { name: []const u8, line: usize, text: []const u8, term: u8 },
    output_open_failed: struct { path: []const u8, err: anyerror },
    /// Writing the result failed; `streaming` for the -m path that writes as it reads.
    write_failed: struct { output: ?[]const u8, streaming: bool },
    out_of_memory,
    /// No temporary file could be made in `directory`.
    temporary_failed: struct { directory: []const u8, err: anyerror },
    temporary_write_failed: []const u8,
    /// The compression program did not start or did not succeed.
    compress_failed: struct { program: []const u8, err: anyerror },
};
pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// Process exit status: 0, 1 (unsorted with -c/-C) or 2 (failure).
    status: u8 = 0,
};

const fail_status: u8 = 2;

/// Whether any key (or the global ordering with no keys) is -R.
pub fn usesRandom(cfg: *const Options) bool {
    if (cfg.gkey.mode == .random) return true;
    for (cfg.keys) |k| if (k.ord.mode == .random) return true;
    return false;
}

/// Fill a `Rand` from `source` (a file) or the system random generator. Null
/// after an event when the file cannot supply 16 bytes.
pub fn seedRandom(env: Env, source: ?[]const u8, obs: Observer) ?Rand {
    var r: Rand = .{};
    for ([_][]const u8{ "LC_ALL", "LC_COLLATE", "LANG" }) |v| {
        if (env.getenv(v)) |val| {
            if (val.len == 0) continue;
            r.nul = !(std.mem.eql(u8, val, "C") or std.mem.eql(u8, val, "POSIX"));
            break;
        }
    }
    const path = source orelse {
        env.io.random(&r.seed);
        return r;
    };
    const file = std.Io.Dir.cwd().openFile(env.io, path, .{}) catch |e| {
        obs.emit(.{ .random_open_failed = .{ .path = path, .err = e } });
        return null;
    };
    defer file.close(env.io);
    var got: usize = 0;
    while (got < r.seed.len) {
        const n = file.readStreaming(env.io, &.{r.seed[got..]}) catch |e| {
            if (e == error.EndOfStream) {
                obs.emit(.{ .random_eof = path });
            } else obs.emit(.{ .random_read_failed = .{ .path = path, .err = e } });
            return null;
        };
        if (n == 0) {
            obs.emit(.{ .random_eof = path });
            return null;
        }
        got += n;
    }
    return r;
}

fn openName(io: Io, name: []const u8) !Io.File {
    if (std.mem.eql(u8, name, "-")) return Io.File.stdin();
    return Io.Dir.cwd().openFile(io, name, .{ .allow_directory = false });
}

fn closeName(io: Io, file: Io.File) void {
    if (file.handle != Io.File.stdin().handle) file.close(io);
}

const ReadError = error{ Reported, OutOfMemory };

/// Append the contents of `name` to `buf`, making sure the data ends with a
/// terminator (GNU supplies a missing final newline).
fn readInto(env: Env, obs: Observer, buf: *std.ArrayList(u8), name: []const u8, term: u8) ReadError!void {
    const start = buf.items.len;
    const file = openName(env.io, name) catch |e| {
        obs.emit(.{ .open_failed = .{ .name = name, .err = e, .checking = false } });
        return error.Reported;
    };
    defer closeName(env.io, file);
    while (true) {
        try buf.ensureUnusedCapacity(env.gpa, 64 * 1024);
        const n = common.readChunk(env.io, file, buf.unusedCapacitySlice()) catch |e| {
            obs.emit(.{ .read_failed = .{ .name = name, .err = e } });
            return error.Reported;
        };
        if (n == 0) break;
        buf.items.len += n;
    }
    if (buf.items.len > start and buf.items[buf.items.len - 1] != term) try buf.append(env.gpa, term);
}

/// Sort, merge or check `inputs` ("-" is standard input). The result goes to
/// `out_w` unless `opts.output` names a file. Problems are sent to `obs`; the
/// returned status is the process exit status.
pub fn run(env: Env, opts: Options, inputs: []const []const u8, out_w: *Io.Writer, obs: Observer) Result {
    const gpa = env.gpa;
    const sorter = Sorter.init(&opts);

    // -c and -m can work one line at a time; only sorting needs the whole input.
    if (opts.check != .none) return .{ .status = checkStream(env, obs, &sorter, &opts, inputs[0]) };
    // Every run is an open file, and decompressing one takes more.
    const spare = spareDescriptors();
    const batch = std.math.clamp(opts.batch_size, 2, @max(2, @min(max_batch, spare / @as(usize, if (opts.compress_program == null) 2 else 4))));
    var spill: Spill = .{ .env = env, .obs = obs, .sorter = &sorter, .opts = &opts, .batch = batch, .most_open = @max(batch, spare / 2) };
    defer spill.deinit();

    // Two readers of standard input would split its lines between them, so
    // that case is read whole.
    if (opts.merge and stdinOnce(inputs)) {
        if (opts.output == null and inputs.len <= batch) return .{ .status = mergeStream(env, obs, out_w, &sorter, &opts, inputs) };
        // Into temporary files first: the output may be one of the inputs.
        var first: usize = 0;
        while (first < inputs.len) : (first += batch) {
            spill.addInputs(inputs[first..@min(first + batch, inputs.len)]) catch |e| return spill.failure(e);
        }
        return spill.finish(out_w);
    }

    // Read everything before touching the output file, so `sort -o f f` works.
    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(gpa);
    var ends: std.ArrayList(usize) = .empty; // buf offset where each input ends
    defer ends.deinit(gpa);
    const limit = if (opts.buffer_size > 0) opts.buffer_size else defaultBufferSize();
    var lines_held: usize = 0;
    for (inputs) |name| {
        const file = openName(env.io, name) catch |e| {
            obs.emit(.{ .open_failed = .{ .name = name, .err = e, .checking = false } });
            return .{ .status = fail_status };
        };
        defer closeName(env.io, file);
        var last: u8 = opts.term;
        while (true) {
            buf.ensureUnusedCapacity(gpa, 64 * 1024) catch return oom(obs);
            // Not past the limit by more than a small read.
            const room = buf.unusedCapacitySlice();
            const want = @max(limit -| (buf.items.len + lines_held * line_overhead), 4096);
            const n = common.readChunk(env.io, file, room[0..@min(room.len, want)]) catch |e| {
                obs.emit(.{ .read_failed = .{ .name = name, .err = e } });
                return .{ .status = fail_status };
            };
            if (n == 0) break;
            lines_held += std.mem.count(u8, room[0..n], &.{opts.term});
            last = room[n - 1];
            buf.items.len += n;
            if (!opts.merge and lines_held > 0 and buf.items.len + lines_held * line_overhead >= limit) {
                // Sort the complete lines into a temporary file.
                const cut = std.mem.lastIndexOfScalar(u8, buf.items, opts.term).? + 1;
                spill.addLines(buf.items[0..cut]) catch |e| return spill.failure(e);
                std.mem.copyForwards(u8, buf.items[0 .. buf.items.len - cut], buf.items[cut..]);
                buf.items.len -= cut;
                lines_held = 0;
            }
        }
        // GNU supplies a missing final newline.
        if (last != opts.term) {
            buf.append(gpa, opts.term) catch return oom(obs);
            lines_held += 1;
        }
        ends.append(gpa, buf.items.len) catch return oom(obs);
    }
    if (spill.runs.items.len > 0) {
        if (buf.items.len > 0) spill.addLines(buf.items) catch |e| return spill.failure(e);
        buf.clearAndFree(gpa);
        return spill.finish(out_w);
    }

    var all_lines: std.ArrayList([]const u8) = .empty;
    defer all_lines.deinit(gpa);
    var run_starts: std.ArrayList(usize) = .empty; // index into all_lines where each input starts
    defer run_starts.deinit(gpa);
    {
        var pos: usize = 0;
        for (ends.items) |end| {
            run_starts.append(gpa, all_lines.items.len) catch return oom(obs);
            while (pos < end) {
                const stop = std.mem.indexOfScalarPos(u8, buf.items[0..end], pos, opts.term) orelse end;
                all_lines.append(gpa, buf.items[pos..stop]) catch return oom(obs);
                pos = stop + 1;
            }
        }
        run_starts.append(gpa, all_lines.items.len) catch return oom(obs);
    }

    if (opts.merge) {
        mergeRuns(gpa, &sorter, all_lines.items, run_starts.items) catch return oom(obs);
    } else {
        sortParallel(gpa, &sorter, all_lines.items, opts.parallel) catch return oom(obs);
    }

    // Output.
    var out_file: ?Io.File = null;
    if (opts.output) |path| {
        out_file = Io.Dir.cwd().createFile(env.io, path, .{}) catch |e| {
            obs.emit(.{ .output_open_failed = .{ .path = path, .err = e } });
            return .{ .status = fail_status };
        };
    }
    defer if (out_file) |f| f.close(env.io);
    var out = if (out_file) |f| wsink.Sink.initFile(env.io, f) else wsink.Sink.initWriter(out_w);
    var prev: ?[]const u8 = null;
    for (all_lines.items) |line| {
        if (opts.unique) {
            if (prev) |p| if (sorter.compare(p, line) == 0) continue;
            prev = line;
        }
        emitRecord(&out, &opts, line);
        if (out.failed) break;
    }
    out.flush();
    if (out.failed) {
        obs.emit(.{ .write_failed = .{ .output = opts.output, .streaming = false } });
        return .{ .status = fail_status };
    }
    return .{ .status = 0 };
}

fn oom(obs: Observer) Result {
    obs.emit(.out_of_memory);
    return .{ .status = fail_status };
}

/// Ordering options of one key, or of the whole command line ("global").
pub const Ordering = struct {
    mode: Mode = .lex,
    /// Bit per numeric-style ordering requested (g, h, M, n); more than one
    /// is an error, as in GNU.
    mode_mask: u6 = 0,
    fold: bool = false, // -f
    dict: bool = false, // -d
    nonprint: bool = false, // -i
    reverse: bool = false, // -r
    skip_sblanks: bool = false, // -b on the start position
    skip_eblanks: bool = false, // -b on the end position
    /// The locale's decimal point, and the separator that -n and -h skip in
    /// whole numbers.
    point: u8 = '.',
    separator: ?u8 = null,
    /// The month names of -M, blanks removed and letters upper-cased; null
    /// for JAN to DEC.
    month_names: ?*const [12][]const u8 = null,

    /// GNU default_key_compare() plus "no -r": a key like this inherits the
    /// global options.
    pub fn isPlain(o: Ordering) bool {
        return o.mode == .lex and !o.fold and !o.dict and !o.nonprint and !o.reverse and !o.skip_sblanks and !o.skip_eblanks;
    }
    /// GNU default_key_compare(): nothing but (maybe) -r is set.
    pub fn isPlainExceptReverse(o: Ordering) bool {
        var c = o;
        c.reverse = false;
        return c.isPlain();
    }
    pub fn ignores(o: Ordering) bool {
        return o.dict or o.nonprint;
    }
};

pub const Key = struct {
    sword: usize = 0, // 0-based first field
    schar: usize = 0, // 0-based first character within it
    eword: usize = no_field, // 0-based last field; no_field = end of line
    echar: usize = 0, // 1-based last character; 0 = end of field
    ord: Ordering = .{},
    synthetic: bool = false, // built from the global options (no -k given)
    obsolete: bool = false, // written as +POS1 [-POS2]
    obs_s: usize = 0, // the POS1 field count as written
    obs_e: usize = 0, // the -POS2 field count as written, plus one when it carries a character offset
    obs_has_e: bool = false,
};

// ---------------------------------------------------------------- compare

const Sorter = struct {
    keys: []const Key,
    tab: ?u8,
    unique: bool,
    stable: bool,
    reverse: bool,
    /// No keys at all: plain bytewise comparison (possibly reversed).
    simple: bool,
    rand: Rand,

    fn init(cfg: *const Options) Sorter {
        return .{
            .keys = cfg.keys,
            .rand = cfg.rand,
            .tab = cfg.tab,
            .unique = cfg.unique,
            .stable = cfg.stable,
            .reverse = cfg.gkey.reverse,
            .simple = cfg.keys.len == 0,
        };
    }

    /// <0, 0, >0 following GNU compare(): keys first, then (unless -s or -u)
    /// a last-resort bytewise comparison of the whole lines.
    fn compare(s: *const Sorter, a: []const u8, b: []const u8) i32 {
        if (!s.simple) {
            const d = s.compareKeys(a, b);
            if (d != 0 or s.unique or s.stable) return d;
        }
        const d = sign(orderBytes(a, b));
        return if (s.reverse) -d else d;
    }

    fn compareKeys(s: *const Sorter, a: []const u8, b: []const u8) i32 {
        for (s.keys) |k| {
            const fa = field(a, k, s.tab);
            const fb = field(b, k, s.tab);
            var d = compareField(&s.rand, k.ord, fa, fb);
            if (k.ord.reverse) d = -d;
            if (d != 0) return d;
        }
        return 0;
    }
};

// ------------------------------------------------------------ fast sorting
//
// Sorting compares O(n log n) pairs, so the work that does not depend on the
// partner line is done once per line: where each key lies, its parsed value
// for -n, and a 64-bit "prefix" of the first key. The sort permutes 16-byte
// Items (prefix + line index) so the merge passes stream through memory; the
// per-line data is only touched when two prefixes tie. Results must equal
// Sorter.compare; test/test_sort.sh checks that against GNU.
//
// Prefix of the first key:
//   * plain lexicographic key (or no keys): its first eight bytes, big-endian,
//     zero padded. Different prefixes decide the order; equal ones do not.
//   * -n key: the value as an IEEE double mapped to an order-preserving
//     integer, but only when the number has at most 15 significant digits.
//     Such a double is the correctly rounded value of the decimal, so
//     different decimals give different, correctly ordered doubles and equal
//     doubles mean equal numbers. Longer numbers are `inexact` and always take
//     the full comparison.

const Item = struct {
    prefix: u64,
    /// The line itself, so a prefix tie costs one memory access, not two.
    ptr: [*]const u8,
    len: u32,
    idx: u32,
    exact: bool,

    fn line(it: Item) []const u8 {
        return it.ptr[0..it.len];
    }
};

const PrefixKind = enum { none, lex, numeric, general };

/// Per-line data of the lines being sorted, indexed by Item.idx.
const Columns = struct {
    nk: usize,
    /// lines.len * nk key slices.
    fields: []const []const u8,
    /// lines.len * nk parsed numbers; valid for -n keys only.
    nums: []const Num,
    /// lines.len * nk parsed floats; valid for -g keys only.
    gens: []const General,
};

fn prefixOf(t: []const u8) u64 {
    const n: usize = @min(@as(usize, 8), t.len); // usize: the shift below must not overflow a narrow type
    if (n == 0) return 0;
    var v: u64 = 0;
    for (t[0..n]) |c| v = (v << 8) | c;
    return v << @intCast(8 * (8 - n));
}

const max_exact_digits = 15;

/// Order-preserving integer for a parsed number; `exact` is false when it has
/// too many digits for the double to be trusted (see above).
fn numericPrefix(n: Num) struct { bits: u64, exact: bool } {
    const digits = n.digits + n.frac.len;
    if (digits > max_exact_digits) return .{ .bits = 0, .exact = false };
    var m: u64 = 0;
    for (n.int) |c| if (std.ascii.isDigit(c)) {
        m = m * 10 + (c - '0');
    };
    for (n.frac) |c| m = m * 10 + (c - '0');
    var scale: f64 = 1;
    for (n.frac) |_| scale *= 10; // powers of ten up to 1e15 are exact doubles
    var v: f64 = @as(f64, @floatFromInt(m)) / scale;
    if (n.neg) v = -v;
    const raw: u64 = @bitCast(v);
    return .{ .bits = if (raw >> 63 != 0) ~raw else raw | (@as(u64, 1) << 63), .exact = true };
}

fn prefixKind(s: *const Sorter) PrefixKind {
    if (s.simple) return .lex;
    const o = s.keys[0].ord;
    if (o.mode == .numeric) return .numeric;
    if (o.mode == .general) return .general;
    if (o.mode == .lex and !o.fold and !o.ignores()) return .lex;
    return .none;
}

fn compareItems(s: *const Sorter, kind: PrefixKind, c: *const Columns, a: Item, b: Item) i32 {
    if (s.simple) {
        var d: i32 = undefined;
        if (a.prefix != b.prefix) {
            d = if (a.prefix < b.prefix) -1 else 1;
        } else {
            d = sign(orderBytes(a.line(), b.line()));
        }
        return if (s.reverse) -d else d;
    }
    var first: usize = 0;
    if (kind != .none and a.exact and b.exact) {
        if (a.prefix != b.prefix) {
            const d: i32 = if (a.prefix < b.prefix) -1 else 1;
            return if (s.keys[0].ord.reverse) -d else d;
        }
        if (kind == .numeric) first = 1; // equal numbers: key 0 is settled
    }
    const nk = c.nk;
    for (s.keys[first..], first..) |k, i| {
        var d = switch (k.ord.mode) {
            .numeric => compareNum(c.nums[a.idx * nk + i], c.nums[b.idx * nk + i]),
            .general => compareGen(c.gens[a.idx * nk + i], c.gens[b.idx * nk + i]),
            else => compareField(&s.rand, k.ord, c.fields[a.idx * nk + i], c.fields[b.idx * nk + i]),
        };
        if (k.ord.reverse) d = -d;
        if (d != 0) return d;
    }
    if (s.unique or s.stable) return 0;
    const d = sign(orderBytes(a.line(), b.line()));
    return if (s.reverse) -d else d;
}

/// Stable merge sort of `lines` (reordered in place). Uses two Item buffers
/// plus the per-line tables; runs of `run` items are insertion sorted, then
/// merged pairwise, alternating between the buffers.
fn sortLines(gpa: std.mem.Allocator, s: *const Sorter, lines: [][]const u8) !void {
    const n = lines.len;
    if (n < 2) return;
    if (n > std.math.maxInt(u32)) return error.OutOfMemory;
    const nk = s.keys.len;

    var any_numeric = false;
    var any_general = false;
    for (s.keys) |k| {
        any_numeric = any_numeric or k.ord.mode == .numeric;
        any_general = any_general or k.ord.mode == .general;
    }
    const fields = try gpa.alloc([]const u8, n * nk);
    defer gpa.free(fields);
    const nums = try gpa.alloc(Num, if (any_numeric) n * nk else 0);
    defer gpa.free(nums);
    const gens = try gpa.alloc(General, if (any_general) n * nk else 0);
    defer gpa.free(gens);

    // -f, -d and -i keys are compared as plain bytes after one transformation
    // per line (folded to upper case, ignorable characters removed), instead
    // of byte by byte with those rules on every comparison. The sort below
    // uses `eff`, whose transformed keys no longer carry those options.
    const eff_keys = try gpa.dupe(Key, s.keys);
    defer gpa.free(eff_keys);
    // A transformed key is never longer than the original, so the sum of the
    // original key lengths bounds the space needed.
    var xtotal: usize = 0;
    for (s.keys) |k| {
        if (k.ord.mode == .lex and (k.ord.fold or k.ord.ignores())) {
            for (lines) |line| xtotal += field(line, k, s.tab).len;
        }
    }
    const xbuf = try gpa.alloc(u8, xtotal);
    defer gpa.free(xbuf);
    var xpos: usize = 0;
    const a = try gpa.alloc(Item, n);
    defer gpa.free(a);
    const b = try gpa.alloc(Item, n);
    defer gpa.free(b);

    for (eff_keys) |*k| {
        if (k.ord.mode == .lex and (k.ord.fold or k.ord.ignores())) {
            // Mark which keys were transformed by clearing their options on the
            // working copy; the per-line pass below tests the original `s.keys`.
            k.ord.fold = false;
            k.ord.dict = false;
            k.ord.nonprint = false;
        }
    }
    var eff = s.*;
    eff.keys = eff_keys;
    const kind = prefixKind(&eff);
    for (lines, 0..) |line, i| {
        if (line.len > std.math.maxInt(u32)) return error.OutOfMemory;
        var item: Item = .{ .prefix = 0, .ptr = line.ptr, .len = @intCast(line.len), .idx = @intCast(i), .exact = true };
        for (s.keys, 0..) |k, j| {
            var f = field(line, k, s.tab);
            switch (k.ord.mode) {
                .numeric => nums[i * nk + j] = parseNum(f, k.ord),
                .general => gens[i * nk + j] = parseGeneral(f, k.ord.point),
                .lex => if (k.ord.fold or k.ord.ignores()) {
                    const start = xpos;
                    for (f) |ch| {
                        if (k.ord.ignores() and ignored(k.ord, ch)) continue;
                        xbuf[xpos] = if (k.ord.fold) std.ascii.toUpper(ch) else ch;
                        xpos += 1;
                    }
                    f = xbuf[start..xpos];
                },
                else => {},
            }
            fields[i * nk + j] = f;
        }
        switch (kind) {
            .none => {},
            .lex => item.prefix = prefixOf(if (s.simple) line else fields[i * nk]),
            .numeric => {
                const p = numericPrefix(nums[i * nk]);
                item.prefix = p.bits;
                item.exact = p.exact;
            },
            .general => item.prefix = generalPrefix(gens[i * nk]),
        }
        a[i] = item;
    }
    const cols: Columns = .{ .nk = nk, .fields = fields, .nums = nums, .gens = gens };

    const run_len = 12;
    var lo: usize = 0;
    while (lo < n) : (lo += run_len) {
        const hi = @min(lo + run_len, n);
        var i = lo + 1;
        while (i < hi) : (i += 1) {
            const x = a[i];
            var j = i;
            while (j > lo and compareItems(&eff, kind, &cols, x, a[j - 1]) < 0) : (j -= 1) a[j] = a[j - 1];
            a[j] = x;
        }
    }

    var src = a;
    var dst = b;
    var width: usize = run_len;
    while (width < n) : (width *= 2) {
        var start: usize = 0;
        while (start < n) : (start += 2 * width) {
            const mid = @min(start + width, n);
            const end = @min(start + 2 * width, n);
            var i = start;
            var j = mid;
            var o = start;
            while (i < mid and j < end) : (o += 1) {
                // Take from the right run only when strictly smaller: stable.
                if (compareItems(&eff, kind, &cols, src[j], src[i]) < 0) {
                    dst[o] = src[j];
                    j += 1;
                } else {
                    dst[o] = src[i];
                    i += 1;
                }
            }
            while (i < mid) : (o += 1) {
                dst[o] = src[i];
                i += 1;
            }
            while (j < end) : (o += 1) {
                dst[o] = src[j];
                j += 1;
            }
        }
        const t = src;
        src = dst;
        dst = t;
    }
    // Items carry their own line, so the caller's slice can be overwritten.
    for (src, 0..) |it, i| lines[i] = it.line();
}

/// Bytewise order like memcmp, eight bytes at a time (std.mem.order is a
/// byte loop).
fn orderBytes(a: []const u8, b: []const u8) std.math.Order {
    const n = @min(a.len, b.len);
    var i: usize = 0;
    while (i + 8 <= n) : (i += 8) {
        const x = std.mem.readInt(u64, a[i..][0..8], .big);
        const y = std.mem.readInt(u64, b[i..][0..8], .big);
        if (x != y) return if (x < y) .lt else .gt;
    }
    while (i < n) : (i += 1) {
        if (a[i] != b[i]) return if (a[i] < b[i]) .lt else .gt;
    }
    return std.math.order(a.len, b.len);
}

fn sign(o: std.math.Order) i32 {
    return switch (o) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    };
}

fn isBlank(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n';
}

/// GNU begfield(): offset where key `k` starts in `line`.
fn begField(line: []const u8, k: Key, tab: ?u8) usize {
    var p: usize = 0;
    var n = k.sword;
    if (tab) |t| {
        while (p < line.len and n > 0) : (n -= 1) {
            while (p < line.len and line[p] != t) p += 1;
            if (p < line.len) p += 1;
        }
    } else {
        while (p < line.len and n > 0) : (n -= 1) {
            while (p < line.len and isBlank(line[p])) p += 1;
            while (p < line.len and !isBlank(line[p])) p += 1;
        }
    }
    if (k.ord.skip_sblanks) while (p < line.len and isBlank(line[p])) {
        p += 1;
    };
    return if (k.schar < line.len - p) p + k.schar else line.len;
}

/// GNU limfield(): offset just past the end of key `k`.
fn limField(line: []const u8, k: Key, tab: ?u8) usize {
    if (k.eword == no_field) return line.len;
    var p: usize = 0;
    var eword = k.eword;
    const echar = k.echar;
    if (echar == 0) eword +%= 1; // skip all of the end field
    if (tab) |t| {
        while (p < line.len and eword > 0) {
            eword -= 1;
            while (p < line.len and line[p] != t) p += 1;
            if (p < line.len and (eword != 0 or echar != 0)) p += 1;
        }
    } else {
        while (p < line.len and eword > 0) {
            eword -= 1;
            while (p < line.len and isBlank(line[p])) p += 1;
            while (p < line.len and !isBlank(line[p])) p += 1;
        }
    }
    if (echar != 0) {
        if (k.ord.skip_eblanks) while (p < line.len and isBlank(line[p])) {
            p += 1;
        };
        p = if (echar < line.len - p) p + echar else line.len;
    }
    return p;
}

fn field(line: []const u8, k: Key, tab: ?u8) []const u8 {
    const beg = begField(line, k, tab);
    const lim = @max(beg, limField(line, k, tab)); // an end before the start is an empty key
    return line[beg..lim];
}

fn compareField(rand: *const Rand, o: Ordering, a: []const u8, b: []const u8) i32 {
    return switch (o.mode) {
        .lex => compareLex(o, a, b),
        .numeric => compareNumeric(a, b, o),
        .general => compareGeneral(a, b, o.point),
        .human => compareHuman(a, b, o),
        .month => monthOf(a, o.month_names) - monthOf(b, o.month_names),
        .random => compareRandom(rand, o, a, b),
        .version => if (o.fold or o.ignores()) filteredVercmp(o, a, b) else filevercmp(a, b),
    };
}

// -V: gnulib filenvercmp (version comparison that understands file suffixes).
fn vOrder(s: []const u8, pos: usize) i32 {
    if (pos >= s.len) return 0;
    const c = s[pos];
    if (std.ascii.isDigit(c)) return 0;
    if (std.ascii.isAlphabetic(c)) return c;
    if (c == '~') return -1;
    return @as(i32, c) + 256;
}

fn verrevcmp(s1: []const u8, s2: []const u8) i32 {
    var p1: usize = 0;
    var p2: usize = 0;
    while (p1 < s1.len or p2 < s2.len) {
        var first_diff: i32 = 0;
        while ((p1 < s1.len and !std.ascii.isDigit(s1[p1])) or (p2 < s2.len and !std.ascii.isDigit(s2[p2]))) {
            const c1 = vOrder(s1, p1);
            const c2 = vOrder(s2, p2);
            if (c1 != c2) return c1 - c2;
            p1 += 1;
            p2 += 1;
        }
        while (p1 < s1.len and s1[p1] == '0') p1 += 1;
        while (p2 < s2.len and s2[p2] == '0') p2 += 1;
        while (p1 < s1.len and p2 < s2.len and std.ascii.isDigit(s1[p1]) and std.ascii.isDigit(s2[p2])) {
            if (first_diff == 0) first_diff = @as(i32, s1[p1]) - @as(i32, s2[p2]);
            p1 += 1;
            p2 += 1;
        }
        if (p1 < s1.len and std.ascii.isDigit(s1[p1])) return 1;
        if (p2 < s2.len and std.ascii.isDigit(s2[p2])) return -1;
        if (first_diff != 0) return first_diff;
    }
    return 0;
}

fn filePrefixLen(s: []const u8) usize {
    if (s.len == 0) return 0;
    var prefix: usize = 0;
    var i: usize = 0;
    while (true) {
        if (i == s.len) return prefix;
        i += 1;
        prefix = i;
        while (i + 1 < s.len and s[i] == '.' and (std.ascii.isAlphabetic(s[i + 1]) or s[i + 1] == '~')) {
            i += 2;
            while (i < s.len and (std.ascii.isAlphanumeric(s[i]) or s[i] == '~')) i += 1;
        }
    }
}

/// -V with -f/-d/-i: GNU compares copies with ignored characters dropped and
/// letters upper-cased.
fn randomDigest(rand: *const Rand, text: []const u8, out: *[16]u8) void {
    var h = std.crypto.hash.Md5.init(.{});
    h.update(&rand.seed);
    h.update(text);
    if (rand.nul) h.update(&.{0});
    h.final(out);
}

fn compareRandom(rand: *const Rand, o: Ordering, a0: []const u8, b0: []const u8) i32 {
    var a = a0;
    var b = b0;
    if (o.fold or o.ignores()) {
        const gpa = std.heap.page_allocator;
        const ba = gpa.alloc(u8, a.len) catch return 0;
        defer gpa.free(ba);
        const bb = gpa.alloc(u8, b.len) catch return 0;
        defer gpa.free(bb);
        a = filterKey(o, a, ba);
        b = filterKey(o, b, bb);
        var da: [16]u8 = undefined;
        var db: [16]u8 = undefined;
        randomDigest(rand, a, &da);
        randomDigest(rand, b, &db);
        return sign(orderBytes(&da, &db));
    }
    var da: [16]u8 = undefined;
    var db: [16]u8 = undefined;
    randomDigest(rand, a, &da);
    randomDigest(rand, b, &db);
    return sign(orderBytes(&da, &db));
}

fn filteredVercmp(o: Ordering, a: []const u8, b: []const u8) i32 {
    const gpa = std.heap.page_allocator;
    const ca = gpa.alloc(u8, a.len) catch return filevercmp(a, b);
    defer gpa.free(ca);
    const cb = gpa.alloc(u8, b.len) catch return filevercmp(a, b);
    defer gpa.free(cb);
    const fa = filterKey(o, a, ca);
    const fb = filterKey(o, b, cb);
    return filevercmp(fa, fb);
}

fn filterKey(o: Ordering, src: []const u8, dst: []u8) []u8 {
    var n: usize = 0;
    for (src) |c| {
        if (o.ignores() and ignored(o, c)) continue;
        dst[n] = if (o.fold) std.ascii.toUpper(c) else c;
        n += 1;
    }
    return dst[0..n];
}

fn filevercmp(a: []const u8, b: []const u8) i32 {
    if (a.len == 0) return if (b.len == 0) 0 else -1;
    if (b.len == 0) return 1;
    if (a[0] == '.') {
        if (b[0] != '.') return -1;
        const adot = a.len == 1;
        const bdot = b.len == 1;
        if (adot) return if (bdot) 0 else -1;
        if (bdot) return 1;
        const add = a.len == 2 and a[1] == '.';
        const bdd = b.len == 2 and b[1] == '.';
        if (add) return if (bdd) 0 else -1;
        if (bdd) return 1;
    } else if (b[0] == '.') return 1;
    const ap = filePrefixLen(a);
    const bp = filePrefixLen(b);
    const one_pass = ap == a.len and bp == b.len;
    const r = verrevcmp(a[0..ap], b[0..bp]);
    return if (r != 0 or one_pass) r else verrevcmp(a, b);
}

fn ignored(o: Ordering, c: u8) bool {
    if (o.dict) return !(std.ascii.isAlphanumeric(c) or isBlank(c));
    return !(c >= 0x20 and c < 0x7f); // -i: keep printable characters only
}

fn compareLex(o: Ordering, a: []const u8, b: []const u8) i32 {
    if (!o.fold and !o.ignores()) return sign(orderBytes(a, b));
    var i: usize = 0;
    var j: usize = 0;
    while (true) {
        if (o.ignores()) {
            while (i < a.len and ignored(o, a[i])) i += 1;
            while (j < b.len and ignored(o, b[j])) j += 1;
        }
        if (!(i < a.len and j < b.len)) break;
        const ca = if (o.fold) std.ascii.toUpper(a[i]) else a[i];
        const cb = if (o.fold) std.ascii.toUpper(b[j]) else b[j];
        if (ca != cb) return if (ca < cb) -1 else 1;
        i += 1;
        j += 1;
    }
    return @as(i32, @intFromBool(i < a.len)) - @as(i32, @intFromBool(j < b.len));
}

// -n: exact decimal comparison without a floating-point conversion.

const Num = struct {
    neg: bool,
    int: []const u8, // integer digits without leading zeros, separators among them
    digits: usize = 0, // how many digits `int` holds
    frac: []const u8, // fraction digits without trailing zeros

    fn isZero(n: Num) bool {
        return n.digits == 0 and n.frac.len == 0;
    }
};

/// Leading blanks, optional '-', digits, optional decimal point and digits.
/// "-0" and "0" are the same number; no match is zero.
fn parseNum(s: []const u8, o: Ordering) Num {
    var i: usize = 0;
    while (i < s.len and isBlank(s[i])) i += 1;
    var neg = false;
    if (i < s.len and s[i] == '-') {
        neg = true;
        i += 1;
    }
    var st = i;
    var digits: usize = 0;
    while (i < s.len and (std.ascii.isDigit(s[i]) or (o.separator != null and s[i] == o.separator.?))) : (i += 1) {
        digits += @intFromBool(std.ascii.isDigit(s[i]));
    }
    var int = s[st..i];
    while (int.len > 0 and (int[0] == '0' or !std.ascii.isDigit(int[0]))) {
        digits -= @intFromBool(int[0] == '0');
        int = int[1..];
    }
    var frac: []const u8 = &.{};
    if (i < s.len and s[i] == o.point) {
        i += 1;
        st = i;
        while (i < s.len and std.ascii.isDigit(s[i])) i += 1;
        frac = s[st..i];
        while (frac.len > 0 and frac[frac.len - 1] == '0') frac = frac[0 .. frac.len - 1];
    }
    var n: Num = .{ .neg = neg, .int = int, .digits = digits, .frac = frac };
    if (n.isZero()) n.neg = false;
    return n;
}

/// Order two runs of the same number of digits, passing over separators.
fn orderDigits(a: []const u8, b: []const u8) i32 {
    var i: usize = 0;
    var j: usize = 0;
    while (true) {
        while (i < a.len and !std.ascii.isDigit(a[i])) i += 1;
        while (j < b.len and !std.ascii.isDigit(b[j])) j += 1;
        if (i >= a.len or j >= b.len) return 0;
        if (a[i] != b[j]) return if (a[i] < b[j]) -1 else 1;
        i += 1;
        j += 1;
    }
}

fn compareNum(x: Num, y: Num) i32 {
    if (x.neg != y.neg) return if (x.neg) -1 else 1;
    var d: i32 = 0;
    if (x.digits != y.digits) {
        d = if (x.digits < y.digits) -1 else 1;
    } else {
        d = orderDigits(x.int, y.int);
        if (d == 0) d = sign(orderBytes(x.frac, y.frac)); // a longer fraction has a nonzero tail
    }
    return if (x.neg) -d else d;
}

fn compareNumeric(a: []const u8, b: []const u8, o: Ordering) i32 {
    return compareNum(parseNum(a, o), parseNum(b, o));
}

// -h: sign, then SI suffix order, then numeric value.

fn at(s: []const u8, i: usize) u8 {
    return if (i < s.len) s[i] else 0;
}

fn unitOrder(c: u8) i32 {
    return switch (c) {
        'k', 'K' => 1,
        'M' => 2,
        'G' => 3,
        'T' => 4,
        'P' => 5,
        'E' => 6,
        'Z' => 7,
        'Y' => 8,
        'R' => 9,
        'Q' => 10,
        else => 0,
    };
}

/// SI suffix order of the number at the start of `s` (which has no leading
/// blanks): the order of the character after the digits, negated for a
/// negative number, and 0 when the number is zero or the unit is unknown.
/// Checked against GNU 9.7 `sort -h`, where "0K" and "x" both count as 0.
fn findUnitOrder(s: []const u8, o: Ordering) i32 {
    const minus = at(s, 0) == '-';
    var p: usize = @intFromBool(minus);
    var nonzero = false;
    while (std.ascii.isDigit(at(s, p)) or (o.separator != null and at(s, p) == o.separator.?)) : (p += 1) {
        nonzero = nonzero or (std.ascii.isDigit(s[p]) and s[p] != '0');
    }
    if (at(s, p) == o.point) {
        p += 1;
        while (std.ascii.isDigit(at(s, p))) : (p += 1) nonzero = nonzero or s[p] != '0';
    }
    if (!nonzero) return 0;
    const order = unitOrder(at(s, p));
    return if (minus) -order else order;
}

fn compareHuman(a: []const u8, b: []const u8, o: Ordering) i32 {
    var i: usize = 0;
    while (i < a.len and isBlank(a[i])) i += 1;
    var j: usize = 0;
    while (j < b.len and isBlank(b[j])) j += 1;
    const ua = findUnitOrder(a[i..], o);
    const ub = findUnitOrder(b[j..], o);
    if (ua != ub) return if (ua < ub) -1 else 1;
    return compareNum(parseNum(a[i..], o), parseNum(b[j..], o));
}

// -g: compare as floating point (double here; GNU uses long double).

const General = struct { parsed: bool, value: f64 };

fn isSpaceC(c: u8) bool {
    return c == ' ' or (c >= '\t' and c <= '\r');
}

/// strtold-like: the longest valid prefix after optional whitespace.
fn parseGeneral(s: []const u8, point: u8) General {
    var i: usize = 0;
    while (i < s.len and isSpaceC(s[i])) i += 1;
    const start = i;
    var neg = false;
    if (i < s.len and (s[i] == '+' or s[i] == '-')) {
        neg = s[i] == '-';
        i += 1;
    }
    const rest = s[i..];
    if (startsWithNoCase(rest, "infinity")) return .{ .parsed = true, .value = if (neg) -std.math.inf(f64) else std.math.inf(f64) };
    if (startsWithNoCase(rest, "inf")) return .{ .parsed = true, .value = if (neg) -std.math.inf(f64) else std.math.inf(f64) };
    if (startsWithNoCase(rest, "nan")) return .{ .parsed = true, .value = std.math.nan(f64) };
    if (rest.len >= 3 and rest[0] == '0' and (rest[1] == 'x' or rest[1] == 'X') and (std.ascii.isHex(rest[2]) or (rest[2] == '.' and rest.len > 3 and std.ascii.isHex(rest[3])))) {
        var v: f64 = 0;
        var k: usize = 2;
        while (k < rest.len and std.ascii.isHex(rest[k])) : (k += 1) v = v * 16 + @as(f64, @floatFromInt(std.fmt.charToDigit(rest[k], 16) catch 0));
        var scale: f64 = 1;
        if (k < rest.len and rest[k] == '.') {
            k += 1;
            while (k < rest.len and std.ascii.isHex(rest[k])) : (k += 1) {
                scale /= 16;
                v += scale * @as(f64, @floatFromInt(std.fmt.charToDigit(rest[k], 16) catch 0));
            }
        }
        if (k < rest.len and (rest[k] == 'p' or rest[k] == 'P')) {
            var m = k + 1;
            var eneg = false;
            if (m < rest.len and (rest[m] == '+' or rest[m] == '-')) {
                eneg = rest[m] == '-';
                m += 1;
            }
            if (m < rest.len and std.ascii.isDigit(rest[m])) {
                var e: i32 = 0;
                while (m < rest.len and std.ascii.isDigit(rest[m])) : (m += 1) e = @min(e *| 10 +| @as(i32, rest[m] - '0'), 100000);
                // Zero stays zero at any exponent (Zig's ldexp gives infinity
                // for a zero and a large one; multiplying by 2^e gave NaN).
                if (v != 0) v = std.math.ldexp(v, if (eneg) -e else e);
            }
        }
        return .{ .parsed = true, .value = if (neg) -v else v };
    }
    // Decimal: digits [. digits] [e [sign] digits], at least one digit.
    var k: usize = 0;
    var digits: usize = 0;
    while (k < rest.len and std.ascii.isDigit(rest[k])) : (k += 1) digits += 1;
    var point_at: ?usize = null;
    if (k < rest.len and rest[k] == point) {
        point_at = k;
        k += 1;
        while (k < rest.len and std.ascii.isDigit(rest[k])) : (k += 1) digits += 1;
    }
    if (digits == 0) return .{ .parsed = false, .value = 0 };
    if (k < rest.len and (rest[k] == 'e' or rest[k] == 'E')) {
        var m = k + 1;
        if (m < rest.len and (rest[m] == '+' or rest[m] == '-')) m += 1;
        if (m < rest.len and std.ascii.isDigit(rest[m])) {
            while (m < rest.len and std.ascii.isDigit(rest[m])) m += 1;
            k = m;
        }
    }
    _ = start;
    var number = rest[0..k];
    var copy: [512]u8 = undefined;
    if (point != '.' and point_at != null and k <= copy.len) {
        @memcpy(copy[0..k], number);
        copy[point_at.?] = '.';
        number = copy[0..k];
    }
    const v = std.fmt.parseFloat(f64, number) catch 0;
    return .{ .parsed = true, .value = if (neg) -v else v };
}

fn startsWithNoCase(s: []const u8, prefix: []const u8) bool {
    return s.len >= prefix.len and std.ascii.eqlIgnoreCase(s[0..prefix.len], prefix);
}

fn compareGeneral(a: []const u8, b: []const u8, point: u8) i32 {
    return compareGen(parseGeneral(a, point), parseGeneral(b, point));
}

/// Order-preserving integer for -g keys: numbers by value (-0 equals +0),
/// everything else (conversion failures and NaNs) 0, which is below every
/// number. Ties are settled by compareGen.
fn generalPrefix(g: General) u64 {
    if (!g.parsed or std.math.isNan(g.value)) return 0;
    const raw: u64 = @bitCast(g.value + 0.0); // + 0.0 turns -0 into +0
    return if (raw >> 63 != 0) ~raw else raw | (@as(u64, 1) << 63);
}

fn compareGen(x: General, y: General) i32 {
    // Conversion failures first, then NaNs, then numbers (-0 == +0).
    if (!x.parsed) return if (y.parsed) -1 else 0;
    if (!y.parsed) return 1;
    const xn = std.math.isNan(x.value);
    const yn = std.math.isNan(y.value);
    if (xn or yn) return if (xn and yn) 0 else if (xn) -1 else 1;
    return if (x.value < y.value) -1 else if (x.value > y.value) 1 else 0;
}

// -M: blanks, then a three-letter month abbreviation (case-insensitive).

const months = [_][]const u8{ "APR", "AUG", "DEC", "FEB", "JAN", "JUL", "JUN", "MAR", "MAY", "NOV", "OCT", "SEP" };
const month_numbers = [_]i32{ 4, 8, 12, 2, 1, 7, 6, 3, 5, 11, 10, 9 };

fn monthOf(s: []const u8, names: ?*const [12][]const u8) i32 {
    var i: usize = 0;
    while (i < s.len and isBlank(s[i])) i += 1;
    if (names) |all| {
        for (all, 1..) |name, number| {
            if (name.len > 0 and name.len <= s.len - i and std.ascii.eqlIgnoreCase(s[i..][0..name.len], name)) return @intCast(number);
        }
        return 0;
    }
    if (s.len - i < 3) return 0;
    var up: [3]u8 = undefined;
    for (s[i..][0..3], 0..) |c, n| up[n] = std.ascii.toUpper(c);
    for (months, 0..) |m, n| if (std.mem.eql(u8, m, &up)) return month_numbers[n];
    return 0;
}


// ------------------------------------------------------------------- --debug

fn keyNumeric(o: Ordering) bool {
    return o.mode == .numeric or o.mode == .general or o.mode == .human;
}

/// GNU key_warnings() and the --debug start-up notes (all on stderr, C locale).
pub fn debugNotes(cfg: *const Options, obs: Observer) void {
    obs.emit(.note_simple_byte_comparison);
    const synth = cfg.keys.len > 0 and cfg.keys[0].synthetic;
    for (cfg.keys, 1..) |k, num| {
        if (k.obsolete) {
            var po: [64]u8 = undefined;
            var pn: [64]u8 = undefined;
            const o1 = std.fmt.bufPrint(&po, "+{d}", .{k.obs_s}) catch "";
            const n1 = std.fmt.bufPrint(&pn, "-k {d}", .{k.obs_s +| 1}) catch "";
            var ob: [96]u8 = undefined;
            var nb: [96]u8 = undefined;
            var ol: []const u8 = o1;
            var nl: []const u8 = n1;
            if (k.obs_has_e) {
                ol = std.fmt.bufPrint(&ob, "{s} -{d}", .{ o1, k.obs_e }) catch o1;
                nl = std.fmt.bufPrint(&nb, "{s},{d}", .{ n1, k.obs_e }) catch n1;
            }
            obs.emit(.{ .note_obsolescent_key = .{ .old = ol, .new = nl } });
        }
        if (k.synthetic) continue;
        const zero_width = k.eword != no_field and k.eword < k.sword;
        if (zero_width) obs.emit(.{ .note_zero_width = num });
        const o = k.ord;
        const implicit_skip = keyNumeric(o) or o.mode == .month;
        const line_offset = k.eword == 0 and k.echar != 0;
        if (!zero_width and cfg.tab == null and !line_offset and
            ((!o.skip_sblanks and !implicit_skip) or (!o.skip_sblanks and k.schar != 0) or (!o.skip_eblanks and k.echar != 0)))
            obs.emit(.{ .note_leading_blanks = num });
        if (keyNumeric(o) and (k.eword == no_field or k.eword > k.sword))
            obs.emit(.{ .note_numeric_multi_field = num });
    }
    var numeric = keyNumeric(cfg.gkey) and cfg.keys.len == 0;
    for (cfg.keys) |k| numeric = numeric or keyNumeric(k.ord);
    if (numeric) obs.emit(.note_decimal_point);
    // Global ordering options that no key picked up.
    if (!synth and cfg.keys.len > 0) {
        const g = cfg.gkey;
        var used: Ordering = .{};
        var any_rev = false;
        for (cfg.keys) |k| {
            const o = k.ord;
            used.skip_sblanks = used.skip_sblanks or o.skip_sblanks or o.skip_eblanks;
            used.dict = used.dict or o.dict;
            used.fold = used.fold or o.fold;
            used.nonprint = used.nonprint or o.nonprint;
            used.mode_mask |= o.mode_mask;
            any_rev = any_rev or o.reverse;
        }
        var letters: [12]u8 = undefined;
        var n: usize = 0;
        const rev_unused = g.reverse and !any_rev;
        const stable_like = cfg.stable or cfg.unique;
        const checks = [_]struct { c: u8, set: bool }{
            .{ .c = 'b', .set = (g.skip_sblanks or g.skip_eblanks) and !used.skip_sblanks },
            .{ .c = 'd', .set = g.dict and !used.dict },
            .{ .c = 'f', .set = g.fold and !used.fold },
            .{ .c = 'g', .set = g.mode_mask & 1 != 0 and used.mode_mask & 1 == 0 },
            .{ .c = 'h', .set = g.mode_mask & 2 != 0 and used.mode_mask & 2 == 0 },
            .{ .c = 'i', .set = g.nonprint and !g.dict and !used.nonprint },
            .{ .c = 'M', .set = g.mode_mask & 4 != 0 and used.mode_mask & 4 == 0 },
            .{ .c = 'n', .set = g.mode_mask & 8 != 0 and used.mode_mask & 8 == 0 },
            .{ .c = 'R', .set = g.mode_mask & 32 != 0 and used.mode_mask & 32 == 0 },
            .{ .c = 'r', .set = rev_unused and stable_like },
            .{ .c = 'V', .set = g.mode_mask & 16 != 0 and used.mode_mask & 16 == 0 },
        };
        for (checks) |c| if (c.set) {
            letters[n] = c.c;
            n += 1;
        };
        if (n == 1) {
            obs.emit(.{ .note_options_ignored = letters[0..n] });
        } else if (n > 1) obs.emit(.{ .note_options_ignored = letters[0..n] });
        if (rev_unused and !stable_like) obs.emit(.note_r_last_resort);
    }
}

/// Columns a byte range takes in the C locale: tabs are shown as '>', other
/// control bytes take no room.
fn debugWidth(text: []const u8) usize {
    var w: usize = 0;
    for (text) |c| {
        if (c == '\t' or !(c < 0x20 or c == 0x7f)) w += 1;
    }
    return w;
}

/// Length of the longest prefix of `s` that strtold() would accept as a number.
fn strtoldLen(s: []const u8) usize {
    var i: usize = 0;
    while (i < s.len and (s[i] == ' ' or (s[i] >= 9 and s[i] <= 13))) i += 1;
    const start = i;
    if (i < s.len and (s[i] == '+' or s[i] == '-')) i += 1;
    const rest = s[i..];
    if (std.ascii.startsWithIgnoreCase(rest, "infinity")) return i + 8;
    if (std.ascii.startsWithIgnoreCase(rest, "inf")) return i + 3;
    if (std.ascii.startsWithIgnoreCase(rest, "nan")) {
        var j = i + 3;
        if (j < s.len and s[j] == '(') {
            var k = j + 1;
            while (k < s.len and (std.ascii.isAlphanumeric(s[k]) or s[k] == '_')) k += 1;
            if (k < s.len and s[k] == ')') j = k + 1;
        }
        return j;
    }
    var hex = false;
    if (rest.len >= 2 and rest[0] == '0' and (rest[1] == 'x' or rest[1] == 'X')) {
        // Needs at least one hex digit (possibly after the point); otherwise only the "0" counts.
        var j = i + 2;
        var digits = false;
        while (j < s.len and std.ascii.isHex(s[j])) : (j += 1) digits = true;
        if (j < s.len and s[j] == '.') {
            j += 1;
            while (j < s.len and std.ascii.isHex(s[j])) : (j += 1) digits = true;
        }
        if (digits) {
            hex = true;
            i = j;
        }
    }
    if (!hex) {
        var digits = false;
        while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) digits = true;
        if (i < s.len and s[i] == '.') {
            i += 1;
            while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) digits = true;
        }
        if (!digits) return 0;
    }
    if (i < s.len and ((!hex and (s[i] == 'e' or s[i] == 'E')) or (hex and (s[i] == 'p' or s[i] == 'P')))) {
        var j = i + 1;
        if (j < s.len and (s[j] == '+' or s[j] == '-')) j += 1;
        if (j < s.len and std.ascii.isDigit(s[j])) {
            while (j < s.len and std.ascii.isDigit(s[j])) j += 1;
            i = j;
        }
    }
    _ = start;
    return i;
}

/// One underline row for key `k` (null = the whole line).
fn debugMark(out: *wsink.Sink, cfg: *const Options, line: []const u8, key: ?Key) void {
    var beg: usize = 0;
    var lim: usize = line.len;
    if (key) |k| {
        beg = begField(line, k, cfg.tab);
        lim = limField(line, k, cfg.tab);
        const o = k.ord;
        if ((o.skip_sblanks and k.synthetic) or o.mode == .month or keyNumeric(o)) {
            const end = @max(beg, @min(lim, line.len));
            while (beg < end and isBlank(line[beg])) beg += 1;
            var tight = beg;
            if (lim < beg) {
                tight = lim;
            } else if (o.mode == .month) {
                if (monthOf(line[beg..lim], null) != 0 and lim - beg >= 3) tight = beg + 3;
            } else if (o.mode == .general) {
                tight = beg + strtoldLen(line[beg..lim]);
            } else if (o.mode == .numeric or o.mode == .human) {
                var p = beg;
                if (p < lim and line[p] == '-') p += 1;
                var found = false;
                while (p < lim and std.ascii.isDigit(line[p])) : (p += 1) found = true;
                if (p < lim and line[p] == '.') {
                    p += 1;
                    while (p < lim and std.ascii.isDigit(line[p])) : (p += 1) found = true;
                }
                if (found) {
                    tight = p;
                    if (o.mode == .human and p < lim and std.mem.indexOfScalar(u8, "kKMGTPEZYRQ", line[p]) != null) tight = p + 1;
                }
            } else tight = lim;
            lim = tight;
        }
    }
    const offset = debugWidth(line[0..@min(beg, line.len)]);
    const width = if (lim > beg) debugWidth(line[beg..@min(lim, line.len)]) else 0;
    var i: usize = 0;
    while (i < offset) : (i += 1) out.writeByte(' ');
    if (width == 0) {
        out.write("^ no match for key\n");
    } else {
        i = 0;
        while (i < width) : (i += 1) out.writeByte('_');
        out.writeByte('\n');
    }
}

/// Write one output record. With --debug the text is followed by the key
/// underlines (GNU write_line + debug_line).
fn emitRecord(out: *wsink.Sink, cfg: *const Options, text: []const u8) void {
    if (!cfg.debug) {
        out.write(text);
        out.writeByte(cfg.term);
        return;
    }
    for (text) |c| out.writeByte(if (c == '\t') '>' else c);
    out.writeByte('\n');
    if (cfg.keys.len == 0) {
        debugMark(out, cfg, text, null);
        return;
    }
    for (cfg.keys) |k| debugMark(out, cfg, text, k);
    if (!cfg.stable and !cfg.unique) debugMark(out, cfg, text, null);
}

// -------------------------------------------------------- check and merge

/// Open an input; a directory is reported by the caller as a read failure
/// (GNU opens it and fails on read).
fn openInput(env: Env, obs: Observer, name: []const u8, checking: bool) ?Io.File {
    return openName(env.io, name) catch |e| {
        obs.emit(.{ .open_failed = .{ .name = name, .err = e, .checking = checking } });
        return null;
    };
}

/// -c / -C: compare each line with the previous one; stops at the first
/// disorder (or duplicate with -u). Memory is one line, not the file.
fn checkStream(env: Env, obs: Observer, s: *const Sorter, cfg: *const Options, name: []const u8) u8 {
    const file = openInput(env, obs, name, true) orelse return fail_status;
    defer closeName(env.io, file);
    var reader = linereader.LineReader.init(env.gpa, env.io, file, cfg.term);
    defer reader.deinit();
    var prev: std.ArrayList(u8) = .empty;
    defer prev.deinit(env.gpa);
    var n: usize = 0;
    while (true) {
        const line = (reader.next() catch |e| {
            obs.emit(.{ .read_failed = .{ .name = name, .err = e } });
            return fail_status;
        }) orelse return 0;
        n += 1;
        if (n > 1) {
            const d = s.compare(prev.items, line.text);
            if (d > 0 or (cfg.unique and d == 0)) {
                if (cfg.check == .diagnose) {
                    obs.emit(.{ .disorder = .{ .name = name, .line = n, .text = line.text, .term = cfg.term } });
                }
                return 1;
            }
        }
        prev.clearRetainingCapacity();
        prev.appendSlice(env.gpa, line.text) catch {
            obs.emit(.out_of_memory);
            return fail_status;
        };
    }
}

/// Standard input is not named twice.
fn stdinOnce(names: []const []const u8) bool {
    var stdin_count: usize = 0;
    for (names) |n| stdin_count += @intFromBool(std.mem.eql(u8, n, "-"));
    return stdin_count <= 1;
}

/// -m on standard output, straight from the inputs.
fn mergeStream(env: Env, obs: Observer, out_w: *Io.Writer, s: *const Sorter, cfg: *const Options, names: []const []const u8) u8 {
    const files = env.gpa.alloc(Io.File, names.len) catch return oomStatus(obs);
    defer env.gpa.free(files);
    var opened: usize = 0;
    defer for (files[0..opened]) |f| closeName(env.io, f);
    for (names) |name| {
        files[opened] = openInput(env, obs, name, false) orelse return fail_status;
        opened += 1;
    }
    var out = wsink.Sink.initWriter(out_w);
    const status = mergeFiles(env, obs, &out, s, cfg, files, names, true);
    if (status != 0) return status;
    out.flush();
    if (out.failed) {
        obs.emit(.{ .write_failed = .{ .output = null, .streaming = true } });
        return fail_status;
    }
    return 0;
}

/// Merge sorted `files`: keep one pending line per file and repeatedly emit
/// the smallest, earlier files winning ties. `result` lines are written as
/// the output wants them (--debug marks), others plainly.
fn mergeFiles(env: Env, obs: Observer, out: *wsink.Sink, s: *const Sorter, cfg: *const Options, files: []const Io.File, names: []const []const u8, result: bool) u8 {
    const k = files.len;
    const gpa = env.gpa;
    const readers = gpa.alloc(linereader.LineReader, k) catch return oomStatus(obs);
    defer gpa.free(readers);
    const heads = gpa.alloc(std.ArrayList(u8), k) catch return oomStatus(obs);
    defer gpa.free(heads);
    const alive = gpa.alloc(bool, k) catch return oomStatus(obs);
    defer gpa.free(alive);
    for (files, 0..) |file, i| {
        readers[i] = linereader.LineReader.init(gpa, env.io, file, cfg.term);
        heads[i] = .empty;
        alive[i] = false;
    }
    defer for (0..k) |i| {
        readers[i].deinit();
        heads[i].deinit(gpa);
    };
    for (0..k) |i| if (!advance(env, obs, readers, heads, alive, names, i)) return fail_status;
    const queue = gpa.alloc(usize, k) catch return oomStatus(obs);
    defer gpa.free(queue);
    var pending: MergeHeap(StreamHeads) = .{ .items = queue[0..0], .ctx = .{ .s = s, .heads = heads } };
    for (0..k) |i| if (alive[i]) {
        queue[pending.items.len] = i;
        pending.items = queue[0 .. pending.items.len + 1];
    };
    pending.init();

    var prev: std.ArrayList(u8) = .empty;
    defer prev.deinit(gpa);
    var have_prev = false;
    while (pending.items.len > 0) {
        const b = pending.items[0];
        const text = heads[b].items;
        if (!(cfg.unique and have_prev and s.compare(prev.items, text) == 0)) {
            if (result) emitRecord(out, cfg, text) else {
                out.write(text);
                out.writeByte(cfg.term);
            }
            if (out.failed) break;
            if (cfg.unique) {
                prev.clearRetainingCapacity();
                prev.appendSlice(gpa, text) catch return oomStatus(obs);
                have_prev = true;
            }
        }
        if (!advance(env, obs, readers, heads, alive, names, b)) return fail_status;
        if (alive[b]) pending.topChanged() else pending.removeTop();
    }
    return 0;
}

// ---------------------------------------------------------- temporary files

/// Runs merged at once, whatever --batch-size says: each is an open file.
const max_batch = 256;

/// What a line costs in memory besides its bytes.
const line_overhead = 48;

/// How many more files may be opened, leaving a few for the input, the output
/// and starting programs.
fn spareDescriptors() usize {
    if (builtin.os.tag == .windows) return 2 * max_batch;
    const limit = std.posix.getrlimit(.NOFILE) catch return 2 * max_batch;
    return @intCast(@min(limit.cur -| 8, 4 * max_batch));
}

fn defaultBufferSize() usize {
    const total = std.process.totalSystemMemory() catch return 1 << 30;
    return std.math.cast(usize, @max(total / 8, 64 << 20)) orelse 1 << 30;
}

/// A sorted temporary file, already open for reading and, except on Windows,
/// already without a name: nothing is left behind however sort ends.
const Run = struct {
    file: Io.File,
    /// Still to be deleted (Windows).
    path: ?[]u8,
    /// How many merges made it.
    level: u32,
};

const SpillError = error{ Reported, OutOfMemory };

const Spill = struct {
    env: Env,
    obs: Observer,
    sorter: *const Sorter,
    opts: *const Options,
    batch: usize,
    /// Merge early rather than keep more runs than this.
    most_open: usize,
    /// SIGPIPE is ignored while a compression program is written to.
    ignoring_pipe: bool = false,
    /// In the order of the input, so that equal lines keep theirs.
    runs: std.ArrayList(Run) = .empty,
    made: usize = 0,

    fn deinit(sp: *Spill) void {
        for (sp.runs.items) |r| sp.discard(r);
        sp.runs.deinit(sp.env.gpa);
    }

    fn discard(sp: *Spill, r: Run) void {
        r.file.close(sp.env.io);
        if (r.path) |path| {
            Io.Dir.cwd().deleteFile(sp.env.io, path) catch {};
            sp.env.gpa.free(path);
        }
    }

    fn failure(sp: *Spill, e: SpillError) Result {
        if (e == error.OutOfMemory) sp.obs.emit(.out_of_memory);
        return .{ .status = fail_status };
    }

    fn directory(sp: *Spill) []const u8 {
        const dirs = sp.opts.temporary_directories;
        if (dirs.len > 0) return dirs[sp.made % dirs.len];
        const names: []const []const u8 = if (builtin.os.tag == .windows) &.{ "TEMP", "TMP" } else &.{"TMPDIR"};
        for (names) |name| if (sp.env.getenv(name)) |v| if (v.len > 0) return v;
        return if (builtin.os.tag == .windows) "." else "/tmp";
    }

    /// A new temporary file being written.
    const Writing = struct {
        sink: wsink.Sink,
        run: Run,
        directory: []const u8,
        child: ?std.process.Child = null,
        out: Io.File,
    };

    fn create(sp: *Spill, level: u32) SpillError!Writing {
        const io = sp.env.io;
        const dir = sp.directory();
        sp.made += 1;
        var random: u64 = undefined;
        io.random(std.mem.asBytes(&random));
        const path = try std.fmt.allocPrint(sp.env.gpa, "{s}/sort{x:0>16}", .{ dir, random });
        var path_owned = true;
        errdefer if (path_owned) sp.env.gpa.free(path);
        const out = Io.Dir.cwd().createFile(io, path, .{ .exclusive = true, .permissions = temporaryMode() }) catch |e| {
            sp.obs.emit(.{ .temporary_failed = .{ .directory = dir, .err = e } });
            return error.Reported;
        };
        errdefer out.close(io);
        const in = Io.Dir.cwd().openFile(io, path, .{}) catch |e| {
            Io.Dir.cwd().deleteFile(io, path) catch {};
            sp.obs.emit(.{ .temporary_failed = .{ .directory = dir, .err = e } });
            return error.Reported;
        };
        var kept: ?[]u8 = path;
        if (builtin.os.tag != .windows) {
            Io.Dir.cwd().deleteFile(io, path) catch {};
            sp.env.gpa.free(path);
            kept = null;
        }
        path_owned = false;
        const run_file: Run = .{ .file = in, .path = kept, .level = level };
        const program = sp.opts.compress_program orelse
            return .{ .sink = wsink.Sink.initFile(io, out), .run = run_file, .directory = dir, .out = out };
        var child = std.process.spawn(io, .{ .argv = &.{program}, .stdin = .pipe, .stdout = .{ .file = out } }) catch |e| {
            sp.discard(run_file);
            sp.obs.emit(.{ .compress_failed = .{ .program = program, .err = e } });
            return error.Reported;
        };
        const pipe = child.stdin.?;
        child.stdin = null;
        // A program that stops reading is reported, not fatal by signal.
        sp.ignoring_pipe = sys.signalState(sys.signo.PIPE).disp == .default;
        if (sp.ignoring_pipe) sys.ignoreSignal(.pipe);
        return .{ .sink = wsink.Sink.initFile(io, pipe), .run = run_file, .directory = dir, .child = child, .out = out };
    }

    fn restorePipe(sp: *Spill) void {
        if (sp.ignoring_pipe) sys.defaultSignal(.pipe);
        sp.ignoring_pipe = false;
    }

    /// Give up a temporary file that is being written.
    fn abandon(sp: *Spill, w: *Writing) void {
        if (w.child) |*child| {
            w.sink.file.?.close(sp.env.io);
            _ = child.wait(sp.env.io) catch {};
            sp.restorePipe();
        }
        w.out.close(sp.env.io);
        sp.discard(w.run);
    }

    /// Finish a temporary file and add it to the runs.
    fn keep(sp: *Spill, w: *Writing) SpillError!void {
        const io = sp.env.io;
        w.sink.flush();
        const ok = !w.sink.failed;
        if (w.child) |*child| {
            w.sink.file.?.close(io);
            const term = child.wait(io) catch null;
            sp.restorePipe();
            if (term == null or term.? != .exited or term.?.exited != 0) {
                sp.obs.emit(.{ .compress_failed = .{ .program = sp.opts.compress_program.?, .err = error.ProgramFailed } });
                w.out.close(io);
                sp.discard(w.run);
                return error.Reported;
            }
        }
        w.out.close(io);
        if (!ok) {
            sp.obs.emit(.{ .temporary_write_failed = w.directory });
            sp.discard(w.run);
            return error.Reported;
        }
        sp.runs.append(sp.env.gpa, w.run) catch {
            sp.discard(w.run);
            return error.OutOfMemory;
        };
    }

    /// Merge as soon as a batch of the same size has gathered, which keeps
    /// the number of open files small.
    fn settle(sp: *Spill) SpillError!void {
        while (sp.runs.items.len >= sp.batch) {
            const runs = sp.runs.items;
            if (runs.len < sp.most_open and runs[runs.len - sp.batch].level != runs[runs.len - 1].level) return;
            try sp.mergeLast(sp.batch);
        }
    }

    /// Sort the lines of `data`, which ends in a terminator, into a run.
    fn addLines(sp: *Spill, data: []const u8) SpillError!void {
        const gpa = sp.env.gpa;
        var lines: std.ArrayList([]const u8) = .empty;
        defer lines.deinit(gpa);
        var it = std.mem.splitScalar(u8, data[0 .. data.len - 1], sp.opts.term);
        while (it.next()) |l| try lines.append(gpa, l);
        try sortParallel(gpa, sp.sorter, lines.items, sp.opts.parallel);
        var w = try sp.create(0);
        var prev: ?[]const u8 = null;
        for (lines.items) |l| {
            if (sp.opts.unique) {
                if (prev) |p| if (sp.sorter.compare(p, l) == 0) continue;
                prev = l;
            }
            w.sink.write(l);
            w.sink.writeByte(sp.opts.term);
        }
        try sp.keep(&w);
        try sp.settle();
    }

    /// Merge sorted inputs (-m) into a run.
    fn addInputs(sp: *Spill, names: []const []const u8) SpillError!void {
        const files = try sp.env.gpa.alloc(Io.File, names.len);
        defer sp.env.gpa.free(files);
        var opened: usize = 0;
        defer for (files[0..opened]) |f| closeName(sp.env.io, f);
        for (names) |name| {
            files[opened] = openInput(sp.env, sp.obs, name, false) orelse return error.Reported;
            opened += 1;
        }
        var w = try sp.create(0);
        if (mergeFiles(sp.env, sp.obs, &w.sink, sp.sorter, sp.opts, files, names, false) != 0) {
            sp.abandon(&w);
            return error.Reported;
        }
        try sp.keep(&w);
        try sp.settle();
    }

    /// The files to read the last `n` runs from, and the programs that
    /// decompress them.
    const Reading = struct {
        files: []Io.File,
        names: [][]const u8,
        children: []?std.process.Child,
    };

    fn open(sp: *Spill, n: usize) SpillError!Reading {
        const gpa = sp.env.gpa;
        const runs = sp.runs.items[sp.runs.items.len - n ..];
        const r: Reading = .{
            .files = try gpa.alloc(Io.File, n),
            .names = try gpa.alloc([]const u8, n),
            .children = try gpa.alloc(?std.process.Child, n),
        };
        @memset(r.children, null);
        for (runs, 0..) |run_file, i| {
            r.files[i] = run_file.file;
            r.names[i] = "temporary file";
            const program = sp.opts.compress_program orelse continue;
            if (sp.ignoring_pipe) sys.defaultSignal(.pipe);
            const spawned = std.process.spawn(sp.env.io, .{ .argv = &.{ program, "-d" }, .stdin = .{ .file = run_file.file }, .stdout = .pipe });
            if (sp.ignoring_pipe) sys.ignoreSignal(.pipe);
            r.children[i] = spawned catch |e| {
                sp.obs.emit(.{ .compress_failed = .{ .program = program, .err = e } });
                _ = sp.done(r, false);
                return error.Reported;
            };
            r.files[i] = r.children[i].?.stdout.?;
        }
        return r;
    }

    /// Wait for the decompressing programs; false if one failed. `complete`
    /// says that everything was read from them.
    fn done(sp: *Spill, r: Reading, complete: bool) bool {
        var ok = true;
        for (r.children) |*c| if (c.*) |*child| {
            // One that is still writing must not be waited for.
            if (child.stdout) |pipe| pipe.close(sp.env.io);
            child.stdout = null;
            const term = child.wait(sp.env.io) catch null;
            if (term == null or term.? != .exited or term.?.exited != 0) ok = false;
        };
        if (!ok and complete) sp.obs.emit(.{ .compress_failed = .{ .program = sp.opts.compress_program.?, .err = error.ProgramFailed } });
        sp.env.gpa.free(r.files);
        sp.env.gpa.free(r.names);
        sp.env.gpa.free(r.children);
        return ok;
    }

    fn mergeLast(sp: *Spill, n: usize) SpillError!void {
        const first = sp.runs.items.len - n;
        const level = sp.runs.items[first].level + 1;
        var w = try sp.create(level);
        const reading = sp.open(n) catch |e| {
            sp.abandon(&w);
            return e;
        };
        const status = mergeFiles(sp.env, sp.obs, &w.sink, sp.sorter, sp.opts, reading.files, reading.names, false);
        const complete = status == 0 and !w.sink.failed;
        const read_ok = sp.done(reading, complete);
        if (status != 0 or (complete and !read_ok)) {
            sp.abandon(&w);
            return error.Reported;
        }
        for (sp.runs.items[first..]) |old| sp.discard(old);
        sp.runs.items.len = first;
        try sp.keep(&w);
    }

    /// Merge what is left into the output.
    fn finish(sp: *Spill, out_w: *Io.Writer) Result {
        while (sp.runs.items.len > sp.batch) sp.mergeLast(sp.batch) catch |e| return sp.failure(e);
        var out_file: ?Io.File = null;
        if (sp.opts.output) |path| {
            out_file = Io.Dir.cwd().createFile(sp.env.io, path, .{}) catch |e| {
                sp.obs.emit(.{ .output_open_failed = .{ .path = path, .err = e } });
                return .{ .status = fail_status };
            };
        }
        defer if (out_file) |f| f.close(sp.env.io);
        var out = if (out_file) |f| wsink.Sink.initFile(sp.env.io, f) else wsink.Sink.initWriter(out_w);
        if (sp.runs.items.len > 0) {
            const reading = sp.open(sp.runs.items.len) catch |e| return sp.failure(e);
            const status = mergeFiles(sp.env, sp.obs, &out, sp.sorter, sp.opts, reading.files, reading.names, true);
            const complete = status == 0 and !out.failed;
            const read_ok = sp.done(reading, complete);
            if (status != 0) return .{ .status = status };
            if (complete and !read_ok) return .{ .status = fail_status };
        }
        out.flush();
        if (out.failed) {
            sp.obs.emit(.{ .write_failed = .{ .output = sp.opts.output, .streaming = false } });
            return .{ .status = fail_status };
        }
        return .{ .status = 0 };
    }
};

fn temporaryMode() Io.File.Permissions {
    return if (builtin.os.tag == .windows) .default_file else .fromMode(0o600);
}

/// `sortLines` on several threads: each sorts a part, and the parts are then
/// merged in order.
fn sortParallel(gpa: std.mem.Allocator, s: *const Sorter, lines: [][]const u8, wanted: usize) !void {
    const per_thread = 1 << 16;
    const most = if (wanted > 0) wanted else @min(std.Thread.getCpuCount() catch 1, 8);
    const n = @min(most, lines.len / per_thread, 64);
    if (builtin.single_threaded or n < 2) return sortLines(gpa, s, lines);

    const Part = struct {
        thread: ?std.Thread = null,
        failed: bool = false,
        fn sortPart(failed: *bool, sorter: *const Sorter, part: [][]const u8) void {
            // An allocator of its own: the caller's may not allow threads.
            sortLines(std.heap.page_allocator, sorter, part) catch {
                failed.* = true;
            };
        }
    };
    var parts: [64]Part = @splat(.{});
    var starts: [65]usize = undefined;
    for (0..n + 1) |i| starts[i] = lines.len / n * i + @min(i, lines.len % n);
    for (parts[0..n], 0..) |*part, i| {
        const slice = lines[starts[i]..starts[i + 1]];
        part.thread = std.Thread.spawn(.{}, Part.sortPart, .{ &part.failed, s, slice }) catch null;
        if (part.thread == null) Part.sortPart(&part.failed, s, slice);
    }
    var failed = false;
    for (parts[0..n]) |*part| {
        if (part.thread) |t| t.join();
        failed = failed or part.failed;
    }
    if (failed) return error.OutOfMemory;
    try mergeRuns(gpa, s, lines, starts[0 .. n + 1]);
}

fn oomStatus(obs: Observer) u8 {
    obs.emit(.out_of_memory);
    return fail_status;
}

/// Load the next line of input `i` into its head slot.
fn advance(env: Env, obs: Observer, readers: []linereader.LineReader, heads: []std.ArrayList(u8), alive: []bool, names: []const []const u8, i: usize) bool {
    const line = (readers[i].next() catch |e| {
        obs.emit(.{ .read_failed = .{ .name = names[i], .err = e } });
        return false;
    }) orelse {
        alive[i] = false;
        return true;
    };
    heads[i].clearRetainingCapacity();
    heads[i].appendSlice(env.gpa, line.text) catch {
        obs.emit(.out_of_memory);
        return false;
    };
    alive[i] = true;
    return true;
}

/// A binary heap of the inputs of a merge that still have a line, smallest
/// line first, so each output line costs the logarithm of their number. Equal
/// lines go to the earlier input, as in a stable merge.
fn MergeHeap(comptime Heads: type) type {
    return struct {
        items: []usize,
        ctx: Heads,

        const Self = @This();

        fn before(h: *const Self, a: usize, b: usize) bool {
            const c = h.ctx.s.compare(h.ctx.head(a), h.ctx.head(b));
            return c < 0 or (c == 0 and a < b);
        }

        fn siftDown(h: *Self, start: usize) void {
            var i = start;
            while (true) {
                var least = i;
                for ([2]usize{ 2 * i + 1, 2 * i + 2 }) |child| {
                    if (child < h.items.len and h.before(h.items[child], h.items[least])) least = child;
                }
                if (least == i) return;
                std.mem.swap(usize, &h.items[i], &h.items[least]);
                i = least;
            }
        }

        fn init(h: *Self) void {
            var i = h.items.len / 2;
            while (i > 0) {
                i -= 1;
                h.siftDown(i);
            }
        }

        /// The first input has a new line.
        fn topChanged(h: *Self) void {
            h.siftDown(0);
        }

        /// The first input has ended.
        fn removeTop(h: *Self) void {
            h.items[0] = h.items[h.items.len - 1];
            h.items = h.items[0 .. h.items.len - 1];
            h.siftDown(0);
        }
    };
}

const StreamHeads = struct {
    s: *const Sorter,
    heads: []std.ArrayList(u8),
    fn head(c: StreamHeads, i: usize) []const u8 {
        return c.heads[i].items;
    }
};

const RunHeads = struct {
    s: *const Sorter,
    lines: [][]const u8,
    pos: []usize,
    fn head(c: RunHeads, i: usize) []const u8 {
        return c.lines[c.pos[i]];
    }
};

/// k-way merge of the already-sorted runs found at `starts[i]..starts[i+1]`
/// of `lines`, in place (the result replaces `lines`). Ties go to the earlier
/// input, as in a stable merge.
fn mergeRuns(gpa: std.mem.Allocator, s: *const Sorter, lines: [][]const u8, starts: []const usize) !void {
    const runs = starts.len - 1;
    if (runs <= 1) return;
    const pos = try gpa.alloc(usize, runs);
    defer gpa.free(pos);
    for (pos, 0..) |*p, r| p.* = starts[r];
    const merged = try gpa.alloc([]const u8, lines.len);
    defer gpa.free(merged);
    const queue = try gpa.alloc(usize, runs);
    defer gpa.free(queue);
    var pending: MergeHeap(RunHeads) = .{ .items = queue[0..0], .ctx = .{ .s = s, .lines = lines, .pos = pos } };
    for (0..runs) |r| if (pos[r] < starts[r + 1]) {
        queue[pending.items.len] = r;
        pending.items = queue[0 .. pending.items.len + 1];
    };
    pending.init();
    var n: usize = 0;
    while (n < merged.len) : (n += 1) {
        const r = pending.items[0];
        merged[n] = lines[pos[r]];
        pos[r] += 1;
        if (pos[r] < starts[r + 1]) pending.topChanged() else pending.removeTop();
    }
    @memcpy(lines, merged);
}

test "begField and limField follow GNU for blank-separated fields" {
    const t = std.testing;
    const k: Key = .{ .sword = 1, .eword = 1 };
    try t.expectEqualStrings(" bb", field("a bb c", k, null));
    const k2: Key = .{ .sword = 1, .schar = 1, .eword = 1, .echar = 2 };
    try t.expectEqualStrings("b", field("a bb c", k2, null));
    try t.expectEqualStrings("bb", field("a:bb:c", .{ .sword = 1, .eword = 1 }, ':'));
    try t.expectEqualStrings("", field("a", .{ .sword = 3 }, null));
}

test "numeric comparison is exact" {
    const t = std.testing;
    try t.expectEqual(@as(i32, -1), compareNumeric("9", "10", .{}));
    try t.expectEqual(@as(i32, 0), compareNumeric("-0", "0.000", .{}));
    try t.expectEqual(@as(i32, -1), compareNumeric("-2", "-1", .{}));
    try t.expectEqual(@as(i32, 1), compareNumeric("1.0000000000000000000001", "1", .{}));
    try t.expectEqual(@as(i32, 0), compareNumeric("abc", "", .{}));
    try t.expectEqual(@as(i32, -1), compareNumeric("-5", "abc", .{}));
}

test "month names" {
    const t = std.testing;
    try t.expectEqual(@as(i32, 1), monthOf("  jan", null));
    try t.expectEqual(@as(i32, 12), monthOf("Decx", null));
    try t.expectEqual(@as(i32, 0), monthOf("ja", null));
}

test "orderBytes agrees with std.mem.order" {
    const t = std.testing;
    const cases = [_][2][]const u8{
        .{ "", "" },                 .{ "a", "" },                              .{ "abc", "abd" },
        .{ "abcdefgh", "abcdefgi" }, .{ "abcdefgh", "abcdefgh1" },              .{ "abcdefghij", "abcdefghik" },
        .{ "\xff\x00", "\x00\xff" }, .{ "same bytes here", "same bytes here" }, .{ "0123456789abcdef", "0123456789abcdeg" },
    };
    for (cases) |c| {
        try t.expectEqual(std.mem.order(u8, c[0], c[1]), orderBytes(c[0], c[1]));
        try t.expectEqual(std.mem.order(u8, c[1], c[0]), orderBytes(c[1], c[0]));
    }
}

test "numericPrefix orders like compareNum for exact numbers" {
    const t = std.testing;
    const nums = [_][]const u8{ "-1000", "-1.5", "-0.1", "0", "0.000000000000001", "0.1", "0.10", "1", "1.5", "999999999999999", "123456789012345", "1e5" };
    for (nums) |x| for (nums) |y| {
        const px = numericPrefix(parseNum(x, .{}));
        const py = numericPrefix(parseNum(y, .{}));
        if (!px.exact or !py.exact) continue;
        const want = compareNumeric(x, y, .{});
        const got: i32 = if (px.bits < py.bits) -1 else if (px.bits > py.bits) 1 else 0;
        try t.expectEqual(want, got);
    };
    try t.expect(!numericPrefix(parseNum("1234567890123456", .{})).exact);
}
