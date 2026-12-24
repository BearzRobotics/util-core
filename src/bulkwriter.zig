// SPDX-License-Identifier: GPL-3.0-or-later
//! Tell the two ways GNU head and tail word a failed write apart. Output that
//! fits their stdio buffer is only written when standard output is closed
//! ("write error"); more than that fails while copying ("error writing
//! 'standard output'").

const std = @import("std");
const Io = std.Io;

/// The stdio buffer GNU has for a full device or a pipe.
pub const held = 4096;

/// A `Io.File.Writer` that remembers whether a failed write had more than
/// `held` bytes behind it. Use in place; do not copy after `watch`.
pub const Watched = struct {
    file: Io.File.Writer,
    large: bool = false,
    inner: *const Io.Writer.VTable = undefined,
    vtable: Io.Writer.VTable = undefined,

    pub fn watch(w: *Watched) *Io.Writer {
        w.inner = w.file.interface.vtable;
        w.vtable = w.inner.*;
        w.vtable.drain = drain;
        w.file.interface.vtable = &w.vtable;
        return &w.file.interface;
    }

    fn drain(io_w: *Io.Writer, data: []const []const u8, splat: usize) Io.Writer.Error!usize {
        const file: *Io.File.Writer = @alignCast(@fieldParentPtr("interface", io_w));
        const w: *Watched = @fieldParentPtr("file", file);
        var offered: u64 = file.pos + io_w.end;
        for (data[0 .. data.len - 1]) |d| offered += d.len;
        offered += data[data.len - 1].len * splat;
        return w.inner.drain(io_w, data, splat) catch |e| {
            if (offered > held) w.large = true;
            return e;
        };
    }
};
