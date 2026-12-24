// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! What util-core needs on Windows and Zig's std does not do (0.17.1 panics on
//! setting times or permissions by name, and has no hard links there). Names
//! are resolved as std resolves them: from an open directory, long ones
//! included.

const std = @import("std");
const Io = std.Io;
const w = std.os.windows;
const winpath = @import("../winpath.zig");

pub const Error = error{
    FileNotFound,
    AccessDenied,
    PathAlreadyExists,
    BadPathName,
    NotDir,
    IsDir,
    FileBusy,
    NotSameDevice,
    NotSupported,
    Unexpected,
};

fn fromStatus(status: w.NTSTATUS) Error {
    return switch (status) {
        .OBJECT_NAME_NOT_FOUND, .OBJECT_PATH_NOT_FOUND, .NO_SUCH_FILE => error.FileNotFound,
        .ACCESS_DENIED, .CANNOT_DELETE => error.AccessDenied,
        .OBJECT_NAME_COLLISION => error.PathAlreadyExists,
        .OBJECT_NAME_INVALID, .OBJECT_PATH_SYNTAX_BAD => error.BadPathName,
        .NOT_A_DIRECTORY => error.NotDir,
        .FILE_IS_A_DIRECTORY => error.IsDir,
        .SHARING_VIOLATION, .DELETE_PENDING => error.FileBusy,
        .NOT_SAME_DEVICE => error.NotSameDevice,
        .NOT_SUPPORTED, .INVALID_DEVICE_REQUEST => error.NotSupported,
        else => error.Unexpected,
    };
}

const Open = struct {
    access: w.ACCESS_MASK,
    follow: bool = true,
    /// Create the file when there is none.
    create: bool = false,
    exclusive: bool = false,
    truncate: bool = false,
    file_only: bool = false,
    /// Each write reaches the disk before it returns (O_SYNC, O_DSYNC).
    write_through: bool = false,
};

/// The checks std.Io's paths get from `winpath.guard`, for the calls made here.
fn verify(dir: w.HANDLE, path: []const u8) Error!void {
    winpath.verify(Io.Threaded.global_single_threaded.io(), .{ .handle = dir }, path) catch |e| return switch (e) {
        error.FileNotFound => error.FileNotFound,
        error.NotDir => error.NotDir,
        error.AccessDenied => error.AccessDenied,
        error.BadPathName => error.BadPathName,
        error.NameTooLong, error.Canceled, error.Unexpected => error.Unexpected,
    };
}

/// A handle on `path`, relative to `dir`, sharing everything with others.
fn open(dir: w.HANDLE, path: []const u8, options: Open) Error!w.HANDLE {
    try verify(dir, path);
    const space = Io.Threaded.sliceToPrefixedFileW(dir, winpath.deviceName(path) orelse path, .{}) catch return error.BadPathName;
    const name = space.span();
    var status_block: w.IO_STATUS_BLOCK = undefined;
    var handle: w.HANDLE = undefined;
    const status = w.ntdll.NtCreateFile(
        &handle,
        options.access,
        &.{
            .RootDirectory = if (Io.Dir.path.isAbsoluteWindowsWtf16(name)) null else dir,
            .ObjectName = @constCast(&w.UNICODE_STRING.init(name)),
        },
        &status_block,
        null,
        .{ .NORMAL = true },
        .VALID_FLAGS,
        if (options.exclusive)
            .CREATE
        else if (options.create)
            (if (options.truncate) .OVERWRITE_IF else .OPEN_IF)
        else if (options.truncate)
            .OVERWRITE
        else
            .OPEN,
        .{
            .IO = .SYNCHRONOUS_NONALERT,
            .WRITE_THROUGH = options.write_through,
            .NON_DIRECTORY_FILE = options.file_only,
            .OPEN_REPARSE_POINT = !options.follow,
        },
        null,
        0,
    );
    if (status != .SUCCESS) return fromStatus(status);
    return handle;
}

const attributes_only: w.ACCESS_MASK = .{
    .STANDARD = .{ .SYNCHRONIZE = true },
    .SPECIFIC = .{ .FILE = .{ .READ_ATTRIBUTES = true, .WRITE_ATTRIBUTES = true } },
};

/// The space the file behind `handle` takes on its volume, in bytes. Less than
/// its length for a sparse or compressed file, and zero for one so small that
/// NTFS keeps it with its name. Null when Windows will not say.
pub fn allocationOfHandle(handle: w.HANDLE) ?u64 {
    var status_block: w.IO_STATUS_BLOCK = undefined;
    var info: w.FILE.STANDARD_INFORMATION = undefined;
    const status = w.ntdll.NtQueryInformationFile(handle, &status_block, &info, @sizeOf(w.FILE.STANDARD_INFORMATION), .Standard);
    if (status != .SUCCESS) return null;
    return std.math.cast(u64, info.AllocationSize);
}

/// `allocationOfHandle` of `path` in `dir`. std reads this along with the rest
/// of a file's status and drops it.
pub fn allocationSize(dir: w.HANDLE, path: []const u8, follow: bool) ?u64 {
    const handle = open(dir, path, .{
        .access = .{ .STANDARD = .{ .SYNCHRONIZE = true }, .SPECIFIC = .{ .FILE = .{ .READ_ATTRIBUTES = true } } },
        .follow = follow,
    }) catch return null;
    defer w.CloseHandle(handle);
    return allocationOfHandle(handle);
}

extern "advapi32" fn GetSecurityInfo(handle: w.HANDLE, object_type: u32, wanted: u32, owner: *?*anyopaque, group: *?*anyopaque, dacl: ?*?*anyopaque, sacl: ?*?*anyopaque, descriptor: *?*anyopaque) callconv(.winapi) u32;
extern "advapi32" fn GetLengthSid(sid: *anyopaque) callconv(.winapi) u32;
extern "advapi32" fn LookupAccountSidW(system: ?[*:0]const u16, sid: *anyopaque, name: [*]u16, name_size: *u32, domain: [*]u16, domain_size: *u32, use: *u32) callconv(.winapi) c_int;
extern "kernel32" fn LocalFree(memory: ?*anyopaque) callconv(.winapi) ?*anyopaque;

/// A security identifier, which is how Windows names users and groups.
pub const Sid = struct {
    pointer: *anyopaque,

    pub fn bytes(sid: Sid) []const u8 {
        return @as([*]const u8, @ptrCast(sid.pointer))[0..GetLengthSid(sid.pointer)];
    }

    /// The account's name, without its domain, as UTF-8 in `buf`.
    pub fn accountName(sid: Sid, buf: []u8) ?[]const u8 {
        var name: [257]u16 = undefined;
        var domain: [257]u16 = undefined;
        var name_size: u32 = name.len;
        var domain_size: u32 = domain.len;
        var use: u32 = 0;
        if (LookupAccountSidW(null, sid.pointer, &name, &name_size, &domain, &domain_size, &use) == 0) return null;
        // On success the size does not count the terminating zero.
        if (name_size > name.len or name_size * 3 > buf.len) return null;
        return buf[0..std.unicode.wtf16LeToWtf8(buf, name[0..name_size])];
    }
};

/// Who owns a file. The identifiers live until `deinit`.
pub const Security = struct {
    descriptor: ?*anyopaque,
    owner: ?Sid,
    group: ?Sid,

    pub fn deinit(s: *Security) void {
        _ = LocalFree(s.descriptor);
    }
};

/// The owner and group of `path` in `dir`; null when they cannot be read.
pub fn fileSecurity(dir: w.HANDLE, path: []const u8, follow: bool) ?Security {
    const handle = open(dir, path, .{
        .access = .{ .STANDARD = .{ .SYNCHRONIZE = true, .RIGHTS = .{ .READ_CONTROL = true } } },
        .follow = follow,
    }) catch return null;
    defer w.CloseHandle(handle);
    var owner: ?*anyopaque = null;
    var group: ?*anyopaque = null;
    var descriptor: ?*anyopaque = null;
    // SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION | GROUP_SECURITY_INFORMATION.
    if (GetSecurityInfo(handle, 1, 0x1 | 0x2, &owner, &group, null, null, &descriptor) != 0) return null;
    return .{
        .descriptor = descriptor,
        .owner = if (owner) |p| .{ .pointer = p } else null,
        .group = if (group) |p| .{ .pointer = p } else null,
    };
}

/// utimensat(2) of `path` in `dir`.
pub fn setTimes(io: Io, dir: w.HANDLE, path: []const u8, access: Io.File.SetTimestamp, modify: Io.File.SetTimestamp, follow: bool) !void {
    const handle = try open(dir, path, .{ .access = attributes_only, .follow = follow });
    defer w.CloseHandle(handle);
    const file: Io.File = .{ .handle = handle, .flags = .{ .nonblocking = false } };
    try file.setTimestamps(io, .{ .access_timestamp = access, .modify_timestamp = modify });
}

const attribute_read_only: u32 = 0x1;
const attribute_directory: u32 = 0x10;
const attribute_normal: u32 = 0x80;

/// The one permission a Windows file has: whether it may be written. The other
/// attributes stay. A directory's read-only mark does not protect it, so it is
/// left alone.
pub fn setReadOnly(dir: w.HANDLE, path: []const u8, read_only: bool, follow: bool) Error!void {
    const handle = try open(dir, path, .{ .access = attributes_only, .follow = follow });
    defer w.CloseHandle(handle);
    var status_block: w.IO_STATUS_BLOCK = undefined;
    var info: w.FILE.BASIC_INFORMATION = undefined;
    var status = w.ntdll.NtQueryInformationFile(handle, &status_block, &info, @sizeOf(w.FILE.BASIC_INFORMATION), .Basic);
    if (status != .SUCCESS) return fromStatus(status);
    var bits: u32 = @bitCast(info.FileAttributes);
    if (bits & attribute_directory != 0) return;
    const wanted = if (read_only) bits | attribute_read_only else bits & ~attribute_read_only;
    if (wanted == bits) return;
    bits = wanted & ~attribute_normal;
    if (bits == 0) bits = attribute_normal;
    // A zero time means "leave it".
    info = .{ .CreationTime = 0, .LastAccessTime = 0, .LastWriteTime = 0, .ChangeTime = 0, .FileAttributes = @bitCast(bits) };
    status = w.ntdll.NtSetInformationFile(handle, &status_block, &info, @sizeOf(w.FILE.BASIC_INFORMATION), .Basic);
    if (status != .SUCCESS) return fromStatus(status);
}

/// FILE_LINK_INFORMATION.
const LinkInformation = extern struct {
    replace_if_exists: u32,
    root_directory: ?w.HANDLE,
    name_length: u32,
    name: [w.PATH_MAX_WIDE]u16,
};

/// link(2): another name for the file `old`. The new name must be free.
pub fn hardLink(old_dir: w.HANDLE, old: []const u8, new_dir: w.HANDLE, new: []const u8, follow: bool) Error!void {
    const handle = try open(old_dir, old, .{
        .access = .{ .STANDARD = .{ .SYNCHRONIZE = true }, .SPECIFIC = .{ .FILE = .{ .READ_ATTRIBUTES = true } } },
        .follow = follow,
        .file_only = true,
    });
    defer w.CloseHandle(handle);
    try verify(new_dir, new);
    const space = Io.Threaded.sliceToPrefixedFileW(new_dir, new, .{}) catch return error.BadPathName;
    const name = space.span();
    var info: LinkInformation = undefined;
    info.replace_if_exists = 0;
    info.root_directory = if (Io.Dir.path.isAbsoluteWindowsWtf16(name)) null else new_dir;
    info.name_length = @intCast(name.len * 2);
    @memcpy(info.name[0..name.len], name);
    var status_block: w.IO_STATUS_BLOCK = undefined;
    const status = w.ntdll.NtSetInformationFile(
        handle,
        &status_block,
        &info,
        @intCast(@offsetOf(LinkInformation, "name") + name.len * 2),
        .Link,
    );
    if (status != .SUCCESS) return fromStatus(status);
}

/// Open `path` so that every write goes to the end of the file, whoever else
/// is writing it: O_APPEND. Windows does that for a handle that may append and
/// may not write.
pub fn openAppend(dir: w.HANDLE, path: []const u8, create: bool, exclusive: bool, truncate: bool, follow: bool, write_through: bool) Error!w.HANDLE {
    // Truncating needs the right to write data, which would end the appending:
    // empty the file first.
    if (truncate) {
        const empty = try open(dir, path, .{
            .access = .{ .STANDARD = .{ .SYNCHRONIZE = true }, .GENERIC = .{ .WRITE = true } },
            .create = create,
            .truncate = true,
            .follow = follow,
            .file_only = true,
        });
        w.CloseHandle(empty);
    }
    return open(dir, path, .{
        .access = .{
            .STANDARD = .{ .SYNCHRONIZE = true },
            .SPECIFIC = .{ .FILE = .{ .APPEND_DATA = true, .READ_ATTRIBUTES = true, .WRITE_ATTRIBUTES = true } },
        },
        .create = create,
        .exclusive = exclusive and !truncate,
        .follow = follow,
        .file_only = true,
        .write_through = write_through,
    });
}

/// Open `path` for reading and writing, every write going through to the disk.
pub fn openWriteThrough(dir: w.HANDLE, path: []const u8, create: bool, exclusive: bool, truncate: bool, follow: bool) Error!w.HANDLE {
    return open(dir, path, .{
        .access = .{ .STANDARD = .{ .SYNCHRONIZE = true }, .GENERIC = .{ .READ = true, .WRITE = true } },
        .create = create,
        .exclusive = exclusive and create,
        .truncate = truncate,
        .follow = follow,
        .file_only = true,
        .write_through = true,
    });
}

const FindData = extern struct {
    attributes: u32,
    creation: [2]u32,
    access: [2]u32,
    write: [2]u32,
    size_high: u32,
    size_low: u32,
    reserved: [2]u32,
    name: [260]u16,
    short_name: [14]u16,
    file_type: u32,
    creator_type: u32,
    finder_flags: u16,
};
extern "kernel32" fn FindFirstFileW(name: [*:0]const u16, data: *FindData) callconv(.winapi) w.HANDLE;
extern "kernel32" fn FindClose(find: w.HANDLE) callconv(.winapi) c_int;

fn timestamp(parts: [2]u32) Io.Timestamp {
    // 100 ns units since 1601.
    const ticks: i64 = @bitCast(@as(u64, parts[1]) << 32 | parts[0]);
    return .{ .nanoseconds = @as(i96, ticks - 116444736000000000) * 100 };
}

/// What the directory says of `path` (relative to the current directory),
/// without opening the file. For one that may not be opened at all while it is
/// in use, such as pagefile.sys.
pub fn directoryEntry(path: []const u8) ?Io.File.Stat {
    // The call would take these as a pattern.
    if (std.mem.indexOfAny(u8, path, "*?") != null) return null;
    var wide: [w.PATH_MAX_WIDE:0]u16 = undefined;
    if (path.len >= wide.len) return null;
    const length = std.unicode.wtf8ToWtf16Le(&wide, path) catch return null;
    wide[length] = 0;
    var data: FindData = undefined;
    const find = FindFirstFileW(wide[0..length :0], &data);
    if (find == w.INVALID_HANDLE_VALUE) return null;
    _ = FindClose(find);
    return .{
        .inode = 0,
        .nlink = 1,
        .size = @as(u64, data.size_high) << 32 | data.size_low,
        .permissions = if (data.attributes & attribute_read_only != 0) @fromBackingInt(@intCast(attribute_read_only)) else .default_file,
        .kind = if (data.attributes & attribute_directory != 0) .directory else .file,
        .atime = timestamp(data.access),
        .mtime = timestamp(data.write),
        .ctime = timestamp(data.write),
        .block_size = 4096,
    };
}

pub extern "kernel32" fn GetLogicalDrives() callconv(.winapi) u32;
extern "kernel32" fn GetDriveTypeW(root: [*:0]const u16) callconv(.winapi) u32;
extern "kernel32" fn GetVolumeInformationW(root: [*:0]const u16, label: ?[*]u16, label_size: u32, serial: ?*u32, component: ?*u32, flags: ?*u32, file_system: [*]u16, file_system_size: u32) callconv(.winapi) c_int;

pub const Volume = struct {
    /// "NTFS", "FAT32" and so on, in the buffer given to `volume`.
    file_system: []const u8,
    remote: bool,
};

/// What is on drive `letter` ('A' to 'Z'); null for no drive, or one with
/// nothing in it.
pub fn volume(letter: u8, buf: []u8) ?Volume {
    const root = [_:0]u16{ letter, ':', '\\' };
    const kind = GetDriveTypeW(&root);
    if (kind <= 1) return null; // unknown, or no such drive
    var wide: [64]u16 = undefined;
    if (GetVolumeInformationW(&root, null, 0, null, null, null, &wide, wide.len) == 0) return null;
    const length = std.mem.indexOfScalar(u16, &wide, 0) orelse wide.len;
    if (length * 3 > buf.len) return null;
    return .{ .file_system = buf[0..std.unicode.wtf16LeToWtf8(buf, wide[0..length])], .remote = kind == 4 };
}

extern "advapi32" fn CheckTokenMembership(token: ?w.HANDLE, sid: *const anyopaque, member: *c_int) callconv(.winapi) c_int;

/// Whether this process has administrator rights, that is, the Administrators
/// group in use; null when Windows will not say. (Whether the token counts as
/// "elevated" is not the same: one from "runas /trustlevel" does, without them.)
pub fn administrator() ?bool {
    // S-1-5-32-544, as Windows lays a SID out.
    const administrators = extern struct { revision: u8, count: u8, authority: [6]u8, sub: [2]u32 }{
        .revision = 1,
        .count = 2,
        .authority = .{ 0, 0, 0, 0, 0, 5 },
        .sub = .{ 32, 544 },
    };
    var member: c_int = 0;
    if (CheckTokenMembership(null, &administrators, &member) == 0) return null;
    return member != 0;
}

const Luid = extern struct { low: u32, high: i32 };
const TokenPrivileges = extern struct { count: u32, luid: Luid, attributes: u32 };
extern "advapi32" fn OpenProcessToken(process: w.HANDLE, access: u32, token: *w.HANDLE) callconv(.winapi) c_int;
extern "advapi32" fn LookupPrivilegeValueW(system: ?[*:0]const u16, name: [*:0]const u16, luid: *Luid) callconv(.winapi) c_int;
extern "advapi32" fn AdjustTokenPrivileges(token: w.HANDLE, disable_all: c_int, new: *const TokenPrivileges, size: u32, previous: ?*TokenPrivileges, needed: ?*u32) callconv(.winapi) c_int;

/// Switch on the right to create symbolic links, if this process holds it. An
/// administrator's desktop prompt holds it switched off, and std.Io does not
/// switch it on, as CreateSymbolicLinkW would. Grants nothing: a process
/// without the right stays without it.
pub fn useSymlinkPrivilege() void {
    const adjust_and_query: u32 = 0x20 | 0x8;
    var token: w.HANDLE = undefined;
    if (OpenProcessToken(w.GetCurrentProcess(), adjust_and_query, &token) == 0) return;
    defer w.CloseHandle(token);
    const enabled: u32 = 0x2; // SE_PRIVILEGE_ENABLED
    var wanted: TokenPrivileges = .{ .count = 1, .luid = undefined, .attributes = enabled };
    const name = std.unicode.utf8ToUtf16LeStringLiteral("SeCreateSymbolicLinkPrivilege");
    if (LookupPrivilegeValueW(null, name, &wanted.luid) == 0) return;
    _ = AdjustTokenPrivileges(token, 0, &wanted, 0, null, null);
}

extern "kernel32" fn GetFileType(handle: w.HANDLE) callconv(.winapi) u32;

/// Whether `handle` is NUL, a console, a serial or printer port and the like.
pub fn isCharacterDevice(handle: w.HANDLE) bool {
    return GetFileType(handle) == 2; // FILE_TYPE_CHAR
}

extern "kernel32" fn SetPriorityClass(process: w.HANDLE, class: u32) callconv(.winapi) c_int;
extern "advapi32" fn GetUserNameW(buffer: [*]u16, size: *u32) callconv(.winapi) c_int;

extern "kernel32" fn OpenProcess(access: u32, inherit: c_int, id: u32) callconv(.winapi) ?w.HANDLE;
extern "kernel32" fn QueryFullProcessImageNameW(process: w.HANDLE, flags: u32, name: [*]u16, size: *u32) callconv(.winapi) c_int;

/// The programs this one descends from, nearest first. `process` starts as the
/// pseudo handle of this process; call `deinit` when done.
pub const Ancestors = struct {
    process: w.HANDLE,
    opened: bool = false,

    pub fn init() Ancestors {
        return .{ .process = w.GetCurrentProcess() };
    }

    pub fn deinit(self: *Ancestors) void {
        if (self.opened) w.CloseHandle(self.process);
        self.opened = false;
    }

    /// The file name of the next one, as UTF-8 in `buf`; null when it has
    /// ended or Windows will not say.
    pub fn next(self: *Ancestors, buf: []u8) ?[]const u8 {
        var basic: w.PROCESS.BASIC_INFORMATION = undefined;
        const status = w.ntdll.NtQueryInformationProcess(self.process, .BasicInformation, &basic, @sizeOf(w.PROCESS.BASIC_INFORMATION), null);
        if (status != .SUCCESS) return null;
        const limited_information: u32 = 0x1000; // PROCESS_QUERY_LIMITED_INFORMATION
        const parent = OpenProcess(limited_information, 0, @truncate(basic.InheritedFromUniqueProcessId)) orelse return null;
        self.deinit();
        self.process = parent;
        self.opened = true;
        var wide: [1024]u16 = undefined;
        var size: u32 = wide.len;
        if (QueryFullProcessImageNameW(parent, 0, &wide, &size) == 0) return null;
        if (3 * @as(usize, size) > buf.len) return null;
        const path = buf[0..std.unicode.wtf16LeToWtf8(buf, wide[0..size])];
        const slash = std.mem.lastIndexOfScalar(u8, path, '\\') orelse return null;
        return path[slash + 1 ..];
    }
};

/// Windows has priority classes where POSIX has niceness. A program started
/// from here keeps the two lower ones. False when the class cannot be set.
pub fn setNice(value: i32) bool {
    const class: u32 = if (value >= 10) 0x40 // IDLE_PRIORITY_CLASS
        else if (value > 0) 0x4000 // BELOW_NORMAL_PRIORITY_CLASS
        else if (value == 0) 0x20 // NORMAL_PRIORITY_CLASS
        else 0x8000; // ABOVE_NORMAL_PRIORITY_CLASS
    return SetPriorityClass(w.GetCurrentProcess(), class) != 0;
}

/// The name of the user this process runs as, as UTF-8 in `buf`.
pub fn userName(buf: []u8) ?[]const u8 {
    var wide: [257]u16 = undefined;
    var size: u32 = wide.len;
    if (GetUserNameW(&wide, &size) == 0 or size == 0) return null;
    // The size counts the terminating zero.
    const name = wide[0 .. size - 1];
    if (name.len * 3 > buf.len) return null;
    return buf[0..std.unicode.wtf16LeToWtf8(buf, name)];
}
