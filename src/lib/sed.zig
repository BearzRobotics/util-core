// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The sed language: compiling a script and running it over inputs.
//!
//! Written from POSIX, the GNU sed manual and man page, this project's sed
//! documentation and tests, and the observed behaviour of sed programs run on
//! chosen inputs.
//!
//! A `Program` holds only what compiling decides (and the open `w` files), so
//! it can run any number of times; everything a run changes lives in `Runner`.

const std = @import("std");
const winpath = @import("../winpath.zig");
const common = @import("common.zig");
const posixre = @import("../posixre.zig");
const regex = @import("regex");
const sys = @import("../sys.zig");
const posixacl = @import("../posixacl.zig");
const unicode = @import("../unicode.zig");
const Io = std.Io;
const LX = std.os.linux;
const Allocator = std.mem.Allocator;
const Bytes = std.ArrayList(u8);

pub const Env = common.Env;

pub const Input = common.Input;

/// One piece of script: an -e argument or the contents of an -f file.
pub const Chunk = struct {
    text: []const u8,

    is_file: bool,

    /// File name for -f.
    name: []const u8,

    /// 1-based -e / -f number.
    index: usize,

    /// `text` is an -f file without its last newline, which it had. `a\` at
    /// its end then appends an empty line.
    newline: bool = false,
};

pub const Options = struct {
    /// -n
    quiet: bool = false,

    /// -E / -r (compile)
    ere: bool = false,

    /// -s
    separate: bool = false,

    /// -i; implies `separate`.
    in_place: bool = false,

    /// -i SUFFIX
    suffix: ?[]const u8 = null,

    /// -l N
    line_len: i64 = 70,

    /// -u
    unbuffered: bool = false,

    /// -z
    null_data: bool = false,

    /// --posix (compile and run)
    posix: bool = false,

    /// --sandbox (compile)
    sandbox: bool = false,

    /// --follow-symlinks
    follow: bool = false,

    /// --debug
    debug: bool = false,

    /// UTF-8 locale (compile and run); see `localeIsUtf8`.
    utf8: bool = false,

    /// Where `w /dev/stderr` goes. Null discards it.
    stderr: ?*Io.Writer = null,

    /// What `r /dev/stdin` reads. Null reads nothing.
    stdin: ?Io.File = null,
};

pub fn localeIsUtf8(env: Env) bool {
    for ([_][]const u8{ "LC_ALL", "LC_CTYPE", "LANG" }) |key| {
        const value = env.getenv(key) orelse continue;
        if (value.len == 0) continue;
        return std.ascii.findIgnoreCase(value, "utf-8") != null or std.ascii.findIgnoreCase(value, "utf8") != null;
    }
    return false;
}

/// Why a script did not compile. For `.syntax` the caller builds GNU's
/// "-e expression #N, char P: MESSAGE" or "file F line L: MESSAGE" from the
/// fields; the exit status is 1. The other kinds exit with status 4.
pub const CompileError = struct {
    kind: Kind = .syntax,

    /// The chunk the error was found in (`Chunk.index`, `.is_file`, `.name`).
    chunk: Chunk = .{ .text = "", .is_file = false, .name = "", .index = 0 },

    /// 1-based byte position within an -e chunk.
    pos: usize = 0,

    /// 1-based line within an -f chunk.
    line: usize = 0,

    /// GNU's message without position (`.syntax`).
    message_buf: [256]u8 = undefined,

    message_len: usize = 0,

    /// `.open_output`: the file; `.missing_label`: the label.
    name_buf: [256]u8 = undefined,

    name_len: usize = 0,

    errno: LX.E = .SUCCESS,

    pub const Kind = enum {
        syntax,

        /// "unmatched `{'" (reported against the first chunk, char 0).
        unmatched_brace,

        /// A `w` file could not be created: "couldn't open file NAME: ERRNO".
        open_output,

        /// "[:alpha:]" written without the outer brackets.
        bare_class,

        /// "can't find label for jump to `NAME'".
        missing_label,
    };

    pub fn message(e: *const CompileError) []const u8 {
        return e.message_buf[0..e.message_len];
    }

    pub fn name(e: *const CompileError) []const u8 {
        return e.name_buf[0..e.name_len];
    }
};

/// Non-fatal problems and the messages of fatal ones; the caller words them.
pub const Event = union(enum) {
    /// "can't read NAME: ERRNO" (status 2, continues).
    cant_read: struct { name: []const u8, errno: LX.E },

    /// "couldn't edit NAME: not a regular file" (status 4, continues).
    cant_edit: []const u8,

    /// --follow-symlinks could not follow NAME: "couldn't readlink NAME:
    /// ERRNO", or with `follow` set (too many links) "couldn't follow symlink
    /// NAME: ERRNO". Fatal, status 4.
    readlink_failed: struct { name: []const u8, errno: LX.E, follow: bool = false },

    /// "error in subprocess": /bin/sh could not be run for `e` or `s///e`
    /// (fatal, status 4).
    subprocess_failed,

    /// "read error on NAME: ERRNO" (fatal, status 4).
    read_error: struct { name: []const u8, errno: LX.E },

    /// "couldn't write ITEMS items to NAME: ERRNO" (fatal, status 4). `name`
    /// is "stdout" for the output writer, whose errno the caller knows
    /// (`errno` null). A broken pipe is not reported for descriptors the
    /// library owns.
    write_error: struct { name: []const u8, items: usize, errno: ?LX.E, flush: bool = false },

    /// "couldn't open temporary file PATH: ERRNO" (status 4, continues).
    temp_open_failed: struct { path: []const u8, errno: LX.E },

    /// "cannot rename NAME: ERRNO" (fatal, status 4). The original is not
    /// replaced.
    rename_failed: struct { name: []const u8, errno: LX.E },

    /// An in-place edit could not give the new file the old one's group (the
    /// edit goes on; the group gets no more than others had).
    group_not_kept: struct { name: []const u8, errno: LX.E },

    /// An in-place edit could not give the new file all of the old one's
    /// mode and access ACL (the edit goes on; it allows nobody more).
    permissions_not_kept: struct { name: []const u8, errno: LX.E },

    /// "couldn't close NAME: ERRNO" (fatal, status 4). Some file systems only
    /// report a failed write here. An in-place original is not replaced.
    close_failed: struct { name: []const u8, errno: LX.E },

    /// An empty regex with no previous one (fatal, status 1). The chunk is
    /// the script's first.
    no_previous_regex: Chunk,
};

pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// GNU sed's exit status: 0, 1 (fatal script problem found at run time),
    /// 2 (an input could not be read), 4 (I/O error), or the `q`/`Q` status.
    exit_code: u8 = 0,
};

pub const RunError = error{OutOfMemory};

pub const CompileFailure = error{ OutOfMemory, BadProgram };

/// A compiled script. Owns its memory and the descriptors of `w` files.
pub const Program = struct {
    arena: *std.heap.ArenaAllocator,

    gpa: std.mem.Allocator,

    st: *State,

    /// Close the `w` files after the last run, reporting through `observer`.
    /// False if any close failed, which means output may be missing. The
    /// program cannot run again if it has `w` files.
    pub fn closeFiles(p: *Program, observer: Observer) bool {
        var ok = true;
        for (p.st.outputs.items) |output| {
            const fd = output.sink.fd orelse continue;
            output.sink.fd = null;
            if (sys.closeFd(fd)) |errno| {
                observer.emit(.{ .close_failed = .{ .name = output.sink.name, .errno = errno } });
                ok = false;
            }
        }
        return ok;
    }

    pub fn deinit(p: *Program) void {
        p.st.release();
        const arena = p.arena;
        arena.deinit();
        p.gpa.destroy(arena);
    }
};

// ---------------------------------------------------------------- program

const State = struct {
    cmds: []Command = &.{},
    regexes: std.ArrayList(*Regex) = .empty,
    outputs: std.ArrayList(*Output) = .empty,
    /// "#n" as the first line of the script.
    quiet: bool = false,
    first_chunk: Chunk = undefined,

    /// Close what is still open; the memory is all in the arena.
    fn release(st: *State) void {
        for (st.outputs.items) |output| {
            if (output.sink.fd) |fd| _ = sys.closeFd(fd);
            output.sink.fd = null;
        }
    }
};

const Regex = struct {
    re: regex.Regex,
    longest: ?posixre.Longest,
    /// Where a run keeps this expression's matcher.
    index: usize,
    /// In a UTF-8 locale, uses something (`.`, a bracket expression, ...)
    /// that works on characters, so a search also moves by characters.
    characters: bool,
};

/// A regex as written: `re` is null for the empty one, which stands for the
/// last one used.
const RegexRef = struct {
    re: ?*Regex = null,
    shown: []const u8 = "",
    icase: bool = false,
    multiline: bool = false,
};

const Address = union(enum) {
    none,
    line: u64,
    step: struct { first: u64, step: u64 },
    last,
    regex: RegexRef,
    /// `addr1,+N`
    plus: u64,
    /// `addr1,~N`
    multiple: u64,
};

const Part = union(enum) {
    literal: []const u8,
    /// 0 is the whole match.
    group: u8,
    upper_all,
    lower_all,
    upper_one,
    lower_one,
    case_end,
};

const Substitution = struct {
    regex: RegexRef,
    parts: []const Part,
    /// The number flag; 0 when none was given.
    nth: u64 = 0,
    global: bool = false,
    print: bool = false,
    eval: bool = false,
    output: ?*Output = null,
};

const Transliteration = struct {
    from: []const u8,
    to: []const u8,
    /// Used when every character on both sides is a single byte.
    table: ?*const [256]u8,
    /// Otherwise: character pairs, the first mapping of a character first.
    pairs: []const [2][]const u8,
};

const Command = struct {
    a1: Address = .none,
    a2: Address = .none,
    negate: bool = false,
    /// `0r`: the file goes out at once, before the line.
    before: bool = false,
    op: u8,
    /// Text of a/i/c/e, file name of r/R, label of : b t T.
    text: []const u8 = "",
    /// `{`: its `}`. b t T: where to continue.
    target: usize = 0,
    /// The argument of q Q l.
    number: ?u64 = null,
    subst: ?*Substitution = null,
    trans: ?*Transliteration = null,
    output: ?*Output = null,
};

/// Output collected into large pieces: a file of our own, or (without a
/// descriptor, `standard`) the caller's writer.
const Sink = struct {
    fd: ?sys.Handle,
    name: []const u8,
    standard: bool = false,
    buf: Bytes = .empty,
    /// A line without its newline was written last.
    owed: bool = false,
    // A failed write is reported with the size of the piece that no longer
    // fitted a 4096-byte buffer (all of them if none), however late the
    // failure is noticed.
    small_total: usize = 0,
    first_large: ?usize = null,

    const report_buffer = 4096;
    const flush_above = 65536;

    fn items(s: *const Sink) usize {
        return s.first_large orelse s.small_total;
    }
};

const Output = struct {
    kind: enum { file, stdout, stderr },
    sink: Sink,
};

// ---------------------------------------------------------------- parser

fn isBlank(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == 0x0b or c == 0x0c;
}

fn isSpace(c: u8) bool {
    return isBlank(c) or c == '\n';
}

const ParseError = CompileFailure;

const Parser = struct {
    a: Allocator,
    options: Options,
    st: *State,
    diag: *CompileError,
    chunk: Chunk = undefined,
    pos: usize = 0,
    cmds: std.ArrayList(Command) = .empty,
    blocks: std.ArrayList(usize) = .empty,
    /// An a/i/c whose text goes on in the next chunk.
    pending: ?usize = null,
    pending_text: Bytes = .empty,
    /// False only for "a\" with nothing at all after it.
    pending_started: bool = false,

    fn peek(p: *const Parser) ?u8 {
        return if (p.pos < p.chunk.text.len) p.chunk.text[p.pos] else null;
    }

    fn next(p: *Parser) ?u8 {
        const c = p.peek() orelse return null;
        p.pos += 1;
        return c;
    }

    fn eat(p: *Parser, c: u8) bool {
        if (p.peek() != c) return false;
        p.pos += 1;
        return true;
    }

    fn skipBlanks(p: *Parser) void {
        while (p.peek()) |c| {
            if (!isBlank(c)) break;
            p.pos += 1;
        }
    }

    fn locate(p: *Parser, kind: CompileError.Kind) void {
        p.diag.kind = kind;
        p.diag.chunk = p.chunk;
        p.diag.pos = p.pos;
        const before = p.chunk.text[0..@min(p.pos -| 1, p.chunk.text.len)];
        p.diag.line = 1 + std.mem.countScalar(u8, before, '\n');
    }

    fn failWith(p: *Parser, comptime fmt: []const u8, args: anytype) error{BadProgram} {
        p.locate(.syntax);
        const text = std.fmt.bufPrint(&p.diag.message_buf, fmt, args) catch &p.diag.message_buf;
        p.diag.message_len = text.len;
        return error.BadProgram;
    }

    fn fail(p: *Parser, message: []const u8) error{BadProgram} {
        return p.failWith("{s}", .{message});
    }

    fn setName(p: *Parser, name: []const u8) void {
        p.diag.name_len = @min(name.len, p.diag.name_buf.len);
        @memcpy(p.diag.name_buf[0..p.diag.name_len], name[0..p.diag.name_len]);
    }

    fn number(p: *Parser) ?u64 {
        var n: u64 = 0;
        const start = p.pos;
        while (p.peek()) |c| {
            if (!std.ascii.isDigit(c)) break;
            n = n *% 10 +% (c - '0');
            p.pos += 1;
        }
        return if (p.pos == start) null else n;
    }

    /// A label or version: up to a blank, a newline, `;`, `#` or `}`. What
    /// follows is the next command, with or without a separator.
    fn word(p: *Parser) []const u8 {
        const start = p.pos;
        while (p.peek()) |c| {
            if (std.mem.indexOfScalar(u8, " \t\n;#}", c) != null) break;
            p.pos += 1;
        }
        return p.chunk.text[start..p.pos];
    }

    fn restOfLine(p: *Parser) []const u8 {
        const start = p.pos;
        while (p.peek()) |c| {
            if (c == '\n') break;
            p.pos += 1;
        }
        // The newline stays: an `s` command may still fail, before it.
        return p.chunk.text[start..p.pos];
    }

    fn endOfCommand(p: *Parser) ParseError!void {
        p.skipBlanks();
        const c = p.peek() orelse return;
        if (c == '#' or c == '}') return;
        p.pos += 1;
        if (c != ';' and c != '\n') return p.fail("extra characters after command");
    }

    fn parse(p: *Parser, chunks: []const Chunk) ParseError!void {
        const first = chunks[0].text;
        if (std.mem.startsWith(u8, first, "#n")) p.st.quiet = true;
        for (chunks) |chunk| {
            p.chunk = chunk;
            p.pos = 0;
            if (p.pending != null) {
                if (p.pending_started) try p.pending_text.append(p.a, '\n');
                try p.readText();
            }
            while (true) {
                while (p.peek()) |c| {
                    if (!isSpace(c) and c != ';') break;
                    p.pos += 1;
                }
                if (p.peek() == null) break;
                try p.command();
            }
        }
        if (p.pending != null) {
            if (p.pending_started) try p.pending_text.append(p.a, '\n');
            try p.finishText();
        }
        if (p.blocks.items.len > 0) {
            p.chunk = chunks[0];
            p.pos = 0;
            p.locate(.unmatched_brace);
            return error.BadProgram;
        }
        try p.resolveLabels();
    }

    fn resolveLabels(p: *Parser) ParseError!void {
        var labels: std.StringHashMapUnmanaged(usize) = .empty;
        for (p.cmds.items, 0..) |cmd, i| {
            if (cmd.op != ':') continue;
            const entry = try labels.getOrPut(p.a, cmd.text);
            if (!entry.found_existing) entry.value_ptr.* = i;
        }
        for (p.cmds.items) |*cmd| {
            if (cmd.op != 'b' and cmd.op != 't' and cmd.op != 'T') continue;
            if (cmd.text.len == 0) {
                cmd.target = p.cmds.items.len;
            } else if (labels.get(cmd.text)) |i| {
                cmd.target = i;
            } else {
                p.locate(.missing_label);
                p.setName(cmd.text);
                return error.BadProgram;
            }
        }
    }

    fn firstAddress(p: *Parser) ParseError!Address {
        const c = p.peek() orelse return .none;
        switch (c) {
            '0'...'9' => {
                const n = p.number().?;
                if (!p.options.posix and p.eat('~')) {
                    const step = p.number() orelse 0;
                    if (step != 0) return .{ .step = .{ .first = n, .step = step } };
                    // "0~0" is rejected at once, before any second address.
                    if (n == 0) {
                        _ = p.next();
                        return p.fail("invalid usage of line address 0");
                    }
                }
                return .{ .line = n };
            },
            '+', '~' => {
                if (p.options.posix) return .none;
                p.pos += 1;
                _ = p.next();
                return p.fail("invalid usage of +N or ~N as first address");
            },
            '$', '/', '\\' => return p.commonAddress(),
            else => return .none,
        }
    }

    /// `$`, `/re/` or `\cREc`, allowed on both sides of the comma.
    fn commonAddress(p: *Parser) ParseError!Address {
        var delim = p.next().?;
        if (delim == '$') return .last;
        if (delim == '\\') delim = p.next() orelse return p.fail("unterminated address regex");
        const raw = try p.regexPart(delim) orelse return p.fail("unterminated address regex");
        var ref: RegexRef = .{ .shown = raw };
        while (!p.options.posix) {
            p.skipBlanks();
            if (p.eat('I')) {
                ref.icase = true;
            } else if (p.eat('M')) {
                ref.multiline = true;
            } else break;
        }
        if (raw.len == 0) {
            if (ref.icase or ref.multiline) return p.fail("cannot specify modifiers on empty regexp");
        } else ref.re = try p.compileRegex(raw, ref.icase, ref.multiline);
        return .{ .regex = ref };
    }

    fn secondAddress(p: *Parser) ParseError!Address {
        const c = p.peek() orelse return p.fail("unexpected `,'");
        switch (c) {
            '0'...'9' => return .{ .line = p.number().? },
            '+', '~' => {
                p.pos += 1;
                if (p.options.posix) return p.fail("unexpected `,'");
                const n = p.number() orelse {
                    _ = p.next();
                    return p.fail("expected newer version of sed");
                };
                return if (c == '+') .{ .plus = n } else .{ .multiple = n };
            },
            '$', '/', '\\' => return p.commonAddress(),
            else => {
                p.pos += 1;
                return p.fail("unexpected `,'");
            },
        }
    }

    fn command(p: *Parser) ParseError!void {
        var cmd: Command = .{ .op = 0 };
        cmd.a1 = try p.firstAddress();
        if (cmd.a1 != .none) {
            p.skipBlanks();
            if (p.eat(',')) {
                p.skipBlanks();
                cmd.a2 = try p.secondAddress();
            }
        }
        p.skipBlanks();
        var op = p.next() orelse return p.fail("missing command");
        // `0r FILE` puts the file before the first line.
        const before_first = op == 'r' and cmd.a1 == .line and cmd.a1.line == 0 and cmd.a2 == .none and !p.options.posix;
        if (before_first) {
            cmd.a1.line = 1;
            cmd.before = true;
        }
        // Reported at the first character after the addresses.
        if (cmd.a1 == .line and cmd.a1.line == 0 and (cmd.a2 != .regex or p.options.posix))
            return p.fail("invalid usage of line address 0");
        if (op == '!') {
            cmd.negate = true;
            p.skipBlanks();
            if (p.eat('!')) return p.fail("multiple `!'s");
            op = p.next() orelse return p.fail("missing command");
        }
        cmd.op = op;
        const addressed = cmd.a1 != .none;
        if (p.options.posix) {
            if (std.mem.indexOfScalar(u8, "eFzTWRQvL", op) != null) return p.failWith("unknown command: `{c}'", .{op});
            if (cmd.a2 != .none and std.mem.indexOfScalar(u8, "ai=rl", op) != null) return p.fail("command only uses one address");
        }

        switch (op) {
            '#' => {
                if (addressed) return p.fail("comments don't accept any addresses");
                _ = p.restOfLine();
                return;
            },
            '{' => try p.blocks.append(p.a, p.cmds.items.len),
            '}' => {
                if (p.blocks.items.len == 0) return p.fail("unexpected `}'");
                if (addressed) return p.fail("`}' doesn't want any addresses");
                const open = p.blocks.pop().?;
                p.cmds.items[open].target = p.cmds.items.len;
                try p.endOfCommand();
            },
            ':' => {
                if (addressed) return p.fail(": doesn't want any addresses");
                p.skipBlanks();
                cmd.text = p.word();
                if (cmd.text.len == 0) return p.fail("\":\" lacks a label");
                cmd.text = try p.a.dupe(u8, cmd.text);
            },
            'b', 't', 'T' => {
                p.skipBlanks();
                cmd.text = try p.a.dupe(u8, p.word());
            },
            'v' => {
                p.skipBlanks();
                if (newerThanUs(p.word())) return p.fail("expected newer version of sed");
                return;
            },
            'q', 'Q', 'l', 'L' => {
                if ((op == 'q' or op == 'Q') and cmd.a2 != .none) return p.fail("command only uses one address");
                p.skipBlanks();
                if (!p.options.posix) cmd.number = p.number();
                try p.endOfCommand();
            },
            '=', 'd', 'D', 'g', 'G', 'h', 'H', 'n', 'N', 'p', 'P', 'x', 'z', 'F' => try p.endOfCommand(),
            'a', 'i', 'c' => {
                p.skipBlanks();
                const expected = "expected \\ after `a', `c' or `i'";
                const c = p.peek() orelse return p.fail(expected);
                if (c == '\n') {
                    p.pos += 1;
                    return p.fail(expected);
                }
                if (p.options.posix and c != '\\') {
                    p.pos += 1;
                    return p.fail(expected);
                }
                p.pending = p.cmds.items.len;
                p.pending_text = .empty;
                p.pending_started = false;
                try p.cmds.append(p.a, cmd);
                if (p.eat('\\')) {
                    if (p.peek() == null) {
                        if (p.chunk.newline) {
                            try p.pending_text.append(p.a, '\n');
                            return p.finishText();
                        }
                        if (p.options.posix) return p.fail("incomplete command");
                        return;
                    }
                    _ = p.eat('\n');
                }
                return p.readText();
            },
            'r', 'R', 'w', 'W' => {
                try p.checkSandbox();
                const name = try p.fileName();
                if (op == 'r' or op == 'R') {
                    cmd.text = try p.a.dupe(u8, name);
                } else cmd.output = try p.openOutput(name);
            },
            'e' => {
                try p.checkSandbox();
                p.skipBlanks();
                cmd.text = try p.a.dupe(u8, p.restOfLine());
            },
            's' => cmd.subst = try p.substitution(),
            'y' => cmd.trans = try p.transliteration(),
            else => return p.failWith("unknown command: `{c}'", .{op}),
        }
        try p.cmds.append(p.a, cmd);
    }

    fn checkSandbox(p: *Parser) ParseError!void {
        if (p.options.sandbox) return p.fail("e/r/w commands disabled in sandbox mode");
    }

    fn fileName(p: *Parser) ParseError![]const u8 {
        p.skipBlanks();
        if (p.peek() == null or p.peek() == '\n') return p.fail("missing filename in r/R/w/W commands");
        return p.restOfLine();
    }

    /// The text of the pending a/i/c, up to a newline that no backslash
    /// precedes, or into the next chunk.
    fn readText(p: *Parser) ParseError!void {
        p.pending_started = true;
        while (p.next()) |c| {
            if (c == '\n') break;
            if (c != '\\') {
                try p.pending_text.append(p.a, c);
                continue;
            }
            const d = p.next() orelse return;
            if (d != '\n') try p.pending_text.append(p.a, '\\');
            try p.pending_text.append(p.a, d);
        }
        try p.pending_text.append(p.a, '\n');
        try p.finishText();
    }

    fn finishText(p: *Parser) ParseError!void {
        const escaped = try p.escapes(p.pending_text.items, .text);
        var text: Bytes = .empty;
        var i: usize = 0;
        while (i < escaped.len) : (i += 1) {
            if (escaped[i] == '\\' and i + 1 < escaped.len) i += 1;
            try text.append(p.a, escaped[i]);
        }
        p.cmds.items[p.pending.?].text = text.items;
        p.pending = null;
    }

    fn openOutput(p: *Parser, name: []const u8) ParseError!*Output {
        for (p.st.outputs.items) |output| {
            if (std.mem.eql(u8, output.sink.name, name)) return output;
        }
        const output = try p.a.create(Output);
        output.* = .{
            .kind = if (std.mem.eql(u8, name, "/dev/stdout")) .stdout else if (std.mem.eql(u8, name, "/dev/stderr")) .stderr else .file,
            .sink = .{ .fd = null, .name = try p.a.dupe(u8, name) },
        };
        try p.st.outputs.append(p.a, output);
        if (output.kind == .file) {
            var errno: LX.E = .SUCCESS;
            output.sink.fd = sys.openFd(name, sys.O.WRONLY | sys.O.CREAT | sys.O.TRUNC, 0o666, &errno) orelse {
                p.locate(.open_output);
                p.setName(name);
                p.diag.errno = errno;
                return error.BadProgram;
            };
        }
        return output;
    }

    /// The text of a regex up to `delim`; null if it does not end. A bracket
    /// expression may contain the delimiter. `\delim` and `\n` are replaced
    /// here, as they mean the same inside the matcher's syntax and out.
    fn regexPart(p: *Parser, delim: u8) ParseError!?[]const u8 {
        var out: Bytes = .empty;
        while (p.next()) |c| {
            if (c == delim) return out.items;
            switch (c) {
                '\n' => return null,
                '\\' => {
                    const d = p.next() orelse return null;
                    if (d == delim) {
                        try out.append(p.a, d);
                    } else if (d == 'n') {
                        try out.append(p.a, '\n');
                    } else try out.appendSlice(p.a, &.{ '\\', d });
                },
                '[' => {
                    const end = bracketEnd(p.chunk.text, p.pos - 1);
                    try out.appendSlice(p.a, p.chunk.text[p.pos - 1 .. end.index]);
                    p.pos = end.index;
                    if (!end.closed) return null;
                },
                else => try out.append(p.a, c),
            }
        }
        return null;
    }

    fn replacementPart(p: *Parser, delim: u8) ParseError!?[]const u8 {
        var out: Bytes = .empty;
        while (p.next()) |c| {
            if (c == delim) return out.items;
            if (c != '\\') {
                try out.append(p.a, c);
                continue;
            }
            const d = p.next() orelse return null;
            // An `&` that was the delimiter stays itself.
            if (d != delim or d == '&') try out.append(p.a, '\\');
            try out.append(p.a, d);
        }
        return null;
    }

    fn substitution(p: *Parser) ParseError!*Substitution {
        const unterminated = "unterminated `s' command";
        const delim = p.next() orelse return p.fail(unterminated);
        if (delim == '\n' or delim == '\\') return p.fail(unterminated);
        const raw = try p.regexPart(delim) orelse return p.fail(unterminated);
        const replacement = try p.replacementPart(delim) orelse return p.fail(unterminated);

        const s = try p.a.create(Substitution);
        s.* = .{ .regex = .{ .shown = raw }, .parts = &.{} };
        while (p.peek()) |c| {
            if (c == '#' or c == '}') break;
            p.pos += 1;
            switch (c) {
                ';', '\n' => break,
                'g' => {
                    if (s.global) return p.fail("multiple `g' options to `s' command");
                    s.global = true;
                },
                'p' => {
                    if (s.print) return p.fail("multiple `p' options to `s' command");
                    s.print = true;
                },
                '0'...'9' => {
                    if (s.nth != 0) return p.fail("multiple number options to `s' command");
                    p.pos -= 1;
                    s.nth = p.number().?;
                    if (s.nth == 0) return p.fail("number option to `s' command may not be zero");
                },
                'i', 'I', 'm', 'M' => {
                    if (p.options.posix) return p.fail("unknown option to `s'");
                    if (c == 'i' or c == 'I') s.regex.icase = true else s.regex.multiline = true;
                },
                'e' => {
                    if (p.options.posix) return p.fail("unknown option to `s'");
                    try p.checkSandbox();
                    s.eval = true;
                },
                'w' => {
                    try p.checkSandbox();
                    s.output = try p.openOutput(try p.fileName());
                    break;
                },
                else => if (!isBlank(c)) return p.fail("unknown option to `s'"),
            }
        }

        if (raw.len == 0) {
            if (s.regex.icase or s.regex.multiline) return p.fail("cannot specify modifiers on empty regexp");
        } else s.regex.re = try p.compileRegex(raw, s.regex.icase, s.regex.multiline);

        var highest: u8 = 0;
        s.parts = try p.replacementParts(try p.escapes(replacement, .replacement), &highest);
        if (s.regex.re) |re| {
            if (highest > re.re.groupCount()) return p.failWith("invalid reference \\{d} on `s' command's RHS", .{highest});
        }
        return s;
    }

    fn replacementParts(p: *Parser, text: []const u8, highest: *u8) ParseError![]const Part {
        var parts: std.ArrayList(Part) = .empty;
        var literal: Bytes = .empty;
        var i: usize = 0;
        while (i < text.len) : (i += 1) {
            var c = text[i];
            var part: ?Part = null;
            if (c == '&') {
                part = .{ .group = 0 };
            } else if (c == '\\' and i + 1 < text.len) {
                i += 1;
                c = text[i];
                part = switch (c) {
                    '0'...'9' => .{ .group = c - '0' },
                    else => if (p.options.posix) null else switch (c) {
                        'U' => .upper_all,
                        'L' => .lower_all,
                        'u' => .upper_one,
                        'l' => .lower_one,
                        'E' => .case_end,
                        else => null,
                    },
                };
            }
            if (part) |found| {
                if (literal.items.len > 0) {
                    try parts.append(p.a, .{ .literal = literal.items });
                    literal = .empty;
                }
                if (found == .group) highest.* = @max(highest.*, found.group);
                try parts.append(p.a, found);
            } else try literal.append(p.a, c);
        }
        if (literal.items.len > 0) try parts.append(p.a, .{ .literal = literal.items });
        return parts.items;
    }

    fn compileRegex(p: *Parser, raw: []const u8, icase: bool, multiline: bool) ParseError!*Regex {
        const pattern = try p.escapes(raw, .regex);
        if (posixre.bareClass(pattern)) {
            p.locate(.bare_class);
            return error.BadProgram;
        }
        const ere = p.options.ere;
        const utf8 = p.options.utf8;
        var flags: posixre.Flags = .{};
        const body = posixre.translateFlags(p.a, pattern, ere, .{
            .utf8 = utf8,
            .icase = icase,
            .dot_newline = true,
            .strict_interval_start = true,
            .posix = p.options.posix,
            .newline_stops = multiline,
        }, &flags) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.BadPattern => return p.fail(posixre.diagnoseMode(pattern, ere)),
        };
        // With M, `.` stops at newlines, and `^` and `$` match at them unless
        // lines are NUL-separated.
        const prefix = if (!multiline) "(?s)" else if (p.options.null_data) "" else "(?m)";
        const source = try std.mem.concat(p.a, u8, &.{ prefix, body });
        const re = try p.a.create(Regex);
        re.* = .{
            .re = regex.Regex.compile(p.a, source, .{ .dialect = .perl, .ignore_case = icase, .limits = posixre.big_limits }, null) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return p.fail(posixre.diagnoseMode(pattern, ere)),
            },
            .longest = try posixre.Longest.compile(p.a, .{
                .pattern = pattern,
                .ere = ere,
                .body = body,
                .prefix = prefix,
                .flags = flags,
                .ignore_case = icase,
                .utf8 = utf8,
                .multiline = multiline and !p.options.null_data,
            }),
            .index = p.st.regexes.items.len,
            .characters = utf8 and flags.mb,
        };
        try p.st.regexes.append(p.a, re);
        return re;
    }

    fn escapes(p: *Parser, src: []const u8, context: Context) ParseError![]const u8 {
        return convertEscapes(p.a, src, context, p.options.posix) catch |e| switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            error.Recursive => p.fail("recursive escaping after \\c not allowed"),
        };
    }

    fn transliteration(p: *Parser) ParseError!*Transliteration {
        const unterminated = "unterminated `y' command";
        const delim = p.next() orelse return p.fail(unterminated);
        var sides: [2]Bytes = .{ .empty, .empty };
        for (&sides) |*side| {
            while (true) {
                const c = p.next() orelse return p.fail(unterminated);
                if (c == delim) break;
                if (c == '\\') {
                    const d = p.next() orelse return p.fail(unterminated);
                    if (d != delim) try side.append(p.a, '\\');
                    try side.append(p.a, d);
                } else try side.append(p.a, c);
            }
        }
        for (&sides) |*side| {
            var n: usize = 0;
            var i: usize = 0;
            const text = side.items;
            while (i < text.len) : (i += 1) {
                var c = text[i];
                if (c == '\\' and delim != '\\' and i + 1 < text.len) {
                    i += 1;
                    c = switch (text[i]) {
                        '\\', '\n' => text[i],
                        'a' => 0x07,
                        'f' => 0x0c,
                        'n' => '\n',
                        'r' => '\r',
                        't' => '\t',
                        'v' => 0x0b,
                        else => return p.failWith("unknown command: `{c}'", .{text[i]}),
                    };
                }
                text[n] = c;
                n += 1;
            }
            side.shrinkRetainingCapacity(n);
        }

        const t = try p.a.create(Transliteration);
        t.* = .{ .from = sides[0].items, .to = sides[1].items, .table = null, .pairs = &.{} };
        const utf8 = p.options.utf8;
        var pairs: std.ArrayList([2][]const u8) = .empty;
        var single = true;
        var i: usize = 0;
        var j: usize = 0;
        while (i < t.from.len and j < t.to.len) {
            const n = unitLength(utf8, t.from, i);
            const m = unitLength(utf8, t.to, j);
            if (n != 1 or m != 1) single = false;
            try pairs.append(p.a, .{ t.from[i..][0..n], t.to[j..][0..m] });
            i += n;
            j += m;
        }
        if (i < t.from.len or j < t.to.len) return p.fail("strings for `y' command are different lengths");
        if (single) {
            const table = try p.a.create([256]u8);
            for (table, 0..) |*slot, byte| slot.* = @intCast(byte);
            var k = pairs.items.len;
            while (k > 0) {
                k -= 1;
                table[pairs.items[k][0][0]] = pairs.items[k][1][0];
            }
            t.table = table;
        } else t.pairs = pairs.items;
        try p.endOfCommand();
        return t;
    }
};

fn unitLength(utf8: bool, s: []const u8, i: usize) usize {
    return if (utf8 and s[i] >= 0x80) unicode.decode(s, i).len else 1;
}

/// Whether `version` (of the `v` command) asks for more than GNU sed 4.9.
fn newerThanUs(version: []const u8) bool {
    var parts = std.mem.splitScalar(u8, version, '.');
    for ([_]i64{ 4, 9, 0 }) |ours| {
        const part = parts.next() orelse "";
        const theirs = std.fmt.parseInt(i64, part, 10) catch 0;
        if (theirs != ours) return theirs > ours;
    }
    return false;
}

/// Where the bracket expression opening at `text[start]` ends. It is not
/// closed if the text ends first or a member is a newline; `index` is then
/// just past what made it so.
fn bracketEnd(text: []const u8, start: usize) struct { index: usize, closed: bool } {
    var i = start + 1;
    if (i < text.len and text[i] == '^') i += 1;
    if (i < text.len and text[i] == ']') i += 1;
    while (i < text.len) : (i += 1) {
        switch (text[i]) {
            ']' => return .{ .index = i + 1, .closed = true },
            '\n' => return .{ .index = i + 1, .closed = false },
            // "[:", "[." and "[=" run to their own terminator, whatever is
            // between.
            '[' => if (i + 1 < text.len and (text[i + 1] == ':' or text[i + 1] == '.' or text[i + 1] == '=')) {
                const close = [2]u8{ text[i + 1], ']' };
                i = (std.mem.findPos(u8, text, i + 2, &close) orelse break) + 1;
            },
            else => {},
        }
    }
    return .{ .index = text.len, .closed = false };
}

const Context = enum { regex, replacement, text };

/// The character escapes sed adds to the regex and replacement syntax. In a
/// regex the character goes in as it is, so `\x2a` is the operator `*`, as
/// in GNU sed; in a replacement it stays ordinary. --posix leaves bracket
/// expressions alone.
fn convertEscapes(a: Allocator, src: []const u8, context: Context, posix: bool) error{ OutOfMemory, Recursive }![]const u8 {
    var out: Bytes = .empty;
    var bracket_end: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        const c = src[i];
        const in_bracket = i < bracket_end;
        if (context == .regex and !in_bracket and c == '[') {
            bracket_end = bracketEnd(src, i).index;
            try out.append(a, c);
            i += 1;
            continue;
        }
        if (c != '\\' or i + 1 >= src.len or (posix and in_bracket)) {
            try out.append(a, c);
            i += 1;
            continue;
        }
        const d = src[i + 1];
        var length: usize = 2;
        const byte: ?u8 = switch (d) {
            'a' => 0x07,
            'f' => 0x0c,
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            'v' => 0x0b,
            'c' => control: {
                if (i + 2 >= src.len or (in_bracket and src[i + 2] == ']')) {
                    if (in_bracket) break :control null;
                    if (context != .text) break :control '\\';
                    i += 2;
                    continue;
                }
                length = 3;
                // The control character of a backslash is written `\c\\`.
                if (src[i + 2] == '\\' and context != .text) {
                    if (i + 3 >= src.len or src[i + 3] != '\\') return error.Recursive;
                    length = 4;
                }
                break :control std.ascii.toUpper(src[i + 2]) ^ 0x40;
            },
            'd', 'o', 'x' => numeric: {
                const base: u8 = if (d == 'd') 10 else if (d == 'o') 8 else 16;
                const most: usize = if (d == 'x') 2 else 3;
                var value: u32 = 0;
                var n: usize = 0;
                while (n < most and i + 2 + n < src.len) : (n += 1) {
                    const digit = std.fmt.charToDigit(src[i + 2 + n], base) catch break;
                    value = value * base + digit;
                }
                if (n == 0) break :numeric null;
                length = 2 + n;
                break :numeric @truncate(value);
            },
            else => null,
        };
        if (byte) |b| {
            const special = !in_bracket and switch (context) {
                .regex => false,
                .replacement => b == '&' or b == '\\',
                .text => b == '\\',
            };
            if (special) try out.append(a, '\\');
            try out.append(a, b);
            i += length;
        } else if (in_bracket) {
            // A backslash is an ordinary member. Two of them are taken
            // together: the second starts no escape.
            try out.append(a, '\\');
            if (d == '\\') try out.append(a, '\\');
            i += if (d == '\\') 2 else 1;
        } else {
            try out.appendSlice(a, &.{ '\\', d });
            i += 2;
        }
    }
    return out.items;
}

/// Compile `chunks` (at least one). On `error.BadProgram` `diag` says why.
pub fn compile(env: Env, options: Options, chunks: []const Chunk, diag: *CompileError) CompileFailure!Program {
    diag.* = .{};
    const arena = try env.gpa.create(std.heap.ArenaAllocator);
    errdefer env.gpa.destroy(arena);
    arena.* = .init(env.gpa);
    errdefer arena.deinit();
    const a = arena.allocator();
    const st = try a.create(State);
    st.* = .{};
    errdefer st.release();
    st.first_chunk = chunks[0];
    st.first_chunk.name = try a.dupe(u8, chunks[0].name);
    st.first_chunk.text = "";
    var parser: Parser = .{ .a = a, .options = options, .st = st, .diag = diag };
    try parser.parse(chunks);
    st.cmds = parser.cmds.items;
    return .{ .arena = arena, .gpa = env.gpa, .st = st };
}

// ---------------------------------------------------------------- input

/// Buffered lines of one descriptor.
const Stream = struct {
    fd: sys.Handle,
    owned: bool,
    /// Reading may wait for someone, who may be waiting for our output.
    live: bool,
    name: []const u8,
    debug_name: []const u8,
    buf: []u8 = &.{},
    start: usize = 0,
    end: usize = 0,
    eof: bool = false,

    fn deinit(s: *Stream, gpa: Allocator) void {
        gpa.free(s.buf);
        if (s.owned) _ = sys.closeFd(s.fd);
    }

    /// Give back what was read ahead to whoever reads the descriptor next.
    fn unread(s: *Stream) void {
        if (s.owned or s.live or s.end == s.start) return;
        var errno: LX.E = .SUCCESS;
        _ = sys.seekFd(s.fd, -@as(i64, @intCast(s.end - s.start)), 1, &errno);
        s.start = s.end;
    }
};

fn isLive(fd: sys.Handle) bool {
    var errno: LX.E = .SUCCESS;
    const st = sys.fstatFd(fd, &errno) orelse return true;
    return !st.isReg();
}

// ---------------------------------------------------------------- run

/// `Fatal`: reported, but output written so far is still wanted.
/// `OutputFailed`: reported, and nothing more can be written.
const Halt = error{ OutOfMemory, Fatal, OutputFailed };

const Space = struct {
    text: Bytes = .empty,
    /// Whether the line it came from ended in a newline.
    terminated: bool = true,
};

const Range = struct {
    active: bool = false,
    end: u64 = 0,
};

const Append = union(enum) {
    text: []const u8,
    file: []const u8,
    /// A line taken by `R`; owned.
    line: []u8,
};

const Destination = union(enum) {
    out,
    out_again,
    err,
    sink: *Sink,
};

const Flow = enum {
    /// The end of the script: print and go on.
    next,
    /// Go on without printing.
    delete,
    /// `D`: run the script again on what is left.
    restart,
    /// Stop altogether.
    quit,
    /// `q`: the same, after completing the last line.
    quit_terminated,
};

const Reader = struct {
    name: []const u8,
    stream: ?Stream,
};

const Runner = struct {
    env: Env,
    gpa: Allocator,
    options: Options,
    st: *State,
    out: *Io.Writer,
    observer: Observer,
    /// Names --follow-symlinks arrives at.
    names: std.heap.ArenaAllocator,
    quiet: bool,
    delim: u8,
    status: u8 = 0,

    // Where lines come from: the inputs of the current file group.
    group: []const Input = &.{},
    group_next: usize = 0,
    stream: ?Stream = null,
    line: u64 = 0,
    line_name: []const u8 = "-",
    line_debug_name: []const u8 = "",

    pattern: Space = .{},
    hold: Space = .{},
    work: Bytes = .empty,
    appends: std.ArrayList(Append) = .empty,
    ranges: []Range = &.{},
    finders: []?posixre.Finder = &.{},
    last_regex: ?*Regex = null,
    readers: std.ArrayList(Reader) = .empty,
    replaced: bool = false,

    /// What is on its way to `out`.
    standard: Sink = .{ .fd = null, .name = "stdout", .standard = true },

    /// Where normal output goes: standard output or the file being rewritten.
    current: Destination = .out,
    out_owed: bool = false,
    /// `w /dev/stdout` and `w /dev/stderr` keep their own account of lines.
    again_owed: bool = false,
    err_owed: bool = false,

    debug_depth: usize = 0,

    fn deinit(r: *Runner) void {
        const gpa = r.gpa;
        if (r.stream) |*s| s.deinit(gpa);
        r.pattern.text.deinit(gpa);
        r.hold.text.deinit(gpa);
        r.work.deinit(gpa);
        r.standard.buf.deinit(gpa);
        r.clearAppends();
        r.appends.deinit(gpa);
        gpa.free(r.ranges);
        for (r.finders) |*finder| if (finder.*) |*f| f.deinit();
        gpa.free(r.finders);
        for (r.readers.items) |*reader| if (reader.stream) |*s| s.deinit(gpa);
        r.readers.deinit(gpa);
        r.names.deinit();
    }

    fn clearAppends(r: *Runner) void {
        for (r.appends.items) |item| if (item == .line) r.gpa.free(item.line);
        r.appends.clearRetainingCapacity();
    }

    fn fatal(r: *Runner, status: u8, event: Event) Halt {
        r.status = status;
        r.observer.emit(event);
        return error.Fatal;
    }

    fn writeFailed(r: *Runner, name: []const u8, items: usize, errno: ?LX.E) Halt {
        return r.reportWrite(name, items, errno, false);
    }

    fn reportWrite(r: *Runner, name: []const u8, items: usize, errno: ?LX.E, flush: bool) Halt {
        r.status = 4;
        r.observer.emit(.{ .write_error = .{ .name = name, .items = items, .errno = errno, .flush = flush } });
        return error.OutputFailed;
    }

    // ------------------------------------------------------------ output

    fn writeOut(r: *Runner, bytes: []const u8) Halt!void {
        try r.writeSink(&r.standard, bytes);
    }

    fn flushOut(r: *Runner) Halt!void {
        try r.flushSink(&r.standard);
        r.out.flush() catch return r.reportWrite("stdout", r.standard.items(), null, true);
    }

    fn writeSink(r: *Runner, sink: *Sink, bytes: []const u8) Halt!void {
        if (bytes.len == 0) return;
        if (r.options.unbuffered) return r.writeThrough(sink, bytes, bytes.len);
        if (sink.first_large == null) {
            if (sink.small_total + bytes.len > Sink.report_buffer) {
                sink.first_large = bytes.len;
            } else sink.small_total += bytes.len;
        }
        // No need to copy a piece that would be written at once anyway.
        if (sink.buf.items.len == 0 and bytes.len > Sink.flush_above)
            return r.writeThrough(sink, bytes, sink.items());
        try sink.buf.appendSlice(r.gpa, bytes);
        if (sink.buf.items.len > Sink.flush_above) try r.flushSink(sink);
    }

    fn writeThrough(r: *Runner, sink: *Sink, bytes: []const u8, items: usize) Halt!void {
        if (sink.standard) {
            // Output that never filled a buffer fails when it is flushed.
            const flush = r.options.unbuffered or sink.first_large == null;
            r.out.writeAll(bytes) catch return r.reportWrite(sink.name, items, null, flush);
            r.out.flush() catch return r.reportWrite(sink.name, items, null, flush);
        } else {
            const errno: ?LX.E = if (sink.fd) |fd| sys.writeAllFd(fd, bytes) else .BADF;
            if (errno) |e| return r.reportWrite(sink.name, items, e, r.options.unbuffered or sink.first_large == null);
        }
    }

    fn flushSink(r: *Runner, sink: *Sink) Halt!void {
        if (sink.buf.items.len == 0) return;
        defer sink.buf.clearRetainingCapacity();
        try r.writeThrough(sink, sink.buf.items, sink.items());
    }

    fn write(r: *Runner, to: Destination, bytes: []const u8) Halt!void {
        switch (to) {
            .out, .out_again => try r.writeOut(bytes),
            .err => {
                const w = r.options.stderr orelse return;
                if (bytes.len == 0) return;
                w.writeAll(bytes) catch return r.writeFailed("stderr", bytes.len, null);
                w.flush() catch return r.writeFailed("stderr", bytes.len, null);
            },
            .sink => |sink| try r.writeSink(sink, bytes),
        }
    }

    fn owedBy(r: *Runner, to: Destination) *bool {
        return switch (to) {
            .out => &r.out_owed,
            .out_again => &r.again_owed,
            .err => &r.err_owed,
            .sink => |sink| &sink.owed,
        };
    }

    /// Write `bytes`, first completing a line left without its newline.
    fn emit(r: *Runner, to: Destination, bytes: []const u8) Halt!void {
        const owed = r.owedBy(to);
        if (owed.*) {
            owed.* = false;
            try r.write(to, &.{r.delim});
        }
        try r.write(to, bytes);
    }

    /// A line of input or part of one: it ends as the input did.
    fn emitLine(r: *Runner, to: Destination, bytes: []const u8, terminated: bool) Halt!void {
        try r.emit(to, bytes);
        if (terminated) {
            try r.write(to, &.{r.delim});
        } else r.owedBy(to).* = true;
    }

    fn emitPattern(r: *Runner, to: Destination) Halt!void {
        try r.emitLine(to, r.pattern.text.items, r.pattern.terminated);
    }

    fn emitFirstLine(r: *Runner, to: Destination) Halt!void {
        const text = r.pattern.text.items;
        if (std.mem.findScalar(u8, text, r.delim)) |end| {
            try r.emitLine(to, text[0..end], true);
        } else try r.emitPattern(to);
    }

    fn destination(output: *Output) Destination {
        return switch (output.kind) {
            .file => .{ .sink = &output.sink },
            .stdout => .out_again,
            .stderr => .err,
        };
    }

    fn autoprint(r: *Runner) Halt!void {
        if (!r.quiet) try r.emitPattern(r.current);
    }

    // ------------------------------------------------------------ input

    /// Make sure `stream` has unread bytes; false at its end.
    fn fill(r: *Runner, s: *Stream) Halt!bool {
        return r.fillOr(s, false);
    }

    /// With `peeking`, a file that cannot be read counts as ended: looking
    /// for the last line must not fail on a directory after it.
    fn fillOr(r: *Runner, s: *Stream, peeking: bool) Halt!bool {
        if (s.start < s.end) return true;
        if (s.eof) return false;
        if (s.buf.len == 0) s.buf = try r.gpa.alloc(u8, if (r.options.unbuffered) 1 else 65536);
        if (s.live) try r.flushOut();
        var errno: LX.E = .SUCCESS;
        const n = sys.readFd(s.fd, s.buf, &errno) orelse {
            if (peeking) return false;
            // Lines already written come out before the message.
            try r.flushOut();
            return r.fatal(4, .{ .read_error = .{ .name = s.name, .errno = errno } });
        };
        s.start = 0;
        s.end = n;
        s.eof = n == 0;
        return n > 0;
    }

    /// Append the next line to `to`; null at the end, else whether it ended
    /// in the delimiter.
    fn takeLine(r: *Runner, s: *Stream, to: *Bytes) Halt!?bool {
        var any = false;
        while (try r.fill(s)) {
            any = true;
            const have = s.buf[s.start..s.end];
            if (std.mem.findScalar(u8, have, r.delim)) |end| {
                to.appendSlice(r.gpa, have[0..end]) catch return r.lineTooLong(s);
                s.start += end + 1;
                return true;
            }
            to.appendSlice(r.gpa, have) catch return r.lineTooLong(s);
            s.start = s.end;
        }
        return if (any) false else null;
    }

    fn openInput(r: *Runner, input: Input) Halt!?Stream {
        const name = input.name orelse switch (input.source) {
            .path => |path| path,
            .file => "-",
        };
        switch (input.source) {
            .path => |given| {
                var errno: LX.E = .SUCCESS;
                const path = if (r.options.follow) try r.follow(given) else given;
                const shown = if (r.options.follow) path else name;
                const fd = sys.openFd(path, sys.O.RDONLY, 0, &errno) orelse {
                    r.status = 2;
                    r.observer.emit(.{ .cant_read = .{ .name = name, .errno = errno } });
                    return null;
                };
                return .{ .fd = fd, .owned = true, .live = isLive(fd), .name = shown, .debug_name = shown };
            },
            .file => |file| {
                const standard = std.mem.eql(u8, name, "-");
                return .{ .fd = file.handle, .owned = false, .live = isLive(file.handle), .name = name, .debug_name = if (standard) "STDIN" else name };
            },
        }
    }

    /// The file at the end of the chain of symbolic links starting at `path`,
    /// for --follow-symlinks. A link or name that cannot be read is fatal.
    fn follow(r: *Runner, path: []const u8) Halt![]const u8 {
        const a = r.names.allocator();
        var current = path;
        for (0..40) |_| {
            var errno: LX.E = .SUCCESS;
            var buf: [4096]u8 = undefined;
            const st = sys.fileStat(current, false, &errno) orelse
                return r.fatal(4, .{ .readlink_failed = .{ .name = current, .errno = errno } });
            if (!st.isLink()) return current;
            const n = sys.readlinkPath(current, &buf, &errno) orelse
                return r.fatal(4, .{ .readlink_failed = .{ .name = current, .errno = errno } });
            const target = buf[0..n];
            current = if (std.fs.path.isAbsolute(target) or winpath.lastSep(current) == null)
                try a.dupe(u8, target)
            else
                try std.mem.concat(a, u8, &.{ directoryOf(current), target });
        }
        return r.fatal(4, .{ .readlink_failed = .{ .name = path, .errno = .LOOP, .follow = true } });
    }

    /// Whether another line follows, moving on to further files to find out.
    fn more(r: *Runner) Halt!bool {
        return r.moreOr(false);
    }

    fn moreOr(r: *Runner, peeking: bool) Halt!bool {
        while (true) {
            if (r.stream) |*s| {
                if (try r.fillOr(s, peeking and s.owned)) return true;
                s.deinit(r.gpa);
                r.stream = null;
            }
            if (r.group_next >= r.group.len) return false;
            r.stream = try r.openInput(r.group[r.group_next]);
            r.group_next += 1;
        }
    }

    /// No memory for more of a line: GNU counts it as a failed read.
    fn lineTooLong(r: *Runner, s: *const Stream) Halt {
        r.flushOut() catch |e| return e;
        return r.fatal(4, .{ .read_error = .{ .name = s.name, .errno = .NOMEM } });
    }

    /// Append the next line to the pattern space; `more` said there is one.
    fn readLine(r: *Runner) Halt!void {
        const s = &r.stream.?;
        r.line_name = s.name;
        r.line_debug_name = s.debug_name;
        r.pattern.terminated = (try r.takeLine(s, &r.pattern.text)) orelse true;
        r.line +%= 1;
        r.replaced = false;
    }

    // ------------------------------------------------------------ queued

    fn flushAppends(r: *Runner) Halt!void {
        defer r.clearAppends();
        for (r.appends.items) |item| switch (item) {
            .text, .line => |text| try r.emit(r.current, text),
            .file => |name| try r.copyFile(name),
        };
    }

    const Opened = struct { fd: sys.Handle, owned: bool };

    /// The file `r` or `R` names, if there is one to read.
    fn openSide(r: *Runner, name: []const u8) ?Opened {
        if (std.mem.eql(u8, name, "/dev/stdin")) {
            const file = r.options.stdin orelse return null;
            // For the process's own input the path starts a regular file
            // over each time; any other handle is simply read.
            if (@import("builtin").os.tag == .windows or file.handle != Io.File.stdin().handle)
                return .{ .fd = file.handle, .owned = false };
        }
        var errno: LX.E = .SUCCESS;
        const fd = sys.openFd(name, sys.O.RDONLY, 0, &errno) orelse return null;
        return .{ .fd = fd, .owned = true };
    }

    // Not inlined, nor is `shell`: their buffers must not become part of the
    // frame of every cycle.
    noinline fn copyFile(r: *Runner, name: []const u8) Halt!void {
        try r.emit(r.current, "");
        const file = r.openSide(name) orelse return;
        defer if (file.owned) {
            _ = sys.closeFd(file.fd);
        };
        var buf: [65536]u8 = undefined;
        while (true) {
            var errno: LX.E = .SUCCESS;
            const n = sys.readFd(file.fd, &buf, &errno) orelse
                return r.fatal(4, .{ .read_error = .{ .name = name, .errno = errno } });
            if (n == 0) return;
            try r.write(r.current, buf[0..n]);
        }
    }

    /// `R`: queue the next line of `name`.
    fn queueLine(r: *Runner, name: []const u8) Halt!void {
        const reader = for (r.readers.items) |*reader| {
            if (std.mem.eql(u8, reader.name, name)) break reader;
        } else new: {
            try r.readers.ensureUnusedCapacity(r.gpa, 1);
            const stream: ?Stream = if (r.openSide(name)) |file|
                .{ .fd = file.fd, .owned = file.owned, .live = false, .name = name, .debug_name = name }
            else
                null;
            r.readers.appendAssumeCapacity(.{ .name = name, .stream = stream });
            break :new &r.readers.items[r.readers.items.len - 1];
        };
        const s = if (reader.stream) |*s| s else return;
        // Read here rather than through `fill`: errors are worded the same,
        // but what is already buffered for output is not flushed first.
        var line: Bytes = .empty;
        errdefer line.deinit(r.gpa);
        var any = false;
        while (true) {
            if (s.start == s.end) {
                if (s.eof) break;
                if (s.buf.len == 0) s.buf = try r.gpa.alloc(u8, if (r.options.unbuffered) 1 else 4096);
                var errno: LX.E = .SUCCESS;
                const n = sys.readFd(s.fd, s.buf, &errno) orelse
                    return r.fatal(4, .{ .read_error = .{ .name = name, .errno = errno } });
                s.start = 0;
                s.end = n;
                s.eof = n == 0;
                continue;
            }
            any = true;
            const have = s.buf[s.start..s.end];
            if (std.mem.findScalar(u8, have, r.delim)) |end| {
                try line.appendSlice(r.gpa, have[0 .. end + 1]);
                s.start += end + 1;
                break;
            }
            try line.appendSlice(r.gpa, have);
            s.start = s.end;
        }
        if (!any) return;
        try r.appends.ensureUnusedCapacity(r.gpa, 1);
        r.appends.appendAssumeCapacity(.{ .line = try line.toOwnedSlice(r.gpa) });
    }

    // ------------------------------------------------------------ matching

    fn resolve(r: *Runner, ref: RegexRef) Halt!*Regex {
        const re = ref.re orelse r.last_regex orelse {
            try r.flushOut();
            return r.fatal(1, .{ .no_previous_regex = r.st.first_chunk });
        };
        r.last_regex = re;
        return re;
    }

    fn find(r: *Runner, re: *Regex, text: []const u8, from: usize) Halt!?regex.Match {
        const slot = &r.finders[re.index];
        if (slot.* == null) {
            slot.* = posixre.Finder.initParts(r.gpa, &re.re, if (re.longest) |*l| l else null) catch return error.OutOfMemory;
        }
        return slot.*.?.find(text, from) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            // A search that exceeds the matcher's limits finds nothing.
            else => return null,
        };
    }

    fn matches(r: *Runner, address: Address) Halt!bool {
        return switch (address) {
            .none, .plus, .multiple => false,
            .line => |n| r.line == n,
            .step => |s| r.line >= s.first and (r.line - s.first) % s.step == 0,
            .last => !try r.moreOr(true),
            .regex => |ref| try r.find(try r.resolve(ref), r.pattern.text.items, 0) != null,
        };
    }

    fn inRange(r: *Runner, cmd: *const Command, range: *Range) Halt!bool {
        if (range.active) {
            switch (cmd.a2) {
                .line, .plus, .multiple => {
                    const end = if (cmd.a2 == .line) cmd.a2.line else range.end;
                    if (r.line >= end) range.active = false;
                    // Lines read by n or N can carry us past the end.
                    return r.line <= end;
                },
                else => {
                    if (try r.matches(cmd.a2)) range.active = false;
                    return true;
                },
            }
        }
        if (!try r.matches(cmd.a1)) return false;
        switch (cmd.a2) {
            .line => |n| range.active = n > r.line,
            .plus => |n| {
                range.end = r.line +| n;
                range.active = range.end > r.line;
            },
            .multiple => |n| if (n != 0) {
                range.end = (r.line / n +| 1) *| n;
                range.active = true;
            },
            else => range.active = true,
        }
        return true;
    }

    // ------------------------------------------------------------ commands

    const Case = enum { keep, upper, lower };

    fn appendCased(r: *Runner, text: []const u8, all: Case, one: *Case) Halt!void {
        if (all == .keep and one.* == .keep) return r.work.appendSlice(r.gpa, text);
        var i: usize = 0;
        while (i < text.len) {
            const how = if (one.* != .keep) one.* else all;
            one.* = .keep;
            const n = unitLength(r.options.utf8, text, i);
            if (n == 1) {
                const c = text[i];
                try r.work.append(r.gpa, switch (how) {
                    .keep => c,
                    .upper => std.ascii.toUpper(c),
                    .lower => std.ascii.toLower(c),
                });
            } else {
                const decoded = unicode.decode(text, i);
                const changed = switch (how) {
                    .keep => decoded.cp,
                    .upper => unicode.toUpper(decoded.cp),
                    .lower => unicode.toLower(decoded.cp),
                };
                if (changed == decoded.cp) {
                    try r.work.appendSlice(r.gpa, text[i..][0..n]);
                } else {
                    var buf: [4]u8 = undefined;
                    try r.work.appendSlice(r.gpa, unicode.encode(changed, &buf));
                }
            }
            i += n;
        }
    }

    fn expand(r: *Runner, parts: []const Part, text: []const u8, m: regex.Match) Halt!void {
        var all: Case = .keep;
        var one: Case = .keep;
        for (parts) |part| switch (part) {
            .literal => |literal| try r.appendCased(literal, all, &one),
            .group => |g| if (g == 0) {
                try r.appendCased(text[m.start()..m.end()], all, &one);
            } else if (m.group(g)) |span| {
                try r.appendCased(text[span[0]..span[1]], all, &one);
            },
            .upper_all, .lower_all => {
                all = if (part == .upper_all) .upper else .lower;
                one = .keep;
            },
            .upper_one => one = .upper,
            .lower_one => one = .lower,
            .case_end => {
                all = .keep;
                one = .keep;
            },
        };
    }

    fn substitute(r: *Runner, s: *const Substitution) Halt!void {
        const re = try r.resolve(s.regex);
        const text = r.pattern.text.items;
        r.work.clearRetainingCapacity();
        var from: usize = 0;
        var copied: usize = 0;
        var previous_end: ?usize = null;
        var seen: u64 = 0;
        var changed = false;
        while (from <= text.len) {
            const m = try r.find(re, text, from) orelse break;
            const start = m.start();
            const end = m.end();
            const step = if (start < text.len) unitLength(re.characters, text, start) else 1;
            // No empty match right where the previous match ended.
            if (start == end and previous_end == start) {
                from = start + step;
                continue;
            }
            if (r.options.debug and previous_end == null) try r.debugRegisters(text, m, re.re.groupCount());
            previous_end = end;
            seen += 1;
            if (seen >= s.nth) {
                try r.work.appendSlice(r.gpa, text[copied..start]);
                try r.expand(s.parts, text, m);
                copied = end;
                changed = true;
                if (!s.global) break;
            }
            from = if (start == end) end + step else end;
        }
        if (!changed) return;
        try r.work.appendSlice(r.gpa, text[copied..]);
        std.mem.swap(Bytes, &r.work, &r.pattern.text);
        r.replaced = true;
        if (s.eval) try r.evaluate();
        if (s.print) try r.emitPattern(r.current);
        if (s.output) |output| try r.emitPattern(destination(output));
    }

    fn transliterate(r: *Runner, t: *const Transliteration) Halt!void {
        if (t.table) |table| {
            for (r.pattern.text.items) |*c| c.* = table[c.*];
            return;
        }
        const text = r.pattern.text.items;
        r.work.clearRetainingCapacity();
        var i: usize = 0;
        while (i < text.len) {
            const unit = text[i..][0..unitLength(r.options.utf8, text, i)];
            const mapped = for (t.pairs) |pair| {
                if (std.mem.eql(u8, pair[0], unit)) break pair[1];
            } else unit;
            try r.work.appendSlice(r.gpa, mapped);
            i += unit.len;
        }
        std.mem.swap(Bytes, &r.work, &r.pattern.text);
    }

    /// Run `command` with the shell and collect all it writes into `output`.
    noinline fn shell(r: *Runner, command: []const u8, output: *Bytes) Halt!void {
        // What we wrote so far comes before what the command writes.
        try r.flushOut();
        const io = r.env.io;
        // The last word is the shell's $0, so its messages begin "sh:" as
        // with popen(3).
        var child = std.process.spawn(io, .{ .argv = &.{ "/bin/sh", "-c", command, "sh" }, .stdout = .pipe }) catch
            return r.fatal(4, .subprocess_failed);
        errdefer child.kill(io);
        var buf: [4096]u8 = undefined;
        while (true) {
            var errno: LX.E = .SUCCESS;
            const n = sys.readFd(child.stdout.?.handle, &buf, &errno) orelse break;
            if (n == 0) break;
            try output.appendSlice(r.gpa, buf[0..n]);
        }
        _ = child.wait(io) catch {};
    }

    /// `e COMMAND`: its output goes out at once.
    fn runCommand(r: *Runner, command: []const u8) Halt!void {
        var output: Bytes = .empty;
        defer output.deinit(r.gpa);
        try r.shell(command, &output);
        try r.emit(r.current, output.items);
    }

    /// Replace the pattern space by the output of running it.
    fn evaluate(r: *Runner) Halt!void {
        var output: Bytes = .empty;
        errdefer output.deinit(r.gpa);
        try r.shell(r.pattern.text.items, &output);
        if (std.mem.endsWith(u8, output.items, "\n")) output.items.len -= 1;
        r.pattern.text.deinit(r.gpa);
        r.pattern.text = output;
    }

    /// `l`: the pattern space with every byte made visible.
    fn showPattern(r: *Runner, width: u64) Halt!void {
        r.work.clearRetainingCapacity();
        var column: u64 = 0;
        for (r.pattern.text.items) |c| {
            var buf: [4]u8 = undefined;
            const token: []const u8 = visible(c, &buf);
            // The last column is for the backslash that marks the break.
            if (width > 0 and column + token.len > width - 1) {
                try r.work.appendSlice(r.gpa, "\\\n");
                column = 0;
            }
            try r.work.appendSlice(r.gpa, token);
            column += token.len;
        }
        try r.work.appendSlice(r.gpa, &.{ '$', r.delim });
        try r.emit(r.current, r.work.items);
    }

    fn copySpace(r: *Runner, to: *Space, from: *const Space) Halt!void {
        to.text.clearRetainingCapacity();
        try to.text.appendSlice(r.gpa, from.text.items);
        to.terminated = from.terminated;
    }

    fn joinSpace(r: *Runner, to: *Space, from: *const Space) Halt!void {
        try to.text.ensureUnusedCapacity(r.gpa, from.text.items.len + 1);
        to.text.appendAssumeCapacity(r.delim);
        to.text.appendSliceAssumeCapacity(from.text.items);
        to.terminated = from.terminated;
    }

    fn setStatus(r: *Runner, cmd: *const Command) void {
        if (cmd.number) |n| r.status = @truncate(n);
    }

    /// Run the script once on the pattern space.
    fn execute(r: *Runner) Halt!Flow {
        const cmds = r.st.cmds;
        const debug = r.options.debug;
        var pc: usize = 0;
        while (pc < cmds.len) {
            const cmd = &cmds[pc];
            if (debug) try r.debugCommand(cmd);
            if (cmd.a1 != .none or cmd.negate) {
                const selected = if (cmd.a1 == .none)
                    true
                else if (cmd.a2 == .none)
                    try r.matches(cmd.a1)
                else
                    try r.inRange(cmd, &r.ranges[pc]);
                if (selected == cmd.negate) {
                    pc = if (cmd.op == '{') cmd.target else pc + 1;
                    continue;
                }
            }
            pc += 1;
            switch (cmd.op) {
                '=' => {
                    var buf: [24]u8 = undefined;
                    const text = std.fmt.bufPrint(&buf, "{d}{c}", .{ r.line, r.delim }) catch unreachable;
                    try r.emit(r.current, text);
                },
                'a' => try r.appends.append(r.gpa, .{ .text = cmd.text }),
                'i' => try r.emit(r.current, cmd.text),
                'c' => {
                    // A range is changed as a whole, at its last line.
                    if (cmd.a2 == .none or cmd.negate or !r.ranges[pc - 1].active)
                        try r.emit(r.current, cmd.text);
                    if (debug) try r.writeOut("END-OF-CYCLE:\n");
                    return .delete;
                },
                'b' => pc = cmd.target,
                't' => if (r.replaced) {
                    r.replaced = false;
                    pc = cmd.target;
                },
                'T' => if (r.replaced) {
                    r.replaced = false;
                } else {
                    pc = cmd.target;
                },
                'd' => {
                    if (debug) try r.writeOut("END-OF-CYCLE:\n");
                    return .delete;
                },
                'D' => {
                    const text = r.pattern.text.items;
                    const end = std.mem.findScalar(u8, text, r.delim) orelse return .delete;
                    r.pattern.text.replaceRangeAssumeCapacity(0, end + 1, "");
                    return .restart;
                },
                'e' => if (cmd.text.len == 0) {
                    try r.evaluate();
                } else try r.runCommand(cmd.text),
                'F' => {
                    try r.emit(r.current, r.line_name);
                    try r.write(r.current, &.{r.delim});
                },
                'g' => {
                    try r.copySpace(&r.pattern, &r.hold);
                    if (debug) try r.debugSpace("HOLD:    ", &r.hold);
                },
                'G' => {
                    try r.joinSpace(&r.pattern, &r.hold);
                    if (debug) try r.debugSpace("PATTERN: ", &r.pattern);
                },
                'h' => {
                    try r.copySpace(&r.hold, &r.pattern);
                    if (debug) try r.debugSpace("HOLD:    ", &r.hold);
                },
                'H' => {
                    try r.joinSpace(&r.hold, &r.pattern);
                    if (debug) try r.debugSpace("HOLD:    ", &r.hold);
                },
                'l' => try r.showPattern(cmd.number orelse @intCast(@max(r.options.line_len, 0))),
                'n' => {
                    if (!try r.more()) {
                        try r.autoprint();
                        if (debug) try r.writeOut("END-OF-CYCLE:\n");
                        return .quit;
                    }
                    try r.autoprint();
                    try r.flushAppends();
                    r.pattern.text.clearRetainingCapacity();
                    try r.readLine();
                    if (debug) try r.debugSpace("PATTERN: ", &r.pattern);
                },
                'N' => {
                    if (!try r.more()) {
                        if (debug) try r.writeOut("END-OF-CYCLE:\n");
                        if (!r.options.posix) try r.autoprint();
                        return .quit;
                    }
                    try r.flushAppends();
                    try r.pattern.text.append(r.gpa, r.delim);
                    try r.readLine();
                    if (debug) try r.debugSpace("PATTERN: ", &r.pattern);
                },
                'p' => try r.emitPattern(r.current),
                'P' => try r.emitFirstLine(r.current),
                'q' => {
                    try r.autoprint();
                    r.setStatus(cmd);
                    return .quit_terminated;
                },
                'Q' => {
                    r.clearAppends();
                    r.setStatus(cmd);
                    return .quit;
                },
                'r' => if (cmd.before) {
                    try r.copyFile(cmd.text);
                } else try r.appends.append(r.gpa, .{ .file = cmd.text }),
                'R' => try r.queueLine(cmd.text),
                's' => {
                    try r.substitute(cmd.subst.?);
                    if (debug) try r.debugSpace("PATTERN: ", &r.pattern);
                },
                'w' => try r.emitPattern(destination(cmd.output.?)),
                'W' => try r.emitFirstLine(destination(cmd.output.?)),
                'x' => {
                    std.mem.swap(Space, &r.pattern, &r.hold);
                    if (debug) {
                        try r.debugSpace("PATTERN: ", &r.pattern);
                        try r.debugSpace("HOLD:    ", &r.hold);
                    }
                },
                'y' => {
                    try r.transliterate(cmd.trans.?);
                    if (debug) try r.debugSpace("PATTERN: ", &r.pattern);
                },
                'z' => {
                    r.pattern.text.clearRetainingCapacity();
                    if (debug) try r.debugSpace("PATTERN: ", &r.pattern);
                },
                else => {},
            }
        }
        if (debug) try r.writeOut("END-OF-CYCLE:\n");
        return .next;
    }

    /// Start counting lines and ranges afresh.
    fn resetGroup(r: *Runner, group: []const Input) void {
        r.group = group;
        r.group_next = 0;
        r.line = 0;
        // 0,/re/ is open before the first line.
        for (r.st.cmds, r.ranges) |cmd, *range|
            range.* = .{ .active = cmd.a1 == .line and cmd.a1.line == 0 };
    }

    /// Run the script over the lines of the current group; true after a quit.
    fn cycles(r: *Runner) Halt!bool {
        var restart = false;
        while (true) {
            if (!restart) {
                if (!try r.more()) return false;
                r.pattern.text.clearRetainingCapacity();
                try r.readLine();
                if (r.options.debug) {
                    try r.debugInput();
                    try r.debugSpace("PATTERN: ", &r.pattern);
                }
            }
            const flow = try r.execute();
            restart = flow == .restart;
            if (flow == .next) try r.autoprint();
            try r.flushAppends();
            if (restart and r.options.debug) try r.debugSpace("PATTERN: ", &r.pattern);
            if (flow == .quit_terminated) {
                // `q` completes a last line that had no newline.
                try r.emit(r.current, "");
            }
            if (flow == .quit or flow == .quit_terminated) {
                if (r.stream) |*s| s.unread();
                return true;
            }
        }
    }

    // ------------------------------------------------------------ in place

    /// Rewrite one file through a temporary one beside it; true after a quit.
    /// The original is only ever replaced by a rename once the new contents
    /// are completely written and closed.
    fn editInPlace(r: *Runner, input: Input) Halt!bool {
        const given = switch (input.source) {
            .path => |path| path,
            .file => {
                r.status = 4;
                r.observer.emit(.{ .cant_edit = input.name orelse "-" });
                return false;
            },
        };
        const followed = if (r.options.follow) try r.follow(given) else given;
        const name = input.name orelse given;
        var errno: LX.E = .SUCCESS;
        const fd = sys.openFd(followed, sys.O.RDONLY, 0, &errno) orelse {
            r.status = 2;
            r.observer.emit(.{ .cant_read = .{ .name = name, .errno = errno } });
            return false;
        };
        var input_open = true;
        defer if (input_open) {
            _ = sys.closeFd(fd);
        };
        const stat = sys.fstatFd(fd, &errno);
        if (stat == null or !stat.?.isReg()) {
            r.status = 4;
            r.observer.emit(.{ .cant_edit = name });
            return false;
        }
        const original = stat.?;

        var arena_state: std.heap.ArenaAllocator = .init(r.gpa);
        defer arena_state.deinit();
        const arena = arena_state.allocator();
        const path = followed;

        var temp_path: []const u8 = undefined;
        var attempts: usize = 0;
        const temp = while (true) {
            var random: [3]u8 = undefined;
            r.env.io.random(&random);
            const hex = std.fmt.bytesToHex(random, .lower);
            temp_path = try std.mem.concat(arena, u8, &.{ directoryOf(path), "sed", &hex });
            if (sys.openFd(temp_path, sys.O.WRONLY | sys.O.CREAT | sys.O.EXCL, 0o600, &errno)) |opened| break opened;
            attempts += 1;
            if (errno != .EXIST or attempts == 100) {
                r.status = 4;
                r.observer.emit(.{ .temp_open_failed = .{ .path = temp_path, .errno = errno } });
                return false;
            }
        };

        var sink: Sink = .{ .fd = temp, .name = temp_path };
        var renamed = false;
        defer {
            sink.buf.deinit(r.gpa);
            if (sink.fd) |open| _ = sys.closeFd(open);
            if (!renamed) _ = sys.unlinkPath(temp_path, false);
        }

        r.resetGroup(&.{});
        if (r.stream) |*s| s.deinit(r.gpa);
        r.stream = .{ .fd = fd, .owned = false, .live = false, .name = name, .debug_name = name };
        r.current = .{ .sink = &sink };
        defer {
            r.current = .out;
            if (r.stream) |*s| s.deinit(r.gpa);
            r.stream = null;
        }
        const quitting = try r.cycles();
        try r.flushSink(&sink);

        r.keepAttributes(name, fd, temp, original);
        input_open = false;
        _ = sys.closeFd(fd);
        sink.fd = null;
        if (sys.closeFd(temp)) |e| return r.fatal(4, .{ .close_failed = .{ .name = temp_path, .errno = e } });

        var kept_as: ?[]const u8 = null;
        if (r.options.suffix) |suffix| {
            const backup = try backupName(arena, path, suffix);
            // A suffix of "*" names the file itself: nothing to keep.
            if (!std.mem.eql(u8, backup, path)) {
                if (sys.renamePath(path, backup, 0)) |e| return r.fatal(4, .{ .rename_failed = .{ .name = path, .errno = e } });
                kept_as = backup;
            }
        }
        if (sys.renamePath(temp_path, path, 0)) |e| {
            // The original must not be left under the backup's name alone.
            if (kept_as) |backup| _ = sys.renamePath(backup, path, 0);
            return r.fatal(4, .{ .rename_failed = .{ .name = temp_path, .errno = e } });
        }
        renamed = true;
        return quitting;
    }

    /// Give the new file the owner, group, mode and ACL of the old one, and
    /// no bit that would mean something else under another owner or group.
    fn keepAttributes(r: *Runner, name: []const u8, from: sys.Handle, to: sys.Handle, original: sys.FileStat) void {
        var mode = original.mode & 0o7777;
        var same_group = true;
        if (sys.fchownFd(to, original.uid, original.gid) != null) {
            const group_error = sys.fchownFd(to, std.math.maxInt(u32), original.gid);
            var errno: LX.E = .SUCCESS;
            const now = sys.fstatFd(to, &errno);
            if (now == null or now.?.uid != original.uid) mode &= ~@as(u32, 0o4000);
            same_group = now != null and now.?.gid == original.gid;
            if (!same_group) {
                mode &= ~@as(u32, 0o2000);
                if (group_error) |e| r.observer.emit(.{ .group_not_kept = .{ .name = name, .errno = e } });
            }
        }
        if (posixacl.replacement(from, to, mode, same_group)) |e|
            r.observer.emit(.{ .permissions_not_kept = .{ .name = name, .errno = e } });
    }

    // ------------------------------------------------------------ debug

    fn debugRegisters(r: *Runner, text: []const u8, m: regex.Match, groups: u32) Halt!void {
        try r.writeOut("MATCHED REGEX REGISTERS\n");
        var i: u32 = 0;
        while (i <= groups) : (i += 1) {
            const span: [2]usize = if (i == 0) .{ m.start(), m.end() } else m.group(i) orelse break;
            var buf: [96]u8 = undefined;
            try r.writeOut(std.fmt.bufPrint(&buf, "  regex[{d}] = {d}-{d} '", .{ i, span[0], span[1] }) catch unreachable);
            try r.writeOut(text[span[0]..span[1]]);
            try r.writeOut("'\n");
        }
    }

    fn debugSpace(r: *Runner, label: []const u8, space: *const Space) Halt!void {
        var line: Bytes = .empty;
        defer line.deinit(r.gpa);
        try line.appendSlice(r.gpa, label);
        try appendVisible(r.gpa, &line, space.text.items, false);
        try line.append(r.gpa, '\n');
        try r.writeOut(line.items);
    }

    fn debugInput(r: *Runner) Halt!void {
        var line: Bytes = .empty;
        defer line.deinit(r.gpa);
        try line.print(r.gpa, "INPUT:   '{s}' line {d}\n", .{ r.line_debug_name, r.line });
        try r.writeOut(line.items);
    }

    fn debugCommand(r: *Runner, cmd: *const Command) Halt!void {
        if (cmd.op == '}') r.debug_depth -|= 1;
        var line: Bytes = .empty;
        defer line.deinit(r.gpa);
        try line.appendSlice(r.gpa, "COMMAND: ");
        try line.appendNTimes(r.gpa, ' ', r.debug_depth * 2);
        try describe(r.gpa, &line, cmd);
        try line.append(r.gpa, '\n');
        try r.writeOut(line.items);
        if (cmd.op == '{') r.debug_depth += 1;
    }

    fn debugProgram(r: *Runner) Halt!void {
        try r.writeOut("SED PROGRAM:\n");
        var line: Bytes = .empty;
        defer line.deinit(r.gpa);
        var depth: usize = 1;
        for (r.st.cmds) |*cmd| {
            if (cmd.op == '}') depth -= 1;
            line.clearRetainingCapacity();
            try line.appendNTimes(r.gpa, ' ', depth * 2);
            try describe(r.gpa, &line, cmd);
            try line.append(r.gpa, '\n');
            try r.writeOut(line.items);
            if (cmd.op == '{') depth += 1;
        }
    }
};

/// How `l` shows one byte.
fn visible(c: u8, buf: *[4]u8) []const u8 {
    return switch (c) {
        '\\' => "\\\\",
        0x07 => "\\a",
        0x08 => "\\b",
        0x0c => "\\f",
        '\n' => "\\n",
        '\r' => "\\r",
        '\t' => "\\t",
        0x0b => "\\v",
        0x20...'\\' - 1, '\\' + 1...0x7e => single: {
            buf[0] = c;
            break :single buf[0..1];
        },
        else => std.fmt.bufPrint(buf, "\\{o:0>3}", .{c}) catch unreachable,
    };
}

/// The escaping --debug uses, which writes octal with an "o".
fn appendVisible(gpa: Allocator, out: *Bytes, text: []const u8, slashes: bool) Allocator.Error!void {
    for (text) |c| {
        var buf: [4]u8 = undefined;
        if (slashes and c == '/') {
            try out.appendSlice(gpa, "\\/");
        } else if ((c < 0x20 and c != 0x07 and (c < '\t' or c > '\r')) or c == 0x08 or c >= 0x7f) {
            try out.print(gpa, "\\o{o:0>3}", .{c});
        } else try out.appendSlice(gpa, visible(c, &buf));
    }
}

fn describeAddress(gpa: Allocator, out: *Bytes, address: Address) Allocator.Error!void {
    switch (address) {
        .none => {},
        .line => |n| try out.print(gpa, "{d}", .{n}),
        .step => |s| try out.print(gpa, "{d}~{d}", .{ s.first, s.step }),
        .last => try out.append(gpa, '$'),
        .plus => |n| try out.print(gpa, "+{d}", .{n}),
        .multiple => |n| try out.print(gpa, "~{d}", .{n}),
        .regex => |ref| {
            try out.append(gpa, '/');
            try appendVisible(gpa, out, ref.shown, true);
            try out.append(gpa, '/');
            if (ref.icase) try out.append(gpa, 'I');
            if (ref.multiline) try out.append(gpa, 'M');
        },
    }
}

/// A command as --debug writes it.
fn describe(gpa: Allocator, out: *Bytes, cmd: *const Command) Allocator.Error!void {
    try describeAddress(gpa, out, cmd.a1);
    if (cmd.a2 != .none) {
        try out.append(gpa, ',');
        try describeAddress(gpa, out, cmd.a2);
    }
    if (cmd.negate) try out.append(gpa, '!');
    if (cmd.a1 != .none or cmd.negate) try out.append(gpa, ' ');
    try out.append(gpa, cmd.op);
    switch (cmd.op) {
        'a', 'i', 'c' => try out.print(gpa, "\\{s}", .{cmd.text}),
        'r', 'R' => try out.print(gpa, " {s}", .{cmd.text}),
        'w', 'W' => try out.appendSlice(gpa, cmd.output.?.sink.name),
        ':' => try out.appendSlice(gpa, cmd.text),
        'b', 't', 'T' => if (cmd.text.len > 0) try out.print(gpa, " {s}", .{cmd.text}),
        'e' => {
            try out.print(gpa, " {s}", .{cmd.text});
            if (cmd.text.len > 0) try out.append(gpa, '\n');
        },
        'l', 'q', 'Q' => if (cmd.number) |n| try out.print(gpa, " {d}", .{n}),
        'y' => try out.print(gpa, "/{s}/{s}/", .{ cmd.trans.?.from, cmd.trans.?.to }),
        's' => {
            const s = cmd.subst.?;
            try out.append(gpa, '/');
            try appendVisible(gpa, out, s.regex.shown, true);
            try out.append(gpa, '/');
            for (s.parts) |part| switch (part) {
                .literal => |text| try out.appendSlice(gpa, text),
                .group => |g| if (g == 0) try out.append(gpa, '&') else try out.print(gpa, "\\{d}", .{g}),
                .upper_all => try out.appendSlice(gpa, "\\U"),
                .lower_all => try out.appendSlice(gpa, "\\L"),
                .upper_one => try out.appendSlice(gpa, "\\u"),
                .lower_one => try out.appendSlice(gpa, "\\l"),
                .case_end => try out.appendSlice(gpa, "\\E"),
            };
            try out.append(gpa, '/');
            if (s.regex.icase) try out.append(gpa, 'i');
            if (s.regex.multiline) try out.append(gpa, 'm');
            if (s.global) try out.append(gpa, 'g');
            if (s.eval) try out.append(gpa, 'e');
            if (s.print) try out.append(gpa, 'p');
            if (s.nth != 0) try out.print(gpa, "{d}", .{s.nth});
            if (s.output) |output| try out.print(gpa, "w{s}", .{output.sink.name});
        },
        else => {},
    }
}

// ---------------------------------------------------------------- paths

/// `path` up to and including its last separator, "./" if it has none.
fn directoryOf(path: []const u8) []const u8 {
    if (winpath.lastSep(path)) |sep| return path[0 .. sep + 1];
    const drive = winpath.driveFloor(path);
    return if (drive > 0) path[0..drive] else "./";
}

fn baseOf(path: []const u8) []const u8 {
    return path[if (winpath.lastSep(path)) |sep| sep + 1 else winpath.driveFloor(path)..];
}

/// The name -i SUFFIX keeps the original under: each "*" in the suffix is
/// the file's base name, and a suffix without one goes after it. A result
/// with a directory is used as it is; any other goes beside the file.
fn backupName(a: Allocator, path: []const u8, suffix: []const u8) Allocator.Error![]const u8 {
    const base = baseOf(path);
    const name = if (std.mem.findScalar(u8, suffix, '*') == null)
        try std.mem.concat(a, u8, &.{ base, suffix })
    else
        try std.mem.replaceOwned(u8, a, suffix, "*", base);
    if (winpath.lastSep(name) != null) return name;
    return std.mem.concat(a, u8, &.{ path[0 .. path.len - base.len], name });
}

/// Execute `program` over `inputs` (never empty: pass standard input as an
/// `Input` with a file source and no name or "-") writing to `out`. The
/// runtime parts of `options` (quiet, separate, in_place, suffix, line_len,
/// unbuffered, null_data, follow, debug, stderr, stdin) apply to this run;
/// `posix` and `utf8` should equal what the program was compiled with.
pub fn run(env: Env, program: *Program, options: Options, inputs: []const Input, out: *Io.Writer, observer: Observer) RunError!Result {
    const st = program.st;
    var r: Runner = .{
        .env = env,
        .gpa = env.gpa,
        .options = options,
        .st = st,
        .out = out,
        .observer = observer,
        .names = .init(env.gpa),
        .quiet = options.quiet or st.quiet,
        .delim = if (options.null_data) 0 else '\n',
    };
    defer r.deinit();
    // A `w` file's buffer belongs to the run that fills it, which may use
    // another allocator than the program.
    defer for (st.outputs.items) |output| {
        output.sink.buf.clearAndFree(r.gpa);
        output.sink.small_total = 0;
        output.sink.first_large = null;
    };
    r.ranges = try r.gpa.alloc(Range, st.cmds.len);
    @memset(r.ranges, .{});
    r.finders = try r.gpa.alloc(?posixre.Finder, st.regexes.items.len);
    @memset(r.finders, null);

    runAll(&r, inputs) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fatal => {},
        error.OutputFailed => return .{ .exit_code = r.status },
    };
    finish(&r) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fatal, error.OutputFailed => {},
    };
    return .{ .exit_code = r.status };
}

fn runAll(r: *Runner, inputs: []const Input) Halt!void {
    if (r.options.debug) try r.debugProgram();
    if (r.options.in_place) {
        for (inputs) |input| if (try r.editInPlace(input)) return;
    } else if (r.options.separate) {
        for (inputs, 0..) |_, i| {
            r.resetGroup(inputs[i..][0..1]);
            if (try r.cycles()) return;
        }
    } else {
        r.resetGroup(inputs);
        _ = try r.cycles();
    }
}

fn finish(r: *Runner) Halt!void {
    try r.flushOut();
    for (r.st.outputs.items) |output| {
        if (output.kind == .file) try r.flushSink(&output.sink);
    }
}

test "compile errors are structured" {
    const env: Env = .{ .io = std.testing.io, .gpa = std.testing.allocator };
    var diag: CompileError = .{};
    try std.testing.expectError(error.BadProgram, compile(env, .{}, &.{.{ .text = "k", .is_file = false, .name = "", .index = 1 }}, &diag));
    try std.testing.expectEqual(CompileError.Kind.syntax, diag.kind);
    try std.testing.expectEqual(@as(usize, 1), diag.pos);
    try std.testing.expectEqualStrings("unknown command: `k'", diag.message());
    try std.testing.expectError(error.BadProgram, compile(env, .{}, &.{.{ .text = "b nowhere", .is_file = false, .name = "", .index = 1 }}, &diag));
    try std.testing.expectEqual(CompileError.Kind.missing_label, diag.kind);
    try std.testing.expectEqualStrings("nowhere", diag.name());
}

test "compile once, run many" {
    const env: Env = .{ .io = std.testing.io, .gpa = std.testing.allocator };
    var diag: CompileError = .{};
    var prog = try compile(env, .{}, &.{.{ .text = "s/a/X/;2q", .is_file = false, .name = "", .index = 1 }}, &diag);
    defer prog.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "in", .data = "a1\na2\na3\n" });
    for (0..2) |_| {
        const f = try tmp.dir.openFile(std.testing.io, "in", .{});
        defer f.close(std.testing.io);
        var out: Io.Writer.Allocating = .init(std.testing.allocator);
        defer out.deinit();
        const r = try run(env, &prog, .{}, &.{.{ .name = "in", .source = .{ .file = f } }}, &out.writer, .none);
        try std.testing.expectEqual(@as(u8, 0), r.exit_code);
        try std.testing.expectEqualStrings("X1\nX2\n", out.written());
    }
}
