// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Operating-system facilities that std.Io (Zig 0.17.1) does not provide.
//!
//! The project does all file, stream, clock and process I/O through `std.Io`
//! (ai/AGENTS.md §13). The few things below have no std.Io equivalent in the
//! toolchain checked on 2026-11-07 (`~/.zvm/0.17.1/lib/std/Io*`): signal
//! dispositions, the umask, the terminal-size ioctl, probing whether a pid
//! exists, and opening a file with O_APPEND. They are collected here so that
//! (a) commands never touch std.posix / std.os directly, (b) each exception is
//! documented in one place, and (c) each can be replaced by a std.Io call as
//! soon as one exists.
//!
//! Platforms: the Linux implementations are in this file; every other
//! operating system (macOS, Windows) is served by `sys/other.zig`, which uses
//! std.Io where it can, libc (macOS) or kernel32 (Windows) otherwise, and
//! reports `E.NOSYS` / `E.OPNOTSUPP` for facilities that cannot exist there
//! (chroot, mknod, signals on Windows, ...). See docs/portability.md.

const std = @import("std");
const numparse = @import("numparse.zig");
const builtin = @import("builtin");
const Io = std.Io;

const is_linux = builtin.os.tag == .linux;
const other = @import("sys/other.zig");

/// Portable errno vocabulary (the Linux numbering and names). Other
/// operating systems map their error codes onto it.
pub const E = std.os.linux.E;

/// Operating-system file handle: a descriptor (i32) on POSIX systems, a HANDLE
/// on Windows. Always the type of `Io.File.handle`.
pub const Handle = Io.File.Handle;

/// Child process identifier as `std.process.Child.id`: a pid on POSIX
/// systems, the process HANDLE on Windows.
pub const Pid = std.process.Child.Id;

/// True where signals, process groups and descriptor juggling (nohup, env
/// signal options) exist.
pub const has_jobcontrol = builtin.os.tag != .windows;

/// The handle for descriptor number `fd` as a shell sees it (`test -t FD`):
/// any descriptor on POSIX systems, only 0, 1 and 2 on Windows.
pub fn handleFromFd(fd: i32) ?Handle {
    if (comptime builtin.os.tag != .windows) return fd;
    return switch (fd) {
        0 => Io.File.stdin().handle,
        1 => Io.File.stdout().handle,
        2 => Io.File.stderr().handle,
        else => null,
    };
}

/// A handle that refers to nothing (-1 on POSIX systems).
pub const invalid_handle: Handle = if (builtin.os.tag == .windows) std.os.windows.INVALID_HANDLE_VALUE else -1;

/// Permissions value for creating a file or directory with POSIX `mode`. On
/// Windows only the write bits matter (they select the read-only attribute).
pub fn permissionsFromMode(mode: u32) Io.File.Permissions {
    if (comptime builtin.os.tag == .windows) {
        return if (mode & 0o222 == 0) @fromBackingInt(@intCast(1)) else .default_file; // FILE_ATTRIBUTE_READONLY
    }
    return Io.File.Permissions.fromMode(@intCast(mode & 0o7777));
}

/// Signal numbers of the host (Linux numbering is used as the abstract
/// numbering on Windows, where signals do not exist).
pub const signo = if (builtin.os.tag.isDarwin() or builtin.os.tag.isBSD()) struct {
    pub const HUP: u8 = 1;
    pub const INT: u8 = 2;
    pub const QUIT: u8 = 3;
    pub const KILL: u8 = 9;
    pub const PIPE: u8 = 13;
    pub const ALRM: u8 = 14;
    pub const TERM: u8 = 15;
    pub const STOP: u8 = 17;
    pub const TSTP: u8 = 18;
    pub const CONT: u8 = 19;
} else struct {
    pub const HUP: u8 = 1;
    pub const INT: u8 = 2;
    pub const QUIT: u8 = 3;
    pub const KILL: u8 = 9;
    pub const PIPE: u8 = 13;
    pub const ALRM: u8 = 14;
    pub const TERM: u8 = 15;
    pub const STOP: u8 = 19;
    pub const TSTP: u8 = 20;
    pub const CONT: u8 = 18;
};

pub const Signal = enum { int, pipe };

fn posixSignal(sg: Signal) std.posix.SIG {
    return switch (sg) {
        .int => .INT,
        .pipe => .PIPE,
    };
}

fn setDisposition(sg: Signal, ignore: bool) void {
    if (comptime !is_linux) return other.setDisposition(sg == .pipe, ignore);
    const act: std.posix.Sigaction = .{
        .handler = .{ .handler = if (ignore) std.posix.SIG.IGN else std.posix.SIG.DFL },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    std.posix.sigaction(posixSignal(sg), &act, null);
}

/// Ignore `sig` for the rest of the process.
pub fn ignoreSignal(sg: Signal) void {
    setDisposition(sg, true);
}

/// Restore the default action of `sig`.
pub fn defaultSignal(sg: Signal) void {
    setDisposition(sg, false);
}

/// Zig's runtime catches SIGPIPE, which would turn `cmd | head` into a write
/// error message, and would lose an inherited "ignore" in the programs we run
/// (exec resets a caught signal). Every entry point puts back what the process
/// was started with, as GNU does: normally the default action, which ends the
/// process silently. `threaded` is the runtime that saved it. Commands that
/// need to see EPIPE (tee --output-error) set it to ignore themselves.
pub fn inheritSigpipe(threaded: *const std.Io.Threaded) void {
    var ignored = false;
    if (comptime !builtin.single_threaded and std.posix.Sigaction != void and builtin.os.tag != .windows) {
        if (threaded.have_signal_handler)
            ignored = threaded.old_sig_pipe.handler.handler == std.posix.SIG.IGN;
    }
    setDisposition(.pipe, ignored);
}

/// The process file-mode creation mask. Linux reads it with umask(2) (set and
/// restore, because the call has no pure query form); other systems fall back
/// to the conventional 022.
pub fn umask() u16 {
    if (comptime builtin.os.tag == .linux) {
        const old = std.os.linux.syscall1(.umask, 0);
        _ = std.os.linux.syscall1(.umask, old);
        return @intCast(old & 0o7777);
    }
    return other.umask();
}

/// Width in columns of the terminal on standard output, or null when it is
/// not a terminal or the system cannot say.
pub fn terminalColumns() ?usize {
    if (comptime !is_linux) return other.terminalColumns();
    var ws: std.posix.winsize = undefined;
    const rc = std.posix.system.ioctl(1, std.posix.T.IOCGWINSZ, @intFromPtr(&ws));
    return if (rc == 0 and ws.col > 0) ws.col else null;
}

/// The controlling terminal in raw mode (the built-in pager's input).
pub const Tty = @import("sys/tty.zig").Tty;
pub const TtySize = @import("sys/tty.zig").Size;
pub const TtyGuard = @import("sys/tty.zig").Guard;

/// Windows: enable ANSI escapes and UTF-8 on the console. Elsewhere true.
pub fn enableAnsiOutput() bool {
    if (comptime is_linux) return true;
    return other.enableAnsiOutput();
}

/// True when process `pid` exists (kill(pid, 0)); EPERM counts as existing.
/// Always true where there is no kill(2).
pub fn processAlive(pid: i32) bool {
    if (comptime !is_linux) return other.processAlive(pid);
    std.posix.kill(pid, @fromBackingInt(@intCast(0))) catch |e| return e == error.PermissionDenied;
    return true;
}

/// Open `path` for appending, creating it if needed, with O_APPEND so that
/// concurrent writers do not overwrite each other. Io.Dir.createFile has no
/// append mode, and emulating it with a seek is not atomic.
pub fn openAppend(path: []const u8) !Io.File {
    if (comptime !is_linux) return other.openAppendMode(path, 0o666);
    const fd = try std.posix.openat(std.posix.AT.FDCWD, path, .{
        .ACCMODE = .WRONLY,
        .CREAT = true,
        .APPEND = true,
        .CLOEXEC = true,
    }, 0o666);
    return .{ .handle = fd, .flags = .{ .nonblocking = false } };
}

// ------------------------------------------------- process and host identity
// No std.Io API exists for these (identity, host name, CPU affinity, group
// list). Linux only; other systems report "unknown"/zero values.

pub const Identity = struct { uid: u32, euid: u32, gid: u32, egid: u32 };

pub fn identity() Identity {
    if (comptime !is_linux) return other.identity();
    return .{
        .uid = std.os.linux.getuid(),
        .euid = std.os.linux.geteuid(),
        .gid = std.os.linux.getgid(),
        .egid = std.os.linux.getegid(),
    };
}

/// Set the calling thread's effective user id, effective group id or
/// supplementary groups. These are the bare Linux system calls: unlike the C
/// library's functions they change this thread only, so a caller that is
/// root can read files as another user for a while and then come back.
pub fn setThreadEffectiveUid(uid: u32) ?LX.E {
    if (comptime !is_linux) return .NOSYS;
    const keep = std.math.maxInt(u32);
    return errOf(LX.setresuid(keep, uid, keep));
}

pub fn setThreadEffectiveGid(gid: u32) ?LX.E {
    if (comptime !is_linux) return .NOSYS;
    const keep = std.math.maxInt(u32);
    return errOf(LX.setresgid(keep, gid, keep));
}

/// Give up for good: set the real, effective and saved ids of the calling
/// thread. For a thread that is about to exec.
pub fn setThreadUid(uid: u32) ?LX.E {
    if (comptime !is_linux) return .NOSYS;
    return errOf(LX.setresuid(uid, uid, uid));
}

pub fn setThreadGid(gid: u32) ?LX.E {
    if (comptime !is_linux) return .NOSYS;
    return errOf(LX.setresgid(gid, gid, gid));
}

pub fn setThreadGroups(groups: []const u32) ?LX.E {
    if (comptime !is_linux) return .NOSYS;
    return errOf(LX.setgroups(groups.len, @ptrCast(groups.ptr)));
}

/// Supplementary group ids of the calling process, in kernel order.
pub fn supplementaryGroups(buf: []u32) []u32 {
    if (comptime !is_linux) return other.supplementaryGroups(buf);
    const n = std.os.linux.getgroups(buf.len, @ptrCast(buf.ptr));
    if (@as(isize, @bitCast(n)) < 0) return buf[0..0];
    return buf[0..n];
}

/// uname(2) result. The strings are read from the stored buffers through
/// methods, so copying the struct never leaves a slice pointing at a dead frame.
pub const Uname = struct {
    raw: if (is_linux) std.os.linux.utsname else other.UnameBuf,

    pub fn sysname(u: *const Uname) []const u8 {
        if (comptime !is_linux) return u.raw.get(0);
        return std.mem.sliceTo(&u.raw.sysname, 0);
    }
    pub fn nodename(u: *const Uname) []const u8 {
        if (comptime !is_linux) return u.raw.get(1);
        return std.mem.sliceTo(&u.raw.nodename, 0);
    }
    pub fn release(u: *const Uname) []const u8 {
        if (comptime !is_linux) return u.raw.get(2);
        return std.mem.sliceTo(&u.raw.release, 0);
    }
    pub fn version(u: *const Uname) []const u8 {
        if (comptime !is_linux) return u.raw.get(3);
        return std.mem.sliceTo(&u.raw.version, 0);
    }
    pub fn machine(u: *const Uname) []const u8 {
        if (comptime !is_linux) return u.raw.get(4);
        return std.mem.sliceTo(&u.raw.machine, 0);
    }
};

pub fn uname() Uname {
    var u: Uname = undefined;
    if (comptime is_linux) {
        _ = std.os.linux.uname(&u.raw);
    } else u.raw = other.uname();
    return u;
}

/// Number of CPUs the process may run on (sched_getaffinity), or null.
pub fn affinityCpus() ?usize {
    // Redox has no affinity call or /sys; relibc's sysconf(_SC_NPROCESSORS_ONLN) counts them.
    if (comptime std.mem.eql(u8, @tagName(builtin.os.tag), "redox")) return std.Thread.getCpuCount() catch null;
    if (comptime !is_linux) return null;
    const set = std.posix.sched_getaffinity(0) catch return null;
    var n: usize = 0;
    for (set) |w| n += @popCount(w);
    return n;
}

// ------------------------------------------------------------------- statx
// std.Io.File.Stat has no owner, device, block count or device numbers, which
// test, stat, ls, du, find and chown need. This is the Linux statx(2) result.

pub const FileStat = struct {
    mode: u32, // file type bits and permissions
    uid: u32,
    gid: u32,
    nlink: u32,
    ino: u64,
    size: u64,
    blocks: u64, // 512-byte units
    blksize: u32,
    dev_major: u32,
    dev_minor: u32,
    rdev_major: u32,
    rdev_minor: u32,
    atime_s: i64,
    atime_ns: u32,
    mtime_s: i64,
    mtime_ns: u32,
    ctime_s: i64,
    ctime_ns: u32,
    btime_s: i64,
    btime_ns: u32,
    has_btime: bool,

    pub fn isDir(s: FileStat) bool {
        return s.mode & 0o170000 == 0o040000;
    }
    pub fn isReg(s: FileStat) bool {
        return s.mode & 0o170000 == 0o100000;
    }
    pub fn isLink(s: FileStat) bool {
        return s.mode & 0o170000 == 0o120000;
    }
};

/// Whether the two describe one file. An inode number is unique only within
/// its file system, so the device has to match too. False where the system
/// gives no device number (Windows): a caller that would skip reading a file
/// because it is "the same" must then read it.
pub fn isSameFile(a: FileStat, b: FileStat) bool {
    if (builtin.os.tag == .windows) return false;
    return a.ino != 0 and a.ino == b.ino and a.dev_major == b.dev_major and a.dev_minor == b.dev_minor;
}

test "isSameFile needs the device as well as the inode" {
    if (builtin.os.tag == .windows) return;
    var a = std.mem.zeroes(FileStat);
    a.ino = 2;
    a.dev_minor = 117;
    var b = a;
    try std.testing.expect(isSameFile(a, b));
    b.dev_minor = 118;
    try std.testing.expect(!isSameFile(a, b));
    b.dev_minor = 117;
    b.dev_major = 8;
    try std.testing.expect(!isSameFile(a, b));
    b.dev_major = 0;
    b.ino = 3;
    try std.testing.expect(!isSameFile(a, b));
    a.ino = 0;
    b.ino = 0;
    try std.testing.expect(!isSameFile(a, b));
}

/// stat (follow = true) or lstat of `path`; null if the call fails. `err`
/// receives the error.
pub fn fileStat(path: []const u8, follow: bool, err: *E) ?FileStat {
    return fileStatAt(cwdFd(), path, follow, err);
}

// The `...At` functions are `noinline`: each puts a PATH_MAX buffer on the
// stack, which must not become part of a recursive tree walker's frame.

/// The handle that makes the `...At` functions resolve a relative path from
/// the current directory.
pub fn cwdFd() Handle {
    return Io.Dir.cwd().handle;
}

/// `fileStat` of `path` resolved from the open directory `dir`.
pub noinline fn fileStatAt(dir: Handle, path: []const u8, follow: bool, err: *E) ?FileStat {
    if (comptime !is_linux) return other.fileStatAt(dir, path, follow, err);
    var buf: [4097]u8 = undefined;
    if (path.len >= 4096) {
        err.* = .NAMETOOLONG;
        return null;
    }
    @memcpy(buf[0..path.len], path);
    buf[path.len] = 0;
    const L = std.os.linux;
    var sx: L.Statx = undefined;
    var flags: u32 = L.AT.NO_AUTOMOUNT;
    if (!follow) flags |= L.AT.SYMLINK_NOFOLLOW;
    const rc = L.statx(dir, @ptrCast(&buf), flags, .{ .TYPE = true, .MODE = true, .NLINK = true, .UID = true, .GID = true, .ATIME = true, .MTIME = true, .CTIME = true, .INO = true, .SIZE = true, .BLOCKS = true, .BTIME = true }, &sx);
    const e = L.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return statxToFileStat(sx);
}

fn statxToFileStat(sx: std.os.linux.Statx) FileStat {
    return .{
        .mode = sx.mode,
        .uid = sx.uid,
        .gid = sx.gid,
        .nlink = sx.nlink,
        .ino = sx.ino,
        .size = sx.size,
        .blocks = sx.blocks,
        .blksize = sx.blksize,
        .dev_major = sx.dev_major,
        .dev_minor = sx.dev_minor,
        .rdev_major = sx.rdev_major,
        .rdev_minor = sx.rdev_minor,
        .atime_s = sx.atime.sec,
        .atime_ns = sx.atime.nsec,
        .mtime_s = sx.mtime.sec,
        .mtime_ns = sx.mtime.nsec,
        .ctime_s = sx.ctime.sec,
        .ctime_ns = sx.ctime.nsec,
        .btime_s = sx.btime.sec,
        .btime_ns = sx.btime.nsec,
        .has_btime = sx.mask.BTIME,
    };
}

/// strerror-style text for a Linux errno.
pub fn errnoText(e: E) []const u8 {
    return switch (e) {
        .NOENT => "No such file or directory",
        .ACCES => "Permission denied",
        .PERM => "Operation not permitted",
        .NOTDIR => "Not a directory",
        .LOOP => "Too many levels of symbolic links",
        .NAMETOOLONG => "File name too long",
        .ISDIR => "Is a directory",
        .NOMEM => "Cannot allocate memory",
        .IO => "Input/output error",
        .INVAL => "Invalid argument",
        .EXIST => "File exists",
        .NOTEMPTY => "Directory not empty",
        .XDEV => "Invalid cross-device link",
        .ROFS => "Read-only file system",
        .NOSPC => "No space left on device",
        .BUSY => "Device or resource busy",
        .MLINK => "Too many links",
        .FBIG => "File too large",
        .TXTBSY => "Text file busy",
        .OVERFLOW => "Value too large for defined data type",
        .NODATA => "No data available",
        .BADF => "Bad file descriptor",
        .FAULT => "Bad address",
        .PIPE => "Broken pipe",
        .RANGE => "Numerical result out of range",
        .DOM => "Numerical argument out of domain",
        .AGAIN => "Resource temporarily unavailable",
        .INTR => "Interrupted system call",
        .NOSYS => "Function not implemented",
        .NXIO => "No such device or address",
        .NODEV => "No such device",
        .NOTTY => "Inappropriate ioctl for device",
        .SRCH => "No such process",
        .CHILD => "No child processes",
        .NFILE => "Too many open files in system",
        .MFILE => "Too many open files",
        .SPIPE => "Illegal seek",
        .DQUOT => "Disk quota exceeded",
        .STALE => "Stale file handle",
        .OPNOTSUPP => "Operation not supported",
        else => @tagName(e),
    };
}

/// Monotonic clock in nanoseconds (for elapsed-time measurements only).
pub fn monotonicNs() i128 {
    if (comptime !is_linux) return other.monotonicNs();
    var ts: std.os.linux.timespec = undefined;
    _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
    return @as(i128, ts.sec) * 1_000_000_000 + ts.nsec;
}

// ----------------------------------------------------------------- signals
// Signal names and dispositions by number, for env, nohup, timeout and kill.
// std.Io has no signal API (see docs/decisions/0002-std-io-exceptions.md).

/// Names of signals 1..31 on Linux (generic architectures), without "SIG".
pub const signal_names = if (builtin.os.tag.isDarwin() or builtin.os.tag.isBSD()) [_][]const u8{
    "HUP",  "INT",    "QUIT", "ILL",   "TRAP", "ABRT", "EMT",  "FPE",
    "KILL", "BUS",    "SEGV", "SYS",   "PIPE", "ALRM", "TERM", "URG",
    "STOP", "TSTP",   "CONT", "CHLD",  "TTIN", "TTOU", "IO",   "XCPU",
    "XFSZ", "VTALRM", "PROF", "WINCH", "INFO", "USR1", "USR2",
} else [_][]const u8{
    "HUP",  "INT",    "QUIT", "ILL",   "TRAP", "ABRT", "BUS",  "FPE",
    "KILL", "USR1",   "SEGV", "USR2",  "PIPE", "ALRM", "TERM", "STKFLT",
    "CHLD", "CONT",   "STOP", "TSTP",  "TTIN", "TTOU", "URG",  "XCPU",
    "XFSZ", "VTALRM", "PROF", "WINCH", "POLL", "PWR",  "SYS",
};

/// Name of signal `n` (1..64, not 32/33 which libc reserves): the table above
/// or RTMIN+k / RTMAX-k for real-time signals. `buf` holds the formatted name.
pub fn signalName(n: u8, buf: *[16]u8) ?[]const u8 {
    if (n >= 1 and n <= 31) return signal_names[n - 1];
    if (!is_linux or n < 34 or n > 64) return null;
    if (n == 34) return "RTMIN";
    if (n == 64) return "RTMAX";
    if (n <= 49) return std.fmt.bufPrint(buf, "RTMIN+{d}", .{n - 34}) catch null;
    return std.fmt.bufPrint(buf, "RTMAX-{d}", .{64 - n}) catch null;
}

/// Signal number for a name ("INT", "SIGINT", case-insensitive) or a decimal
/// number; null if unknown. "IO" is accepted as an alias of POLL.
pub fn signalNumber(text: []const u8) ?u8 {
    if (text.len == 0) return null;
    if (std.ascii.isDigit(text[0])) {
        const n = numparse.parseInt(u8, text, 10) catch return null;
        return if (n <= 64) n else null;
    }
    var name = text;
    if (name.len > 3 and std.ascii.eqlIgnoreCase(name[0..3], "SIG")) name = name[3..];
    if (is_linux and std.ascii.eqlIgnoreCase(name, "IO")) return 29;
    if (std.ascii.eqlIgnoreCase(name, "CLD")) name = "CHLD";
    for (signal_names, 1..) |n, i| if (std.ascii.eqlIgnoreCase(n, name)) return @intCast(i);
    var n: u8 = 34;
    while (is_linux and n <= 64) : (n += 1) {
        var buf: [16]u8 = undefined;
        if (signalName(n, &buf)) |nm| if (std.ascii.eqlIgnoreCase(nm, name)) return n;
    }
    return null;
}

pub const Disposition = enum { default, ignore, block };

/// Set the action for signal `num` (1..64) in this process; it is inherited
/// across exec, which is how `env` and `nohup` use it.
pub fn setSignal(num: u8, d: Disposition) bool {
    if (comptime !is_linux) return other.setSignal(num, d);
    const L = std.os.linux;
    const sig: L.SIG = @fromBackingInt(@intCast(num));
    // KILL and STOP can be blocked (silently ineffective) but not caught or ignored.
    if ((num == 9 or num == 19) and d != .block) return false;
    switch (d) {
        .block => {
            var set = L.sigemptyset();
            L.sigaddset(&set, sig);
            _ = L.sigprocmask(L.SIG.BLOCK, &set, null);
            return true;
        },
        .default, .ignore => {
            const act: L.Sigaction = .{
                .handler = .{ .handler = if (d == .ignore) L.SIG.IGN else L.SIG.DFL },
                .mask = L.sigemptyset(),
                .flags = 0,
            };
            return L.errno(L.sigaction(sig, &act, null)) == .SUCCESS;
        },
    }
}

/// Unblock signal `num` (used before running a child that should see it).
pub fn unblockSignal(num: u8) void {
    if (comptime !is_linux) return other.unblockSignal(num);
    const L = std.os.linux;
    var set = L.sigemptyset();
    L.sigaddset(&set, @fromBackingInt(@intCast(num)));
    _ = L.sigprocmask(L.SIG.UNBLOCK, &set, null);
}

/// Current action of signal `num`: .ignore, .default, or null when a handler
/// is installed (or on error). Also reports whether it is blocked.
pub const SignalState = struct { disp: ?Disposition, blocked: bool };
pub fn signalState(num: u8) SignalState {
    if (comptime !is_linux) return other.signalState(num);
    const L = std.os.linux;
    const sig: L.SIG = @fromBackingInt(@intCast(num));
    if (num == 9 or num == 19) return .{ .disp = .default, .blocked = false };
    var old: L.Sigaction = undefined;
    _ = L.sigaction(sig, null, &old);
    var cur: L.sigset_t = undefined;
    _ = L.sigprocmask(L.SIG.BLOCK, null, &cur);
    const blocked = L.sigismember(&cur, sig);
    const h = old.handler.handler;
    const d: ?Disposition = if (h == L.SIG.IGN) .ignore else if (h == L.SIG.DFL or h == null) .default else null;
    return .{ .disp = d, .blocked = blocked };
}

/// kill(2): send `sig` to `pid`. Returns the errno on failure. On Windows the
/// process handle is terminated for any signal but 0 (the only thing a signal
/// can mean there).
pub fn sendSignal(pid: Pid, sig: u8) ?E {
    if (comptime !is_linux) return other.sendSignal(pid, sig);
    const rc = std.os.linux.kill(pid, @fromBackingInt(@intCast(sig)));
    const e = std.os.linux.errno(rc);
    return if (e == .SUCCESS) null else e;
}

/// kill(0, sig): signal every process of our own process group.
pub fn signalOwnGroup(sig: u8) ?E {
    if (comptime !is_linux) return other.signalOwnGroup(sig);
    const rc = std.os.linux.kill(0, @fromBackingInt(@intCast(sig)));
    const e = std.os.linux.errno(rc);
    return if (e == .SUCCESS) null else e;
}

/// Send `sig` to this process itself.
pub fn raiseSelf(sig: u8) ?E {
    if (comptime !is_linux) return other.raiseSelf(sig);
    const rc = std.os.linux.kill(@intCast(std.os.linux.getpid()), @fromBackingInt(@intCast(sig)));
    const e = std.os.linux.errno(rc);
    return if (e == .SUCCESS) null else e;
}

// ------------------------------------------------- processes and descriptors
// Linux system calls used by nohup, nice, timeout, sync, chroot, mkfifo and
// mknod; none has a std.Io equivalent.

const LX = std.os.linux;

fn errOf(rc: usize) ?LX.E {
    const e = LX.errno(rc);
    return if (e == .SUCCESS) null else e;
}

/// dup2(2).
pub fn dup2(old: Handle, new: i32) ?LX.E {
    if (comptime !is_linux) return other.dup2(old, new);
    return errOf(LX.dup2(old, new));
}

/// dup(2).
pub fn dupFd(fd: Handle, err: *LX.E) ?Handle {
    if (comptime !is_linux) return other.dupFd(fd, err);
    const rc = LX.dup(fd);
    const e = LX.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return @intCast(rc);
}

/// True when descriptor `fd` is open (fcntl F_GETFD succeeds).
pub fn fdOpen(fd: i32) bool {
    if (comptime !is_linux) return other.fdOpen(fd);
    return LX.errno(LX.fcntl(fd, LX.F.GETFD, 0)) == .SUCCESS;
}

/// Open `path` for appending, creating it with `mode` if needed.
pub fn openAppendMode(path: []const u8, mode: u32) !Io.File {
    if (comptime !is_linux) return other.openAppendMode(path, mode);
    const fd = try std.posix.openat(std.posix.AT.FDCWD, path, .{
        .ACCMODE = .WRONLY,
        .CREAT = true,
        .APPEND = true,
        .CLOEXEC = true,
    }, mode);
    return .{ .handle = fd, .flags = .{ .nonblocking = false } };
}

/// Scheduling priority ("niceness") of this process, -20..19.
pub fn getNice() i32 {
    if (comptime !is_linux) return other.getNice();
    // The raw syscall returns 20 - nice.
    const rc = LX.syscall2(.getpriority, 0, 0);
    return 20 - @as(i32, @intCast(@as(isize, @bitCast(rc))));
}

/// setpriority(PRIO_PROCESS, 0, nice).
pub fn setNice(value: i32) ?LX.E {
    if (comptime !is_linux) return other.setNice(value);
    return errOf(LX.syscall3(.setpriority, 0, 0, @bitCast(@as(isize, value))));
}

fn terminalStopHandler(_: LX.SIG) callconv(.c) void {}

/// A process that is not in the terminal's foreground group is stopped, with
/// its whole group, when one of them reads the terminal (SIGTTIN) or changes
/// it (SIGTTOU). These two keep a supervisor running through that.
///
/// Call this before starting the program to be watched: caught signals do not
/// stop the caller, and revert to their default action in the new program.
/// Call `ignoreTerminalStops` once it has started.
pub fn catchTerminalStops() void {
    if (comptime !is_linux) return other.catchTerminalStops();
    const act: LX.Sigaction = .{ .handler = .{ .handler = terminalStopHandler }, .mask = LX.sigemptyset(), .flags = LX.SA.RESTART };
    _ = LX.sigaction(.TTIN, &act, null);
    _ = LX.sigaction(.TTOU, &act, null);
}

/// Ignore SIGTTIN and SIGTTOU. A handler would not do for good: a diagnostic
/// written under `stty tostop` would be signalled and retried for ever.
pub fn ignoreTerminalStops() void {
    if (comptime !is_linux) return other.ignoreTerminalStops();
    const act: LX.Sigaction = .{ .handler = .{ .handler = LX.SIG.IGN }, .mask = LX.sigemptyset(), .flags = 0 };
    _ = LX.sigaction(.TTIN, &act, null);
    _ = LX.sigaction(.TTOU, &act, null);
}

/// Make this process a process-group leader (setpgid(0, 0)).
pub fn becomeGroupLeader() void {
    if (comptime !is_linux) return other.becomeGroupLeader();
    _ = LX.syscall2(.setpgid, 0, 0);
}

/// chroot(2).
pub fn chroot(path: [:0]const u8) ?LX.E {
    if (comptime !is_linux) return other.chrootPath(path);
    return errOf(LX.chroot(path.ptr));
}

/// sync(2), fsync(2), fdatasync(2) and syncfs(2) on an open descriptor.
pub const SyncKind = enum { all, data, file, fs };
pub fn syncFile(fd: Handle, kind: SyncKind) ?LX.E {
    if (comptime !is_linux) return other.syncFile(fd, kind);
    return switch (kind) {
        .all => blk: {
            LX.sync();
            break :blk null;
        },
        .data => errOf(LX.fdatasync(fd)),
        .file => errOf(LX.fsync(fd)),
        .fs => errOf(LX.syncfs(fd)),
    };
}

/// mknodat(2) relative to the working directory; `mode` includes the file
/// type bits (S_IFIFO, S_IFCHR, ...) and `dev` is makedev(major, minor).
pub fn mknod(path: [:0]const u8, mode: u32, dev: u64) ?LX.E {
    return mknodAt(cwdFd(), path, mode, dev);
}

/// `mknod` of `path` resolved from the open directory `dir`.
pub noinline fn mknodAt(dir: Handle, path: []const u8, mode: u32, dev: u64) ?LX.E {
    if (comptime !is_linux) return other.mknodAt(dir, path, mode, dev);
    var b: [4097]u8 = undefined;
    const p = cstr(&b, path) orelse return .NAMETOOLONG;
    // The system call takes 32 bits; as glibc does, refuse what does not fit.
    const small = std.math.cast(u32, dev) orelse return .INVAL;
    return errOf(LX.mknodat(dir, p, mode, small));
}

/// Result of waiting for a child.
pub const WaitResult = union(enum) { exited: u8, signaled: u8, none };

/// waitpid(pid, WNOHANG or blocking).
pub fn waitPid(pid: Pid, block: bool) WaitResult {
    if (comptime !is_linux) return other.waitPid(pid, block);
    var status: i32 = 0;
    while (true) {
        const rc = LX.waitpid(pid, &status, if (block) 0 else LX.W.NOHANG);
        switch (LX.errno(rc)) {
            .SUCCESS => {},
            .INTR => continue,
            else => return .none,
        }
        if (rc == 0) return .none;
        const st: u32 = @bitCast(status);
        if (LX.W.IFEXITED(st)) return .{ .exited = LX.W.EXITSTATUS(st) };
        if (LX.W.IFSIGNALED(st)) return .{ .signaled = @intCast(@backingInt(LX.W.TERMSIG(st))) };
        return .none;
    }
}

/// What `peekEnded` found.
pub const Ended = union(enum) {
    /// This one of the given children has ended; wait for it to reap it.
    child: usize,
    /// None of them has ended yet.
    none,
    /// This system offers no way to tell without reaping.
    unknown,
};

/// Find one of the caller's children `pids` that has ended, without reaping it
/// (so `std.process.Child.wait` still works on it) and without touching any
/// other child of the process. With `block` it waits for a child to end where
/// the system can wait for any one of them (Linux); it may still answer
/// `.none` (Windows, or another child of the process has ended), and the
/// caller then asks again a little later.
pub fn peekEnded(pids: []const Pid, block: bool) Ended {
    if (comptime !is_linux) return other.peekEnded(pids);
    const flags: u32 = LX.W.EXITED | LX.W.NOWAIT;
    // Any child first: this is the call that can wait, and without waiting it
    // answers in one step however many children there are.
    var info = std.mem.zeroes(LX.siginfo_t);
    while (true) {
        const rc = LX.waitid(.ALL, 0, &info, flags | if (block) @as(u32, 0) else LX.W.NOHANG, null);
        switch (LX.errno(rc)) {
            .SUCCESS => break,
            .INTR => continue,
            else => return .unknown,
        }
    }
    const first = info.fields.common.first.piduid.pid;
    if (first == 0) return .none;
    if (std.mem.indexOfScalar(Pid, pids, first)) |i| return .{ .child = i };
    // A child that is not the caller's hides the others from that call.
    for (pids, 0..) |pid, i| {
        info = std.mem.zeroes(LX.siginfo_t);
        const rc = LX.waitid(.PID, pid, &info, flags | LX.W.NOHANG, null);
        if (LX.errno(rc) == .SUCCESS and info.fields.common.first.piduid.pid != 0) return .{ .child = i };
    }
    return .none;
}

/// Resources a finished child used (the fields of getrusage(2), in common
/// units). Fields a platform cannot report stay 0.
pub const Usage = struct {
    user_ns: u64 = 0,
    sys_ns: u64 = 0,
    max_rss_kb: u64 = 0,
    minor_faults: u64 = 0,
    major_faults: u64 = 0,
    vol_switches: u64 = 0,
    invol_switches: u64 = 0,
    swaps: u64 = 0,
    in_blocks: u64 = 0,
    out_blocks: u64 = 0,
    msgs_sent: u64 = 0,
    msgs_received: u64 = 0,
    signals: u64 = 0,
};

/// See `other.mknod_unsupported`.
pub const mknod_unsupported = if (is_linux) false else other.mknod_unsupported;
pub const mknod_unsupported_text = if (is_linux) "" else other.mknod_unsupported_text;

/// See `other.usage_unsupported`.
pub const usage_unsupported = if (is_linux) false else other.usage_unsupported;
pub const usage_unsupported_text = if (is_linux) "" else other.usage_unsupported_text;

pub const WaitUsage = struct { result: WaitResult, usage: Usage };

/// Block until child `pid` ends and return how it ended with its resource
/// usage (wait4(2); GetProcessTimes on Windows, where the process handle is
/// closed). Only for a child the caller started and has not waited for.
pub fn waitUsage(pid: Pid) WaitUsage {
    if (comptime !is_linux) return other.waitUsage(pid);
    var status: i32 = 0;
    var ru: LX.rusage = std.mem.zeroes(LX.rusage);
    while (true) {
        const rc = LX.wait4(pid, &status, 0, &ru);
        switch (LX.errno(rc)) {
            .SUCCESS => {},
            .INTR => continue,
            else => return .{ .result = .none, .usage = .{} },
        }
        const st: u32 = @bitCast(status);
        const result: WaitResult = if (LX.W.IFEXITED(st))
            .{ .exited = LX.W.EXITSTATUS(st) }
        else if (LX.W.IFSIGNALED(st))
            .{ .signaled = @intCast(@backingInt(LX.W.TERMSIG(st))) }
        else
            .none;
        const tv = struct {
            fn ns(t: LX.timeval) u64 {
                return @as(u64, @intCast(@max(t.sec, 0))) * 1_000_000_000 + @as(u64, @intCast(@max(t.usec, 0))) * 1000;
            }
            fn u(v: isize) u64 {
                return @intCast(@max(v, 0));
            }
        };
        return .{ .result = result, .usage = .{
            .user_ns = tv.ns(ru.utime),
            .sys_ns = tv.ns(ru.stime),
            .max_rss_kb = tv.u(ru.maxrss),
            .minor_faults = tv.u(ru.minflt),
            .major_faults = tv.u(ru.majflt),
            .vol_switches = tv.u(ru.nvcsw),
            .invol_switches = tv.u(ru.nivcsw),
            .swaps = tv.u(ru.nswap),
            .in_blocks = tv.u(ru.inblock),
            .out_blocks = tv.u(ru.oublock),
            .msgs_sent = tv.u(ru.msgsnd),
            .msgs_received = tv.u(ru.msgrcv),
            .signals = tv.u(ru.nsignals),
        } };
    }
}

/// Hardware counters (Linux perf_event_open), the way poop and crap use them:
/// opened before a child is started, they stay off until that child execs
/// (`enable_on_exec`, inherited), so only the command is counted. One set per
/// run: `open`, start the child, `read`, `close`. Any counter the kernel or
/// CPU refuses (perf_event_paranoid, virtual machines, other systems) is null.
pub const Perf = struct {
    pub const Kind = enum { cycles, instructions, cache_references, cache_misses, branch_misses };
    pub const count = 5;
    pub const Sample = [count]?u64;

    fds: [count]i32 = @splat(-1),

    pub fn open() Perf {
        var p: Perf = .{};
        if (comptime !is_linux) return p;
        const hw = LX.PERF.COUNT.HW;
        const cfg = [count]hw{ .CPU_CYCLES, .INSTRUCTIONS, .CACHE_REFERENCES, .CACHE_MISSES, .BRANCH_MISSES };
        for (cfg, 0..) |c, i| {
            if (i > 0 and p.fds[0] < 0) break; // no group leader
            var attr: LX.perf_event_attr = .{
                .type = .HARDWARE,
                .config = @backingInt(c),
                .flags = .{ .disabled = true, .inherit = true, .exclude_kernel = true, .exclude_hv = true, .enable_on_exec = true },
            };
            const leader: i32 = if (i == 0) -1 else p.fds[0];
            const rc = LX.perf_event_open(&attr, 0, -1, leader, 8); // PERF_FLAG_FD_CLOEXEC
            if (LX.errno(rc) == .SUCCESS) p.fds[i] = @intCast(rc);
        }
        if (p.fds[0] >= 0) {
            _ = LX.ioctl(p.fds[0], 0x2401, 1); // PERF_EVENT_IOC_DISABLE, PERF_IOC_FLAG_GROUP
            _ = LX.ioctl(p.fds[0], 0x2403, 1); // PERF_EVENT_IOC_RESET
        }
        return p;
    }

    pub fn available(p: Perf) bool {
        return p.fds[0] >= 0;
    }

    /// True when counters can be opened at all (a probe that opens and closes).
    pub fn probe() bool {
        var p = open();
        defer p.close();
        return p.available();
    }

    /// Counts so far; call after the child ended.
    pub fn read(p: Perf) Sample {
        var out: Sample = @splat(null);
        if (comptime !is_linux) return out;
        for (p.fds, 0..) |fd, i| if (fd >= 0) {
            var v: u64 = 0;
            const n = LX.read(fd, @ptrCast(&v), 8);
            if (LX.errno(n) == .SUCCESS and n == 8) out[i] = v;
        };
        return out;
    }

    pub fn close(p: *Perf) void {
        if (comptime !is_linux) return;
        for (&p.fds) |*fd| if (fd.* >= 0) {
            _ = LX.close(fd.*);
            fd.* = -1;
        };
    }
};

/// An event source for `timeout`: waits until the child exits, a watched
/// signal arrives, or the timeout passes. Signals are received through a
/// signalfd so no handler (and no async-signal-safety concern) is needed.
pub const Watcher = struct {
    pidfd: i32,
    sigfd: i32,
    /// State of the non-Linux implementations (sys/other.zig).
    extra: if (is_linux) void else other.WatchState = if (is_linux) {} else undefined,

    pub const Event = union(enum) { child_exited, signal: u8, timeout, failed };

    /// Block `signals` and open descriptors for `pid` and for those signals.
    pub fn init(pid: Pid, signals: []const u8) ?Watcher {
        if (comptime !is_linux) {
            const st = other.watchInit(pid, signals) orelse return null;
            return .{ .pidfd = -1, .sigfd = -1, .extra = st };
        }
        var set = LX.sigemptyset();
        for (signals) |s| LX.sigaddset(&set, @fromBackingInt(@intCast(s)));
        _ = LX.sigprocmask(LX.SIG.BLOCK, &set, null);
        const sfd = LX.signalfd(-1, &set, LX.SFD.CLOEXEC);
        if (LX.errno(sfd) != .SUCCESS) return null;
        const pfd = LX.syscall2(.pidfd_open, @intCast(pid), 0);
        if (LX.errno(pfd) != .SUCCESS) return null;
        return .{ .pidfd = @intCast(pfd), .sigfd = @intCast(sfd), .extra = {} };
    }

    /// Wait up to `timeout_ns` (null = forever).
    pub fn wait(w: Watcher, timeout_ns: ?u64) Event {
        if (comptime !is_linux) return other.watchWait(w.extra, timeout_ns);
        var fds = [_]LX.pollfd{
            .{ .fd = w.pidfd, .events = LX.POLL.IN, .revents = 0 },
            .{ .fd = w.sigfd, .events = LX.POLL.IN, .revents = 0 },
        };
        while (true) {
            var ts: LX.timespec = undefined;
            var tsp: ?*LX.timespec = null;
            if (timeout_ns) |t| {
                ts = .{ .sec = @intCast(t / std.time.ns_per_s), .nsec = @intCast(t % std.time.ns_per_s) };
                tsp = &ts;
            }
            const rc = LX.ppoll(&fds, fds.len, tsp, null);
            switch (LX.errno(rc)) {
                .SUCCESS => {},
                .INTR => continue,
                else => return .failed,
            }
            if (rc == 0) return .timeout;
            if (fds[1].revents & LX.POLL.IN != 0) {
                var info: LX.signalfd_siginfo = undefined;
                const n = LX.read(w.sigfd, @ptrCast(&info), @sizeOf(LX.signalfd_siginfo));
                if (LX.errno(n) == .SUCCESS and n == @sizeOf(LX.signalfd_siginfo)) return .{ .signal = @intCast(info.signo) };
            }
            if (fds[0].revents & LX.POLL.IN != 0) return .child_exited;
        }
    }

    pub fn deinit(w: Watcher) void {
        if (comptime !is_linux) return other.watchDeinit(w.extra);
        _ = LX.close(w.pidfd);
        _ = LX.close(w.sigfd);
    }
};

// ------------------------------------------------------------- the clock

/// clock_settime(CLOCK_REALTIME); needs CAP_SYS_TIME.
pub fn setRealtime(sec: i64, nsec: u32) ?LX.E {
    if (comptime !is_linux) return other.setRealtime(sec, nsec);
    const ts: LX.timespec = .{ .sec = sec, .nsec = nsec };
    return errOf(LX.clock_settime(.REALTIME, &ts));
}

// ------------------------------------------------------------ file times

pub const TimeSpec = struct {
    sec: i64 = 0,
    nsec: i64 = 0,
    /// UTIME_NOW / UTIME_OMIT are encoded in nsec as in utimensat(2).
    pub const now_ns: i64 = (1 << 30) - 1;
    pub const omit_ns: i64 = (1 << 30) - 2;
};

/// utimensat(2) on `path` (cwd-relative), or futimens on `fd` when path is
/// null. `times` null means "now" for both. Returns the errno on failure.
pub fn setTimes(path: ?[]const u8, fd: Handle, times: ?[2]TimeSpec, nofollow: bool) ?LX.E {
    if (path) |p| return setTimesAt(cwdFd(), p, times, nofollow);
    if (comptime !is_linux) return other.setTimes(null, fd, times, nofollow);
    var ts: [2]LX.timespec = undefined;
    var tp: ?*[2]LX.timespec = null;
    if (times) |t| {
        for (0..2) |i| ts[i] = .{ .sec = t[i].sec, .nsec = t[i].nsec };
        tp = &ts;
    }
    return errOf(LX.utimensat(fd, null, tp, 0));
}

/// `setTimes` of `path` resolved from the open directory `dir`.
pub noinline fn setTimesAt(dir: Handle, path: []const u8, times: ?[2]TimeSpec, nofollow: bool) ?LX.E {
    if (comptime !is_linux) return other.setTimesAt(dir, path, times, nofollow);
    var ts: [2]LX.timespec = undefined;
    var tp: ?*[2]LX.timespec = null;
    if (times) |t| {
        for (0..2) |i| ts[i] = .{ .sec = t[i].sec, .nsec = t[i].nsec };
        tp = &ts;
    }
    var buf: [4097]u8 = undefined;
    const p = cstr(&buf, path) orelse return .NAMETOOLONG;
    return errOf(LX.utimensat(dir, p, tp, if (nofollow) LX.AT.SYMLINK_NOFOLLOW else 0));
}

/// fchownat(2) on `path` (cwd-relative); uid or gid == maxInt(u32) leaves
/// that id unchanged. `nofollow` changes a symbolic link itself.
pub fn chownAt(path: []const u8, uid: u32, gid: u32, nofollow: bool) ?LX.E {
    return chownAtDir(cwdFd(), path, uid, gid, nofollow);
}

/// `chownAt` of `path` resolved from the open directory `dir`.
pub noinline fn chownAtDir(dir: Handle, path: []const u8, uid: u32, gid: u32, nofollow: bool) ?LX.E {
    if (comptime !is_linux) return other.chownAtDir(dir, path, uid, gid, nofollow);
    var buf: [4097]u8 = undefined;
    const p = cstr(&buf, path) orelse return .NAMETOOLONG;
    const flags: u32 = if (nofollow) LX.AT.SYMLINK_NOFOLLOW else 0;
    return errOf(LX.fchownat(dir, p, uid, gid, flags));
}

// ------------------------------------------------ file systems and xattrs

pub const StatFs = struct {
    type: u64,
    bsize: u64,
    blocks: u64,
    bfree: u64,
    bavail: u64,
    files: u64,
    ffree: u64,
    fsid: u64,
    namelen: u64,
    frsize: u64,
};

/// statfs(2) of `path`; `err` receives the errno on failure.
pub fn statfs(path: []const u8, err: *LX.E) ?StatFs {
    if (comptime !is_linux) return other.statfs(path, err);
    var buf: [4097]u8 = undefined;
    if (path.len >= 4096) {
        err.* = .NAMETOOLONG;
        return null;
    }
    @memcpy(buf[0..path.len], path);
    buf[path.len] = 0;
    var raw: [15]u64 = undefined;
    const rc = LX.syscall2(.statfs, @intFromPtr(&buf), @intFromPtr(&raw));
    if (LX.errno(rc) != .SUCCESS) {
        err.* = LX.errno(rc);
        return null;
    }
    // struct statfs on x86_64: f_type f_bsize f_blocks f_bfree f_bavail f_files
    // f_ffree f_fsid[2] f_namelen f_frsize f_flags f_spare[4]
    const fsid_lo: u64 = raw[7] & 0xffffffff;
    const fsid_hi: u64 = raw[7] >> 32;
    return .{
        .type = raw[0],
        .bsize = raw[1],
        .blocks = raw[2],
        .bfree = raw[3],
        .bavail = raw[4],
        .files = raw[5],
        .ffree = raw[6],
        .fsid = (fsid_lo << 32) | fsid_hi,
        .namelen = raw[8],
        .frsize = raw[9],
    };
}

/// fgetxattr(2) into `buf`; returns the value length.
pub fn getXattrFd(fd: Handle, name: [:0]const u8, buf: []u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.getXattrFd(fd, name, buf, err);
    const rc = LX.syscall4(.fgetxattr, @bitCast(@as(isize, fd)), @intFromPtr(name.ptr), @intFromPtr(buf.ptr), buf.len);
    if (LX.errno(rc) != .SUCCESS) {
        err.* = LX.errno(rc);
        return null;
    }
    return rc;
}

/// flistxattr(2) into `buf`: the names, each ending in NUL; returns the length.
pub fn listXattrFd(fd: Handle, buf: []u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.listXattrFd(fd, buf, err);
    const rc = LX.syscall3(.flistxattr, @bitCast(@as(isize, fd)), @intFromPtr(buf.ptr), buf.len);
    if (LX.errno(rc) != .SUCCESS) {
        err.* = LX.errno(rc);
        return null;
    }
    return rc;
}

/// listxattr(2), following a symbolic link: the names, each ending in NUL.
pub fn listXattr(path: []const u8, buf: []u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.listXattr(path, buf, err);
    var pbuf: [4097]u8 = undefined;
    if (path.len >= 4096) {
        err.* = .NAMETOOLONG;
        return null;
    }
    @memcpy(pbuf[0..path.len], path);
    pbuf[path.len] = 0;
    const rc = LX.syscall3(.listxattr, @intFromPtr(&pbuf), @intFromPtr(buf.ptr), buf.len);
    if (LX.errno(rc) != .SUCCESS) {
        err.* = LX.errno(rc);
        return null;
    }
    return rc;
}

/// fsetxattr(2).
pub fn setXattrFd(fd: Handle, name: [:0]const u8, value: []const u8) ?LX.E {
    if (comptime !is_linux) return other.setXattrFd(fd, name, value);
    return errOf(LX.syscall5(.fsetxattr, @bitCast(@as(isize, fd)), @intFromPtr(name.ptr), @intFromPtr(value.ptr), value.len, 0));
}

/// setxattr(2), following a symbolic link.
pub fn setXattr(path: []const u8, name: [:0]const u8, value: []const u8) ?LX.E {
    if (comptime !is_linux) return other.setXattr(path, name, value);
    var pbuf: [4097]u8 = undefined;
    const p = cstr(&pbuf, path) orelse return .NAMETOOLONG;
    return errOf(LX.syscall5(.setxattr, @intFromPtr(p), @intFromPtr(name.ptr), @intFromPtr(value.ptr), value.len, 0));
}

/// getxattr(2)/lgetxattr(2) into `buf`; returns the value length.
pub fn getXattr(path: []const u8, name: [:0]const u8, follow: bool, buf: []u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.getXattr(path, name, follow, buf, err);
    var pbuf: [4097]u8 = undefined;
    if (path.len >= 4096) {
        err.* = .NAMETOOLONG;
        return null;
    }
    @memcpy(pbuf[0..path.len], path);
    pbuf[path.len] = 0;
    const rc = LX.syscall4(if (follow) .getxattr else .lgetxattr, @intFromPtr(&pbuf), @intFromPtr(name.ptr), @intFromPtr(buf.ptr), buf.len);
    if (LX.errno(rc) != .SUCCESS) {
        err.* = LX.errno(rc);
        return null;
    }
    return rc;
}

// ------------------------------------------------ errno-faithful file calls
// cp, mv and install must report the exact strerror text of the failing call
// (and use O_EXCL, O_NOFOLLOW, renameat2 and similar flags), which the error
// sets of std.Io.Dir do not preserve. These wrappers return the errno.

/// NUL-terminated copy of `path` in `buf`.
fn cstr(buf: *[4097]u8, path: []const u8) ?[*:0]const u8 {
    if (path.len >= 4096) return null;
    @memcpy(buf[0..path.len], path);
    buf[path.len] = 0;
    return @ptrCast(buf);
}

/// open(2) flags as raw bits for `openFd`. Linux numbers some of them
/// differently on each architecture (DIRECTORY, NOFOLLOW and DIRECT swap
/// places on arm), so every value comes from std's per-target layout.
pub const O = struct {
    pub const RDONLY: u32 = 0;
    pub const WRONLY: u32 = 1;
    pub const RDWR: u32 = 2;
    pub const CREAT = openBits(.{ .CREAT = true });
    pub const EXCL = openBits(.{ .EXCL = true });
    pub const NOCTTY = openBits(.{ .NOCTTY = true });
    pub const TRUNC = openBits(.{ .TRUNC = true });
    pub const APPEND = openBits(.{ .APPEND = true });
    pub const NONBLOCK = openBits(.{ .NONBLOCK = true });
    pub const DSYNC = openBits(.{ .DSYNC = true });
    pub const DIRECT = openBits(.{ .DIRECT = true });
    pub const DIRECTORY = openBits(.{ .DIRECTORY = true });
    pub const NOFOLLOW = openBits(.{ .NOFOLLOW = true });
    pub const NOATIME = openBits(.{ .NOATIME = true });
    pub const CLOEXEC = openBits(.{ .CLOEXEC = true });
    /// A descriptor that only names a file (to run in a directory, say).
    pub const PATH = openBits(.{ .PATH = true });
    /// O_SYNC includes O_DSYNC.
    pub const SYNC = openBits(.{ .SYNC = true, .DSYNC = true });
};

fn openBits(flags: LX.O) u32 {
    // `LX.O` defaults its access mode to std.posix.ACCMODE's RDONLY, which is not 0 on every
    // OS (on Redox the access mode is encoded 1 = read-only), and these are the abstract
    // Linux numbers, in which the access mode of a constant is 0.
    var o = flags;
    o.ACCMODE = @fromBackingInt(@intCast(0));
    return @bitCast(o);
}

// The numbers in the kernel's asm/fcntl.h headers, checked when each target
// is compiled (cross builds cannot run tests).
comptime {
    if (is_linux) switch (builtin.cpu.arch) {
        .x86_64 => std.debug.assert(O.DIRECT == 0o40000 and O.DIRECTORY == 0o200000 and O.NOFOLLOW == 0o400000),
        .aarch64, .arm => std.debug.assert(O.DIRECTORY == 0o40000 and O.NOFOLLOW == 0o100000 and O.DIRECT == 0o200000),
        else => {},
    };
}

test "open flags do what they are named for" {
    if (!is_linux) return;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "file", .data = "x" });
    try tmp.dir.symLink(io, "file", "link", .{});
    var buf: [128]u8 = undefined;
    var err: LX.E = .SUCCESS;
    const file = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/file", .{tmp.sub_path});
    try std.testing.expect(openFd(file, O.RDONLY | O.DIRECTORY, 0, &err) == null);
    try std.testing.expectEqual(LX.E.NOTDIR, err);
    const link = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/link", .{tmp.sub_path});
    try std.testing.expect(openFd(link, O.RDONLY | O.NOFOLLOW, 0, &err) == null);
    try std.testing.expectEqual(LX.E.LOOP, err);
}

/// openat(AT_FDCWD, path, flags | O_CLOEXEC, mode).
pub fn openFd(path: []const u8, flags: u32, mode: u32, err: *LX.E) ?Handle {
    return openFdAt(cwdFd(), path, flags, mode, err);
}

/// `openFd` of `path` resolved from the open directory `dir`.
pub noinline fn openFdAt(dir: Handle, path: []const u8, flags: u32, mode: u32, err: *LX.E) ?Handle {
    if (comptime !is_linux) return other.openFdAt(dir, path, flags, mode, err);
    var b: [4097]u8 = undefined;
    const p = cstr(&b, path) orelse {
        err.* = .NAMETOOLONG;
        return null;
    };
    const rc = LX.syscall4(.openat, @bitCast(@as(isize, dir)), @intFromPtr(p), flags | O.CLOEXEC, mode);
    const e = LX.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return @intCast(rc);
}

/// One directory entry as the kernel returns it.
pub const RawEntry = struct { name: []u8, dtype: u8, ino: u64 = 0 };

/// Free a list returned by `readDirRaw` or `readDirNames`.
pub fn freeDirEntries(gpa: std.mem.Allocator, entries: []RawEntry) void {
    for (entries) |entry| gpa.free(entry.name);
    gpa.free(entries);
}

/// `readDirRaw` without "." and "..". The list is complete or the call fails:
/// a walk that copies or removes must never mistake a read error for the end
/// of the directory.
pub fn readDirNames(gpa: std.mem.Allocator, path: []const u8, err: *LX.E) ?[]RawEntry {
    const all = readDirRaw(gpa, path, err) orelse return null;
    return dropDots(gpa, all, err);
}

/// `readDirNames` of a directory that is already open and not yet read.
pub fn readDirNamesFd(gpa: std.mem.Allocator, fd: Handle, err: *LX.E) ?[]RawEntry {
    const all = readDirFd(gpa, fd, err) orelse return null;
    return dropDots(gpa, all, err);
}

fn dropDots(gpa: std.mem.Allocator, all: []RawEntry, err: *LX.E) ?[]RawEntry {
    var kept: usize = 0;
    for (all) |entry| {
        if (std.mem.eql(u8, entry.name, ".") or std.mem.eql(u8, entry.name, "..")) {
            gpa.free(entry.name);
            continue;
        }
        all[kept] = entry;
        kept += 1;
    }
    var list: std.ArrayList(RawEntry) = .fromOwnedSlice(all);
    list.shrinkRetainingCapacity(kept);
    return list.toOwnedSlice(gpa) catch {
        for (list.items) |entry| gpa.free(entry.name);
        list.deinit(gpa);
        err.* = .NOMEM;
        return null;
    };
}

/// All entries of the directory `path` in readdir order, including "." and
/// ".." (std.Io hides them). Names are allocated with `gpa`.
pub fn readDirRaw(gpa: std.mem.Allocator, path: []const u8, err: *LX.E) ?[]RawEntry {
    const fd = openFd(path, O.RDONLY | O.DIRECTORY, 0, err) orelse return null;
    defer _ = closeFd(fd);
    return readDirFd(gpa, fd, err);
}

/// `readDirRaw` of a directory that is already open and not yet read.
pub fn readDirFd(gpa: std.mem.Allocator, fd: Handle, err: *LX.E) ?[]RawEntry {
    if (comptime !is_linux) return other.readDirFd(gpa, fd, err);
    var list: std.ArrayList(RawEntry) = .empty;
    // Whatever has not been handed to the caller (every failure path).
    defer {
        for (list.items) |x| gpa.free(x.name);
        list.deinit(gpa);
    }
    const e = appendDirEntries(gpa, &list, fd);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return list.toOwnedSlice(gpa) catch {
        err.* = .NOMEM;
        return null;
    };
}

/// What could be read of a directory: `failure` is set when the listing ended
/// early, and `entries` (free with `freeDirEntries`) holds what came before.
pub const DirListing = struct { entries: []RawEntry, failure: ?LX.E = null };

/// `readDirNamesFd` for a walk that only reports (find), which visits the
/// names it did get before reporting the error, as GNU find does. Null when
/// there is nothing to give. Other systems give a complete listing or none.
pub fn readDirNamesPartialFd(gpa: std.mem.Allocator, fd: Handle, err: *LX.E) ?DirListing {
    if (comptime !is_linux) return .{ .entries = readDirNamesFd(gpa, fd, err) orelse return null };
    var list: std.ArrayList(RawEntry) = .empty;
    defer {
        for (list.items) |x| gpa.free(x.name);
        list.deinit(gpa);
    }
    const e = appendDirEntries(gpa, &list, fd);
    if (e != .SUCCESS and list.items.len == 0) {
        err.* = e;
        return null;
    }
    const all = list.toOwnedSlice(gpa) catch {
        err.* = .NOMEM;
        return null;
    };
    const names = dropDots(gpa, all, err) orelse return null;
    return .{ .entries = names, .failure = if (e == .SUCCESS) null else e };
}

/// Append the entries of the open directory `fd` to `list`. On failure the
/// entries read until then stay in the list.
fn appendDirEntries(gpa: std.mem.Allocator, list: *std.ArrayList(RawEntry), fd: Handle) LX.E {
    var buf: [32768]u8 align(8) = undefined;
    while (true) {
        const rc = LX.syscall3(.getdents64, @bitCast(@as(isize, fd)), @intFromPtr(&buf), buf.len);
        const e = LX.errno(rc);
        if (e == .INTR) continue;
        if (e != .SUCCESS) return e;
        if (rc == 0) break;
        var off: usize = 0;
        while (off < rc) {
            const reclen = std.mem.readInt(u16, buf[off + 16 ..][0..2], .little);
            const dtype = buf[off + 18];
            const nm = std.mem.sliceTo(buf[off + 19 .. off + reclen], 0);
            const dup = gpa.dupe(u8, nm) catch return .NOMEM;
            const ino = std.mem.readInt(u64, buf[off..][0..8], .little);
            list.append(gpa, .{ .name = dup, .dtype = dtype, .ino = ino }) catch {
                gpa.free(dup);
                return .NOMEM;
            };
            off += reclen;
        }
    }
    return .SUCCESS;
}

pub fn closeFd(fd: Handle) ?LX.E {
    if (comptime !is_linux) return other.closeFd(fd);
    return errOf(LX.close(fd));
}

/// read(2); returns the byte count (0 at end of file).
pub fn readFd(fd: Handle, buf: []u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.readFd(fd, buf, err);
    while (true) {
        const rc = LX.read(fd, buf.ptr, buf.len);
        const e = LX.errno(rc);
        if (e == .INTR) continue;
        if (e != .SUCCESS) {
            err.* = e;
            return null;
        }
        return rc;
    }
}

/// `readFd` that also returns when a caught signal interrupts it (.INTR), so
/// the caller can act on the signal before reading again.
pub fn readFdInterruptible(fd: Handle, buf: []u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.readFd(fd, buf, err);
    const rc = LX.read(fd, buf.ptr, buf.len);
    const e = LX.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return rc;
}

/// `writeFd` that also returns .INTR, like `readFdInterruptible`.
pub fn writeFdInterruptible(fd: Handle, bytes: []const u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.writeFd(fd, bytes, err);
    const rc = LX.write(fd, bytes.ptr, bytes.len);
    const e = LX.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return rc;
}

/// One write(2); returns the byte count written.
pub fn writeFd(fd: Handle, bytes: []const u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.writeFd(fd, bytes, err);
    while (true) {
        const rc = LX.write(fd, bytes.ptr, bytes.len);
        const e = LX.errno(rc);
        if (e == .INTR) continue;
        if (e != .SUCCESS) {
            err.* = e;
            return null;
        }
        return rc;
    }
}

/// fcntl(F_GETFL): the file status flags (O_APPEND, O_DIRECT, ...). Systems
/// without them report 0.
pub fn getStatusFlags(fd: Handle, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.getStatusFlags(fd, err);
    const rc = LX.fcntl(fd, LX.F.GETFL, 0);
    const e = LX.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return rc;
}

/// fcntl(F_SETFL).
pub fn setStatusFlags(fd: Handle, flags: usize) ?LX.E {
    if (comptime !is_linux) return other.setStatusFlags(fd, flags);
    return errOf(LX.fcntl(fd, LX.F.SETFL, flags));
}

/// Write all of `bytes`.
pub fn writeAllFd(fd: Handle, bytes: []const u8) ?LX.E {
    if (comptime !is_linux) return other.writeAllFd(fd, bytes);
    var off: usize = 0;
    while (off < bytes.len) {
        const rc = LX.write(fd, bytes.ptr + off, bytes.len - off);
        const e = LX.errno(rc);
        if (e == .INTR) continue;
        if (e != .SUCCESS) return e;
        off += rc;
    }
    return null;
}

pub fn mkdirPath(path: []const u8, mode: u32) ?LX.E {
    return mkdirAt(cwdFd(), path, mode);
}

/// `mkdirPath` of `path` resolved from the open directory `dir`.
pub noinline fn mkdirAt(dir: Handle, path: []const u8, mode: u32) ?LX.E {
    if (comptime !is_linux) return other.mkdirAt(dir, path, mode);
    var b: [4097]u8 = undefined;
    const p = cstr(&b, path) orelse return .NAMETOOLONG;
    return errOf(LX.mkdirat(dir, p, mode));
}

/// unlinkat(AT_FDCWD, path, removedir ? AT_REMOVEDIR : 0).
pub fn unlinkPath(path: []const u8, removedir: bool) ?LX.E {
    return unlinkAt(cwdFd(), path, removedir);
}

/// `unlinkPath` of `path` resolved from the open directory `dir`.
pub noinline fn unlinkAt(dir: Handle, path: []const u8, removedir: bool) ?LX.E {
    if (comptime !is_linux) return other.unlinkAt(dir, path, removedir);
    var b: [4097]u8 = undefined;
    const p = cstr(&b, path) orelse return .NAMETOOLONG;
    return errOf(LX.unlinkat(dir, p, if (removedir) LX.AT.REMOVEDIR else 0));
}

/// Make `dst` share the data of `src` (ioctl FICLONE, as cp --reflink does).
/// Anything already in `dst` past the length of `src` stays.
pub fn cloneFile(dst: Handle, src: Handle) ?LX.E {
    if (comptime !is_linux) return .OPNOTSUPP;
    const ficlone = LX.IOCTL.IOW(0x94, 9, c_int);
    return errOf(LX.ioctl(dst, ficlone, @as(usize, @intCast(src))));
}

/// Whether `src` could be cloned into the directory `path` of `dir`, tried on
/// a file with no name there; null when it could, or when that cannot be told.
pub fn cloneProbe(dir: Handle, path: []const u8, src: Handle) ?LX.E {
    if (comptime !is_linux) return .OPNOTSUPP;
    var e: LX.E = .SUCCESS;
    const unnamed = openBits(.{ .TMPFILE = true, .DIRECTORY = true });
    const fd = openFdAt(dir, path, O.WRONLY | unnamed, 0o600, &e) orelse return null;
    defer _ = closeFd(fd);
    return cloneFile(fd, src);
}

pub const RENAME_NOREPLACE: u32 = 1;
pub const RENAME_EXCHANGE: u32 = 2;

pub fn renamePath(old: []const u8, new: []const u8, flags: u32) ?LX.E {
    return renameAt(cwdFd(), old, cwdFd(), new, flags);
}

/// `renamePath` with each name resolved from its own open directory.
pub noinline fn renameAt(old_dir: Handle, old: []const u8, new_dir: Handle, new: []const u8, flags: u32) ?LX.E {
    if (comptime !is_linux) return other.renameAt(old_dir, old, new_dir, new, flags);
    var b1: [4097]u8 = undefined;
    var b2: [4097]u8 = undefined;
    const p1 = cstr(&b1, old) orelse return .NAMETOOLONG;
    const p2 = cstr(&b2, new) orelse return .NAMETOOLONG;
    if (flags == 0) return errOf(LX.renameat(old_dir, p1, new_dir, p2));
    const failed = errOf(LX.syscall5(.renameat2, @bitCast(@as(isize, old_dir)), @intFromPtr(p1), @bitCast(@as(isize, new_dir)), @intFromPtr(p2), flags)) orelse return null;
    // NFS, CIFS and many FUSE file systems reject the flag (and old kernels
    // the call). As gnulib's renameatu does: check that nothing has the new
    // name, then rename without the flag. That is not atomic.
    if (flags != RENAME_NOREPLACE or (failed != .INVAL and failed != .NOSYS and failed != .OPNOTSUPP)) return failed;
    var e: LX.E = .SUCCESS;
    if (fileStatAt(new_dir, new, false, &e) != null or e == .OVERFLOW) return .EXIST;
    if (e != .NOENT) return e;
    return errOf(LX.renameat(old_dir, p1, new_dir, p2));
}

/// linkat(2); `follow` makes a hard link to the target of a symlink.
pub fn linkPath(old: []const u8, new: []const u8, follow: bool) ?LX.E {
    return linkAt(cwdFd(), old, cwdFd(), new, follow);
}

/// `linkPath` with each name resolved from its own open directory.
pub noinline fn linkAt(old_dir: Handle, old: []const u8, new_dir: Handle, new: []const u8, follow: bool) ?LX.E {
    if (comptime !is_linux) return other.linkAt(old_dir, old, new_dir, new, follow);
    var b1: [4097]u8 = undefined;
    var b2: [4097]u8 = undefined;
    const p1 = cstr(&b1, old) orelse return .NAMETOOLONG;
    const p2 = cstr(&b2, new) orelse return .NAMETOOLONG;
    return errOf(LX.linkat(old_dir, p1, new_dir, p2, if (follow) LX.AT.SYMLINK_FOLLOW else 0));
}

pub fn symlinkPath(target: []const u8, path: []const u8) ?LX.E {
    return symlinkAt(target, cwdFd(), path);
}

/// `symlinkPath` with `path` resolved from the open directory `dir`.
pub noinline fn symlinkAt(target: []const u8, dir: Handle, path: []const u8) ?LX.E {
    if (comptime !is_linux) return other.symlinkAt(target, dir, path);
    var b1: [4097]u8 = undefined;
    var b2: [4097]u8 = undefined;
    const p1 = cstr(&b1, target) orelse return .NAMETOOLONG;
    const p2 = cstr(&b2, path) orelse return .NAMETOOLONG;
    return errOf(LX.symlinkat(p1, dir, p2));
}

pub fn readlinkPath(path: []const u8, buf: []u8, err: *LX.E) ?usize {
    return readlinkAt(cwdFd(), path, buf, err);
}

/// `readlinkPath` of `path` resolved from the open directory `dir`.
pub noinline fn readlinkAt(dir: Handle, path: []const u8, buf: []u8, err: *LX.E) ?usize {
    if (comptime !is_linux) return other.readlinkAt(dir, path, buf, err);
    var b: [4097]u8 = undefined;
    const p = cstr(&b, path) orelse {
        err.* = .NAMETOOLONG;
        return null;
    };
    const rc = LX.readlinkat(dir, p, buf.ptr, buf.len);
    const e = LX.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return rc;
}

/// fchmodat(2); `nofollow` is honoured by retrying through /proc where the
/// kernel lacks AT_SYMLINK_NOFOLLOW support (symlinks are then left alone).
pub fn chmodPath(path: []const u8, mode: u32, nofollow: bool) ?LX.E {
    if (comptime !is_linux) return other.chmodPath(path, mode, nofollow);
    var b: [4097]u8 = undefined;
    const p = cstr(&b, path) orelse return .NAMETOOLONG;
    if (nofollow) {
        // Symbolic links have no permission bits on Linux.
        var e: LX.E = .SUCCESS;
        if (fileStat(path, false, &e)) |st| {
            if (st.isLink()) return .OPNOTSUPP;
        } else return e;
    }
    return errOf(LX.syscall4(.fchmodat, @bitCast(@as(isize, LX.AT.FDCWD)), @intFromPtr(p), mode, 0));
}

/// `chmodAt` for the systems without O_PATH (see sys/other.zig).
pub fn chmodAtOther(dir: Handle, name: []const u8, mode: u32, follow: bool) ?LX.E {
    if (comptime is_linux) return .NOSYS;
    return other.chmodAt(dir, name, mode, follow);
}

/// Change the mode of the file an `O.PATH` descriptor names: fchmodat2(2)
/// with AT_EMPTY_PATH, or on kernels before 6.6 a chmod of the descriptor's
/// /proc/self/fd link, which leads to that file and nowhere else.
pub fn chmodHeld(fd: Handle, mode: u32) ?LX.E {
    if (comptime !is_linux) return other.fchmodFd(fd, mode);
    const AT_EMPTY_PATH = 0x1000;
    const empty: [*:0]const u8 = "";
    const e = LX.errno(LX.syscall4(.fchmodat2, @bitCast(@as(isize, fd)), @intFromPtr(empty), mode, AT_EMPTY_PATH));
    // A sandbox that does not know the call may answer EPERM.
    if (e != .NOSYS and e != .PERM) return if (e == .SUCCESS) null else e;
    var buf: [32]u8 = undefined;
    const link = std.fmt.bufPrint(&buf, "/proc/self/fd/{d}", .{fd}) catch unreachable;
    return chmodPath(link, mode, false);
}

pub fn fchmodFd(fd: Handle, mode: u32) ?LX.E {
    if (comptime !is_linux) return other.fchmodFd(fd, mode);
    return errOf(LX.fchmod(fd, mode));
}

pub fn fchownFd(fd: Handle, uid: u32, gid: u32) ?LX.E {
    if (comptime !is_linux) return other.fchownFd(fd, uid, gid);
    return errOf(LX.fchown(fd, uid, gid));
}

pub fn ftruncateFd(fd: Handle, len: u64) ?LX.E {
    if (comptime !is_linux) return other.ftruncateFd(fd, len);
    return errOf(LX.ftruncate(fd, @intCast(len)));
}

pub fn accessPath(path: []const u8, mode: u32) ?LX.E {
    return accessAt(cwdFd(), path, mode);
}

/// `accessPath` of `path` resolved from the open directory `dir`.
pub noinline fn accessAt(dir: Handle, path: []const u8, mode: u32) ?LX.E {
    if (comptime !is_linux) return other.accessAt(dir, path, mode);
    var b: [4097]u8 = undefined;
    const p = cstr(&b, path) orelse return .NAMETOOLONG;
    return errOf(LX.syscall4(.faccessat2, @bitCast(@as(isize, dir)), @intFromPtr(p), mode, 0x200));
}

/// A duplicate of `fd`, above the standard streams, that a program started
/// from here does not inherit. Null when there is none (or on Windows).
pub fn dupCloexec(fd: Handle) ?Handle {
    if (comptime !is_linux) return other.dupCloexec(fd);
    const rc = LX.fcntl(fd, LX.F.DUPFD_CLOEXEC, 3);
    return if (LX.errno(rc) == .SUCCESS) @intCast(rc) else null;
}

/// lseek(2): whence 0/1/2 or SEEK_DATA 3 / SEEK_HOLE 4.
pub fn seekFd(fd: Handle, off: i64, whence: u32, err: *LX.E) ?i64 {
    if (comptime !is_linux) return other.seekFd(fd, off, whence, err);
    const rc = LX.syscall3(.lseek, @bitCast(@as(isize, fd)), @bitCast(off), whence);
    const e = LX.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return @bitCast(rc);
}

/// Wait up to `timeout_ms` for the reading end of `fd`, a pipe or socket we
/// write to, to be closed; true when it has been. Writing is the only other way
/// to learn that, so a program with nothing to write needs this. Null (without
/// waiting) when the system cannot be asked. std.Io has no poll.
pub fn waitReaderGone(fd: Handle, timeout_ms: i32) ?bool {
    if (comptime builtin.os.tag == .windows or builtin.os.tag == .wasi) return null;
    // No events requested: only POLLERR (pipe) or POLLHUP (socket) end the wait.
    var fds = [1]std.posix.pollfd{.{ .fd = fd, .events = 0, .revents = 0 }};
    const n = std.posix.poll(&fds, timeout_ms) catch return null;
    return n > 0 and fds[0].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP) != 0;
}

/// Whether a read of `fd` would return at once (data, or end of input). False
/// where the system cannot be asked. std.Io has no poll.
pub fn readReady(fd: Handle) bool {
    if (comptime builtin.os.tag == .windows or builtin.os.tag == .wasi) return false;
    var fds = [1]std.posix.pollfd{.{ .fd = fd, .events = std.posix.POLL.IN, .revents = 0 }};
    return (std.posix.poll(&fds, 0) catch return false) > 0;
}

/// The offset at which the next streaming read or write of `fd` happens, or
/// null when it has none or the system cannot say. (seekFd's result cannot be
/// used for this everywhere: on Windows it does not report a position.)
pub fn filePosition(fd: Handle) ?u64 {
    if (comptime !is_linux) return other.filePosition(fd);
    var e: LX.E = .SUCCESS;
    return if (seekFd(fd, 0, 1, &e)) |p| @intCast(p) else null;
}

/// Ask the kernel to drop what it has cached of `fd` (posix_fadvise); the
/// error, if it cannot. Nothing is done outside Linux.
pub fn dropCache(fd: Handle) ?LX.E {
    if (comptime !is_linux) return null;
    const e = LX.errno(LX.fadvise(fd, 0, 0, LX.POSIX_FADV.DONTNEED));
    return if (e == .SUCCESS) null else e;
}

/// statx(2) on an open descriptor.
pub fn fstatFd(fd: Handle, err: *LX.E) ?FileStat {
    if (comptime !is_linux) return other.fstatFd(fd, err);
    var sx: LX.Statx = undefined;
    const rc = LX.statx(fd, "", LX.AT.EMPTY_PATH, .{ .TYPE = true, .MODE = true, .NLINK = true, .UID = true, .GID = true, .ATIME = true, .MTIME = true, .CTIME = true, .INO = true, .SIZE = true, .BLOCKS = true, .BTIME = true }, &sx);
    const e = LX.errno(rc);
    if (e != .SUCCESS) {
        err.* = e;
        return null;
    }
    return statxToFileStat(sx);
}

/// Current umask (read without changing it).
pub fn currentUmask() u32 {
    return umask();
}

/// glibc makedev().
pub fn makedev(major: u64, minor: u64) u64 {
    if (comptime !is_linux) return other.makedev(major, minor);
    return ((major & 0xfff) << 8) | (minor & 0xff) | ((minor & ~@as(u64, 0xff)) << 12) | ((major & ~@as(u64, 0xfff)) << 32);
}

/// umask(2): set the mask and return the previous one.
pub fn setUmask(mask: u32) u32 {
    if (comptime !is_linux) return other.setUmask(mask);
    return @intCast(std.os.linux.syscall1(.umask, mask) & 0o7777);
}

/// Parent process id.
pub fn parentPid() i32 {
    if (comptime !is_linux) return other.parentPid();
    return @intCast(std.os.linux.getppid());
}

// ------------------------------------------- catching terminating signals (ls)
// GNU ls installs handlers for the signals that end or stop it so that a
// coloured listing does not leave the terminal in the last colour: the handler
// only records the signal, and the program acts on it at the next safe point
// (flush, reset the colour, then deliver the signal with its default action).
// std.Io has no signal API (decision 0002).

const catch_signals = [_]u8{ 1, 2, 13, 3, 15, 14, 20 }; // HUP INT PIPE QUIT TERM ALRM TSTP (Linux numbers)
var caught_signal: std.atomic.Value(u8) = .init(0);
var saved_actions: [catch_signals.len]std.os.linux.Sigaction = undefined;
var saved_valid: [catch_signals.len]bool = @splat(false);

pub fn recordCaught(n: u8) void {
    caught_signal.store(n, .release);
}

fn catchHandler(sg: std.os.linux.SIG) callconv(.c) void {
    caught_signal.store(@intCast(@backingInt(sg)), .release);
}

fn catchOne(i: usize) void {
    if (comptime !is_linux) return;
    const L = std.os.linux;
    const sig: L.SIG = @fromBackingInt(@intCast(catch_signals[i]));
    var old: L.Sigaction = undefined;
    if (L.errno(L.sigaction(sig, null, &old)) != .SUCCESS) return;
    if (old.handler.handler == L.SIG.IGN) return; // an ignored signal stays ignored
    const act: L.Sigaction = .{
        .handler = .{ .handler = catchHandler },
        .mask = L.sigemptyset(),
        .flags = L.SA.RESTART,
    };
    if (L.errno(L.sigaction(sig, &act, null)) != .SUCCESS) return;
    if (!saved_valid[i]) {
        saved_actions[i] = old;
        saved_valid[i] = true;
    }
}

/// Catch SIGHUP, SIGINT, SIGPIPE, SIGQUIT, SIGTERM, SIGALRM and SIGTSTP unless
/// they are ignored; a caught signal is recorded for `takeCaughtSignal`.
pub fn catchSignals() void {
    if (comptime !is_linux) return other.catchSignals();
    for (0..catch_signals.len) |i| catchOne(i);
}

/// As `catchSignals`, for SIGHUP, SIGINT, SIGQUIT and SIGTERM alone: for a
/// caller that waits for a child and must tidy up before it dies. SIGTSTP is
/// left alone, so that the two stop together.
pub fn catchTerminationSignals() void {
    if (comptime !is_linux) return other.catchTerminationSignals();
    for ([_]usize{ 0, 1, 3, 4 }) |i| catchOne(i);
}

/// Record rather than act on each of `signals` that is not ignored, until the
/// caller blocks them. For a supervisor about to start its child: a signal that
/// comes before it is ready does not end it, and the child, which exec gives
/// the default actions, is not affected. Linux only.
pub fn holdSignals(signals: []const u8) void {
    if (comptime !is_linux) return;
    const L = std.os.linux;
    for (signals) |n| {
        const sig: L.SIG = @fromBackingInt(@intCast(n));
        var old: L.Sigaction = undefined;
        if (L.errno(L.sigaction(sig, null, &old)) != .SUCCESS) continue;
        if (old.handler.handler == L.SIG.IGN) continue;
        const act: L.Sigaction = .{ .handler = .{ .handler = catchHandler }, .mask = L.sigemptyset(), .flags = L.SA.RESTART };
        _ = L.sigaction(sig, &act, null);
    }
}

/// Send `sig` to this process again, to be read from a `Watcher` that has
/// blocked it.
pub fn raiseHeld(sig: u8) void {
    if (comptime !is_linux) return;
    _ = std.os.linux.kill(std.os.linux.getpid(), @fromBackingInt(@intCast(sig)));
}

/// Put back the actions that were in place before `catchSignals`.
pub fn restoreCaughtSignals() void {
    if (comptime !is_linux) return other.restoreCaughtSignals();
    const L = std.os.linux;
    for (0..catch_signals.len) |i| {
        if (!saved_valid[i]) continue;
        _ = L.sigaction(@fromBackingInt(@intCast(catch_signals[i])), &saved_actions[i], null);
        saved_valid[i] = false;
    }
}

/// The signal recorded by the handler since the last call, or null.
pub fn takeCaughtSignal() ?u8 {
    const v = caught_signal.swap(0, .acq_rel);
    return if (v == 0) null else v;
}

/// Act on a signal from `takeCaughtSignal` as if it had not been caught: the
/// default action runs (SIGTSTP stops the process with SIGSTOP and the handler
/// is installed again when it continues).
pub fn deliverCaughtSignal(sig: u8) void {
    if (comptime !is_linux) return other.deliverCaughtSignal(sig);
    const L = std.os.linux;
    const self: i32 = @intCast(L.getpid());
    if (sig == 20) {
        _ = L.kill(self, @fromBackingInt(@intCast(19)));
        return; // execution resumes here after SIGCONT; the handler is still set
    }
    const act: L.Sigaction = .{ .handler = .{ .handler = L.SIG.DFL }, .mask = L.sigemptyset(), .flags = 0 };
    _ = L.sigaction(@fromBackingInt(@intCast(sig)), &act, null);
    unblockSignal(sig);
    _ = L.kill(self, @fromBackingInt(@intCast(sig)));
}

// ----------------------------------- statistics on request (dd: USR1, INT)
// The handlers only record the signal; the program prints at its next safe
// point. They are installed without SA_RESTART, so that a read or write that
// is waiting returns and that point is reached.

var statistics_requested: std.atomic.Value(bool) = .init(false);
var interrupt_received: std.atomic.Value(bool) = .init(false);

pub fn recordStatisticsRequest() void {
    statistics_requested.store(true, .release);
}

pub fn recordInterrupt() void {
    interrupt_received.store(true, .release);
}

fn statisticsHandler(_: std.os.linux.SIG) callconv(.c) void {
    recordStatisticsRequest();
}

fn interruptHandler(_: std.os.linux.SIG) callconv(.c) void {
    recordInterrupt();
}

/// Catch SIGINT unless it is ignored (once: a second one ends the process even
/// if the first has not been acted on) and, with `on_user_signal`, SIGUSR1
/// (SIGINFO too where it exists). Does nothing on Windows.
pub fn catchStatisticsSignals(on_user_signal: bool) void {
    if (comptime !is_linux) return other.catchStatisticsSignals(on_user_signal);
    const L = std.os.linux;
    if (on_user_signal) {
        const act: L.Sigaction = .{ .handler = .{ .handler = statisticsHandler }, .mask = L.sigemptyset(), .flags = 0 };
        _ = L.sigaction(L.SIG.USR1, &act, null);
    }
    var old: L.Sigaction = undefined;
    if (L.errno(L.sigaction(L.SIG.INT, null, &old)) != .SUCCESS or old.handler.handler == L.SIG.IGN) return;
    const act: L.Sigaction = .{ .handler = .{ .handler = interruptHandler }, .mask = L.sigemptyset(), .flags = L.SA.RESETHAND };
    _ = L.sigaction(L.SIG.INT, &act, null);
}

/// Whether statistics were asked for since the last call.
pub fn takeStatisticsRequest() bool {
    return statistics_requested.swap(false, .acq_rel);
}

pub fn interruptReceived() bool {
    return interrupt_received.load(.acquire);
}

/// End the process the way the caught SIGINT would have.
pub fn dieOfInterrupt() noreturn {
    defaultSignal(.int);
    _ = raiseSelf(signo.INT);
    std.process.exit(128 + @as(u8, signo.INT));
}
