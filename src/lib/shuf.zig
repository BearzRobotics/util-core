// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! shuf: write a random permutation (or sample) of lines.
//!
//! Written from the GNU coreutils manual ("shuf invocation", "Random
//! sources"), the callers here, and black-box probing: which bytes of a
//! --random-source are used, how many, and when files are opened were worked
//! out from the output, exit status and system calls of the installed shuf and
//! of the previous build. The uniform draw that keeps its unused randomness is
//! the textbook rejection method; the author of this file also knew that
//! gnulib draws this way.

const std = @import("std");
const common = @import("common.zig");
const wsink = @import("wsink.zig");
const Io = std.Io;

pub const Env = common.Env;

pub const Input = common.Input;

/// Where the lines to shuffle come from.
pub const Source = union(enum) {
    /// -e: each element is one line.
    echo: []const []const u8,

    /// -i LO-HI: the integers from lo to hi inclusive.
    range: [2]u64,

    /// Lines of a file or standard input.
    file: Input,
};

pub const Options = struct {
    source: Source,

    /// -r: sample with replacement.
    repeat: bool = false,

    /// Line terminator (-z makes it 0).
    eol: u8 = '\n',

    /// -n: at most this many lines.
    head_lines: u64 = std.math.maxInt(u64),

    /// -o: write to this file (created, truncated) instead of `out`.
    output_path: ?[]const u8 = null,

    /// --random-source: file of random bytes (reproducible output).
    random_source: ?[]const u8 = null,
};

/// A fatal problem; `run` returns `error.Failed` after reporting one.
pub const Event = union(enum) {
    /// The input file could not be opened.
    open_input: struct { name: []const u8, err: anyerror },

    /// Reading the input failed.
    read_input,

    /// -r with nothing to choose from.
    no_lines_to_repeat,

    /// The random source could not be opened.
    open_random: struct { name: []const u8, err: anyerror },

    /// Reading the random source failed.
    random_read_error: []const u8,

    /// The random source ran out.
    random_eof: []const u8,

    /// The -o file could not be created.
    open_output: struct { name: []const u8, err: anyerror },
};

pub const Observer = common.Observer(Event);

pub const Error = error{ Failed, OutOfMemory, WriteFailed };

/// Input files larger than this are sampled line by line when -n limits the
/// output, instead of being held whole.
const sample_above = 8 * 1024 * 1024;

fn fail(obs: Observer, event: Event) error{Failed} {
    obs.emit(event);
    return error.Failed;
}

/// Uniform numbers from a stream of bytes, using no more of it than needed:
/// what one draw does not use up is kept for the next. The arithmetic and the
/// order in which bytes are taken fix the output for a given --random-source.
const Random = struct {
    io: Io,
    obs: Observer,
    from: union(enum) {
        file: struct { file: Io.File, name: []const u8 },
        /// Seeded when first needed: many runs draw nothing.
        system: ?std.Random.ChaCha,
    },
    buf: [4096]u8 = undefined,
    pos: usize = 0,
    end: usize = 0,
    /// `num` is uniformly distributed over 0..max and not yet used.
    num: u64 = 0,
    max: u64 = 0,

    fn init(io: Io, obs: Observer, path: ?[]const u8) error{Failed}!Random {
        const name = path orelse return .{ .io = io, .obs = obs, .from = .{ .system = null } };
        const file = Io.Dir.cwd().openFile(io, name, .{}) catch |e|
            return fail(obs, .{ .open_random = .{ .name = name, .err = e } });
        return .{ .io = io, .obs = obs, .from = .{ .file = .{ .file = file, .name = name } } };
    }

    fn deinit(r: *Random) void {
        switch (r.from) {
            .file => |f| f.file.close(r.io),
            .system => {},
        }
    }

    fn refill(r: *Random) error{Failed}!void {
        switch (r.from) {
            .file => |f| {
                const n = common.readChunk(r.io, f.file, &r.buf) catch
                    return fail(r.obs, .{ .random_read_error = f.name });
                if (n == 0) return fail(r.obs, .{ .random_eof = f.name });
                r.end = n;
            },
            .system => |*state| {
                if (state.* == null) {
                    var seed: [std.Random.ChaCha.secret_seed_length]u8 = undefined;
                    r.io.randomSecure(&seed) catch r.io.random(&seed);
                    state.* = .init(seed);
                }
                state.*.?.fill(&r.buf);
                r.end = r.buf.len;
            },
        }
        r.pos = 0;
    }

    /// A number in 0..top, each equally likely.
    fn upTo(r: *Random, top: u64) error{Failed}!u64 {
        while (true) {
            while (r.max < top) {
                if (r.pos == r.end) try r.refill();
                // Wraps for tops above 2^56; reproducible output depends on it.
                r.num = (r.num << 8) | r.buf[r.pos];
                r.max = (r.max << 8) | 0xff;
                r.pos += 1;
            }
            if (r.max == top) {
                const value = r.num;
                r.num = 0;
                r.max = 0;
                return value;
            }
            // top < max, so top + 1 cannot overflow, and max - top >= 1.
            const choices = top + 1;
            const spare = r.max - top;
            const unusable = spare % choices;
            const value = r.num % choices;
            if (r.num <= r.max - unusable) {
                r.num /= choices;
                r.max = spare / choices;
                return value;
            }
            // Rejected, but where it fell among the unusable values is still random.
            r.num = value;
            r.max = unusable -% 1;
        }
    }
};

/// Move a random selection of `count` items, in random order, to the front.
fn shuffleFront(random: *Random, items: [][]const u8, count: usize) error{Failed}!void {
    for (0..count) |i| {
        const j = i + @as(usize, @intCast(try random.upTo(items.len - 1 - i)));
        std.mem.swap([]const u8, &items[i], &items[j]);
    }
}

/// The first `count` places of a random permutation of 0..n-1, as `shuffleFront`
/// would leave them.
fn pickOffsets(gpa: std.mem.Allocator, random: *Random, n: u64, count: u64) (error{ Failed, OutOfMemory })![]u64 {
    const wanted = std.math.cast(usize, count) orelse return error.OutOfMemory;

    // A whole table is simplest and fastest unless only a few of many are wanted.
    if (n <= 1 << 16 or n / 8 <= count) {
        const len = std.math.cast(usize, n) orelse return error.OutOfMemory;
        const table = try gpa.alloc(u64, len);
        errdefer gpa.free(table);
        for (table, 0..) |*v, i| v.* = i;
        for (0..wanted) |i| {
            const j = i + @as(usize, @intCast(try random.upTo(n - 1 - i)));
            std.mem.swap(u64, &table[i], &table[j]);
        }
        return gpa.realloc(table, wanted);
    }

    // Allocated first, so that an impossible count fails at once.
    const picked = try gpa.alloc(u64, wanted);
    errdefer gpa.free(picked);
    // Only the places whose value is no longer their own index.
    var moved: std.AutoHashMapUnmanaged(u64, u64) = .empty;
    defer moved.deinit(gpa);
    for (picked, 0..) |*out, i| {
        const j = i + try random.upTo(n - 1 - i);
        const here = if (moved.fetchRemove(i)) |kv| kv.value else i;
        if (j == i) {
            out.* = here;
            continue;
        }
        const slot = try moved.getOrPut(gpa, j);
        out.* = if (slot.found_existing) slot.value_ptr.* else j;
        slot.value_ptr.* = here;
    }
    return picked;
}

/// Where the result goes. Nothing is opened or truncated before `open`.
const Output = struct {
    io: Io,
    file: ?Io.File = null,
    sink: wsink.Sink,

    fn open(io: Io, path: ?[]const u8, out_w: *Io.Writer, obs: Observer) error{Failed}!Output {
        const name = path orelse return .{ .io = io, .sink = .initWriter(out_w) };
        const file = Io.Dir.cwd().createFile(io, name, .{}) catch |e|
            return fail(obs, .{ .open_output = .{ .name = name, .err = e } });
        return .{ .io = io, .file = file, .sink = .initFile(io, file) };
    }

    fn close(o: *Output) void {
        if (o.file) |f| f.close(o.io);
    }

    fn line(o: *Output, bytes: []const u8, eol: u8) error{WriteFailed}!void {
        o.sink.write(bytes);
        o.sink.writeByte(eol);
        if (o.sink.failed) return error.WriteFailed;
    }

    fn number(o: *Output, value: u64, eol: u8) error{WriteFailed}!void {
        var digits: [20]u8 = undefined;
        const len = std.fmt.printInt(&digits, value, 10, .lower, .{});
        try o.line(digits[0..len], eol);
    }

    /// Only on success: after a fatal error what is still buffered is dropped.
    fn finish(o: *Output) error{WriteFailed}!void {
        o.sink.flush();
        if (o.sink.failed) return error.WriteFailed;
    }
};

/// All lines of an input, without their terminators.
const Lines = struct {
    text: std.ArrayList(u8) = .empty,
    items: [][]const u8 = &.{},

    fn deinit(l: *Lines, gpa: std.mem.Allocator) void {
        gpa.free(l.items);
        l.text.deinit(gpa);
    }

    fn read(l: *Lines, env: Env, file: Io.File, size_hint: u64, eol: u8, obs: Observer) (error{ Failed, OutOfMemory })!void {
        const gpa = env.gpa;
        // One spare byte lets the end of a file be seen without growing.
        if (std.math.cast(usize, size_hint)) |size| {
            if (size > 0) try l.text.ensureTotalCapacityPrecise(gpa, size +| 1);
        }
        while (true) {
            if (l.text.items.len == l.text.capacity) try l.text.ensureUnusedCapacity(gpa, 64 * 1024);
            const n = common.readChunk(env.io, file, l.text.unusedCapacitySlice()) catch
                return fail(obs, .read_input);
            if (n == 0) break;
            l.text.items.len += n;
        }

        const text = l.text.items;
        var count = std.mem.countScalar(u8, text, eol);
        if (text.len > 0 and text[text.len - 1] != eol) count += 1;
        l.items = try gpa.alloc([]const u8, count);
        var rest: []const u8 = text;
        for (l.items) |*item| {
            const end = std.mem.indexOfScalar(u8, rest, eol) orelse rest.len;
            item.* = rest[0..end];
            rest = rest[@min(end + 1, rest.len)..];
        }
    }
};

/// A uniform sample of at most `limit` lines, holding no more than those.
const Reservoir = struct {
    slots: std.ArrayList(std.ArrayList(u8)) = .empty,
    limit: u64,
    /// Lines completed so far.
    seen: u64 = 0,
    /// Where the line being read goes; null: it is not part of the sample.
    target: ?usize = null,
    /// The current line has been given its place.
    placed: bool = false,
    /// The current line has bytes.
    started: bool = false,

    fn deinit(r: *Reservoir, gpa: std.mem.Allocator) void {
        for (r.slots.items) |*s| s.deinit(gpa);
        r.slots.deinit(gpa);
    }

    /// Choose the place of the next line. Once the sample is full the choice
    /// is drawn before the line is seen, so also once past the last line.
    fn place(r: *Reservoir, random: *Random) error{Failed}!void {
        r.placed = true;
        if (r.seen < r.limit) {
            r.target = @intCast(r.seen);
        } else {
            const j = try random.upTo(r.seen);
            r.target = if (j < r.limit) @intCast(j) else null;
        }
    }

    fn append(r: *Reservoir, gpa: std.mem.Allocator, bytes: []const u8) error{OutOfMemory}!void {
        const t = r.target orelse return;
        if (t == r.slots.items.len) try r.slots.append(gpa, .empty);
        const slot = &r.slots.items[t];
        if (!r.started) slot.clearRetainingCapacity();
        try slot.appendSlice(gpa, bytes);
    }

    fn read(r: *Reservoir, env: Env, random: *Random, file: Io.File, eol: u8, obs: Observer) (error{ Failed, OutOfMemory })!void {
        var buf: [64 * 1024]u8 = undefined;
        while (true) {
            const n = common.readChunk(env.io, file, &buf) catch return fail(obs, .read_input);
            if (n == 0) break;
            var rest: []const u8 = buf[0..n];
            while (rest.len > 0) {
                if (!r.placed) try r.place(random);
                const found = std.mem.indexOfScalar(u8, rest, eol);
                const end = found orelse rest.len;
                try r.append(env.gpa, rest[0..end]);
                if (found == null) {
                    r.started = true;
                    break;
                }
                r.seen += 1;
                r.placed = false;
                r.started = false;
                rest = rest[end + 1 ..];
            }
        }
        if (r.started) {
            r.seen += 1;
            r.placed = false;
        }
        if (!r.placed) try r.place(random);
    }

    /// The sampled lines. Valid while the reservoir is.
    fn lines(r: *Reservoir, gpa: std.mem.Allocator) error{OutOfMemory}![][]const u8 {
        const items = try gpa.alloc([]const u8, r.slots.items.len);
        for (items, r.slots.items) |*item, s| item.* = s.items;
        return items;
    }
};

/// Shuffle the source and write the result to `out_w` (or to the file
/// `opts.output_path`). Fatal problems are reported through `obs` and end the
/// run with `error.Failed`.
pub fn run(env: Env, opts: Options, out_w: *Io.Writer, obs: Observer) Error!void {
    // With -n 0 the lines do not matter: the input is not even opened.
    if (opts.head_lines == 0) {
        var random = try Random.init(env.io, obs, opts.random_source);
        defer random.deinit();
        var out = try Output.open(env.io, opts.output_path, out_w, obs);
        defer out.close();
        return;
    }
    switch (opts.source) {
        .range => |r| return runRange(env, opts, r, out_w, obs),
        .echo => |args| {
            const items = try env.gpa.dupe([]const u8, args);
            defer env.gpa.free(items);
            var random = try Random.init(env.io, obs, opts.random_source);
            defer random.deinit();
            return writeLines(env, opts, &random, items, out_w, obs);
        },
        .file => |input| return runFile(env, opts, input, out_w, obs),
    }
}

fn runFile(env: Env, opts: Options, input: Input, out_w: *Io.Writer, obs: Observer) Error!void {
    const opened = input.open(env.io) catch |e|
        return fail(obs, .{ .open_input = .{ .name = input.name orelse "-", .err = e } });
    defer opened.close(env.io);

    // A failing stat only loses the size; reading reports what is wrong.
    var size: u64 = 0;
    if (opened.file.stat(env.io)) |st| {
        if (st.kind == .file) size = st.size;
    } else |_| {}

    const limited = opts.head_lines != std.math.maxInt(u64);
    if (limited and !opts.repeat and size > sample_above) {
        var random = try Random.init(env.io, obs, opts.random_source);
        defer random.deinit();
        var sample: Reservoir = .{ .limit = opts.head_lines };
        defer sample.deinit(env.gpa);
        try sample.read(env, &random, opened.file, opts.eol, obs);
        const items = try sample.lines(env.gpa);
        defer env.gpa.free(items);
        return writeLines(env, opts, &random, items, out_w, obs);
    }

    var all: Lines = .{};
    defer all.deinit(env.gpa);
    try all.read(env, opened.file, size, opts.eol, obs);
    var random = try Random.init(env.io, obs, opts.random_source);
    defer random.deinit();
    return writeLines(env, opts, &random, all.items, out_w, obs);
}

fn writeLines(env: Env, opts: Options, random: *Random, items: [][]const u8, out_w: *Io.Writer, obs: Observer) Error!void {
    if (opts.repeat) {
        var out = try Output.open(env.io, opts.output_path, out_w, obs);
        defer out.close();
        if (items.len == 0) return fail(obs, .no_lines_to_repeat);
        var left = opts.head_lines;
        while (left > 0) : (left -= 1) {
            try out.line(items[@intCast(try random.upTo(items.len - 1))], opts.eol);
        }
        return out.finish();
    }
    // Draw before opening the output, which is left alone if drawing fails.
    const count: usize = @intCast(@min(opts.head_lines, items.len));
    try shuffleFront(random, items, count);
    var out = try Output.open(env.io, opts.output_path, out_w, obs);
    defer out.close();
    for (items[0..count]) |item| try out.line(item, opts.eol);
    return out.finish();
}

fn runRange(env: Env, opts: Options, range: [2]u64, out_w: *Io.Writer, obs: Observer) Error!void {
    const lo = range[0];
    // 0 for the empty range hi = lo - 1.
    const n = range[1] -% lo +% 1;
    var random = try Random.init(env.io, obs, opts.random_source);
    defer random.deinit();

    if (opts.repeat) {
        var out = try Output.open(env.io, opts.output_path, out_w, obs);
        defer out.close();
        if (n == 0) return fail(obs, .no_lines_to_repeat);
        var left = opts.head_lines;
        while (left > 0) : (left -= 1) try out.number(lo + try random.upTo(n - 1), opts.eol);
        return out.finish();
    }

    const picked = try pickOffsets(env.gpa, &random, n, @min(opts.head_lines, n));
    defer env.gpa.free(picked);
    var out = try Output.open(env.io, opts.output_path, out_w, obs);
    defer out.close();
    for (picked) |offset| try out.number(lo + offset, opts.eol);
    return out.finish();
}

test "the two ways of picking agree" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var data: [4096]u8 = undefined;
    var prng: std.Random.DefaultPrng = .init(1);
    prng.random().bytes(&data);
    try tmp.dir.writeFile(t.io, .{ .sub_path = "r", .data = &data });
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, ".zig-cache/tmp/{s}/r", .{tmp.sub_path});

    // 100000 values: 50 picks take the sparse way, the model a whole table.
    const n = 100_000;
    var random = try Random.init(t.io, .none, path);
    defer random.deinit();
    const sparse = try pickOffsets(t.allocator, &random, n, 50);
    defer t.allocator.free(sparse);

    var again = try Random.init(t.io, .none, path);
    defer again.deinit();
    const table = try t.allocator.alloc(u64, n);
    defer t.allocator.free(table);
    for (table, 0..) |*v, i| v.* = i;
    for (0..50) |i| {
        const j = i + try again.upTo(n - 1 - i);
        std.mem.swap(u64, &table[i], &table[@intCast(j)]);
    }
    try t.expectEqualSlices(u64, table[0..50], sparse);
}
