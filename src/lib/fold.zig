// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Wraps input lines to a given width.
//!
//! Written from POSIX.1-2024 fold, the GNU manual node "fold invocation",
//! docs/compatibility/fold.md and the observed behaviour of the fold program.
//!
//! The output line being built stays in the read buffer until a newline, a
//! break or the end of the input settles it. After a read error it is dropped.

const std = @import("std");
const common = @import("common.zig");
const Io = std.Io;

pub const Env = common.Env;

pub const Input = common.Input;

pub const Options = struct {
    /// Maximum width; must be at least 1.
    width: usize = 80,

    /// Count bytes rather than columns.
    bytes: bool = false,

    /// Break at blanks.
    spaces: bool = false,
};

/// A problem with one input; the run continues with the next one. `err` is
/// the open error, or the read error (null: a failure not worth naming; GNU
/// words it "read error").
pub const Event = struct {
    name: []const u8,

    stage: enum { open, read },

    err: ?anyerror = null,
};

pub const Result = struct {
    failed: bool = false,
};

pub const Observer = common.Observer(Event);

pub fn run(env: Env, options: Options, inputs: []const Input, writer: *Io.Writer, observer: Observer) error{ OutOfMemory, WriteFailed }!Result {
    var buffer: std.ArrayList(u8) = try .initCapacity(env.gpa, read_size);
    defer buffer.deinit(env.gpa);

    var result: Result = .{};
    for (inputs) |input| {
        const name = input.name orelse "-";
        const opened = input.open(env.io) catch |err| {
            observer.emit(.{ .name = name, .stage = .open, .err = err });
            result.failed = true;
            continue;
        };
        defer opened.close(env.io);

        buffer.clearRetainingCapacity();
        var line: Line = .{};
        while (true) {
            // A line too long to hold ends this input like a failed read.
            buffer.ensureUnusedCapacity(env.gpa, read_size) catch {
                observer.emit(.{ .name = name, .stage = .read });
                result.failed = true;
                break;
            };
            const count = common.readChunk(env.io, opened.file, buffer.unusedCapacitySlice()[0..read_size]) catch |err| {
                observer.emit(.{ .name = name, .stage = .read, .err = err });
                result.failed = true;
                break;
            };
            if (count == 0) {
                try writer.writeAll(buffer.items);
                break;
            }
            const seen = buffer.items.len;
            buffer.items.len += count;
            const done = try line.wrap(options, buffer.items, seen, writer);

            // Keep only the unfinished line, at the front. Moving a long line
            // onto itself after every read would be quadratic.
            if (done == 0) continue;
            const left = buffer.items.len - done;
            @memmove(buffer.items[0..left], buffer.items[done..]);
            buffer.shrinkRetainingCapacity(left);
        }
    }
    try writer.flush();
    return result;
}

const read_size = 64 * 1024;

/// What is known about the unfinished output line, which starts at offset 0
/// of the buffer between calls to `wrap`.
const Line = struct {
    column: usize = 0,
    /// Length of the line up to and including its last blank (with -s).
    blank_end: ?usize = null,

    /// Take in `text[seen..]`, writing every output line it settles. Returns
    /// where the unfinished line starts.
    fn wrap(line: *Line, options: Options, text: []u8, seen: usize, writer: *Io.Writer) error{WriteFailed}!usize {
        var start: usize = 0;
        var column = line.column;
        var blank_end = line.blank_end;
        for (text[seen..], seen..) |byte, i| {
            if (byte == '\n') {
                try writer.writeAll(text[start .. i + 1]);
                start = i + 1;
                column = 0;
                blank_end = null;
                continue;
            }
            var next = advance(column, byte, options.bytes);
            // A line always takes one byte, however wide. What moves down
            // after a break at a blank may still leave no room, hence a loop.
            while (next > options.width and i > start) {
                // The two kinds of break write differently, which shows in
                // how output and diagnostics interleave.
                const end = if (blank_end) |len| start + len else i;
                if (blank_end != null) {
                    try writer.writeAll(text[start..end]);
                    try writer.writeByte('\n');
                } else {
                    // One write for the line: the newline borrows the place
                    // of the byte after it.
                    const after = text[end];
                    text[end] = '\n';
                    try writer.writeAll(text[start .. end + 1]);
                    text[end] = after;
                }
                start = end;
                blank_end = null;
                // Tabs and the like land differently at the start of a line.
                column = columnOf(text[start..i], options.bytes);
                next = advance(column, byte, options.bytes);
            }
            column = next;
            if (options.spaces and (byte == ' ' or byte == '\t')) blank_end = i + 1 - start;
        }
        line.column = column;
        line.blank_end = blank_end;
        return start;
    }
};

/// The column after `byte`, which is not a newline, written at `column`.
fn advance(column: usize, byte: u8, bytes: bool) usize {
    if (bytes) return column +| 1;
    return switch (byte) {
        '\t' => column +| (8 - column % 8),
        '\x08' => column -| 1,
        '\r' => 0,
        else => column +| 1,
    };
}

fn columnOf(text: []const u8, bytes: bool) usize {
    var column: usize = 0;
    for (text) |byte| column = advance(column, byte, bytes);
    return column;
}

test "advance and columnOf" {
    const t = std.testing;
    try t.expectEqual(@as(usize, 8), advance(0, '\t', false));
    try t.expectEqual(@as(usize, 16), advance(8, '\t', false));
    try t.expectEqual(@as(usize, 8), advance(7, '\t', false));
    try t.expectEqual(@as(usize, 0), advance(0, '\x08', false));
    try t.expectEqual(@as(usize, 4), advance(5, '\x08', false));
    try t.expectEqual(@as(usize, 0), advance(9, '\r', false));
    try t.expectEqual(@as(usize, 1), advance(0, '\t', true));
    try t.expectEqual(@as(usize, 3), columnOf("abc", false));
}
