// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! find: the expression language, the tree walk and the actions.
//!
//! Written from POSIX.1-2024 find, the GNU findutils manual and the find(1)
//! man page, and by observing the behaviour of the installed GNU find and of
//! the previous util-core build. docs/compatibility/find.md lists where the
//! behaviour differs from GNU on purpose.

const std = @import("std");
const builtin = @import("builtin");
const winpath = @import("../winpath.zig");
const numparse = @import("../numparse.zig");
const rx = @import("../regexutil.zig");
const common = @import("common.zig");
const fu = @import("fu_common.zig");
const sys = @import("../sys.zig");
const dirat = @import("../dirat.zig");
const programpath = @import("../programpath.zig");
const regex = @import("regex");
const fnmatch = @import("../fnmatch.zig");
const strftime = @import("../strftime.zig");
const localedata = @import("../localedata.zig");
const tzmod = @import("../tz.zig");
const userdb = @import("../userdb.zig");
const owners = @import("../owners.zig");
const quotearg = @import("../quotearg.zig");
const xargs = @import("xargs.zig");
const fileinfo = @import("../fileinfo.zig");
const datetime = @import("../datetime.zig");
const quote = @import("../quote.zig");
const subprog = @import("subprog.zig");
const modemod = @import("../mode.zig");
const errtext = @import("../errtext.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Env = common.Env;

pub const FileStat = sys.FileStat;

pub const RegexSyntax = fu.RegexSyntax;

/// What a problem during the walk is about. Texts are valid during the call.
pub const Event = union(enum) {
    /// A file or directory could not be examined (stat, open, readdir).
    path_error: struct { path: []const u8, text: []const u8 },

    /// A symbolic-link loop under -L.
    loop: struct { path: []const u8, ancestor: []const u8 },

    delete_failed: struct { path: []const u8, text: []const u8 },

    /// Writing the file of -fprint, -fprint0, -fprintf or -fls failed, so it
    /// is incomplete.
    output_failed: struct { path: []const u8, text: []const u8 },

    /// A -exec/-ok command could not be started.
    exec_failed: struct { program: []const u8, text: []const u8 },

    /// -printf %Z: this system has no security contexts.
    no_security_context: []const u8,

    /// A warning from `compile`, fully worded ("warning: ...") without the
    /// program prefix.
    warning: []const u8,
};

pub const Observer = common.Observer(Event);

/// The lines of a rejected expression, each printed as `find: <line>`.
pub const Diagnostic = struct {
    lines: []const []const u8 = &.{},

    pub fn deinit(d: *Diagnostic, gpa: std.mem.Allocator) void {
        for (d.lines) |line| gpa.free(line);
        gpa.free(d.lines);
        d.lines = &.{};
    }
};

/// Answers a -ok/-okdir question ("< cmd ... path > ? "). Without one the
/// answer is no.
pub const Confirm = struct {
    context: ?*anyopaque = null,

    func: *const fn (context: ?*anyopaque, prompt: []const u8) bool,
};

/// The "quote" GNU find uses in its messages: single quotes with C escapes,
/// or curly quotes in a UTF-8 locale.
pub fn quoteMsg(gpa: std.mem.Allocator, text: []const u8, utf8: bool) std.mem.Allocator.Error![]const u8 {
    if (!utf8) return std.fmt.allocPrint(gpa, "{f}", .{fu.quoteC(text)});
    // As GNU: printable characters stay, the closing mark is escaped.
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try quotearg.quoteIn(&out, gpa, text, if (builtin.os.tag == .windows) .literal else .escape, null, true);
    const inner = try std.mem.replaceOwned(u8, gpa, out.items, "\u{2019}", "\\\u{2019}");
    defer gpa.free(inner);
    const quoted = try std.fmt.allocPrint(gpa, "\u{2018}{s}\u{2019}", .{inner});
    out.deinit(gpa);
    return quoted;
}

pub const Follow = enum {
    physical,

    command_line,

    logical,
};

pub const Settings = struct {
    follow: Follow = .physical,

    /// Deepest level to descend to (-maxdepth); negative: no limit.
    maxdepth: i64 = -1,

    /// Shallowest level at which the visitor/expression is applied.
    mindepth: i64 = 0,

    /// Visit a directory after its contents (-depth).
    depth_first: bool = false,

    /// Do not cross file-system boundaries (-xdev).
    xdev: bool = false,

    /// Treat a file that vanishes during the walk as not an error.
    ignore_race: bool = false,
};

pub const CompileOptions = struct {
    /// The starting points, when known: a -path pattern that names one of
    /// them is not warned about for ending in a slash.
    starts: []const []const u8 = &.{},
    /// -H / -L / -P given before the start points.
    follow: Follow = .physical,

    /// No start point was given (adds a hint to one diagnostic).
    no_starts: bool = false,

    /// UTF-8 locale: curly quotes in messages.
    utf8: bool = false,

    /// "Now" for -mtime, -newerXt, -daystart; null: the current time.
    now: ?datetime.Timespec = null,

    /// Accept -files0-from. The caller then reads the file `files0From`
    /// names, passes its names to `run`, and does not call `run` at all when
    /// there are none (an empty `starts` means the current directory).
    files0_from: bool = false,
};

pub const Result = struct {
    /// What the executable exits with (1 after any error during the walk).
    exit_status: u8 = 0,

    /// A write to the output writer failed (output after it was dropped).
    write_failed: bool = false,
};

/// Which of the process's standard streams are terminals.
pub const Terminals = struct {
    stdout: bool = false,

    stderr: bool = false,
};

pub const RunOptions = struct {
    /// For output a person reads. When set, file names that -print, -fprint,
    /// -printf and -fprintf write to a terminal (one of these streams, or a
    /// terminal named to -fprint) have their unprintable characters replaced,
    /// as GNU find does. Null: names are always written byte for byte.
    terminals: ?Terminals = null,

    /// Target of -fprint /dev/stderr (dropped when null).
    stderr: ?*Io.Writer = null,

    confirm: ?Confirm = null,

    /// When set, starting points come from here one at a time, as each search
    /// is done, instead of from `run`'s `starts`, which is then not looked at.
    starts_source: ?Starts = null,
};

/// A source of starting points, read while the search goes on.
pub const Starts = struct {
    context: *anyopaque,
    /// The next one, or null at the end. It stays valid until the next call.
    next: *const fn (context: *anyopaque) ?[]const u8,
};

/// A compiled expression plus the settings its options (-maxdepth, -xdev,
/// -depth, -daystart, ...) switched on. Owns its memory and the files opened
/// for -fprint and friends.
pub const Expr = struct {
    arena: *std.heap.ArenaAllocator,

    st: *State,

    pub fn deinit(e: *Expr) void {
        e.st.deinit();
        const gpa = e.st.env.gpa;
        e.arena.deinit();
        gpa.destroy(e.arena);
    }

    /// The settings the expression carries.
    pub fn settings(e: *const Expr) Settings {
        return e.st.settings;
    }

    /// The argument of -files0-from, if the expression has one.
    pub fn files0From(e: *const Expr) ?[]const u8 {
        return e.st.files0_from;
    }

    /// Whether the expression has an action that asks before it acts.
    pub fn prompts(e: *const Expr) bool {
        return e.st.has_prompt;
    }

    /// Whether the expression has a -delete action.
    pub fn deletes(e: *const Expr) bool {
        return e.st.has_delete;
    }

    /// Walk `starts` (the current directory when empty), apply the expression
    /// to every entry and write the output to `writer`.
    pub fn run(e: *Expr, starts: []const []const u8, writer: *Io.Writer, options: RunOptions, observer: Observer) error{OutOfMemory}!Result {
        const st = e.st;
        st.writer = writer;
        st.options = options;
        st.observer = observer;
        st.result = .{};
        st.quit = false;
        st.stdout.tty = if (options.terminals) |t| t.stdout else false;
        st.stderr.tty = if (options.terminals) |t| t.stderr else false;
        for (st.files.items) |out| {
            const file: Io.File = .{ .handle = out.fd, .flags = .{ .nonblocking = false } };
            out.tty = options.terminals != null and (file.isTty(st.env.io) catch false);
        }
        try st.walkAll(starts);
        st.runBatches(.all);
        st.finishOutputs();
        return st.result;
    }
};

/// Compile the expression `args`. On `error.Invalid`, `diag` holds the
/// diagnostic lines (free with `Diagnostic.deinit`).
pub fn compile(env: Env, args: []const []const u8, options: CompileOptions, observer: Observer, diag: *Diagnostic) error{ OutOfMemory, Invalid }!Expr {
    const arena = try env.gpa.create(std.heap.ArenaAllocator);
    errdefer env.gpa.destroy(arena);
    arena.* = .init(env.gpa);
    errdefer arena.deinit();
    const st = try arena.allocator().create(State);
    st.* = .init(env, arena.allocator());
    errdefer st.deinit();
    st.observer = observer;
    st.utf8 = options.utf8;
    st.settings.follow = options.follow;
    st.now = options.now orelse currentTime(env.io);

    var parser: Parser = .{
        .st = st,
        .a = arena.allocator(),
        .args = args,
        .options = options,
        .diag = diag,
        .follow = options.follow,
    };
    st.root = try parser.parse();
    return .{ .arena = arena, .st = st };
}

/// One entry of a `walk`, valid during the visitor call.
pub const Entry = struct {
    st: *State,

    /// The path as find prints it (start point plus the names below it).
    pub fn path(e: Entry) []const u8 {
        return e.st.path.items;
    }

    /// Distance from the start point (0 for the start point itself).
    pub fn depth(e: Entry) i64 {
        return e.st.cur.depth;
    }

    /// The last path component.
    pub fn name(e: Entry) []const u8 {
        return baseOf(e.st.path.items);
    }

    /// The start point the entry was reached from.
    pub fn root(e: Entry) []const u8 {
        return e.st.start;
    }

    /// Metadata, following symbolic links as the walk's `follow` setting says.
    /// Null when it cannot be read (reported once through the Observer).
    pub fn stat(e: Entry) ?FileStat {
        return e.st.stat();
    }

    /// Metadata of the link itself.
    pub fn lstat(e: Entry) ?FileStat {
        return e.st.lstat();
    }

    /// Do not descend into this directory (no effect with `depth_first`).
    pub fn prune(e: Entry) void {
        e.st.cur.pruned = true;
    }

    /// End the walk after this entry.
    pub fn stop(e: Entry) void {
        e.st.quit = true;
    }
};

pub const Visitor = struct {
    context: ?*anyopaque = null,

    func: *const fn (context: ?*anyopaque, entry: *Entry) void,
};

/// Walk `starts` and call `visitor` for every entry deeper than `mindepth`.
pub fn walk(env: Env, settings: Settings, starts: []const []const u8, visitor: Visitor, observer: Observer) error{OutOfMemory}!Result {
    var arena: std.heap.ArenaAllocator = .init(env.gpa);
    defer arena.deinit();
    var st: State = .init(env, arena.allocator());
    defer st.deinit();
    st.settings = settings;
    st.observer = observer;
    st.visitor = visitor;
    try st.walkAll(starts);
    return st.result;
}

pub const localeIsUtf8 = fu.localeIsUtf8;

// ------------------------------------------------------------- expressions

const Cmp = enum { lt, eq, gt };

/// "+n", "-n" or "n" as the numeric tests take it.
const Num = struct { cmp: Cmp, n: u64 };
/// The count of a time test, which may be a fraction.
const TimeNum = struct { cmp: Cmp, n: f64 };

/// `count` units in nanoseconds, kept well inside what an i128 holds.
fn nanosOf(count: f64, unit: i128) i128 {
    const x = count * @as(f64, @floatFromInt(unit));
    if (x >= 1e36) return 1_000_000_000_000_000_000_000_000_000_000_000_000;
    if (x <= -1e36) return -1_000_000_000_000_000_000_000_000_000_000_000_000;
    return @intFromFloat(x);
}

fn cmpI(op: Cmp, value: anytype, wanted: anytype) bool {
    return switch (op) {
        .lt => value < wanted,
        .eq => value == wanted,
        .gt => value > wanted,
    };
}

fn typeLetter(mode: u32) u8 {
    return switch (mode & 0o170000) {
        0o010000 => 'p',
        0o020000 => 'c',
        0o040000 => 'd',
        0o060000 => 'b',
        0o100000 => 'f',
        0o120000 => 'l',
        0o140000 => 's',
        else => 'U',
    };
}

/// One bit per type letter, so that -type's list is a mask.
fn typeBit(mode: u32) u64 {
    return @as(u64, 1) << @intCast(typeLetter(mode) - 'A');
}

const Stamp = enum { access, change, modify };

const Time = struct {
    sec: i64,
    nsec: u32,

    fn of(s: FileStat, which: Stamp) Time {
        return switch (which) {
            .access => .{ .sec = s.atime_s, .nsec = s.atime_ns },
            .change => .{ .sec = s.ctime_s, .nsec = s.ctime_ns },
            .modify => .{ .sec = s.mtime_s, .nsec = s.mtime_ns },
        };
    }

    fn nanos(t: Time) i128 {
        return @as(i128, t.sec) * std.time.ns_per_s + t.nsec;
    }
};

const day_ns: i128 = std.time.ns_per_day;
const minute_ns: i128 = std.time.ns_per_min;

const Glob = struct { pattern: []const u8, fold: bool };

const Output = struct {
    kind: enum { stdout, stderr, file },
    name: []const u8 = "",
    fd: sys.Handle = sys.invalid_handle,
    buf: std.ArrayList(u8) = .empty,
    /// Nothing more is written after a failure.
    failed: bool = false,
    failure: sys.E = .SUCCESS,
    tty: bool = false,

    /// Large enough that a big tree costs few writes.
    const limit = 65536;
};

const Exec = struct {
    argv: []const []const u8,
    /// -execdir/-okdir: run in the file's directory with "./name".
    in_dir: bool,
    ask: bool,
    batched: bool,
    /// The pending arguments of a "+" command.
    batch: std.ArrayList([]const u8) = .empty,
    batch_arena: std.heap.ArenaAllocator,
    bytes: usize = 0,
    /// The directory a pending -execdir batch belongs to.
    dir: sys.Handle = sys.invalid_handle,
    dir_id: DirId = .{},

    /// The most bytes the words of one command may take, each with its NUL:
    /// GNU's 128 KiB buffer, or less where the system allows less.
    fn limit(env: Env) usize {
        return @min(xargs.systemLimits(env).usable, 131071);
    }
};

const DirId = struct {
    dev: u64 = 0,
    ino: u64 = 0,

    fn eql(a: DirId, b: DirId) bool {
        return a.dev == b.dev and a.ino == b.ino;
    }
};

const Directive = struct {
    /// "+" and " ", which only the signed numbers (%d, %S) heed.
    plus: bool = false,
    space: bool = false,
    left: bool = false,
    zero: bool = false,
    alternate: bool = false,
    width: usize = 0,
    precision: ?usize = null,
    ch: u8,
    /// The conversion after %A, %C or %T.
    sub: u8 = 0,
};

const Piece = union(enum) {
    text: []const u8,
    directive: Directive,
    /// \c: write out what there is.
    flush,
};

const Node = union(enum) {
    both: []const *const Node,
    either: []const *const Node,
    list: []const *const Node,
    not: *const Node,
    yes,
    no,
    name: Glob,
    whole_path: Glob,
    link_name: Glob,
    regex: *regex.Searcher,
    type_in: u64,
    xtype_in: u64,
    size: struct { num: Num, unit: u64 },
    perm: struct { kind: enum { exact, all, any }, bits: u32, dir_bits: u32 },
    owner_is: u64,
    group_is: u64,
    uid: Num,
    gid: Num,
    links: Num,
    inum: Num,
    no_user,
    no_group,
    newer: struct { which: Stamp, than: i128 },
    age: struct { which: Stamp, num: TimeNum, minutes: bool, origin: i128 },
    used: TimeNum,
    same_file: DirId,
    empty,
    fstype: []const u8,
    access: u32,
    print: struct { out: *Output, end: u8 },
    printf: struct { out: *Output, pieces: []const Piece },
    ls: *Output,
    json,
    delete,
    prune,
    quit,
    exec: *Exec,
};

// ------------------------------------------------------------------ parsing

const Word = enum {
    // options
    depth,
    d,
    maxdepth,
    mindepth,
    xdev,
    mount,
    noleaf,
    ignore_readdir_race,
    noignore_readdir_race,
    follow,
    daystart,
    warn,
    nowarn,
    regextype,
    @"files0-from",
    // tests
    true,
    false,
    name,
    iname,
    path,
    wholename,
    ipath,
    iwholename,
    lname,
    ilname,
    regex,
    iregex,
    type,
    xtype,
    size,
    perm,
    user,
    group,
    uid,
    gid,
    nouser,
    nogroup,
    links,
    inum,
    samefile,
    empty,
    fstype,
    readable,
    writable,
    executable,
    context,
    newer,
    anewer,
    cnewer,
    atime,
    ctime,
    mtime,
    amin,
    cmin,
    mmin,
    used,
    // actions
    print,
    print0,
    printf,
    fprint,
    fprint0,
    fprintf,
    ls,
    fls,
    json,
    delete,
    prune,
    quit,
    exec,
    execdir,
    ok,
    okdir,
};

/// An open parenthesis (or the whole expression) being collected.
const Level = struct {
    commas: std.ArrayList(*const Node) = .empty,
    ors: std.ArrayList(*const Node) = .empty,
    ands: std.ArrayList(*const Node) = .empty,
    /// The operator still waiting for its right-hand side.
    pending: ?[]const u8 = null,
    negate: bool = false,
};

const Failed = error{ OutOfMemory, Invalid };

const Parser = struct {
    st: *State,
    a: Allocator,
    args: []const []const u8,
    i: usize = 0,
    options: CompileOptions,
    diag: *Diagnostic,
    /// The link handling in force for the reference files of later tests.
    follow: Follow,
    syntax: RegexSyntax = .emacs,
    daystart: bool = false,
    /// The predicate or operator before this one, for the hint about an
    /// unquoted pattern.
    last_token: ?[]const u8 = null,
    has_action: bool = false,
    explicit_depth: bool = false,
    has_prune: bool = false,

    fn failLines(p: *Parser, lines: []const []const u8) Failed {
        const gpa = p.st.env.gpa;
        const copy = try gpa.alloc([]const u8, lines.len);
        // Filled as it goes, so that `Diagnostic.deinit` frees a partial copy.
        for (copy) |*line| line.* = "";
        p.diag.lines = copy;
        for (lines, copy) |line, *kept| kept.* = try gpa.dupe(u8, line);
        return error.Invalid;
    }

    fn fail(p: *Parser, comptime fmt: []const u8, values: anytype) Failed {
        return p.failLines(&.{try std.fmt.allocPrint(p.a, fmt, values)});
    }

    fn quoted(p: *Parser, text: []const u8) Allocator.Error![]const u8 {
        return quoteMsg(p.a, text, p.options.utf8);
    }

    fn node(p: *Parser, value: Node) Allocator.Error!*const Node {
        const n = try p.a.create(Node);
        n.* = value;
        return n;
    }

    fn joined(p: *Parser, items: []const *const Node, comptime tag: std.meta.Tag(Node)) Allocator.Error!*const Node {
        if (items.len == 1) return items[0];
        return p.node(@unionInit(Node, @tagName(tag), items));
    }

    fn closeOr(p: *Parser, level: *Level) Allocator.Error!void {
        try level.ors.append(p.a, try p.joined(level.ands.items, .both));
        level.ands = .empty;
    }

    fn closeComma(p: *Parser, level: *Level) Allocator.Error!void {
        try p.closeOr(level);
        try level.commas.append(p.a, try p.joined(level.ors.items, .either));
        level.ors = .empty;
    }

    fn finish(p: *Parser, level: *Level) Allocator.Error!*const Node {
        try p.closeComma(level);
        return p.joined(level.commas.items, .list);
    }

    fn operand(p: *Parser, level: *Level, value: *const Node) Allocator.Error!void {
        const n = if (level.negate) try p.node(.{ .not = value }) else value;
        try level.ands.append(p.a, n);
        level.negate = false;
        level.pending = null;
    }

    /// An explicit stack, so that no number of parentheses or negations can
    /// overflow the real one.
    fn parse(p: *Parser) Failed!*const Node {
        var stack: std.ArrayList(Level) = .empty;
        try stack.append(p.a, .{});
        while (p.i < p.args.len) {
            const tok = p.args[p.i];
            p.i += 1;
            const level = &stack.items[stack.items.len - 1];
            const is = std.mem.eql;
            const is_and = is(u8, tok, "-a") or is(u8, tok, "-and");
            const is_or = is(u8, tok, "-o") or is(u8, tok, "-or");
            const is_comma = is(u8, tok, ",");
            if (is_and or is_or or is_comma) {
                if (level.pending != null or level.ands.items.len == 0 and level.ors.items.len == 0 and level.commas.items.len == 0)
                    return p.fail("invalid expression; you have used a binary operator '{s}' with nothing before it.", .{tok});
                if (is_or) try p.closeOr(level);
                if (is_comma) try p.closeComma(level);
                level.pending = tok;
            } else if (is(u8, tok, "!") or is(u8, tok, "-not")) {
                level.negate = !level.negate;
                level.pending = tok;
            } else if (is(u8, tok, "(")) {
                try stack.append(p.a, .{});
            } else if (is(u8, tok, ")")) {
                if (level.pending) |op| return p.fail("expected an expression between '{s}' and ')'", .{op});
                if (stack.items.len == 1) return p.fail("you have too many ')'", .{});
                if (level.ands.items.len == 0) return p.fail("invalid expression; empty parentheses are not allowed.", .{});
                const inner = try p.finish(level);
                _ = stack.pop();
                try p.operand(&stack.items[stack.items.len - 1], inner);
            } else {
                try p.operand(level, try p.primary(tok));
            }
            p.last_token = tok;
        }
        const level = &stack.items[stack.items.len - 1];
        if (level.pending) |op| {
            // GNU says less once there is an action.
            if (p.has_action) return p.fail("invalid expression", .{});
            return p.fail("expected an expression after '{s}'", .{op});
        }
        if (stack.items.len > 1) {
            if (std.mem.eql(u8, p.args[p.args.len - 1], "("))
                return p.fail("invalid expression; expected to find a ')' but didn't see one. Perhaps you need an extra predicate after '('", .{});
            return p.fail("invalid expression; I was expecting to find a ')' somewhere but did not see one.", .{});
        }
        if (p.st.has_delete and p.has_prune and !p.explicit_depth)
            return p.fail("The -delete action automatically turns on -depth, but -prune does nothing when -depth is in effect.  If you want to carry on anyway, just explicitly use the -depth option.", .{});

        const whole: ?*const Node = if (level.ands.items.len == 0) null else try p.finish(level);
        if (p.has_action) return whole orelse p.node(.yes);
        const print = try p.node(.{ .print = .{ .out = &p.st.stdout, .end = '\n' } });
        const w = whole orelse return print;
        const pair = try p.a.alloc(*const Node, 2);
        pair[0] = w;
        pair[1] = print;
        return p.node(.{ .both = pair });
    }

    fn argument(p: *Parser, predicate: []const u8) Failed![]const u8 {
        if (p.i >= p.args.len) return p.fail("missing argument to `{s}'", .{predicate});
        defer p.i += 1;
        return p.args[p.i];
    }

    fn badArgument(p: *Parser, value: []const u8, predicate: []const u8) Failed {
        return p.fail("invalid argument `{s}' to `{s}'", .{ value, predicate });
    }

    fn unknown(p: *Parser, tok: []const u8) Failed {
        return p.fail("unknown predicate `{s}'", .{tok});
    }

    fn primary(p: *Parser, tok: []const u8) Failed!*const Node {
        if (tok.len == 0 or tok[0] != '-') {
            const first = try std.fmt.allocPrint(p.a, "paths must precede expression: `{s}'", .{tok});
            var err: sys.E = .SUCCESS;
            if (p.last_token) |t| if (tok.len > 0 and sys.fileStat(tok, true, &err) != null) {
                return p.failLines(&.{ first, try std.fmt.allocPrint(p.a, "possible unquoted pattern after predicate `{s}'?", .{t}) });
            };
            return p.failLines(&.{first});
        }
        if (tok.len == 8 and std.mem.startsWith(u8, tok, "-newer")) return p.newerXY(tok);
        const word = std.meta.stringToEnum(Word, tok[1..]) orelse return p.unknown(tok);
        const st = p.st;
        const settings = &st.settings;
        switch (word) {
            .depth, .d => {
                settings.depth_first = true;
                p.explicit_depth = true;
            },
            .maxdepth => settings.maxdepth = try p.depthValue(tok),
            .mindepth => settings.mindepth = try p.depthValue(tok),
            .xdev, .mount => settings.xdev = true,
            .noleaf, .warn, .nowarn => {},
            .ignore_readdir_race => settings.ignore_race = true,
            .noignore_readdir_race => settings.ignore_race = false,
            .follow => {
                settings.follow = .logical;
                p.follow = .logical;
            },
            .daystart => p.daystart = true,
            .regextype => {
                const v = try p.argument(tok);
                p.syntax = RegexSyntax.parse(v) orelse return p.fail("Unknown regular expression type {s}; valid types are {s}.", .{ try p.quoted(v), if (p.options.utf8) comptime quote.curlyMarks("'findutils-default', 'ed', 'emacs', 'gnu-awk', 'grep', 'posix-awk', 'awk', 'posix-basic', 'posix-egrep', 'egrep', 'posix-extended', 'posix-minimal-basic', 'sed'") else "'findutils-default', 'ed', 'emacs', 'gnu-awk', 'grep', 'posix-awk', 'awk', 'posix-basic', 'posix-egrep', 'egrep', 'posix-extended', 'posix-minimal-basic', 'sed'" });
            },
            .@"files0-from" => {
                if (!p.options.files0_from) return p.unknown(tok);
                st.files0_from = try p.a.dupe(u8, try p.argument(tok));
            },
            .print, .print0 => {
                p.has_action = true;
                return p.node(.{ .print = .{ .out = &st.stdout, .end = if (word == .print) '\n' else 0 } });
            },
            .fprint, .fprint0 => {
                p.has_action = true;
                const out = try p.output(try p.argument(tok));
                return p.node(.{ .print = .{ .out = out, .end = if (word == .fprint) '\n' else 0 } });
            },
            .printf => {
                p.has_action = true;
                const pieces = try p.format(try p.argument(tok));
                return p.node(.{ .printf = .{ .out = &st.stdout, .pieces = pieces } });
            },
            .fprintf => {
                p.has_action = true;
                const file = try p.argument(tok);
                if (p.i >= p.args.len) return p.badArgument(file, tok);
                const out = try p.output(file);
                const pieces = try p.format(try p.argument(tok));
                return p.node(.{ .printf = .{ .out = out, .pieces = pieces } });
            },
            .ls => {
                p.has_action = true;
                return p.node(.{ .ls = &st.stdout });
            },
            .fls => {
                p.has_action = true;
                return p.node(.{ .ls = try p.output(try p.argument(tok)) });
            },
            .json => {
                p.has_action = true;
                return p.node(.json);
            },
            .delete => {
                p.has_action = true;
                st.has_delete = true;
                settings.depth_first = true;
                return p.node(.delete);
            },
            .prune => {
                p.has_prune = true;
                return p.node(.prune);
            },
            .quit => return p.node(.quit),
            .exec, .execdir, .ok, .okdir => {
                p.has_action = true;
                return p.command(tok, word);
            },
            else => {
                return p.testNode(tok, word);
            },
        }
        return p.node(.yes);
    }

    fn testNode(p: *Parser, tok: []const u8, word: Word) Failed!*const Node {
        switch (word) {
            .true => return p.node(.yes),
            .false => return p.node(.no),
            .nouser => return p.node(.no_user),
            .nogroup => return p.node(.no_group),
            .empty => return p.node(.empty),
            .readable => return p.node(.{ .access = 4 }),
            .writable => return p.node(.{ .access = 2 }),
            .executable => return p.node(.{ .access = 1 }),
            else => {},
        }
        const v = try p.argument(tok);
        const st = p.st;
        switch (word) {
            .name, .iname => return p.node(.{ .name = try p.glob(v, word == .iname) }),
            .path, .wholename, .ipath, .iwholename => {
                if (std.mem.endsWith(u8, v, "/")) {
                    const start = for (p.options.starts) |a| {
                        if (std.mem.eql(u8, a, v)) break true;
                    } else false;
                    if (!start) st.observer.emit(.{ .warning = try std.fmt.allocPrint(p.a, "warning: {s} {s} will not match anything because it ends with /.", .{ tok, v }) });
                }
                return p.node(.{ .whole_path = try p.glob(v, word == .ipath or word == .iwholename) });
            },
            .lname, .ilname => return p.node(.{ .link_name = try p.glob(v, word == .ilname) }),
            .regex, .iregex => {
                var failure: fu.RegexFailure = .{ .text = "" };
                const re = fu.compileRegexIn(p.a, v, p.syntax, word == .iregex, true, p.options.utf8, &failure) catch |e| switch (e) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.BadRegex => return p.fail("failed to compile regular expression '{s}': {s}", .{ v, failure.text }),
                };
                const searcher = try p.a.create(regex.Searcher);
                try p.st.searchers.ensureUnusedCapacity(p.a, 1);
                searcher.* = try rx.searcher(re, p.st.env.gpa);
                p.st.searchers.appendAssumeCapacity(searcher);
                return p.node(.{ .regex = searcher });
            },
            .type, .xtype => {
                const mask = try p.typeList(tok, v);
                return p.node(if (word == .type) .{ .type_in = mask } else .{ .xtype_in = mask });
            },
            .size => return p.sizeTest(v),
            .perm => return p.permTest(v),
            .user => {
                if (st.users().userByName(v)) |u| return p.node(.{ .owner_is = u.uid });
                const id = numparse.parseInt(u64, v, 10) catch null;
                if (id == null or v[0] == '-') return p.fail("invalid user name or UID argument to -user: {s}", .{try p.quoted(v)});
                return p.node(.{ .owner_is = id.? });
            },
            .group => {
                if (st.users().groupByName(v)) |g| return p.node(.{ .group_is = g.gid });
                const id = numparse.parseInt(u64, v, 10) catch null;
                if (id == null or v[0] == '-') return p.fail("invalid group name or GID argument to -group: {s}", .{try p.quoted(v)});
                return p.node(.{ .group_is = id.? });
            },
            .uid, .gid, .links, .inum => {
                const num = p.number(v) catch |e| switch (e) {
                    error.Overflow, error.NotANumber => return p.fail("non-numeric argument to {s}: {s}", .{ tok, try p.quoted(v) }),
                };
                return p.node(switch (word) {
                    .uid => .{ .uid = num },
                    .gid => .{ .gid = num },
                    .links => .{ .links = num },
                    else => .{ .inum = num },
                });
            },
            .atime, .ctime, .mtime, .amin, .cmin, .mmin => {
                const num = timeValue(v) orelse return p.badArgument(v, tok);
                if (std.math.isNan(num.n)) return p.notANumber();
                return p.node(.{ .age = .{
                    .which = switch (tok[1]) {
                        'a' => .access,
                        'c' => .change,
                        else => .modify,
                    },
                    .num = num,
                    .minutes = word == .amin or word == .cmin or word == .mmin,
                    .origin = p.origin(),
                } });
            },
            .used => {
                const rest = if (v.len > 0 and (v[0] == '+' or v[0] == '-')) v[1..] else v;
                if (rest.len == 0) return p.fail("Invalid argument {s} to -used", .{v});
                const num = timeValue(v) orelse return p.fail("Invalid argument {s} to -used", .{v});
                if (std.math.isNan(num.n)) return p.notANumber();
                return p.node(.{ .used = num });
            },
            .newer, .anewer, .cnewer => {
                const s = try p.reference(v);
                return p.node(.{ .newer = .{
                    .which = switch (word) {
                        .anewer => .access,
                        .cnewer => .change,
                        else => .modify,
                    },
                    .than = Time.of(s, .modify).nanos(),
                } });
            },
            .samefile => {
                const s = try p.reference(v);
                return p.node(.{ .same_file = .{ .dev = dirat.devOf(s), .ino = s.ino } });
            },
            .fstype => return p.node(.{ .fstype = try p.a.dupe(u8, v) }),
            .context => return p.fail("invalid predicate -context: SELinux is not enabled.", .{}),
            else => unreachable,
        }
    }

    fn glob(p: *Parser, pattern: []const u8, fold: bool) Allocator.Error!Glob {
        return .{ .pattern = try p.a.dupe(u8, pattern), .fold = fold };
    }

    fn depthValue(p: *Parser, tok: []const u8) Failed!i64 {
        const v = try p.argument(tok);
        if (allDigits(v)) {
            if (std.fmt.parseInt(i32, v, 10)) |n| return n else |_| {}
            return p.fail("{s}: Numerical result out of range", .{v});
        }
        return p.fail("Expected a positive decimal integer argument to {s}, but got {s}", .{ tok, try p.quoted(v) });
    }

    fn number(_: *Parser, v: []const u8) error{ NotANumber, Overflow }!Num {
        var rest = v;
        var cmp: Cmp = .eq;
        if (v.len > 0 and (v[0] == '+' or v[0] == '-')) {
            cmp = if (v[0] == '+') .gt else .lt;
            rest = v[1..];
        }
        if (!allDigits(rest)) return error.NotANumber;
        const n = std.fmt.parseInt(u64, rest, 10) catch return error.Overflow;
        return .{ .cmp = cmp, .n = @intCast(n) };
    }

    fn notANumber(p: *Parser) Failed {
        return p.fail("invalid not-a-number argument: `nan'", .{});
    }

    /// The argument of a time test: a sign and a number as `strtod` reads it.
    fn timeValue(v: []const u8) ?TimeNum {
        var rest = v;
        var cmp: Cmp = .eq;
        if (v.len > 0 and (v[0] == '+' or v[0] == '-')) {
            cmp = if (v[0] == '+') .gt else .lt;
            rest = v[1..];
        }
        rest = std.mem.trimStart(u8, rest, " \t\n\x0b\x0c\r");
        if (std.mem.indexOfScalar(u8, rest, '_') != null) return null;
        return .{ .cmp = cmp, .n = std.fmt.parseFloat(f64, rest) catch return null };
    }

    fn typeList(p: *Parser, tok: []const u8, v: []const u8) Failed!u64 {
        if (v.len == 0) return p.fail("Arguments to {s} should contain at least one letter", .{tok});
        var mask: u64 = 0;
        var i: usize = 0;
        while (true) {
            const c = v[i];
            if (c == 'D') return p.fail("{s} D is not supported because Solaris doors are not supported on the platform find was compiled on.", .{tok});
            if (std.mem.indexOfScalar(u8, "bcdpfls", c) == null) return p.fail("Unknown argument to {s}: {c}", .{ tok, c });
            mask |= @as(u64, 1) << @intCast(c - 'A');
            i += 1;
            if (i == v.len) return mask;
            if (v[i] != ',') return p.fail("Must separate multiple arguments to {s} using: ','", .{tok});
            i += 1;
            if (i == v.len) return p.fail("Last file type in list argument to {s} is missing, i.e., list is ending on: ','", .{tok});
        }
    }

    fn sizeTest(p: *Parser, v: []const u8) Failed!*const Node {
        if (v.len == 0) return p.fail("invalid null argument to -size", .{});
        const units = "bcwkMG";
        const start: usize = @intFromBool(v[0] == '+' or v[0] == '-');
        var end = start;
        while (end < v.len and std.ascii.isDigit(v[end])) end += 1;
        if (end == start) {
            const c = if (start < v.len) v[start] else v[0];
            if (std.mem.indexOfScalar(u8, units, c) == null) return p.fail("invalid -size type `{c}'", .{c});
            return p.fail("Invalid argument `{s}' to -size", .{v});
        }
        var unit: u64 = 512;
        if (end < v.len) {
            if (end + 1 != v.len) return p.fail("Invalid argument `{s}' to -size", .{v});
            unit = switch (v[end]) {
                'b' => 512,
                'c' => 1,
                'w' => 2,
                'k' => 1 << 10,
                'M' => 1 << 20,
                'G' => 1 << 30,
                else => return p.fail("invalid -size type `{c}'", .{v[end]}),
            };
        }
        const num = p.number(v[0..end]) catch return p.fail("Invalid argument `{s}' to -size", .{v});
        return p.node(.{ .size = .{ .num = num, .unit = unit } });
    }

    fn permTest(p: *Parser, v: []const u8) Failed!*const Node {
        var rest = v;
        var kind: @FieldType(@FieldType(Node, "perm"), "kind") = .exact;
        if (v.len > 0 and (v[0] == '-' or v[0] == '/')) {
            kind = if (v[0] == '-') .all else .any;
            rest = v[1..];
        }
        const old_plus = kind == .exact and rest.len > 1 and rest[0] == '+' and std.ascii.isDigit(rest[1]);
        // "X" means execute permission for directories only (no file has any
        // to begin with), so the two kinds are asked for different bits.
        const bits = (if (old_plus) null else modemod.apply(rest, 0, false, 0)) orelse
            return p.fail("invalid mode {s}", .{try p.quoted(v)});
        const dir_bits = modemod.apply(rest, 0, true, 0) orelse bits;
        if (kind == .any and bits == 0 and dir_bits == 0) {
            p.st.observer.emit(.{ .warning = try std.fmt.allocPrint(p.a, "warning: you have specified a mode pattern {s} (which is equivalent to /000). The meaning of -perm /000 has now been changed to be consistent with -perm -000; that is, while it used to match no files, it now matches all files.", .{v}) });
        }
        return p.node(.{ .perm = .{ .kind = kind, .bits = bits, .dir_bits = dir_bits } });
    }

    /// The file named by -newer, -samefile and the like.
    fn reference(p: *Parser, name: []const u8) Failed!FileStat {
        var err: sys.E = .SUCCESS;
        const found = if (name.len == 0) null else sys.fileStat(name, p.follow == .logical, &err);
        if (name.len == 0) err = .NOENT;
        return found orelse p.fail("{s}: {s}", .{ try p.quoted(name), sys.errnoText(err) });
    }

    /// What the age tests count back from: now, or with -daystart the
    /// beginning of tomorrow.
    fn origin(p: *Parser) i128 {
        const now = p.st.now;
        if (!p.daystart) return @as(i128, now.sec) * std.time.ns_per_s + now.nsec;
        const zone = p.st.timeZone();
        const tm = tzmod.localtime(zone, now.sec);
        return @as(i128, tzmod.mktime(zone, tm.year, @as(i64, tm.mon) - 1, @as(i64, tm.mday) + 1, 0, 0, 0)) * std.time.ns_per_s;
    }

    fn newerXY(p: *Parser, tok: []const u8) Failed!*const Node {
        const v = try p.argument(tok);
        const x = tok[6];
        const y = tok[7];
        const valid = std.mem.indexOfScalar(u8, "aBcm", x) != null and std.mem.indexOfScalar(u8, "aBcmt", y) != null;
        const invalid = try std.fmt.allocPrint(p.a, "invalid predicate `{s}'", .{tok});
        if (!valid) return p.failLines(&.{invalid});
        if (x == 'B' or y == 'B') return p.failLines(&.{ "This system does not provide a way to find the birth time of a file.", invalid });
        const stamps = struct {
            fn of(c: u8) Stamp {
                return switch (c) {
                    'a' => .access,
                    'c' => .change,
                    else => .modify,
                };
            }
        };
        const than: i128 = if (y == 't') blk: {
            const when = datetime.parse(p.st.env.gpa, p.st.env.io, v, p.st.now, p.st.timeZone()) orelse
                return p.fail("I cannot figure out how to interpret {s} as a date or time", .{try p.quoted(v)});
            break :blk @as(i128, when.sec) * std.time.ns_per_s + when.nsec;
        } else Time.of(try p.reference(v), stamps.of(y)).nanos();
        return p.node(.{ .newer = .{ .which = stamps.of(x), .than = than } });
    }

    /// The destination of -fprint and friends, opened while compiling so that
    /// it is emptied even when nothing matches.
    fn output(p: *Parser, name: []const u8) Failed!*Output {
        const st = p.st;
        if (std.mem.eql(u8, name, "/dev/stdout")) return &st.stdout;
        if (std.mem.eql(u8, name, "/dev/stderr")) return &st.stderr;
        for (st.files.items) |out| if (std.mem.eql(u8, out.name, name)) return out;
        const out = try p.a.create(Output);
        out.* = .{ .kind = .file, .name = try p.a.dupe(u8, name) };
        try st.files.ensureUnusedCapacity(p.a, 1);
        var err: sys.E = .NOENT;
        const fd = if (name.len == 0) null else sys.openFd(name, sys.O.WRONLY | sys.O.CREAT | sys.O.TRUNC, 0o666, &err);
        out.fd = fd orelse return p.fail("{s}: {s}", .{ try p.quoted(name), sys.errnoText(err) });
        st.files.appendAssumeCapacity(out);
        return out;
    }

    fn command(p: *Parser, tok: []const u8, word: Word) Failed!*const Node {
        const in_dir = word == .execdir or word == .okdir;
        const ask = word == .ok or word == .okdir;
        if (in_dir) try p.checkPath(tok);
        const first = p.i;
        var batched = false;
        while (true) : (p.i += 1) {
            if (p.i >= p.args.len) return p.fail("missing argument to `{s}'", .{tok});
            const a = p.args[p.i];
            if (std.mem.eql(u8, a, ";")) break;
            // "+" ends the command only right after the file names.
            if (!ask and std.mem.eql(u8, a, "+") and p.i > first and std.mem.indexOf(u8, p.args[p.i - 1], "{}") != null) {
                batched = true;
                break;
            }
        }
        var words = p.args[first..p.i];
        p.i += 1;
        if (words.len == 0) return p.badArgument(";", tok);
        if (batched) {
            var holders: usize = 0;
            for (words) |w| holders += @intFromBool(std.mem.indexOf(u8, w, "{}") != null);
            if (holders > 1) return p.fail("Only one instance of {{}} is supported with -exec ... +", .{});
            const last = words[words.len - 1];
            if (!std.mem.eql(u8, last, "{}")) return p.fail("In '{s} ... {{}} +' the '{{}}' must appear by itself, but you specified '{s}'", .{ tok, last });
            words = words[0 .. words.len - 1];
        }
        const argv = try p.a.alloc([]const u8, words.len);
        for (words, argv) |w, *copy| copy.* = try p.a.dupe(u8, w);
        const exec = try p.a.create(Exec);
        exec.* = .{ .argv = argv, .in_dir = in_dir, .ask = ask, .batched = batched, .batch_arena = .init(p.st.env.gpa) };
        try p.st.execs.append(p.a, exec);
        if (ask) p.st.has_prompt = true;
        if (in_dir) p.st.has_execdir = true;
        return p.node(.{ .exec = exec });
    }

    /// A relative PATH entry would let the searched tree supply the program
    /// that -execdir runs inside it.
    fn checkPath(p: *Parser, tok: []const u8) Failed!void {
        const path = p.st.env.getenv("PATH") orelse return;
        const windows = builtin.os.tag == .windows;
        var entries = std.mem.splitScalar(u8, path, if (windows) ';' else ':');
        while (entries.next()) |entry| {
            if (entry.len == 0 or std.mem.eql(u8, entry, "."))
                return p.fail("The current directory is included in the PATH environment variable, which is insecure in combination with the {s} action of find.  Please remove the current directory from your $PATH (that is, remove \".\", doubled colons, or leading or trailing colons)", .{tok});
            const absolute = if (windows) std.fs.path.isAbsoluteWindows(std.mem.trim(u8, entry, "\"")) else entry[0] == '/';
            if (!absolute)
                return p.fail("The relative path {s} is included in the PATH environment variable, which is insecure in combination with the {s} action of find.  Please remove that entry from $PATH", .{ try p.quoted(entry), tok });
        }
    }

    /// Split a -printf format into text and directives.
    fn format(p: *Parser, fmt: []const u8) Failed![]const Piece {
        var pieces: std.ArrayList(Piece) = .empty;
        var text: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < fmt.len) {
            const c = fmt[i];
            i += 1;
            if (c == '\\') {
                if (i == fmt.len) {
                    p.st.observer.emit(.{ .warning = "warning: escape `\\' followed by nothing at all" });
                    try text.append(p.a, '\\');
                    break;
                }
                const e = fmt[i];
                i += 1;
                switch (e) {
                    'a' => try text.append(p.a, 7),
                    'b' => try text.append(p.a, 8),
                    'f' => try text.append(p.a, 12),
                    'n' => try text.append(p.a, '\n'),
                    'r' => try text.append(p.a, '\r'),
                    't' => try text.append(p.a, '\t'),
                    'v' => try text.append(p.a, 11),
                    '\\' => try text.append(p.a, '\\'),
                    'c' => {
                        if (text.items.len > 0) try pieces.append(p.a, .{ .text = text.items });
                        try pieces.append(p.a, .flush);
                        return pieces.items;
                    },
                    '0'...'7' => {
                        var value: u32 = e - '0';
                        var digits: usize = 1;
                        while (digits < 3 and i < fmt.len and fmt[i] >= '0' and fmt[i] <= '7') : (digits += 1) {
                            value = value * 8 + (fmt[i] - '0');
                            i += 1;
                        }
                        try text.append(p.a, @truncate(value));
                    },
                    else => {
                        p.st.observer.emit(.{ .warning = try std.fmt.allocPrint(p.a, "warning: unrecognized escape `\\{c}'", .{e}) });
                        try text.appendSlice(p.a, &.{ '\\', e });
                    },
                }
                continue;
            }
            if (c != '%') {
                try text.append(p.a, c);
                continue;
            }
            const from = i - 1;
            var d: Directive = .{ .ch = 0 };
            while (i < fmt.len) : (i += 1) switch (fmt[i]) {
                '-' => d.left = true,
                '0' => d.zero = true,
                '#' => d.alternate = true,
                '+' => d.plus = true,
                ' ' => d.space = true,
                else => break,
            };
            d.width = scanCount(fmt, &i);
            if (i < fmt.len and fmt[i] == '.') {
                i += 1;
                d.precision = scanCount(fmt, &i);
            }
            if (i == fmt.len) return p.fail("error: % at end of format string", .{});
            d.ch = fmt[i];
            i += 1;
            if (d.ch == '%') {
                try text.appendSlice(p.a, if (i - from == 2) "%" else fmt[from .. i - 1]);
                continue;
            }
            if (d.ch == 'A' or d.ch == 'C' or d.ch == 'T') {
                if (i == fmt.len) {
                    p.st.observer.emit(.{ .warning = try std.fmt.allocPrint(p.a, "warning: format directive `%{c}' should be followed by another character", .{d.ch}) });
                    try text.appendSlice(p.a, fmt[from..i]);
                    continue;
                }
                d.sub = fmt[i];
                i += 1;
            } else if (std.mem.indexOfScalar(u8, "{[(", d.ch) != null) {
                return p.fail("error: the format directive `%{c}' is reserved for future use", .{d.ch});
            } else if (std.mem.indexOfScalar(u8, "abcdDfFgGhHiklmMnpPsStuUyYZ", d.ch) == null) {
                p.st.observer.emit(.{ .warning = try std.fmt.allocPrint(p.a, "warning: unrecognized format directive `%{c}'", .{d.ch}) });
                try text.appendSlice(p.a, fmt[from..i]);
                continue;
            }
            if (text.items.len > 0) {
                try pieces.append(p.a, .{ .text = text.items });
                text = .empty;
            }
            try pieces.append(p.a, .{ .directive = d });
        }
        if (text.items.len > 0) try pieces.append(p.a, .{ .text = text.items });
        return pieces.items;
    }
};

/// A field width or precision, kept within what an int would hold.
fn scanCount(fmt: []const u8, i: *usize) usize {
    var n: usize = 0;
    while (i.* < fmt.len and std.ascii.isDigit(fmt[i.*])) : (i.* += 1) {
        n = @min(n * 10 + (fmt[i.*] - '0'), std.math.maxInt(i32));
    }
    return n;
}

fn allDigits(s: []const u8) bool {
    for (s) |c| if (!std.ascii.isDigit(c)) return false;
    return s.len > 0;
}

// -------------------------------------------------------------------- paths

/// The last component, keeping one trailing slash where there were any.
fn baseOf(path: []const u8) []const u8 {
    var end = path.len;
    while (end > 0 and winpath.isSep(path[end - 1])) end -= 1;
    if (end == 0) return path[0..@min(path.len, 1)];
    const start = if (winpath.lastSep(path[0..end])) |i| i + 1 else 0;
    return path[start..@min(end + 1, path.len)];
}

/// What -execdir passes for `path`: "./name", and "/" for the root itself.
fn inDirName(a: Allocator, path: []const u8) Allocator.Error![]const u8 {
    const base = baseOf(path);
    if (base.len == 1 and winpath.isSep(base[0])) return a.dupe(u8, base);
    return std.fmt.allocPrint(a, "./{s}", .{base});
}

/// What -printf %h shows: everything before the last component.
fn dirnameOf(path: []const u8) []const u8 {
    var end = path.len;
    while (end > 0 and winpath.isSep(path[end - 1])) end -= 1;
    if (end > 1) return if (winpath.lastSep(path[0..end])) |i| path[0..i] else ".";
    // Slashes only, or one character and slashes ("a//" gives "a/"), which
    // GNU does not trim.
    if (winpath.lastSep(path)) |i| return path[0..i];
    return ".";
}

/// What -name matches against: the last component without trailing slashes.
fn matchName(path: []const u8) []const u8 {
    const base = baseOf(path);
    var end = base.len;
    while (end > 1 and winpath.isSep(base[end - 1])) end -= 1;
    return base[0..end];
}

fn currentTime(io: Io) datetime.Timespec {
    const ns = Io.Timestamp.now(io, .real).nanoseconds;
    return .{
        .sec = @intCast(@divFloor(ns, std.time.ns_per_s)),
        .nsec = @intCast(@mod(ns, std.time.ns_per_s)),
    };
}

// ----------------------------------------------------------------- the walk

/// What is known about the entry being looked at.
const Current = struct {
    depth: i64 = 0,
    /// The open directory holding the entry; null for a start point.
    parent: ?*dirat.Level = null,
    /// Where the entry's name begins in the path.
    name_at: usize = 0,
    path_len: usize = 0,
    /// The type from the directory listing (0: not known).
    dtype: u8 = 0,
    followed: ?FileStat = null,
    own: ?FileStat = null,
    /// A failure to examine the entry has been reported.
    reported: bool = false,
    pruned: bool = false,
    /// Following the link failed with more than "no such file": nothing is
    /// known about the entry but its name.
    broken: bool = false,
};

/// A directory being walked. Heap-allocated: `level` must not move.
const Frame = struct {
    level: dirat.Level,
    entries: []sys.RawEntry = &.{},
    index: usize = 0,
    failure: ?sys.E = null,
    dir: Current,
};

const State = struct {
    env: Env,
    /// Lives as long as the compiled expression.
    arena: Allocator,
    observer: Observer = .none,
    visitor: ?Visitor = null,
    settings: Settings = .{},
    utf8: bool = false,
    now: datetime.Timespec = .{ .sec = 0, .nsec = 0 },

    root: *const Node = &.yes,
    files0_from: ?[]const u8 = null,
    has_prompt: bool = false,
    has_delete: bool = false,
    has_execdir: bool = false,
    stdout: Output = .{ .kind = .stdout },
    stderr: Output = .{ .kind = .stderr },
    files: std.ArrayList(*Output) = .empty,
    execs: std.ArrayList(*Exec) = .empty,
    searchers: std.ArrayList(*regex.Searcher) = .empty,

    writer: ?*Io.Writer = null,
    options: RunOptions = .{},
    result: Result = .{},
    quit: bool = false,

    path: std.ArrayList(u8) = .empty,
    start: []const u8 = "",
    cur: Current = .{},
    root_dev: u64 = 0,
    stack: std.ArrayList(*Frame) = .empty,
    /// The parent directory of the start point, for -execdir.
    start_dir: sys.Handle = sys.invalid_handle,
    /// Scratch space for one formatted value.
    scratch: std.ArrayList(u8) = .empty,
    cleaned: std.ArrayList(u8) = .empty,
    link: std.ArrayList(u8) = .empty,

    user_db: ?userdb.Db = null,
    zone: ?tzmod.Zone = null,
    mounts: ?fu.Mounts = null,
    locale_loaded: bool = false,
    locale: ?*const localedata.Time = null,
    owner_cache: owners.Cache = .{},

    fn init(env: Env, arena: Allocator) State {
        return .{ .env = env, .arena = arena };
    }

    fn deinit(st: *State) void {
        const gpa = st.env.gpa;
        for (st.files.items) |out| {
            _ = sys.closeFd(out.fd);
            out.buf.deinit(gpa);
        }
        st.files.items.len = 0;
        for (st.execs.items) |exec| {
            if (exec.dir != sys.invalid_handle) _ = sys.closeFd(exec.dir);
            exec.batch.deinit(gpa);
            exec.batch_arena.deinit();
        }
        st.execs.items.len = 0;
        for (st.searchers.items) |searcher| searcher.deinit();
        st.searchers.items.len = 0;
        st.stdout.buf.deinit(gpa);
        st.stderr.buf.deinit(gpa);
        st.path.deinit(gpa);
        st.scratch.deinit(gpa);
        st.cleaned.deinit(gpa);
        st.link.deinit(gpa);
        st.unwind();
        st.stack.deinit(gpa);
        if (st.user_db) |*db| db.deinit();
        if (st.zone) |*z| z.deinit();
        st.owner_cache.deinit();
    }

    fn users(st: *State) *userdb.Db {
        if (st.user_db == null) st.user_db = userdb.Db.load(st.env.gpa, st.env.io);
        return &st.user_db.?;
    }

    fn timeZone(st: *State) *tzmod.Zone {
        if (st.zone == null) st.zone = tzmod.load(st.env.gpa, st.env.io, st.env.getenv("TZ"));
        return &st.zone.?;
    }

    fn localTime(st: *State, sec: i64) tzmod.Tm {
        if (!st.locale_loaded) {
            st.locale_loaded = true;
            st.locale = localedata.time(st.env.io, st.arena, st.env.environ);
        }
        var tm = tzmod.localtime(st.timeZone(), sec);
        tm.locale = st.locale;
        return tm;
    }

    fn fsType(st: *State, s: FileStat) Allocator.Error![]const u8 {
        if (st.mounts == null) st.mounts = try fu.Mounts.load(st.arena);
        return st.mounts.?.fsType(dirat.devOf(s));
    }

    // -------- reporting and output

    /// Report a problem, after the output that led up to it.
    fn report(st: *State, event: Event) void {
        st.flush(&st.stdout);
        st.observer.emit(event);
    }

    fn pathError(st: *State, path: []const u8, e: sys.E) void {
        st.report(.{ .path_error = .{ .path = path, .text = sys.errnoText(e) } });
        st.result.exit_status = 1;
    }

    /// `pathError` for the current entry, unless it merely vanished and that
    /// is to be ignored.
    fn entryError(st: *State, e: sys.E) void {
        if (st.cur.broken) return;
        if (st.cur.reported) return;
        st.cur.reported = true;
        if (st.settings.ignore_race and e == .NOENT) return;
        st.pathError(st.path.items, e);
    }

    fn flush(st: *State, out: *Output) void {
        const bytes = out.buf.items;
        if (bytes.len == 0) return;
        defer out.buf.clearRetainingCapacity();
        if (out.failed and out.kind != .stderr) return;
        switch (out.kind) {
            .stdout => {
                const w = st.writer orelse return;
                w.writeAll(bytes) catch return st.stdoutFailed();
                w.flush() catch return st.stdoutFailed();
            },
            .stderr => {
                const w = st.options.stderr orelse return;
                w.writeAll(bytes) catch {
                    st.result.exit_status = 1;
                    return;
                };
                w.flush() catch {
                    st.result.exit_status = 1;
                };
            },
            .file => if (sys.writeAllFd(out.fd, bytes)) |e| {
                out.failed = true;
                out.failure = e;
            },
        }
    }

    fn stdoutFailed(st: *State) void {
        st.stdout.failed = true;
        st.result.write_failed = true;
        st.result.exit_status = 1;
    }

    /// An action has added to `out`.
    fn wrote(st: *State, out: *Output) void {
        if (out.kind == .stderr or out.buf.items.len > Output.limit) st.flush(out);
    }

    fn finishOutputs(st: *State) void {
        st.flush(&st.stdout);
        for (st.files.items) |out| {
            st.flush(out);
            // Some file systems only report a failed write on close.
            if (!out.failed) {
                var err: sys.E = .SUCCESS;
                if (sys.dupFd(out.fd, &err)) |copy| {
                    if (sys.closeFd(copy)) |e| {
                        out.failed = true;
                        out.failure = e;
                    }
                }
            }
            if (out.failed) {
                st.report(.{ .output_failed = .{ .path = out.name, .text = sys.errnoText(out.failure) } });
                st.result.exit_status = 1;
            }
        }
    }

    // -------- examining the current entry

    fn dirFd(st: *State) sys.Handle {
        return dirat.fdOf(st.cur.parent);
    }

    /// The name of the entry relative to `dirFd`.
    fn atName(st: *State) []const u8 {
        return st.path.items[st.cur.name_at..];
    }

    fn follows(st: *State) bool {
        return st.settings.follow == .logical or (st.settings.follow == .command_line and st.cur.depth == 0);
    }

    fn examine(st: *State, follow: bool, err: *sys.E) ?FileStat {
        const name = st.atName();
        if (name.len == 0) {
            err.* = .NOENT;
            return null;
        }
        return sys.fileStatAt(st.dirFd(), name, follow, err);
    }

    /// `stat` without a diagnostic.
    fn tryStat(st: *State, err: *sys.E) ?FileStat {
        if (st.cur.followed) |s| return s;
        const follow = st.follows();
        if (st.cur.broken) return null;
        var found = st.examine(follow, err);
        // A link that leads nowhere is looked at itself.
        if (found == null and follow and (st.visitor != null or err.* == .NOENT)) found = st.examine(false, err);
        st.cur.followed = found;
        return found;
    }

    /// Null, with no message, for an entry already given up on (`broken`).
    fn stat(st: *State) ?FileStat {
        var err: sys.E = .SUCCESS;
        return st.tryStat(&err) orelse {
            st.entryError(err);
            return null;
        };
    }

    fn lstat(st: *State) ?FileStat {
        if (st.cur.own) |s| return s;
        if (!st.follows()) return st.stat();
        var err: sys.E = .SUCCESS;
        st.cur.own = st.examine(false, &err);
        if (st.cur.own == null) st.entryError(err);
        return st.cur.own;
    }

    /// The type bits of the entry, from the directory listing when that is
    /// enough.
    fn typeMode(st: *State) ?u32 {
        if (st.cur.followed) |s| return s.mode & 0o170000;
        const dtype = st.cur.dtype;
        if (dtype != 0 and !(dtype == 10 and st.follows())) return @as(u32, dtype) << 12;
        const s = st.stat() orelse return null;
        return s.mode & 0o170000;
    }

    // -------- traversal

    fn walkAll(st: *State, starts: []const []const u8) Allocator.Error!void {
        if (st.options.starts_source) |source| {
            while (!st.quit) try st.walkFrom(source.next(source.context) orelse break);
            return;
        }
        const list: []const []const u8 = if (starts.len == 0) &.{"."} else starts;
        for (list) |start| {
            if (st.quit) break;
            try st.walkFrom(start);
        }
    }

    fn walkFrom(st: *State, start: []const u8) Allocator.Error!void {
        const gpa = st.env.gpa;
        st.start = start;
        st.path.clearRetainingCapacity();
        try st.path.appendSlice(gpa, start);
        st.cur = .{ .path_len = start.len };

        defer if (st.start_dir != sys.invalid_handle) {
            _ = sys.closeFd(st.start_dir);
            st.start_dir = sys.invalid_handle;
        };
        if (st.has_execdir and start.len > 0) {
            // Where the last component is, whatever slashes follow it.
            const trimmed = std.mem.trimEnd(u8, start, winpath.separators);
            const above = if (trimmed.len == 0) "/" else dirnameOf(trimmed);
            var err: sys.E = .SUCCESS;
            if (sys.openFd(if (above.len == 0) "/" else above, sys.O.PATH | sys.O.DIRECTORY, 0, &err)) |fd| st.start_dir = fd;
        }

        const s = st.stat() orelse return;
        st.root_dev = dirat.devOf(s);
        errdefer st.unwind();
        try st.process();
        while (st.stack.items.len > 0) {
            const frame = st.stack.items[st.stack.items.len - 1];
            if (frame.index < frame.entries.len and !st.quit) {
                const entry = frame.entries[frame.index];
                frame.index += 1;
                try st.moveTo(frame, entry);
                try st.process();
            } else try st.ascend();
        }
    }

    fn unwind(st: *State) void {
        while (st.stack.pop()) |frame| {
            _ = dirat.leave(&frame.level);
            sys.freeDirEntries(st.env.gpa, frame.entries);
            st.env.gpa.destroy(frame);
        }
    }

    fn moveTo(st: *State, frame: *Frame, entry: sys.RawEntry) Allocator.Error!void {
        const gpa = st.env.gpa;
        // Below a start point made of slashes only, one is enough.
        const root_only = frame.dir.depth == 0 and std.mem.allEqual(u8, st.start, '/');
        st.path.shrinkRetainingCapacity(if (root_only) 1 else frame.dir.path_len);
        if (st.path.items.len == 0 or !winpath.isSep(st.path.items[st.path.items.len - 1])) try st.path.append(gpa, '/');
        const name_at = st.path.items.len;
        try st.path.appendSlice(gpa, entry.name);
        st.cur = .{
            .depth = frame.dir.depth + 1,
            .parent = &frame.level,
            .name_at = name_at,
            .path_len = st.path.items.len,
            .dtype = entry.dtype,
        };
    }

    /// Evaluate the current entry and open it if it is to be descended into.
    fn process(st: *State) Allocator.Error!void {
        // Under -L or -H a link that cannot be followed is reported. As GNU, a
        // start point and a loop of links are then left out. A target below a
        // non-directory leaves the link itself to be tested; after any other
        // failure only the name is known.
        if (st.visitor == null and st.follows() and (st.cur.dtype == 0 or st.cur.dtype == 10)) {
            var err: sys.E = .SUCCESS;
            if (st.tryStat(&err) == null) {
                st.entryError(err);
                if (err == .LOOP or err == .NOENT or st.cur.depth == 0) return;
                if (err == .NOTDIR) st.cur.followed = st.examine(false, &err);
                st.cur.broken = st.cur.followed == null;
                st.cur.reported = true;
                if (st.cur.depth >= st.settings.mindepth) try st.visit();
                return;
            }
        }
        const mode = st.typeMode() orelse return;
        const is_dir = mode == 0o040000;
        if (is_dir) {
            // Remembered so that what gets opened can be checked against it.
            var err: sys.E = .SUCCESS;
            _ = st.tryStat(&err);
            if (st.settings.follow == .logical and st.loops()) return;
        }
        const settings = st.settings;
        const wanted = st.cur.depth >= settings.mindepth;
        var down = is_dir and (settings.maxdepth < 0 or st.cur.depth < settings.maxdepth);
        if (!settings.depth_first) {
            if (wanted) try st.visit();
            if (st.cur.pruned) down = false;
        }
        if (st.quit) return;
        if (down and settings.xdev) {
            if (st.cur.followed) |s| down = dirat.devOf(s) == st.root_dev;
        }
        if (down and try st.descend()) return;
        if (settings.depth_first and wanted) try st.visit();
    }

    /// Under -L a directory may lead back to one of those above it.
    fn loops(st: *State) bool {
        const s = st.cur.followed orelse return false;
        var i = st.stack.items.len;
        while (i > 0) {
            i -= 1;
            const frame = st.stack.items[i];
            if (frame.level.ino == s.ino and frame.level.dev == dirat.devOf(s)) {
                const ancestor = if (frame.dir.depth == 0) st.start else st.path.items[0..frame.dir.path_len];
                st.report(.{ .loop = .{ .path = st.path.items, .ancestor = ancestor } });
                st.result.exit_status = 1;
                return true;
            }
        }
        return false;
    }

    fn descend(st: *State) Allocator.Error!bool {
        const gpa = st.env.gpa;
        try st.stack.ensureUnusedCapacity(gpa, 1);
        const frame = try gpa.create(Frame);
        frame.* = .{ .level = undefined, .dir = st.cur };
        if (dirat.enter(&frame.level, st.cur.parent, st.atName(), .{
            .follow = st.follows(),
            .expect = st.cur.followed,
            .same_device = st.settings.xdev,
        })) |e| {
            gpa.destroy(frame);
            st.pathError(st.path.items, e);
            return false;
        }
        var err: sys.E = .SUCCESS;
        if (sys.readDirNamesPartialFd(gpa, frame.level.fd, &err)) |names| {
            frame.entries = names.entries;
            frame.failure = names.failure;
        } else {
            frame.failure = err;
        }
        st.stack.appendAssumeCapacity(frame);
        return true;
    }

    /// Done with the innermost directory.
    fn ascend(st: *State) Allocator.Error!void {
        const gpa = st.env.gpa;
        const frame = st.stack.pop().?;
        defer gpa.destroy(frame);
        // Children have overwritten the path below (or, for "//", within) it.
        if (frame.dir.depth == 0) {
            st.path.clearRetainingCapacity();
            try st.path.appendSlice(gpa, st.start);
        } else st.path.shrinkRetainingCapacity(frame.dir.path_len);
        st.cur = frame.dir;
        sys.freeDirEntries(gpa, frame.entries);
        if (frame.failure) |e| st.pathError(st.path.items, e);
        if (dirat.leave(&frame.level)) |e| {
            // The directory above is lost: nothing more can be done in it.
            if (st.stack.items.len > 0) {
                const above = st.stack.items[st.stack.items.len - 1];
                above.index = above.entries.len;
                st.pathError(st.path.items[0..above.dir.path_len], e);
                return;
            }
        }
        if (st.settings.depth_first and !st.quit and st.cur.depth >= st.settings.mindepth) try st.visit();
    }

    fn visit(st: *State) Allocator.Error!void {
        st.cur.pruned = false;
        if (st.visitor) |v| {
            var entry: Entry = .{ .st = st };
            v.func(v.context, &entry);
            return;
        }
        if (st.has_execdir) {
            // A batch is run before the walk moves to another directory.
            const here = st.dirId();
            for (st.execs.items) |exec| {
                if (exec.in_dir and exec.batch.items.len > 0 and !exec.dir_id.eql(here)) {
                    st.runBatches(.in_dir);
                    break;
                }
            }
        }
        _ = try st.eval(st.root);
    }

    // -------- evaluation

    fn eval(st: *State, node: *const Node) Allocator.Error!bool {
        switch (node.*) {
            .both => |list| {
                for (list) |n| {
                    if (!try st.eval(n) or st.quit) return false;
                }
                return true;
            },
            .either => |list| {
                for (list) |n| {
                    if (try st.eval(n)) return true;
                    if (st.quit) return false;
                }
                return false;
            },
            .list => |list| {
                var last = false;
                for (list) |n| {
                    last = try st.eval(n);
                    if (st.quit) break;
                }
                return last;
            },
            .not => |n| return !try st.eval(n),
            else => return st.primary(node),
        }
    }

    /// A test or action. Apart from `eval`, whose frame is one per level of
    /// parentheses and so has to stay small.
    noinline fn primary(st: *State, node: *const Node) Allocator.Error!bool {
        switch (node.*) {
            .both, .either, .list, .not => unreachable,
            .yes => return true,
            .no => return false,
            .name => |g| return fnmatch.match(g.pattern, matchName(st.path.items), .{ .casefold = g.fold, .utf8 = st.utf8 }),
            .whole_path => |g| return fnmatch.match(g.pattern, st.path.items, .{ .casefold = g.fold, .utf8 = st.utf8 }),
            .link_name => |g| {
                if (st.stat() == null) return false;
                const own = st.lstat() orelse return false;
                if (!own.isLink()) return false;
                const target = try st.readLink() orelse return false;
                return fnmatch.match(g.pattern, target, .{ .casefold = g.fold, .utf8 = st.utf8 });
            },
            .regex => |searcher| return (searcher.find(st.path.items, 0) catch return false) != null,
            .type_in => |mask| {
                const mode = st.typeMode() orelse return false;
                return mask & typeBit(mode) != 0;
            },
            .xtype_in => |mask| {
                if (st.stat() == null) return false;
                const mode = if (st.settings.follow == .logical)
                    (st.lstat() orelse return false).mode
                else mode: {
                    const mode = st.typeMode() orelse return false;
                    if (mode != 0o120000) break :mode mode;
                    var err: sys.E = .SUCCESS;
                    break :mode if (st.examine(true, &err)) |s| s.mode else mode;
                };
                return mask & typeBit(mode) != 0;
            },
            .size => |t| {
                const s = st.stat() orelse return false;
                const units = s.size / t.unit + @intFromBool(s.size % t.unit != 0);
                return cmpI(t.num.cmp, units, t.num.n);
            },
            .perm => |t| {
                const s = st.stat() orelse return false;
                const want = if (s.mode & 0o170000 == 0o040000) t.dir_bits else t.bits;
                const have = s.mode & 0o7777;
                return switch (t.kind) {
                    .exact => have == want,
                    .all => have & want == want,
                    .any => want == 0 or have & want != 0,
                };
            },
            .owner_is => |id| return if (st.stat()) |s| s.uid == id else false,
            .group_is => |id| return if (st.stat()) |s| s.gid == id else false,
            .uid => |n| return if (st.stat()) |s| cmpI(n.cmp, @as(u64, s.uid), n.n) else false,
            .gid => |n| return if (st.stat()) |s| cmpI(n.cmp, @as(u64, s.gid), n.n) else false,
            .links => |n| return if (st.stat()) |s| cmpI(n.cmp, @as(u64, s.nlink), n.n) else false,
            .inum => |n| return if (st.stat()) |s| cmpI(n.cmp, s.ino, n.n) else false,
            .no_user => return if (st.stat()) |s| st.users().userByUid(s.uid) == null else false,
            .no_group => return if (st.stat()) |s| st.users().groupByGid(s.gid) == null else false,
            .newer => |t| {
                const s = st.stat() orelse return false;
                return Time.of(s, t.which).nanos() > t.than;
            },
            .age => |t| {
                const s = st.stat() orelse return false;
                const age = t.origin - Time.of(s, t.which).nanos();
                const n = nanosOf(t.num.n, if (t.minutes) minute_ns else day_ns);
                // Minutes are rounded up, days down.
                if (t.minutes) return switch (t.num.cmp) {
                    .lt => age < n,
                    .gt => age > n,
                    .eq => age > n - minute_ns and age <= n,
                };
                return switch (t.num.cmp) {
                    // GNU counts the second the limit falls in.
                    .lt => age < n + std.time.ns_per_s,
                    .gt => age >= n + day_ns,
                    .eq => age >= n and age < n + day_ns,
                };
            },
            .used => |num| {
                const s = st.stat() orelse return false;
                const delta = Time.of(s, .access).nanos() - Time.of(s, .change).nanos();
                if (delta < 0) return false;
                const n = nanosOf(num.n, day_ns);
                return switch (num.cmp) {
                    .lt => delta < n,
                    .gt => delta > n,
                    .eq => delta >= n - day_ns and delta < n,
                };
            },
            .same_file => |id| {
                const s = st.stat() orelse return false;
                return s.ino == id.ino and dirat.devOf(s) == id.dev;
            },
            .empty => return st.isEmpty(),
            .fstype => |wanted| {
                const s = st.stat() orelse return false;
                return std.mem.eql(u8, try st.fsType(s), wanted);
            },
            .access => |mode| {
                const name = st.atName();
                return name.len > 0 and sys.accessAt(st.dirFd(), name, mode) == null;
            },
            .print => |a| {
                const out = a.out;
                try out.buf.appendSlice(st.env.gpa, try st.shown(out, a.end == '\n', st.path.items));
                try out.buf.append(st.env.gpa, a.end);
                st.wrote(out);
                return true;
            },
            .printf => |a| {
                try st.printf(a.out, a.pieces);
                st.wrote(a.out);
                return true;
            },
            .ls => |out| {
                try st.listing(out);
                st.wrote(out);
                return true;
            },
            .json => {
                try st.json();
                st.wrote(&st.stdout);
                return true;
            },
            .delete => return st.delete(),
            .prune => {
                st.cur.pruned = true;
                return true;
            },
            .quit => {
                st.quit = true;
                return true;
            },
            .exec => |exec| return st.execute(exec),
        }
    }

    /// The target of the current symbolic link.
    fn readLink(st: *State) Allocator.Error!?[]const u8 {
        const gpa = st.env.gpa;
        var size: usize = 256;
        while (true) {
            try st.link.resize(gpa, size);
            var err: sys.E = .SUCCESS;
            const n = sys.readlinkAt(st.dirFd(), st.atName(), st.link.items, &err) orelse {
                st.entryError(err);
                return null;
            };
            if (n < size) return st.link.items[0..n];
            size *= 2;
        }
    }

    fn isEmpty(st: *State) Allocator.Error!bool {
        const s = st.stat() orelse return false;
        if (s.isReg()) return s.size == 0;
        if (!s.isDir()) return false;
        var err: sys.E = .SUCCESS;
        const nofollow: u32 = if (st.follows()) 0 else sys.O.NOFOLLOW;
        const fd = sys.openFdAt(st.dirFd(), st.atName(), sys.O.RDONLY | sys.O.DIRECTORY | sys.O.NONBLOCK | nofollow, 0, &err) orelse {
            st.pathError(st.path.items, err);
            return false;
        };
        defer _ = sys.closeFd(fd);
        const entries = sys.readDirNamesFd(st.env.gpa, fd, &err) orelse {
            st.pathError(st.path.items, err);
            return false;
        };
        defer sys.freeDirEntries(st.env.gpa, entries);
        return entries.len == 0;
    }

    fn delete(st: *State) bool {
        // Removing "." cannot work and is not meant by "find . -delete".
        if (std.mem.eql(u8, st.path.items, ".")) return true;
        // The type the tests saw decides between rmdir and unlink, as in GNU:
        // a link followed to a directory is then refused ("Not a directory")
        // instead of being removed.
        const mode = st.typeMode() orelse return false;
        const e = sys.unlinkAt(st.dirFd(), st.atName(), mode == 0o040000) orelse return true;
        if (e == .NOENT and st.settings.ignore_race) return true;
        st.report(.{ .delete_failed = .{ .path = st.path.items, .text = sys.errnoText(e) } });
        st.result.exit_status = 1;
        return false;
    }

    // -------- running commands

    fn dirId(st: *State) DirId {
        if (st.cur.parent) |level| return .{ .dev = level.dev, .ino = level.ino };
        var err: sys.E = .SUCCESS;
        const s = sys.fstatFd(st.start_dir, &err) orelse return .{};
        return .{ .dev = dirat.devOf(s), .ino = s.ino };
    }

    /// Run one command; false when it did not start or did not succeed.
    fn spawn(st: *State, argv: []const []const u8, dir: ?sys.Handle, quiet_stdin: bool) bool {
        // Our output so far must come before the command's.
        st.flush(&st.stdout);
        for (st.files.items) |out| st.flush(out);
        const gpa = st.env.gpa;
        // An empty name is no file, whatever a PATH search would make of it.
        if (argv[0].len == 0) return st.execFailed(argv[0], error.FileNotFound);
        const program = programpath.resolve(st.env, gpa, argv[0]) catch |e| return st.execFailed(argv[0], e);
        defer if (program.ptr != argv[0].ptr) gpa.free(program);
        const full = gpa.dupe([]const u8, argv) catch |e| return st.execFailed(argv[0], e);
        defer gpa.free(full);
        full[0] = program;
        var child = subprog.spawn(st.env, .{
            .argv = full,
            .cwd = if (dir) |fd| .{ .dir = .{ .handle = fd } } else .inherit,
            // GNU closes it, so that the command cannot take the answers.
            .stdin = if (quiet_stdin) .close else .inherit,
        }) catch |e| return st.execFailed(argv[0], e);
        const term = child.wait(st.env.io) catch return false;
        if (term == .signal) st.signalled(argv[0], @backingInt(term.signal));
        return term == .exited and term.exited == 0;
    }

    fn signalled(st: *State, program: []const u8, signal: u32) void {
        const gpa = st.env.gpa;
        const name = quoteMsg(gpa, program, st.utf8) catch return;
        defer gpa.free(name);
        const text = std.fmt.allocPrint(gpa, "{s} terminated by signal {d}", .{ name, signal }) catch return;
        defer gpa.free(text);
        st.observer.emit(.{ .warning = text });
    }

    fn execFailed(st: *State, program: []const u8, e: anyerror) bool {
        // Only the usual failures are put into words.
        const text = switch (e) {
            error.FileNotFound, error.AccessDenied => errtext.errText(e),
            error.PermissionDenied => errtext.errText(e),
            else => @errorName(e),
        };
        st.report(.{ .exec_failed = .{ .program = program, .text = text } });
        return false;
    }

    fn execute(st: *State, exec: *Exec) Allocator.Error!bool {
        const gpa = st.env.gpa;
        const dir: ?sys.Handle = if (!exec.in_dir) null else if (st.cur.parent) |level| level.fd else st.start_dir;
        if (dir != null and dir.? == sys.invalid_handle) return false;
        if (exec.batched) {
            // Run what is waiting if this name would not fit beside it.
            if (exec.batch.items.len > 0) {
                var size = exec.bytes + 1 + if (exec.in_dir) 2 + baseOf(st.path.items).len else st.path.items.len;
                for (exec.argv) |arg| size += arg.len + 1;
                if (size > Exec.limit(st.env)) st.runBatch(exec);
            }
            const a = exec.batch_arena.allocator();
            const name = if (exec.in_dir) try inDirName(a, st.path.items) else try a.dupe(u8, st.path.items);
            if (dir) |fd| if (exec.batch.items.len == 0) {
                // The walk will have left the directory when the batch runs.
                var err: sys.E = .SUCCESS;
                exec.dir = sys.openFdAt(fd, ".", sys.O.PATH | sys.O.DIRECTORY, 0, &err) orelse {
                    const above = if (st.cur.depth == 0) st.path.items else if (st.cur.depth == 1) st.start else st.path.items[0 .. st.cur.name_at - 1];
                    st.pathError(above, err);
                    return false;
                };
                exec.dir_id = st.dirId();
            };
            try exec.batch.append(gpa, name);
            exec.bytes += name.len + 1;
            return true;
        }
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const name = if (exec.in_dir) try inDirName(a, st.path.items) else st.path.items;
        const argv = try a.alloc([]const u8, exec.argv.len);
        for (exec.argv, argv) |template, *arg| {
            arg.* = if (std.mem.indexOf(u8, template, "{}") == null) template else try std.mem.replaceOwned(u8, a, template, "{}", name);
        }
        if (exec.ask) {
            const confirm = st.options.confirm orelse return false;
            const prompt = try std.fmt.allocPrint(a, "< {s} ... {s} > ? ", .{ argv[0], st.path.items });
            st.flush(&st.stdout);
            if (!confirm.func(confirm.context, prompt)) return false;
        }
        return st.spawn(argv, dir, exec.ask);
    }

    fn runBatch(st: *State, exec: *Exec) void {
        if (exec.batch.items.len == 0) return;
        const gpa = st.env.gpa;
        defer {
            exec.batch.clearRetainingCapacity();
            _ = exec.batch_arena.reset(.retain_capacity);
            exec.bytes = 0;
            if (exec.dir != sys.invalid_handle) _ = sys.closeFd(exec.dir);
            exec.dir = sys.invalid_handle;
        }
        const argv = std.mem.concat(gpa, []const u8, &.{ exec.argv, exec.batch.items }) catch {
            st.result.exit_status = 1;
            return;
        };
        defer gpa.free(argv);
        if (!st.spawn(argv, if (exec.in_dir) exec.dir else null, false)) st.result.exit_status = 1;
    }

    fn runBatches(st: *State, which: enum { all, in_dir }) void {
        for (st.execs.items) |exec| {
            if (exec.batched and (which == .all or exec.in_dir)) st.runBatch(exec);
        }
    }

    // -------- formatted output

    /// `name` as it is to be written to `out`.
    fn shown(st: *State, out: *Output, readable: bool, name: []const u8) Allocator.Error![]const u8 {
        if (!readable or !out.tty or st.options.terminals == null) return name;
        st.cleaned.clearRetainingCapacity();
        try quote.appendForTerminal(&st.cleaned, st.env.gpa, name, st.utf8);
        return st.cleaned.items;
    }

    const Owner = enum { user, group };

    /// The owner or group name of the current entry; null if it has none.
    fn ownerName(st: *State, s: FileStat, which: Owner) ?[]const u8 {
        if (owners.supported) {
            const names = st.owner_cache.lookup(st.env.gpa, st.path.items, st.follows()) orelse return null;
            return if (which == .user) names.user else names.group;
        }
        if (which == .user) return if (st.users().userByUid(s.uid)) |u| u.name else null;
        return if (st.users().groupByGid(s.gid)) |g| g.name else null;
    }

    /// `ownerName`, or the number (Windows has none worth showing).
    fn ownerText(st: *State, s: FileStat, which: Owner, buf: *[16]u8) []const u8 {
        if (st.ownerName(s, which)) |name| return name;
        if (owners.supported) return "?";
        return std.fmt.bufPrint(buf, "{d}", .{if (which == .user) s.uid else s.gid}) catch unreachable;
    }

    fn json(st: *State) Allocator.Error!void {
        const s = st.stat() orelse return;
        const path = st.path.items;
        var dir: ?[]const u8 = null;
        var name: []const u8 = path;
        if (!std.mem.eql(u8, path, "/")) if (winpath.lastSep(path)) |i| {
            dir = if (i == 0) "/" else path[0..i];
            if (i + 1 < path.len) name = path[i + 1 ..];
        };
        const target: ?[]const u8 = if (s.isLink()) try st.readLink() else null;
        var w: Io.Writer.Allocating = .fromArrayList(st.env.gpa, &st.stdout.buf);
        defer st.stdout.buf = w.toArrayList();
        fileinfo.writeJsonIn(&w.writer, dir, name, &s, target, st.ownerName(s, .user), st.ownerName(s, .group)) catch return error.OutOfMemory;
        w.writer.writeByte('\n') catch return error.OutOfMemory;
    }

    /// Names in -ls output are escaped so that each entry stays on one line.
    fn appendEscaped(st: *State, list: *std.ArrayList(u8), name: []const u8) Allocator.Error!void {
        const gpa = st.env.gpa;
        for (name) |c| switch (c) {
            ' ' => try list.appendSlice(gpa, "\\ "),
            '"' => try list.appendSlice(gpa, "\\\""),
            '\\' => try list.appendSlice(gpa, if (builtin.os.tag == .windows) "\\" else "\\\\"),
            8 => try list.appendSlice(gpa, "\\b"),
            9 => try list.appendSlice(gpa, "\\t"),
            10 => try list.appendSlice(gpa, "\\n"),
            12 => try list.appendSlice(gpa, "\\f"),
            13 => try list.appendSlice(gpa, "\\r"),
            else => if (c < 0x20 or c >= 0x7f) try list.print(gpa, "\\{o:0>3}", .{c}) else try list.append(gpa, c),
        };
    }

    fn listing(st: *State, out: *Output) Allocator.Error!void {
        const s = st.stat() orelse return;
        const gpa = st.env.gpa;
        const buf = &out.buf;
        var mode: [10]u8 = undefined;
        var user: [16]u8 = undefined;
        var group: [16]u8 = undefined;
        try buf.print(gpa, "{d:>9} {d:>6} {s} {d:>3} {s:<8} ", .{ s.ino, s.blocks / 2 + s.blocks % 2, fileinfo.modeString(s.mode, &mode), s.nlink, st.ownerText(s, .user, &user) });
        try buf.print(gpa, "{s:<8} ", .{st.ownerText(s, .group, &group)});
        const kind = s.mode & 0o170000;
        if (kind == 0o020000 or kind == 0o060000) {
            try buf.print(gpa, "{d:>3}, {d:>3} ", .{ s.rdev_major, s.rdev_minor });
        } else try buf.print(gpa, "{d:>8} ", .{s.size});

        const tm = st.localTime(s.mtime_s);
        if (tzmod.fitsStructTm(&tm)) {
            const age = @as(i128, st.now.sec) - s.mtime_s;
            const recent = age < 183 * std.time.s_per_day and age >= -std.time.s_per_hour;
            try strftime.format(buf, gpa, if (recent) "%b %e %H:%M" else "%b %e  %Y", &tm, s.mtime_s, s.mtime_ns);
        } else try buf.print(gpa, "{d}", .{s.mtime_s});
        try buf.append(gpa, ' ');
        try st.appendEscaped(buf, st.path.items);
        if (kind == 0o120000) {
            if (try st.readLink()) |target| {
                try buf.appendSlice(gpa, " -> ");
                try st.appendEscaped(buf, target);
            }
        }
        try buf.append(gpa, '\n');
    }

    /// Add `text` to `out` cut to the precision and padded to the width.
    fn pad(st: *State, out: *Output, d: Directive, text: []const u8, fill: u8) Allocator.Error!void {
        const gpa = st.env.gpa;
        const t = if (d.precision) |n| text[0..@min(n, text.len)] else text;
        const n = d.width -| t.len;
        if (!d.left) try out.buf.appendNTimes(gpa, fill, n);
        try out.buf.appendSlice(gpa, t);
        if (d.left) try out.buf.appendNTimes(gpa, ' ', n);
    }

    fn printf(st: *State, out: *Output, pieces: []const Piece) Allocator.Error!void {
        const gpa = st.env.gpa;
        const found = st.stat();
        if (st.cur.broken) return;
        for (pieces) |piece| switch (piece) {
            .text => |t| try out.buf.appendSlice(gpa, t),
            .flush => st.flush(out),
            .directive => |d| {
                const fill: u8 = if (d.zero and !d.left) '0' else ' ';
                // %d and %m are numbers: no precision, and they take '0'.
                if (d.ch == 'd' or d.ch == 'm') {
                    var number = d;
                    number.precision = null;
                    var buf: [32]u8 = undefined;
                    const prefix: []const u8 = if (d.alternate and d.ch == 'm') "0" else "";
                    const text = if (d.ch == 'd')
                        std.fmt.bufPrint(&buf, "{s}{d}", .{ signOf(d), @as(u64, @intCast(st.cur.depth)) }) catch unreachable
                    else if (found) |s| blk: {
                        const bits = s.mode & 0o7777;
                        break :blk std.fmt.bufPrint(&buf, "{s}{o}", .{ prefix, bits }) catch unreachable;
                    } else prefix;
                    // Zeros go between the sign and the digits.
                    var from: usize = 0;
                    if (fill == '0' and d.ch == 'd' and signOf(d).len > 0) {
                        try out.buf.append(gpa, text[0]);
                        from = 1;
                        number.width -|= 1;
                    }
                    try st.pad(out, number, text[from..], fill);
                    continue;
                }
                var text = try st.value(out, d, found);
                var signed: [40]u8 = undefined;
                if (d.ch == 'S' and text.len > 0)
                    text = std.fmt.bufPrint(&signed, "{s}{s}", .{ signOf(d), text }) catch text;
                try st.pad(out, d, text, ' ');
            },
        };
    }

    /// The text one directive stands for; empty when it needs metadata that
    /// could not be read.
    fn value(st: *State, out: *Output, d: Directive, found: ?FileStat) Allocator.Error![]const u8 {
        const gpa = st.env.gpa;
        const path = st.path.items;
        switch (d.ch) {
            'p' => return st.shown(out, true, path),
            'f' => return st.shown(out, true, baseOf(path)),
            'h' => return st.shown(out, true, dirnameOf(path)),
            'H' => return st.shown(out, true, st.start),
            'P' => {
                var rest: []const u8 = if (st.cur.depth == 0) "" else path[@min(st.start.len, path.len)..];
                if (rest.len > 0 and winpath.isSep(rest[0])) rest = rest[1..];
                return st.shown(out, true, rest);
            },
            else => {},
        }
        if (d.ch == 'Z') {
            st.report(.{ .no_security_context = path });
            st.result.exit_status = 1;
            return "";
        }
        const s = found orelse return "";
        const list = &st.scratch;
        list.clearRetainingCapacity();
        switch (d.ch) {
            's' => try list.print(gpa, "{d}", .{s.size}),
            'b' => try list.print(gpa, "{d}", .{s.blocks}),
            'k' => try list.print(gpa, "{d}", .{s.blocks / 2 + s.blocks % 2}),
            'i' => try list.print(gpa, "{d}", .{s.ino}),
            'n' => try list.print(gpa, "{d}", .{s.nlink}),
            'D' => try list.print(gpa, "{d}", .{fileinfo.makedev(s.dev_major, s.dev_minor)}),
            'U' => try list.print(gpa, "{d}", .{s.uid}),
            'G' => try list.print(gpa, "{d}", .{s.gid}),
            'u', 'g' => {
                var buf: [16]u8 = undefined;
                try list.appendSlice(gpa, st.ownerText(s, if (d.ch == 'u') .user else .group, &buf));
            },
            'F' => return st.fsType(s),
            'M' => {
                var buf: [10]u8 = undefined;
                try list.appendSlice(gpa, fileinfo.modeString(s.mode, &buf));
            },
            'y' => try list.append(gpa, typeLetter(s.mode)),
            'Y' => {
                var letter = typeLetter(s.mode);
                const own = st.lstat() orelse return "";
                if (own.isLink()) {
                    var err: sys.E = .SUCCESS;
                    letter = if (st.examine(true, &err)) |target| typeLetter(target.mode) else switch (err) {
                        .NOENT, .NOTDIR => 'N',
                        .LOOP => 'L',
                        else => '?',
                    };
                }
                try list.append(gpa, letter);
            },
            'l' => {
                if (!s.isLink()) return "";
                const target = try st.readLink() orelse return "";
                return st.shown(out, true, target);
            },
            'S' => try appendSparseness(gpa, list, s),
            'a', 'c', 't' => {
                const t = Time.of(s, switch (d.ch) {
                    'a' => .access,
                    'c' => .change,
                    else => .modify,
                });
                const tm = st.localTime(t.sec);
                if (!tzmod.fitsStructTm(&tm)) {
                    try list.print(gpa, "{d}.{d:0>9}0", .{ t.sec, t.nsec });
                } else {
                    // These three are in English whatever the locale.
                    var c = tm;
                    c.locale = null;
                    try strftime.format(list, gpa, "%a %b %e %H:%M:%S", &c, t.sec, t.nsec);
                    try list.print(gpa, ".{d:0>9}0 ", .{t.nsec});
                    try strftime.format(list, gpa, "%Y", &c, t.sec, t.nsec);
                }
            },
            'A', 'C', 'T' => try st.timeField(list, Time.of(s, switch (d.ch) {
                'A' => .access,
                'C' => .change,
                else => .modify,
            }), d.sub),
            else => unreachable,
        }
        return list.items;
    }

    /// %Ak, %Ck and %Tk.
    fn timeField(st: *State, list: *std.ArrayList(u8), t: Time, k: u8) Allocator.Error!void {
        const gpa = st.env.gpa;
        if (k == '@') return list.print(gpa, "{d}.{d:0>9}0", .{ t.sec, t.nsec });
        const with_fraction = k == 'S' or k == 'T' or k == 'X' or k == '+';
        if (!with_fraction and std.mem.indexOfScalar(u8, "abcdeghjklmnprstuwxyzABCDFGHIMRUVWYZ", k) == null)
            return list.appendSlice(gpa, &.{ '%', k });
        const tm = st.localTime(t.sec);
        if (!tzmod.fitsStructTm(&tm)) {
            try list.print(gpa, "{d}", .{t.sec});
            if (with_fraction) try list.print(gpa, ".{d:0>9}0", .{t.nsec});
            return;
        }
        var fraction: [16]u8 = undefined;
        const f = std.fmt.bufPrint(&fraction, ".{d:0>9}0", .{t.nsec}) catch unreachable;
        switch (k) {
            '+' => {
                try strftime.format(list, gpa, "%Y-%m-%d+%H:%M:%S", &tm, t.sec, t.nsec);
                try list.appendSlice(gpa, f);
            },
            'S' => {
                try strftime.format(list, gpa, "%S", &tm, t.sec, t.nsec);
                try list.appendSlice(gpa, f);
            },
            'T' => {
                try strftime.format(list, gpa, "%H:%M:%S", &tm, t.sec, t.nsec);
                try list.appendSlice(gpa, f);
            },
            'X' => {
                // The fraction goes right after the seconds of the locale's
                // time format.
                var fmt: []const u8 = if (tm.locale) |l| l.t_fmt else "%H:%M:%S";
                if (std.mem.eql(u8, fmt, "%r")) fmt = if (tm.locale) |l| l.t_fmt_ampm else "%I:%M:%S %p";
                const seconds: ?struct { at: usize, with: []const u8 } = if (std.mem.indexOf(u8, fmt, "%S")) |i|
                    .{ .at = i, .with = "%S" }
                else if (std.mem.indexOf(u8, fmt, "%T")) |i|
                    .{ .at = i, .with = "%H:%M:%S" }
                else
                    null;
                if (seconds) |sec| {
                    try strftime.format(list, gpa, fmt[0..sec.at], &tm, t.sec, t.nsec);
                    try strftime.format(list, gpa, sec.with, &tm, t.sec, t.nsec);
                    try list.appendSlice(gpa, f);
                    try strftime.format(list, gpa, fmt[sec.at + 2 ..], &tm, t.sec, t.nsec);
                } else try strftime.format(list, gpa, fmt, &tm, t.sec, t.nsec);
            },
            else => try strftime.format(list, gpa, &.{ '%', k }, &tm, t.sec, t.nsec),
        }
    }
};

fn signOf(d: Directive) []const u8 {
    return if (d.plus) "+" else if (d.space) " " else "";
}

/// %S: allocated bytes over size, to six significant digits.
fn appendSparseness(gpa: Allocator, list: *std.ArrayList(u8), s: FileStat) Allocator.Error!void {
    if (s.size == 0) return list.append(gpa, '1');
    const ratio = @as(f64, @floatFromInt(s.blocks)) * 512.0 / @as(f64, @floatFromInt(s.size));
    if (ratio == 0) return list.append(gpa, '0');
    var decimals: usize = 5;
    var bound: f64 = 9.999995;
    var low: f64 = 0.9999995;
    while (ratio >= bound and decimals > 0) : (bound *= 10) decimals -= 1;
    while (ratio < low) : (low /= 10) decimals += 1;
    try list.print(gpa, "{d:.[1]}", .{ ratio, decimals });
    if (decimals > 0) {
        while (list.items[list.items.len - 1] == '0') list.items.len -= 1;
        if (list.items[list.items.len - 1] == '.') list.items.len -= 1;
    }
}

test "quoteMsg" {
    const gpa = std.testing.allocator;
    const a = try quoteMsg(gpa, "a b", false);
    defer gpa.free(a);
    try std.testing.expectEqualStrings("'a b'", a);
    const b = try quoteMsg(gpa, "a'b", true);
    defer gpa.free(b);
    try std.testing.expectEqualStrings("\u{2018}a'b\u{2019}", b);
}

test "typeBit and cmpI" {
    try std.testing.expect(cmpI(.gt, 3, 2));
    try std.testing.expect(!cmpI(.lt, 3, 2));
    try std.testing.expect(typeBit(0o100644) == (@as(u64, 1) << ('f' - 'A')));
}

test "baseOf and dirnameOf follow find for trailing slashes" {
    try std.testing.expectEqualStrings("b", baseOf("a/b"));
    try std.testing.expectEqualStrings("a", dirnameOf("a/b"));
    try std.testing.expectEqualStrings(".", dirnameOf("b"));
    try std.testing.expectEqualStrings("b/", dirnameOf("b//"));
    try std.testing.expectEqualStrings("", dirnameOf("/b"));
    try std.testing.expectEqualStrings("a", dirnameOf("a/"));
}
