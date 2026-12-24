// SPDX-License-Identifier: GPL-3.0-or-later
//! Interactive paging on the terminal, shared by `less` and `cat`: the
//! terminal in raw mode on the alternate screen, a thread that reads keys, and
//! a growing `Pager` that the producer (the thread that reads the input)
//! feeds while the user scrolls. So a long or endless stream can be paged
//! without waiting for it to finish.
//!
//! In lazy mode (`cat`, `less -F`) nothing of that happens, and the terminal
//! is not even read, until the text no longer fits on one screen: whatever is
//! typed meanwhile is for the shell, or for another program in the pipeline.
//!
//! Two threads touch the pager, always under `mutex`: the key thread (keys,
//! resize) and the producer (new data). Each redraws after its own change; the
//! producer limits itself to about 30 frames a second.
//!
//! The model and the drawing are in src/lib/pager.zig; the raw terminal is
//! `sys.Tty`. When the process ends while the key thread is still blocked in
//! a read, the operating system cleans it up.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const sys = @import("sys.zig");
const pager = @import("lib/pager.zig");

pub const Options = pager.Options;

pub const Outcome = enum {
    /// The user left the pager.
    quit,
    /// Everything fitted on one screen (and `quit_if_fits` was set): the text
    /// was printed to the terminal and no pager was shown.
    printed,
};

/// What a program that runs other programs, or opens more files, adds to the
/// pager. `cat` gives none.
pub const Host = struct {
    context: *anyopaque,
    /// `Ui.pg.request` is set: do it. Called on the key thread with the pager
    /// held, so nothing else draws or adds text meanwhile.
    serve: *const fn (context: *anyopaque, ui: *Ui) void,
    /// The user is leaving: the process ends when this returns.
    closing: *const fn (context: *anyopaque) void,
};

/// Keys that stand for other keys (less's lesskey files).
pub const Binding = struct {
    /// The bytes from the terminal.
    keys: []const u8,
    /// What they are taken for: the keys of the command, then any text given
    /// with it. Empty for nothing.
    out: []const u8,
    /// The exit status, for a binding that quits.
    status: u8 = 0,
};

pub const Ui = struct {
    host: ?Host = null,
    bindings: []const Binding = &.{},
    exit_status: u8 = 0,
    /// Asked of the host once the input has ended (less -t).
    start_request: ?pager.Request = null,
    parser: pager.KeyParser = .{},
    /// The start of a binding, not yet complete.
    held: [16]u8 = undefined,
    held_len: usize = 0,
    io: Io,
    gpa: std.mem.Allocator,
    mutex: Io.Mutex = .init,
    /// Open (and in raw mode) once the pager takes over the screen.
    tty: ?sys.Tty = null,
    /// The terminal could not be taken after all: the input is passed on.
    direct: bool = false,
    /// Text that is printed without being paged goes out as the bytes it
    /// is, as from `cat`. Otherwise it is shown as the pager would show it.
    verbatim: bool = false,
    pg: pager.Pager,
    /// A copy of the input (less -o and s): what `feed` gets while
    /// `log_input` says it is the input to copy. The owner closes it, if it
    /// wants to before the process ends.
    log: ?Io.File = null,
    log_input: bool = false,
    out_buf: [16384]u8 = undefined,
    out: Io.File.Writer,
    last_draw: Io.Timestamp,
    thread: ?std.Thread = null,
    /// Set (under the mutex) when the key thread has ended or the viewer was
    /// shut down by the producer.
    stopped: bool = false,
    /// The alternate screen was already left (or never entered).
    left: bool = false,
    /// The alternate screen is in use.
    entered: bool = false,
    /// The key thread has returned: there is nobody left to wait for.
    keys_ended: std.atomic.Value(bool) = .init(false),
    sink_state: Sink = undefined,

    /// Open the terminal and show an empty pager. Null when there is no
    /// terminal to page on.
    /// With `lazy`, the terminal is taken over only once the text no longer
    /// fits on one screen, so short output never flashes and the keyboard is
    /// left alone.
    pub fn start(gpa: std.mem.Allocator, io: Io, opts: Options, name: []const u8, lazy: bool) ?*Ui {
        if (lazy and !sys.Tty.available(io)) return null;
        const size: sys.TtySize = sys.Tty.outputSize() orelse .{ .rows = 24, .cols = 80 };
        // The key thread may outlive the pager (it can sit in a blocking read
        // until the process ends), so the struct it reads comes from the page
        // allocator: it is never freed and the leak checker does not track it.
        const ui = std.heap.page_allocator.create(Ui) catch return null;
        ui.* = .{
            .io = io,
            .gpa = gpa,
            .pg = pager.Pager.init(gpa, opts, size.rows, size.cols),
            .out = undefined,
            .last_draw = Io.Timestamp.now(io, .awake),
            .left = true,
        };
        ui.pg.name = name;
        ui.out = Io.File.stdout().writerStreaming(io, &ui.out_buf);
        if (!lazy and !ui.takeTerminal()) {
            ui.pg.deinit();
            return null;
        }
        return ui;
    }

    /// Switch the terminal to raw mode, show the pager and start reading keys
    /// (mutex held, or before the key thread exists). False, with nothing
    /// changed, when that cannot be done.
    fn takeTerminal(ui: *Ui) bool {
        ui.tty = sys.Tty.open(ui.io) orelse return false;
        ui.thread = std.Thread.spawn(.{}, keyLoop, .{ui}) catch {
            ui.closeTerminal();
            return false;
        };
        ui.entered = true;
        ui.left = false;
        const modes = ui.sequences();
        ui.out.interface.writeAll(modes.enter) catch {};
        ui.draw();
        // A signal can cut a frame short; CAN ends an unfinished sequence.
        sys.TtyGuard.arm(&ui.tty.?, Io.File.stdout().handle, modes.enter, modes.restore);
        return true;
    }

    const Modes = struct { enter: []const u8, leave: []const u8, restore: []const u8 };

    /// What switches the screen into the pager's modes and back.
    fn sequences(ui: *const Ui) Modes {
        const mouse_on = "\x1b[?1000h\x1b[?1006h";
        const mouse_off = "\x1b[?1006l\x1b[?1000l";
        // less -X: no alternate screen, so the text stays after quitting.
        const keep_on = "\x1b[?7l\x1b[2J";
        const keep_off = "\x1b[?7h\r\x1b[K";
        const alt_on = pager.Pager.enter_sequence;
        const alt_off = pager.Pager.leave_sequence;
        const cut = "\x18\x1b[0m";
        const keep = ui.pg.opts.keep_screen;
        if (ui.pg.opts.mouse) return if (keep)
            .{ .enter = keep_on ++ mouse_on, .leave = mouse_off ++ keep_off, .restore = cut ++ mouse_off ++ keep_off }
        else
            .{ .enter = alt_on ++ mouse_on, .leave = mouse_off ++ alt_off, .restore = cut ++ mouse_off ++ alt_off };
        return if (keep)
            .{ .enter = keep_on, .leave = keep_off, .restore = cut ++ keep_off }
        else
            .{ .enter = alt_on, .leave = alt_off, .restore = cut ++ alt_off };
    }

    /// Give the terminal its former mode back, if it was changed.
    fn closeTerminal(ui: *Ui) void {
        if (ui.tty) |*t| {
            sys.TtyGuard.disarm();
            t.close(ui.io);
        }
        ui.tty = null;
    }

    /// Write what the pager holds to the normal screen.
    fn printHeld(ui: *Ui, held: *const pager.Pager) bool {
        const w = &ui.out.interface;
        if (ui.verbatim) {
            w.writeAll(held.text.items) catch return false;
        } else held.print(w) catch return false;
        w.flush() catch return false;
        return true;
    }

    /// `printHeld` for input that arrives when nothing is paged any more.
    fn pass(ui: *Ui, bytes: []const u8) bool {
        var part = pager.Pager.init(ui.gpa, ui.pg.opts, ui.pg.rows, ui.pg.cols);
        defer part.deinit();
        _ = part.append(bytes) catch return false;
        return ui.printHeld(&part);
    }

    /// Take over the screen if that has not happened yet (mutex held). When
    /// that fails, what was held back is printed, as is all that follows.
    fn ensureEntered(ui: *Ui) bool {
        if (ui.entered) return true;
        if (!ui.direct) {
            if (ui.takeTerminal()) return true;
            ui.direct = true;
            _ = ui.printHeld(&ui.pg);
        }
        return false;
    }

    fn lock(ui: *Ui) void {
        ui.mutex.lockUncancelable(ui.io);
    }

    fn unlock(ui: *Ui) void {
        ui.mutex.unlock(ui.io);
    }

    /// Redraw (mutex held).
    fn draw(ui: *Ui) void {
        if (!ui.entered) return;
        if (ui.tty.?.size()) |s| ui.pg.resize(s.rows, s.cols);
        ui.pg.render(&ui.out.interface) catch {};
        ui.out.interface.flush() catch {};
        ui.last_draw = Io.Timestamp.now(ui.io, .awake);
    }

    /// Leave the alternate screen (mutex held or the key thread gone).
    fn restore(ui: *Ui) void {
        if (ui.left) return;
        ui.left = true;
        ui.out.interface.writeAll(ui.sequences().leave) catch {};
        ui.out.interface.flush() catch {};
    }

    fn keyLoop(ui: *Ui) void {
        defer ui.keys_ended.store(true, .release);
        // A copy: `deinit` may close the terminal while this thread reads.
        const tty = ui.tty.?;
        while (true) {
            // End of input on the terminal: nobody can type, so stop reading but
            // let the pager finish its output (no keys means no way to quit it).
            const b = switch (tty.waitByte(200)) {
                .byte => |b| b,
                .closed => return,
                .idle => {
                    const went_on = sys.TtyGuard.resumed();
                    ui.lock();
                    // (A command given with + asks from the other thread.)
                    if (!ui.stopped and ui.pg.request != null) ui.serve() else if (!ui.stopped and went_on) ui.draw();
                    ui.unlock();
                    continue;
                },
            };
            ui.lock();
            if (ui.stopped) {
                ui.unlock();
                return;
            }
            if (tty.size()) |s| ui.pg.resize(s.rows, s.cols);
            ui.typed(b);
            ui.unlock();
        }
    }

    /// A byte from the terminal (mutex held): through the key bindings, when
    /// a command is expected, and on to the pager.
    fn typed(ui: *Ui, b: u8) void {
        const command = ui.pg.mode == .browse and ui.pg.pending == .none and ui.parser.state == .ground;
        if (ui.bindings.len == 0 or (!command and ui.held_len == 0)) return ui.press(b);
        ui.held[ui.held_len] = b;
        ui.held_len += 1;
        const got = ui.held[0..ui.held_len];
        var longer = false;
        for (ui.bindings) |binding| {
            if (std.mem.eql(u8, binding.keys, got)) {
                ui.held_len = 0;
                ui.exit_status = binding.status;
                // A key has been pressed, whatever it does.
                ui.pg.greeted = true;
                for (binding.out) |c| ui.press(c);
                return;
            }
            if (std.mem.startsWith(u8, binding.keys, got)) longer = true;
        }
        if (longer and ui.held_len < ui.held.len) return;
        const n = ui.held_len;
        ui.held_len = 0;
        for (ui.held[0..n]) |c| ui.press(c);
    }

    fn press(ui: *Ui, b: u8) void {
        const k = ui.parser.feed(b) orelse return;
        const act = ui.pg.key(k);
        if (act == .quit) {
            // The producer may be blocked reading a stream that never ends;
            // leave the terminal tidy and end the process, as less does.
            ui.stopped = true;
            ui.quitNow();
        }
        if (ui.pg.request != null) return ui.serve();
        if (act == .redraw) ui.draw();
    }

    fn serve(ui: *Ui) void {
        if (ui.host) |h| h.serve(h.context, ui);
        ui.pg.request = null;
        if (!ui.stopped) ui.draw();
    }

    /// Give the terminal back, as it was, for another program (mutex held).
    /// The result is for `takeBack`; null when that cannot be done.
    pub fn lend(ui: *Ui) ?Lent {
        if (comptime builtin.os.tag == .windows) return null;
        const t = ui.tty orelse return null;
        const raw = std.posix.tcgetattr(t.handle) catch return null;
        ui.restore();
        sys.TtyGuard.disarm();
        std.posix.tcsetattr(t.handle, .FLUSH, t.saved_termios) catch {};
        return .{ .raw = raw };
    }

    pub const Lent = struct { raw: if (builtin.os.tag == .windows) void else std.posix.termios };

    pub fn takeBack(ui: *Ui, lent: Lent) void {
        if (comptime builtin.os.tag == .windows) return;
        const t = ui.tty orelse return;
        std.posix.tcsetattr(t.handle, .FLUSH, lent.raw) catch {};
        const modes = ui.sequences();
        ui.out.interface.writeAll(modes.enter) catch {};
        ui.left = false;
        sys.TtyGuard.arm(&ui.tty.?, Io.File.stdout().handle, modes.enter, modes.restore);
    }

    /// Say `message` below the output of a program that has run, and wait
    /// for a key (between `lend` and `takeBack`). The key, unless it was one
    /// that only says "go on".
    pub fn pause(ui: *Ui, lent: Lent, message: []const u8) ?u8 {
        if (comptime builtin.os.tag == .windows) return null;
        const t = ui.tty orelse return null;
        std.posix.tcsetattr(t.handle, .FLUSH, lent.raw) catch {};
        ui.out.interface.print("\x1b[7m{s}\x1b[0m", .{message}) catch {};
        ui.out.interface.flush() catch {};
        const b = t.readByte() orelse return null;
        ui.out.interface.writeAll("\r\n") catch {};
        return if (b == '\r' or b == '\n' or b == ' ') null else b;
    }

    /// Restore the terminal and end the process (mutex held).
    fn quitNow(ui: *Ui) noreturn {
        ui.restore();
        ui.closeTerminal();
        if (ui.host) |h| h.closing(h.context);
        std.process.exit(ui.exit_status);
    }

    /// Add input (producer thread). Returns error.Quit once the user has left.
    pub fn feed(ui: *Ui, bytes: []const u8) error{ Quit, OutOfMemory }!void {
        ui.lock();
        defer ui.unlock();
        if (ui.stopped) return error.Quit;
        // (Under the lock, so that nothing is missed or written twice when a
        // copy is started meanwhile.)
        if (ui.log_input) if (ui.log) |f| f.writeStreamingAll(ui.io, bytes) catch {};
        if (ui.direct) return if (ui.pass(bytes)) {} else error.Quit;
        const changed = try ui.pg.append(bytes);
        if (!ui.entered) {
            if (sys.Tty.outputSize()) |s| ui.pg.resize(s.rows, s.cols);
            if (ui.pg.fits()) return; // still short: stay on the normal screen
            _ = ui.ensureEntered();
            return;
        }
        if (!changed) return;
        // At most ~30 frames a second: wait out the rest of the interval
        // (the input is buffered by the pipe meanwhile).
        const since = ui.last_draw.untilNow(ui.io, .awake).toMilliseconds();
        if (since < 33) {
            ui.unlock();
            ui.io.sleep(Io.Duration.fromMilliseconds(33 - since), .awake) catch {};
            ui.lock();
            if (ui.stopped) return error.Quit;
        }
        ui.draw();
    }

    /// What is fed from now on is another file, shown on its own.
    pub fn beginFile(ui: *Ui, name: []const u8) void {
        ui.lock();
        defer ui.unlock();
        ui.pg.addFile(name) catch {};
    }

    /// A command for when the input has ended (less +CMD).
    pub fn run(ui: *Ui, text: []const u8) void {
        ui.lock();
        defer ui.unlock();
        if (ui.stopped) return;
        if (ui.pg.command(text) == .quit) {
            ui.stopped = true;
            ui.quitNow();
        }
    }

    /// A writer whose bytes go to `feed`; lets `cat` write its output
    /// straight into the pager.
    pub fn sink(ui: *Ui, buffer: []u8) *Io.Writer {
        ui.sink_state = .{ .ui = ui, .writer = .{
            .vtable = &.{ .drain = Sink.drain },
            .buffer = buffer,
        } };
        return &ui.sink_state.writer;
    }

    /// The producer has no more input. With `quit_if_fits`, a text that fits
    /// on one screen is printed and the pager closed (less -F). Otherwise
    /// wait here until the user leaves.
    pub fn finish(ui: *Ui, quit_if_fits: bool) Outcome {
        return ui.finishGrowing(quit_if_fits, null);
    }

    /// `finish` for input that ends in a regular file, which may still grow:
    /// while the pager is in follow mode, what is added to `source` is read.
    pub fn finishGrowing(ui: *Ui, quit_if_fits: bool, source: ?Io.File) Outcome {
        return ui.finishWith(quit_if_fits, source, null, &.{});
    }

    /// `finishGrowing`, following `path` by name when it is given (less
    /// --follow-name) and then running `commands`.
    pub fn finishWith(ui: *Ui, quit_if_fits: bool, source: ?Io.File, path: ?[]const u8, commands: []const []const u8) Outcome {
        ui.lock();
        ui.pg.growing = source != null;
        ui.pg.finish();
        if (ui.stopped) {
            ui.unlock();
            return .quit;
        }
        if (ui.direct) {
            ui.unlock();
            return .printed;
        }
        if (quit_if_fits and ui.pg.fits()) {
            ui.stopped = true;
            ui.restore();
            _ = ui.printHeld(&ui.pg);
            ui.unlock();
            return .printed;
        }
        if (!ui.ensureEntered()) {
            ui.unlock();
            return .printed;
        }
        ui.draw();
        ui.unlock();
        if (commands.len > 0) {
            for (commands) |c| ui.run(c);
            ui.lock();
            ui.draw();
            ui.unlock();
        }
        if (ui.start_request) |r| {
            ui.lock();
            ui.pg.request = r;
            ui.unlock();
        }
        if (source) |file| ui.watch(file, path);
        if (ui.thread) |t| {
            t.join();
            ui.thread = null;
        }
        return .quit;
    }

    /// Feed the pager what is appended to `file` while it is following, for
    /// as long as keys can still arrive. Leaving the pager ends the process.
    fn watch(ui: *Ui, first: Io.File, path: ?[]const u8) void {
        var buf: [65536]u8 = undefined;
        var file = first;
        // How much of `file` has been read, to notice that it was truncated.
        var offset: u64 = if (first.stat(ui.io)) |st| st.size else |_| 0;
        var reopened = false;
        defer if (reopened) file.close(ui.io);
        while (!ui.keys_ended.load(.acquire)) {
            ui.lock();
            const following = ui.pg.follow;
            ui.unlock();
            if (following) {
                // At the present end a read returns nothing, or fails with
                // end of stream; a later one returns what has been added.
                const n = file.readStreaming(ui.io, &.{&buf}) catch 0;
                if (n > 0) {
                    offset += n;
                    ui.feed(buf[0..n]) catch return;
                    continue;
                }
                // Replaced or cut short: read what the name holds now.
                if (path) |name| if (replaced(ui.io, file, name, offset)) |new| {
                    if (reopened) file.close(ui.io);
                    file = new;
                    reopened = true;
                    offset = 0;
                    continue;
                };
            }
            ui.io.sleep(Io.Duration.fromMilliseconds(100), .awake) catch return;
        }
    }

    /// The file now named `name`, if it is not what has been read to
    /// `offset` of `file`.
    fn replaced(io: Io, file: Io.File, name: []const u8, offset: u64) ?Io.File {
        const old = file.stat(io) catch return null;
        const new = Io.Dir.cwd().statFile(io, name, .{}) catch return null;
        if (new.kind != .file or (new.inode == old.inode and new.size >= offset)) return null;
        return Io.Dir.cwd().openFile(io, name, .{}) catch null;
    }

    /// Restore the terminal and free everything. Call after `finish`, or to
    /// abandon the pager early.
    pub fn deinit(ui: *Ui) void {
        ui.lock();
        const was_stopped_by_user = ui.stopped;
        ui.stopped = true;
        ui.unlock();
        _ = was_stopped_by_user;
        // The key thread may still be blocked in a read; do not join it.
        if (ui.thread) |t| t.detach();
        ui.lock();
        ui.restore();
        // A running key thread looks at `stopped` before it touches the pager,
        // so the text can be freed now; the struct itself stays (see `start`).
        ui.pg.deinit();
        ui.closeTerminal();
        ui.unlock();
    }
};

const Sink = struct {
    ui: *Ui,
    writer: Io.Writer,

    fn drain(w: *Io.Writer, data: []const []const u8, splat: usize) Io.Writer.Error!usize {
        const s: *Sink = @fieldParentPtr("writer", w);
        if (w.end > 0) {
            s.ui.feed(w.buffer[0..w.end]) catch return error.WriteFailed;
            w.end = 0;
        }
        var n: usize = 0;
        for (data[0 .. data.len - 1]) |d| {
            s.ui.feed(d) catch return error.WriteFailed;
            n += d.len;
        }
        const last = data[data.len - 1];
        for (0..splat) |_| s.ui.feed(last) catch return error.WriteFailed;
        n += last.len * splat;
        return n;
    }
};
