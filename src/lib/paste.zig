// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! paste library (decision 0004): merge corresponding lines of inputs.
//! References: GNU coreutils manual "paste invocation" (9.7); POSIX.1-2024.
//!
//! Parallel mode joins line N of every input with the delimiters (used
//! circularly, restarting for each output line); serial mode joins all lines
//! of each input. An exhausted input behaves like empty lines. Inputs that
//! are the same open file (several standard-input operands) share one reader
//! and so read successive lines.

const std = @import("std");
const Io = std.Io;
const common = @import("common.zig");
const lines = @import("../lines.zig");
const stickyout = @import("stickyout.zig");

pub const Env = common.Env;
pub const Input = common.Input;

pub const Options = struct {
    serial: bool = false,
    /// The delimiter list as given to -d: bytes used circularly, with the
    /// escapes `\n`, `\t`, `\\` and `\0` (an empty delimiter).
    delimiters: []const u8 = "\t",
    /// Line terminator for input and output.
    terminator: u8 = '\n',
};

/// A problem with one input. An input that cannot be opened ends the run
/// before any output; a read error ends only that input.
pub const Event = struct {
    name: []const u8,
    err: anyerror,
};

pub const Result = struct { failed: bool = false };

pub const Observer = common.Observer(Event);

pub const RunError = error{
    OutOfMemory,
    WriteFailed,
    /// `Options.delimiters` ends with an unescaped backslash.
    UnescapedBackslash,
};

const Source = struct {
    reader: *lines.LineReader,
    name: []const u8,
    done: bool = false,
    /// -s: why this input could not be opened, reported when its turn comes.
    unopened: ?anyerror = null,
};

pub fn run(env: Env, options: Options, inputs: []const Input, writer: *Io.Writer, observer: Observer) RunError!Result {
    // Delimiters: each element is one byte or empty (from "\0").
    var delims: std.ArrayList([]const u8) = .empty;
    defer delims.deinit(env.gpa);
    try expandDelims(env.gpa, options.delimiters, &delims);

    const term = options.terminator;
    const readers = try env.gpa.alloc(lines.LineReader, inputs.len);
    defer env.gpa.free(readers);
    const owned = try env.gpa.alloc(bool, inputs.len);
    defer env.gpa.free(owned);
    const sources = try env.gpa.alloc(Source, inputs.len);
    defer env.gpa.free(sources);
    for (readers, owned) |*r, *o| {
        r.* = lines.LineReader.init(env.gpa, env.io, Io.File.stdin(), term);
        o.* = false;
    }
    defer for (readers, owned) |*r, o| {
        if (o) r.file.close(env.io);
        r.deinit();
    };

    for (inputs, 0..) |in, k| {
        switch (in.source) {
            .file => |f| {
                const stdin_like = in.name == null or std.mem.eql(u8, in.name.?, "-");
                var shared: ?usize = null;
                for (inputs[0..k], 0..) |prev, j| switch (prev.source) {
                    .file => |pf| if (pf.handle == f.handle and shared == null) {
                        shared = j;
                    },
                    .path => {},
                };
                if (shared) |j| {
                    sources[k] = .{ .reader = sources[j].reader, .name = sources[j].name };
                } else {
                    readers[k] = lines.LineReader.init(env.gpa, env.io, f, term);
                    sources[k] = .{ .reader = &readers[k], .name = if (stdin_like) "standard input" else in.name.? };
                }
            },
            .path => |p| {
                const opened = in.open(env.io) catch |e| {
                    // -s reads one input after another, so only this one is lost.
                    if (options.serial) {
                        sources[k] = .{ .reader = &readers[k], .name = in.name orelse p, .unopened = e };
                        continue;
                    }
                    observer.emit(.{ .name = in.name orelse p, .err = e });
                    return .{ .failed = true };
                };
                readers[k] = lines.LineReader.init(env.gpa, env.io, opened.file, term);
                owned[k] = opened.owned;
                sources[k] = .{ .reader = &readers[k], .name = in.name orelse p };
            },
        }
    }

    var out = stickyout.Out.init(writer);
    var status: u8 = 0;
    if (options.serial) {
        try pasteSerial(&out, sources, delims.items, term, observer, &status);
    } else try pasteParallel(env, &out, sources, delims.items, term, observer, &status);
    try out.finish();
    return .{ .failed = status != 0 };
}

fn nextPiece(s: *Source, status: *u8, observer: Observer) error{OutOfMemory}!?lines.Piece {
    if (s.done) return null;
    const piece = s.reader.nextPiece() catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        observer.emit(.{ .name = s.name, .err = e });
        status.* = 1;
        s.done = true;
        return null;
    };
    if (piece == null) s.done = true;
    return piece;
}

/// Write the rest of the line that begins with `first`, as it is read.
fn copyLine(out: *stickyout.Out, s: *Source, first: lines.Piece, status: *u8, observer: Observer) error{OutOfMemory}!void {
    var piece = first;
    while (true) {
        out.write(piece.text);
        if (piece.ends_line or out.failed) return;
        piece = try nextPiece(s, status, observer) orelse return;
    }
}

fn pasteParallel(env: Env, out: *stickyout.Out, sources: []Source, delims: []const []const u8, term: u8, observer: Observer, status: *u8) !void {
    // A row is written as its pieces arrive, since a line may have no end.
    // Delimiters are held back until a line turns up: if every input is
    // exhausted, nothing at all is written for that round.
    var held: std.ArrayList(u8) = .empty;
    defer held.deinit(env.gpa);
    while (true) {
        held.clearRetainingCapacity();
        var got_any = false;
        for (sources, 0..) |*s, k| {
            if (try nextPiece(s, status, observer)) |piece| {
                got_any = true;
                out.write(held.items);
                held.clearRetainingCapacity();
                try copyLine(out, s, piece, status, observer);
                if (out.failed) return;
            }
            if (k + 1 < sources.len and delims.len > 0) try held.appendSlice(env.gpa, delims[k % delims.len]);
        }
        if (!got_any) return;
        out.write(held.items);
        out.writeByte(term);
        if (out.failed) return;
    }
}

fn pasteSerial(out: *stickyout.Out, sources: []Source, delims: []const []const u8, term: u8, observer: Observer, status: *u8) !void {
    for (sources) |*s| {
        if (s.unopened) |e| {
            // As in GNU, a directory opens and reads as nothing: an empty
            // line, ended before the message.
            if (e == error.IsDir) out.writeByte(term);
            out.flush();
            observer.emit(.{ .name = s.name, .err = e });
            status.* = 1;
            continue;
        }
        var k: usize = 0;
        var first = true;
        while (try nextPiece(s, status, observer)) |piece| {
            if (!first and delims.len > 0) {
                out.write(delims[k % delims.len]);
                k += 1;
            }
            first = false;
            try copyLine(out, s, piece, status, observer);
            if (out.failed) return;
        }
        out.writeByte(term);
        if (out.failed) return;
    }
}

/// Split a -d list into elements: plain bytes, and the escapes \b \f \n \r
/// \t \v \\ \0.
fn expandDelims(gpa: std.mem.Allocator, text: []const u8, list: *std.ArrayList([]const u8)) !void {
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        if (text[i] != '\\') {
            try list.append(gpa, text[i .. i + 1]);
            continue;
        }
        i += 1;
        if (i >= text.len) return error.UnescapedBackslash;
        const e: []const u8 = switch (text[i]) {
            'b' => "\x08",
            'f' => "\x0c",
            'n' => "\n",
            'r' => "\r",
            'v' => "\x0b",
            't' => "\t",
            '\\' => "\\",
            '0' => "",
            else => text[i .. i + 1], // GNU: backslash before another character stands for it
        };
        try list.append(gpa, e);
    }
}

test "expandDelims" {
    const t = std.testing;
    var l: std.ArrayList([]const u8) = .empty;
    defer l.deinit(t.allocator);
    try expandDelims(t.allocator, "a\\tb\\0", &l);
    try t.expectEqual(@as(usize, 4), l.items.len);
    try t.expectEqualStrings("\t", l.items[1]);
    try t.expectEqualStrings("", l.items[3]);
    try t.expectError(error.UnescapedBackslash, expandDelims(t.allocator, "a\\", &l));
}
