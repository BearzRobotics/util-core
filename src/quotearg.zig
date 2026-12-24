// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Quote a file name in one of the ten `--quoting-style` styles, as `ls`,
//! `stat` and diagnostics show it.
//!
//! Written from the GNU coreutils manual ("Formatting the file names"), the
//! POSIX shell quoting rules, and the output of the installed programs for
//! every byte value in each style, with and without the extra characters
//! `ls` asks for.
//!
//! The styles fall into three families: as is (`literal`), words for a shell
//! (`shell*`) and backslash escapes (`c`, `c_maybe`, `escape`, `locale`,
//! `clocale`). The locale styles use ASCII quote marks in the C locale and
//! ‘ and ’ when the caller says the locale is UTF-8.

const std = @import("std");
const unicode = @import("unicode.zig");
const Allocator = std.mem.Allocator;

pub const Style = enum {
    literal,

    shell,

    shell_always,

    shell_escape,

    shell_escape_always,

    c,

    c_maybe,

    escape,

    locale,

    clocale,
};

/// Names accepted by `--quoting-style`, in GNU's order.
pub const style_names = [_][]const u8{
    "literal",
    "shell",
    "shell-always",
    "shell-escape",
    "shell-escape-always",
    "c",
    "c-maybe",
    "escape",
    "locale",
    "clocale",
};

pub const style_values = [_]Style{
    .literal,
    .shell,
    .shell_always,
    .shell_escape,
    .shell_escape_always,
    .c,
    .c_maybe,
    .escape,
    .locale,
    .clocale,
};

/// A set of extra bytes to quote (GNU set_char_quoting).
pub const ExtraSet = struct {
    bits: [256]bool = @splat(false),

    pub fn add(s: *ExtraSet, c: u8) void {
        s.bits[c] = true;
    }
};

/// One character of the name: a byte, or a whole UTF-8 sequence.
const Char = struct {
    bytes: []const u8,
    printable: bool,

    /// The byte, for a character that is one ASCII byte; else 0.
    fn ascii(ch: Char) u8 {
        return if (ch.bytes.len == 1 and ch.bytes[0] < 0x80) ch.bytes[0] else 0;
    }
};

const Chars = struct {
    name: []const u8,
    utf8: bool,
    at: usize = 0,

    fn next(it: *Chars) ?Char {
        if (it.at >= it.name.len) return null;
        const first = it.name[it.at];
        var len: usize = 1;
        var printable = first >= ' ' and first <= '~';
        if (it.utf8 and first >= 0x80) {
            const d = unicode.decode(it.name, it.at);
            if (d.valid) {
                len = d.len;
                printable = unicode.isPrint(d.cp);
            }
        }
        defer it.at += len;
        return .{ .bytes = it.name[it.at..][0..len], .printable = printable };
    }
};

fn inExtra(extra: ?*const ExtraSet, ch: Char) bool {
    const set = extra orelse return false;
    return ch.bytes.len == 1 and set.bits[ch.bytes[0]];
}

/// Append every byte of `bytes` as a C escape: a letter where C has one,
/// three octal digits otherwise.
fn appendEscapes(out: *std.ArrayList(u8), gpa: Allocator, bytes: []const u8) Allocator.Error!void {
    const lettered = "\x07\x08\t\n\x0b\x0c\r";
    const letters = "abtnvfr";
    for (bytes) |b| {
        if (std.mem.indexOfScalar(u8, lettered, b)) |i| {
            try out.appendSlice(gpa, &.{ '\\', letters[i] });
        } else {
            try out.appendSlice(gpa, &.{ '\\', '0' + (b >> 6), '0' + ((b >> 3) & 7), '0' + (b & 7) });
        }
    }
}

/// What a shell word needs to know about the whole name before writing it.
const ShellNeeds = struct {
    /// Left bare, the shell (or a reader) would not take it as it is.
    quotes: bool,
    /// It holds a ' and nothing that is active between double quotes, so
    /// "..." is the shorter way to write it.
    double_quotes: bool,

    fn of(name: []const u8, extra: ?*const ExtraSet, escaping: bool, utf8: bool) ShellNeeds {
        var quotes = name.len == 0;
        var apostrophe = false;
        var plain_enough = true;
        var chars: Chars = .{ .name = name, .utf8 = utf8 };
        while (true) {
            const first = chars.at == 0;
            const ch = chars.next() orelse break;
            if (inExtra(extra, ch)) quotes = true;
            if (!ch.printable) {
                plain_enough = false;
                if (escaping) quotes = true;
            }
            switch (ch.ascii()) {
                ' ' => quotes = true,
                '\'' => {
                    quotes = true;
                    apostrophe = true;
                },
                // Operators, expansions, patterns and word separators.
                '\t', '\n', '\r', '!', '"', '$', '&', '(', ')', '*', ';', '<', '=', '>', '?', '[', '\\', '^', '`', '|' => {
                    quotes = true;
                    plain_enough = false;
                },
                // A comment or a home directory, only where a word starts.
                '#', '~' => if (first) {
                    quotes = true;
                } else {
                    plain_enough = false;
                },
                // Reserved words only when they are the whole word.
                '{', '}' => {
                    if (name.len == 1) quotes = true;
                    plain_enough = false;
                },
                else => {},
            }
        }
        return .{ .quotes = quotes, .double_quotes = apostrophe and plain_enough };
    }
};

fn shellWord(out: *std.ArrayList(u8), gpa: Allocator, name: []const u8, extra: ?*const ExtraSet, always: bool, escaping: bool, utf8: bool) Allocator.Error!void {
    const needs: ShellNeeds = .of(name, extra, escaping, utf8);
    if (!needs.quotes and !always) return out.appendSlice(gpa, name);

    var chars: Chars = .{ .name = name, .utf8 = utf8 };
    if (needs.double_quotes) {
        try out.append(gpa, '"');
        while (chars.next()) |ch| {
            // Only the "always" styles mark the extra characters in here.
            if (always and inExtra(extra, ch)) try out.append(gpa, '\\');
            try out.appendSlice(gpa, ch.bytes);
        }
        return out.append(gpa, '"');
    }

    // '...' holds everything but a ' itself; when escaping, what cannot be
    // printed goes into $'...' pieces between the plain ones.
    var in_dollar = false;
    try out.append(gpa, '\'');
    while (chars.next()) |ch| {
        if (escaping and !ch.printable) {
            if (!in_dollar) try out.appendSlice(gpa, "'$'");
            in_dollar = true;
            try appendEscapes(out, gpa, ch.bytes);
        } else if (ch.ascii() == '\'') {
            // Close whichever quote is open, add \', open a plain one.
            try out.appendSlice(gpa, "'\\''");
            in_dollar = false;
        } else {
            if (in_dollar) try out.appendSlice(gpa, "''");
            in_dollar = false;
            try out.appendSlice(gpa, ch.bytes);
        }
    }
    try out.append(gpa, '\'');
}

/// Whether `c_maybe` has to put the name in quotes. A backslash alone does
/// not make it.
fn cNeedsQuotes(name: []const u8, extra: ?*const ExtraSet, utf8: bool) bool {
    var chars: Chars = .{ .name = name, .utf8 = utf8 };
    while (chars.next()) |ch| {
        if (!ch.printable or ch.ascii() == '"' or inExtra(extra, ch)) return true;
    }
    return false;
}

/// The backslash styles: `mark` surrounds the name, if there is one, and
/// `mark_extra` says whether the extra characters get a backslash. With
/// `keep_backslash` a backslash in the name is shown once.
fn backslashed(out: *std.ArrayList(u8), gpa: Allocator, name: []const u8, mark: ?u8, extra: ?*const ExtraSet, mark_extra: bool, utf8: bool, keep_backslash: bool) Allocator.Error!void {
    if (mark) |m| try out.append(gpa, m);
    var chars: Chars = .{ .name = name, .utf8 = utf8 };
    while (chars.next()) |ch| {
        if (!ch.printable) {
            try appendEscapes(out, gpa, ch.bytes);
            continue;
        }
        const c = ch.ascii();
        if ((c == '\\' and !keep_backslash) or (mark != null and c == mark.?) or (mark_extra and inExtra(extra, ch)))
            try out.append(gpa, '\\');
        try out.appendSlice(gpa, ch.bytes);
    }
    if (mark) |m| try out.append(gpa, m);
}

const windows = @import("builtin").os.tag == .windows;

/// The locale styles in a UTF-8 locale: between ‘ and ’, where a ’ in the name
/// gets a backslash.
fn curly(out: *std.ArrayList(u8), gpa: Allocator, name: []const u8, extra: ?*const ExtraSet) Allocator.Error!void {
    try out.appendSlice(gpa, "\u{2018}");
    var chars: Chars = .{ .name = name, .utf8 = true };
    while (chars.next()) |ch| {
        if (!ch.printable) {
            try appendEscapes(out, gpa, ch.bytes);
            continue;
        }
        if ((ch.ascii() == '\\' and !windows) or inExtra(extra, ch) or std.mem.eql(u8, ch.bytes, "\u{2019}"))
            try out.append(gpa, '\\');
        try out.appendSlice(gpa, ch.bytes);
    }
    try out.appendSlice(gpa, "\u{2019}");
}

/// Append the quoted form of `arg`.
pub fn quote(out: *std.ArrayList(u8), gpa: Allocator, arg: []const u8, style: Style, extra: ?*const ExtraSet) Allocator.Error!void {
    return quoteIn(out, gpa, arg, style, extra, false);
}

/// As `quote`, and with `utf8` set a printable UTF-8 character stays as it
/// is instead of being escaped byte by byte.
pub fn quoteIn(out: *std.ArrayList(u8), gpa: Allocator, arg: []const u8, style: Style, extra: ?*const ExtraSet, utf8: bool) Allocator.Error!void {
    switch (style) {
        .literal => try out.appendSlice(gpa, arg),
        .shell => try shellWord(out, gpa, arg, extra, false, false, utf8),
        .shell_always => try shellWord(out, gpa, arg, extra, true, false, utf8),
        .shell_escape => try shellWord(out, gpa, arg, extra, false, true, utf8),
        .shell_escape_always => try shellWord(out, gpa, arg, extra, true, true, utf8),
        .c => try backslashed(out, gpa, arg, '"', extra, true, utf8, false),
        // The two styles of messages. On Windows a backslash separates the
        // names in a path, so a message shows it as it was typed.
        .clocale => if (utf8)
            try curly(out, gpa, arg, extra)
        else
            try backslashed(out, gpa, arg, '"', extra, true, utf8, windows),
        .locale => if (utf8)
            try curly(out, gpa, arg, extra)
        else
            try backslashed(out, gpa, arg, '\'', extra, true, utf8, windows),
        .escape => try backslashed(out, gpa, arg, null, extra, true, utf8, false),
        // The quotes are what protect an extra character here.
        .c_maybe => if (cNeedsQuotes(arg, extra, utf8))
            try backslashed(out, gpa, arg, '"', extra, false, utf8, false)
        else
            try out.appendSlice(gpa, arg),
    }
}

/// Quote into a fresh allocation.
pub fn quoteAlloc(gpa: Allocator, arg: []const u8, style: Style, extra: ?*const ExtraSet) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try quote(&out, gpa, arg, style, extra);
    return out.toOwnedSlice(gpa);
}

test "shell styles" {
    const t = std.testing;
    const a = t.allocator;
    const cases = [_]struct { s: Style, in: []const u8, out: []const u8 }{
        .{ .s = .shell, .in = "abc", .out = "abc" },
        .{ .s = .shell, .in = "a b", .out = "'a b'" },
        .{ .s = .shell, .in = "it's", .out = "\"it's\"" },
        .{ .s = .shell_escape, .in = "a\nb", .out = "'a'$'\\n''b'" },
        .{ .s = .c, .in = "a\"b", .out = "\"a\\\"b\"" },
        .{ .s = .escape, .in = "a\tb", .out = "a\\tb" },
        .{ .s = .literal, .in = "a b", .out = "a b" },
        .{ .s = .shell, .in = "", .out = "''" },
    };
    for (cases) |cs| {
        const got = try quoteAlloc(a, cs.in, cs.s, null);
        defer a.free(got);
        try t.expectEqualStrings(cs.out, got);
    }
}
