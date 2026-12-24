// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The `dircolors` database and the LS_COLORS commands made from it.
//!
//! Written from the GNU coreutils manual ("dircolors invocation"), the
//! dir_colors(5) manual page and the observed behaviour of the previously
//! built program.

const std = @import("std");
const common = @import("common.zig");
const wsink = @import("wsink.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Env = common.Env;

pub const Input = common.Input;

/// Built-in database, used when no FILE is given and printed by -p. It is
/// parsed at run time by the same code as user files.
pub const default_database = @embedFile("dircolors.db");

pub const Entry = struct {
    /// '*' for ".ext" keywords (so ".gz" is shown as "*.gz"), else 0.
    prefix: u8,

    /// Two-letter code ("di"), the extension (".gz"), or a pattern ("*~").
    key: []const u8,

    value: []const u8,
};

/// Shell-style glob match (fnmatch with no flags): `*`, `?`, `[...]` with
/// ranges and `!`/`^` negation, and backslash quoting.
pub fn globMatch(pattern: []const u8, text: []const u8) bool {
    var p: usize = 0;
    var t: usize = 0;
    // After the last "*": where the pattern resumes, and how much of the text
    // the star has taken so far.
    var star: ?usize = null;
    var taken: usize = 0;
    while (t < text.len) {
        if (p < pattern.len and pattern[p] == '*') {
            p += 1;
            star = p;
            taken = t;
        } else if (matchOne(pattern, p, text[t])) |next| {
            p = next;
            t += 1;
        } else if (star) |resume_at| {
            p = resume_at;
            taken += 1;
            t = taken;
        } else return false;
    }
    while (p < pattern.len and pattern[p] == '*') p += 1;
    return p == pattern.len;
}

/// Where the pattern continues when its element at `p` matches `c`.
fn matchOne(pattern: []const u8, p: usize, c: u8) ?usize {
    if (p >= pattern.len) return null;
    switch (pattern[p]) {
        '?' => return p + 1,
        '\\' => return if (p + 1 < pattern.len and pattern[p + 1] == c) p + 2 else null,
        '[' => if (bracket(pattern, p + 1, c)) |set| return if (set.matched) set.end else null,
        else => {},
    }
    return if (pattern[p] == c) p + 1 else null;
}

const Bracket = struct { matched: bool, end: usize };

/// The bracket expression whose "[" is before `start`. Null when it is never
/// closed, which leaves the "[" an ordinary character.
fn bracket(pattern: []const u8, start: usize, c: u8) ?Bracket {
    var i = start;
    const negated = i < pattern.len and (pattern[i] == '!' or pattern[i] == '^');
    if (negated) i += 1;
    const first = i;
    var found = false;
    while (i < pattern.len) {
        // A "]" that comes first is a member.
        if (pattern[i] == ']' and i != first) return .{ .matched = found != negated, .end = i + 1 };
        const low = member(pattern, &i) orelse return null;
        var high = low;
        if (i + 1 < pattern.len and pattern[i] == '-' and pattern[i + 1] != ']') {
            i += 1;
            high = member(pattern, &i) orelse return null;
        }
        if (c >= low and c <= high) found = true;
    }
    return null;
}

fn member(pattern: []const u8, i: *usize) ?u8 {
    if (pattern[i.*] == '\\') i.* += 1;
    if (i.* >= pattern.len) return null;
    defer i.* += 1;
    return pattern[i.*];
}

pub const Problem = struct {
    pub const Kind = enum {
        missing_second_token,

        unrecognized_keyword,
    };

    kind: Kind,

    line: usize,

    /// The keyword for unrecognized_keyword. Borrows from the parsed text.
    keyword: []const u8,
};

const Keyword = struct { []const u8, []const u8 };

/// The statements of dir_colors(5) and of the built-in database, with the
/// LS_COLORS codes they stand for.
const keywords = [_]Keyword{
    .{ "NORMAL", "no" },                .{ "NORM", "no" },
    .{ "FILE", "fi" },                  .{ "RESET", "rs" },
    .{ "DIR", "di" },                   .{ "LINK", "ln" },
    .{ "LNK", "ln" },                   .{ "SYMLINK", "ln" },
    .{ "MULTIHARDLINK", "mh" },         .{ "ORPHAN", "or" },
    .{ "MISSING", "mi" },               .{ "FIFO", "pi" },
    .{ "PIPE", "pi" },                  .{ "SOCK", "so" },
    .{ "DOOR", "do" },                  .{ "BLK", "bd" },
    .{ "BLOCK", "bd" },                 .{ "CHR", "cd" },
    .{ "CHAR", "cd" },                  .{ "EXEC", "ex" },
    .{ "SUID", "su" },                  .{ "SETUID", "su" },
    .{ "SGID", "sg" },                  .{ "SETGID", "sg" },
    .{ "CAPABILITY", "ca" },            .{ "STICKY", "st" },
    .{ "STICKY_OTHER_WRITABLE", "tw" }, .{ "OTHER_WRITABLE", "ow" },
    .{ "LEFTCODE", "lc" },              .{ "LEFT", "lc" },
    .{ "RIGHTCODE", "rc" },             .{ "RIGHT", "rc" },
    .{ "ENDCODE", "ec" },               .{ "END", "ec" },
    .{ "CLRTOEOL", "cl" },              .{ "OWR", "ow" },
    .{ "OWT", "tw" },
};

/// Statements that other programs act on.
const ignored = [_][]const u8{ "OPTIONS", "COLOR", "EIGHTBIT" };

/// Whether the statements being read apply to this terminal.
const Section = enum {
    /// Before the first TERM or COLORTERM: they do.
    global,
    /// In a list of TERM and COLORTERM lines, one of which has matched.
    chosen,
    /// Below such a list.
    matched,
    /// Below, or in, a list that has not matched.
    other,
};

const space = " \t\r\n\x0b\x0c";

/// Parse a database. `term` is $TERM (or "none" when unset or empty) and
/// `colorterm` is $COLORTERM (or "" when unset). Entries are appended in file
/// order and borrow from `text`; problems are appended in file order and
/// parsing continues past them, as the output is withheld if there are any.
pub fn parseDatabase(
    gpa: std.mem.Allocator,
    text: []const u8,
    term: []const u8,
    colorterm: []const u8,
    entries: *std.ArrayList(Entry),
    problems: *std.ArrayList(Problem),
) std.mem.Allocator.Error!void {
    var section: Section = .global;
    var lines = std.mem.splitScalar(u8, text, '\n');
    var number: usize = 0;
    while (lines.next()) |raw| {
        number += 1;
        const line = std.mem.trimStart(u8, raw, space);
        if (line.len == 0 or line[0] == '#') continue;
        const end = std.mem.indexOfAny(u8, line, space) orelse line.len;
        const keyword = line[0..end];
        const rest = std.mem.trimStart(u8, line[end..], space);
        const value = std.mem.trimEnd(u8, rest[0 .. std.mem.indexOfScalar(u8, rest, '#') orelse rest.len], space);
        if (value.len == 0) {
            try problems.append(gpa, .{ .kind = .missing_second_token, .line = number, .keyword = keyword });
            continue;
        }

        const eql = std.ascii.eqlIgnoreCase;
        const subject: ?[]const u8 = if (eql(keyword, "TERM")) term else if (eql(keyword, "COLORTERM")) colorterm else null;
        if (subject) |name| {
            if (globMatch(value, name)) {
                section = .chosen;
            } else if (section != .chosen) section = .other;
            continue;
        }
        if (section == .chosen) section = .matched;
        if (section == .other) continue;

        if (keyword[0] == '.') {
            try entries.append(gpa, .{ .prefix = '*', .key = keyword, .value = value });
        } else if (keyword[0] == '*') {
            try entries.append(gpa, .{ .prefix = 0, .key = keyword, .value = value });
        } else if (codeOf(keyword)) |code| {
            try entries.append(gpa, .{ .prefix = 0, .key = code, .value = value });
        } else if (section == .matched and !isIgnored(keyword)) {
            // In the global part an unknown statement may be meant for
            // another program.
            try problems.append(gpa, .{ .kind = .unrecognized_keyword, .line = number, .keyword = keyword });
        }
    }
}

fn codeOf(keyword: []const u8) ?[]const u8 {
    for (keywords) |k| if (std.ascii.eqlIgnoreCase(keyword, k[0])) return k[1];
    return null;
}

fn isIgnored(keyword: []const u8) bool {
    for (ignored) |k| if (std.ascii.eqlIgnoreCase(keyword, k)) return true;
    return false;
}

pub const Shell = enum {
    unknown,

    bourne,

    c,
};

pub const Options = struct {
    shell: Shell = .unknown,

    print_database: bool = false,

    print_ls_colors: bool = false,
};

/// What went wrong. Each is followed by `error.Failed` from `run`.
pub const Event = union(enum) {
    /// No shell option and $SHELL is unset or empty.
    no_shell,

    /// The database file could not be read.
    read_failed: struct { path: []const u8, err: anyerror },

    /// A line of the database is bad; `path` is null for the built-in one.
    problem: struct { path: ?[]const u8, problem: Problem },
};

pub const Observer = common.Observer(Event);

pub const Error = error{ Failed, OutOfMemory, WriteFailed };

/// C shell when the basename of $SHELL is exactly csh or tcsh.
pub fn guessShell(env: Env) Shell {
    const shell = env.getenv("SHELL") orelse return .unknown;
    if (shell.len == 0) return .unknown;
    const trimmed = std.mem.trimEnd(u8, shell, "/");
    const base = trimmed[if (std.mem.lastIndexOfScalar(u8, trimmed, '/')) |s| s + 1 else 0..];
    return if (std.mem.eql(u8, base, "csh") or std.mem.eql(u8, base, "tcsh")) .c else .bourne;
}

const Quoting = enum { bourne, c, raw };

/// Write `str` for use inside a single-quoted shell word that sets LS_COLORS.
fn writeQuoted(out: *wsink.Sink, str: []const u8, quoting: Quoting) void {
    if (quoting == .raw) return out.write(str);
    // ":" and "=" separate the entries, so they get a backslash unless an
    // escape in the text ("\\" or "^") already covers them.
    var escaped = false;
    for (str) |ch| {
        var next = false;
        switch (ch) {
            '\'' => out.write("'\\'"),
            '\\', '^' => next = !escaped,
            ':', '=' => if (!escaped) out.writeByte('\\'),
            // History expansion happens even within quotes.
            '!' => if (quoting == .c) out.writeByte('\\'),
            else => {},
        }
        out.writeByte(ch);
        escaped = next;
    }
}

fn readAll(env: Env, input: Input, text: *std.ArrayList(u8)) !void {
    const opened = try input.open(env.io);
    defer opened.close(env.io);
    while (true) {
        try text.ensureUnusedCapacity(env.gpa, 4096);
        const n = try common.readChunk(env.io, opened.file, text.unusedCapacitySlice());
        if (n == 0) return;
        text.items.len += n;
    }
}

/// Write the LS_COLORS commands (or, per `opts`, the built-in database or the
/// display listing) to `out`. `database` is the file to read, or null for the
/// built-in one. Option conflicts are the caller's business.
pub fn run(env: Env, opts_in: Options, database: ?Input, out_w: *Io.Writer, obs: Observer) Error!void {
    var out = wsink.Sink.initWriter(out_w);
    if (opts_in.print_database) {
        out.write(default_database);
        return finish(&out);
    }

    var shell = opts_in.shell;
    if (shell == .unknown and !opts_in.print_ls_colors) {
        shell = guessShell(env);
        if (shell == .unknown) {
            obs.emit(.no_shell);
            return error.Failed;
        }
    }

    var read: std.ArrayList(u8) = .empty;
    defer read.deinit(env.gpa);
    const path: ?[]const u8 = if (database) |input| input.name orelse "-" else null;
    if (database) |input| {
        readAll(env, input, &read) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            obs.emit(.{ .read_failed = .{ .path = path.?, .err = e } });
            return error.Failed;
        };
    }

    var term = env.getenv("TERM") orelse "";
    if (term.len == 0) term = "none";
    const colorterm = env.getenv("COLORTERM") orelse "";

    var entries: std.ArrayList(Entry) = .empty;
    defer entries.deinit(env.gpa);
    var problems: std.ArrayList(Problem) = .empty;
    defer problems.deinit(env.gpa);
    try parseDatabase(env.gpa, if (database == null) default_database else read.items, term, colorterm, &entries, &problems);
    if (problems.items.len != 0) {
        for (problems.items) |problem| obs.emit(.{ .problem = .{ .path = path, .problem = problem } });
        return error.Failed;
    }

    if (opts_in.print_ls_colors) {
        for (entries.items) |e| {
            out.write("\x1b[");
            out.write(e.value);
            out.writeByte('m');
            if (e.prefix != 0) out.writeByte(e.prefix);
            out.write(e.key);
            out.writeByte('\t');
            out.write(e.value);
            out.write("\x1b[0m\n");
        }
        return finish(&out);
    }

    const quoting: Quoting = if (shell == .c) .c else .bourne;
    out.write(if (shell == .c) "setenv LS_COLORS '" else "LS_COLORS='");
    for (entries.items) |e| {
        if (e.prefix != 0) out.writeByte(e.prefix);
        writeQuoted(&out, e.key, quoting);
        out.writeByte('=');
        writeQuoted(&out, e.value, quoting);
        out.writeByte(':');
    }
    out.write(if (shell == .c) "'\n" else "';\nexport LS_COLORS\n");
    return finish(&out);
}

fn finish(out: *wsink.Sink) Error!void {
    out.flush();
    if (out.failed) return error.WriteFailed;
}

fn parseForTest(
    text: []const u8,
    term: []const u8,
    colorterm: []const u8,
    entries: *std.ArrayList(Entry),
    problems: *std.ArrayList(Problem),
) !void {
    try parseDatabase(std.testing.allocator, text, term, colorterm, entries, problems);
}

test "globMatch" {
    const t = std.testing;
    try t.expect(globMatch("xterm*", "xterm-256color"));
    try t.expect(!globMatch("xterm*", "vt100"));
    try t.expect(globMatch("*color*", "xterm-256color"));
    try t.expect(globMatch("?*", "a"));
    try t.expect(!globMatch("?*", ""));
    try t.expect(globMatch("con[0-9]*x[0-9]*", "con80x25"));
    try t.expect(!globMatch("con[0-9]*x[0-9]*", "conx25"));
    try t.expect(globMatch("[!a]b", "cb"));
    try t.expect(!globMatch("[!a]b", "ab"));
    try t.expect(globMatch("a\\*b", "a*b"));
    try t.expect(!globMatch("a\\*b", "aXb"));
    try t.expect(globMatch("[", "["));
    try t.expect(globMatch("*", ""));
    try t.expect(globMatch("a*a*a", "aXaYa"));
}

test "parse: keywords, aliases, comments, white space" {
    var e: std.ArrayList(Entry) = .empty;
    defer e.deinit(std.testing.allocator);
    var pr: std.ArrayList(Problem) = .empty;
    defer pr.deinit(std.testing.allocator);
    try parseForTest("# c\r\ndir 01;34  # note\n.tar 1\n*~ 2\nLNK 3\nOPTIONS x\n  link\t4 \r\nDIR a#b\n", "none", "", &e, &pr);
    try std.testing.expectEqual(@as(usize, 0), pr.items.len);
    try std.testing.expectEqual(@as(usize, 6), e.items.len);
    try std.testing.expectEqualStrings("di", e.items[0].key);
    try std.testing.expectEqualStrings("01;34", e.items[0].value);
    try std.testing.expectEqual(@as(u8, '*'), e.items[1].prefix);
    try std.testing.expectEqualStrings(".tar", e.items[1].key);
    try std.testing.expectEqualStrings("*~", e.items[2].key);
    try std.testing.expectEqualStrings("ln", e.items[3].key);
    try std.testing.expectEqualStrings("4", e.items[4].value);
    try std.testing.expectEqualStrings("a", e.items[5].value); // '#' ends the value even inside a word
}

test "parse: TERM state machine (a later TERM line can cancel)" {
    var d: std.ArrayList(Problem) = .empty;
    defer d.deinit(std.testing.allocator);
    const Case = struct { text: []const u8, term: []const u8, colorterm: []const u8, want: usize };
    const cases = [_]Case{
        .{ .text = "TERM vt*\nDIR 1\nTERM xterm*\nFILE 2\n", .term = "xterm-256color", .colorterm = "", .want = 1 },
        .{ .text = "TERM xterm*\nDIR 1\nTERM vt*\nFILE 2\n", .term = "xterm", .colorterm = "", .want = 1 }, // cancelled
        .{ .text = "TERM xterm*\nTERM vt*\nDIR 1\n", .term = "xterm", .colorterm = "", .want = 1 }, // sure is sticky until an entry follows
        .{ .text = "COLORTERM ?*\nDIR 5\n", .term = "x", .colorterm = "", .want = 0 },
        .{ .text = "COLORTERM ?*\nDIR 5\n", .term = "x", .colorterm = "truecolor", .want = 1 },
        .{ .text = "TERM zzz\nCOLORTERM ?*\nDIR 5\n", .term = "zzz", .colorterm = "1", .want = 1 },
        .{ .text = "DIR 1\nTERM vt*\nFILE 2\n", .term = "xterm", .colorterm = "", .want = 1 }, // global entry kept
    };
    for (cases, 0..) |c, i| {
        var e: std.ArrayList(Entry) = .empty;
        defer e.deinit(std.testing.allocator);
        d.clearRetainingCapacity();
        try parseForTest(c.text, c.term, c.colorterm, &e, &d);
        std.testing.expectEqual(c.want, e.items.len) catch |err| {
            std.debug.print("case {d} failed\n", .{i});
            return err;
        };
    }
}

test "parse: unknown keywords are reported only inside a matching TERM block" {
    var e: std.ArrayList(Entry) = .empty;
    defer e.deinit(std.testing.allocator);
    var pr: std.ArrayList(Problem) = .empty;
    defer pr.deinit(std.testing.allocator);

    try parseForTest("FOO 1\n", "x", "", &e, &pr); // global: silent
    try std.testing.expectEqual(@as(usize, 0), pr.items.len);
    try parseForTest("TERM no*\nFOO 1\n", "x", "", &e, &pr); // not matching: silent
    try std.testing.expectEqual(@as(usize, 0), pr.items.len);
    try parseForTest("TERM x\nFOO 1\nDIR\n", "x", "", &e, &pr); // matching: reported
    try std.testing.expectEqual(@as(usize, 2), pr.items.len);
    try std.testing.expectEqual(Problem.Kind.unrecognized_keyword, pr.items[0].kind);
    try std.testing.expectEqual(@as(usize, 2), pr.items[0].line);
    try std.testing.expectEqualStrings("FOO", pr.items[0].keyword);
    try std.testing.expectEqual(Problem.Kind.missing_second_token, pr.items[1].kind);
    try std.testing.expectEqual(@as(usize, 3), pr.items[1].line);
}

test "parse: a keyword followed only by a comment has no value" {
    var e: std.ArrayList(Entry) = .empty;
    defer e.deinit(std.testing.allocator);
    var pr: std.ArrayList(Problem) = .empty;
    defer pr.deinit(std.testing.allocator);
    // "DIR#x" is a single (unknown, silently skipped) keyword with value "1".
    try parseForTest("DIR # nothing\nDIR#x 1\n", "none", "", &e, &pr);
    try std.testing.expectEqual(@as(usize, 1), pr.items.len);
    try std.testing.expectEqual(@as(usize, 1), pr.items[0].line);
    try std.testing.expectEqual(@as(usize, 0), e.items.len);
}

test "shell quoting" {
    var aw: Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();
    var out = wsink.Sink.initWriter(&aw.writer);
    writeQuoted(&out, "a:b=c\\:d^:e'f!g", .bourne);
    try std.testing.expectEqualStrings("a\\:b\\=c\\:d^:e'\\''f!g", out.buf[0..out.len]);
    out.len = 0;
    writeQuoted(&out, "x!y", .c);
    try std.testing.expectEqualStrings("x\\!y", out.buf[0..out.len]);
    out.len = 0;
    writeQuoted(&out, "a:b", .raw);
    try std.testing.expectEqualStrings("a:b", out.buf[0..out.len]);
}

test "built-in database parses cleanly; unknown terminals get nothing" {
    var e: std.ArrayList(Entry) = .empty;
    defer e.deinit(std.testing.allocator);
    var pr: std.ArrayList(Problem) = .empty;
    defer pr.deinit(std.testing.allocator);
    try parseForTest(default_database, "xterm-256color", "", &e, &pr);
    try std.testing.expectEqual(@as(usize, 0), pr.items.len);
    try std.testing.expectEqualStrings("rs", e.items[0].key);
    try std.testing.expectEqualStrings("di", e.items[1].key);
    try std.testing.expect(e.items.len > 150);

    e.clearRetainingCapacity();
    try parseForTest(default_database, "none", "", &e, &pr);
    try std.testing.expectEqual(@as(usize, 0), e.items.len);
}
