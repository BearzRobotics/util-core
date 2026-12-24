// SPDX-License-Identifier: GPL-3.0-or-later
//! nl — number lines of files.
//! References: GNU coreutils manual "nl invocation" (9.7); POSIX.1-2024 nl
//! (an XSI utility).
//!
//! Logical pages (header/body/footer) are separated by lines made of the
//! section delimiter repeated three, two or one times (`\:\:\:`, `\:\:`, `\:`);
//! such a line is replaced by an empty line and, unless -p, restarts the
//! numbering. All input files form one document. A line that is not numbered
//! is written as spaces of the width of the number plus the separator.
//! The `pBRE` numbering style numbers the lines a basic regular expression
//! matches.

const std = @import("std");
const numparse = @import("../numparse.zig");
const cli = @import("../cli.zig");
const nl = @import("../lib/nl.zig");
const posixre = @import("../posixre.zig");
const Io = std.Io;

const long_names = [_][]const u8{ "body-numbering", "section-delimiter", "footer-numbering", "header-numbering", "line-increment", "join-blank-lines", "number-format", "no-renumber", "number-separator", "starting-line-number", "number-width", "help", "version" };

pub fn main(ctx: cli.Context) u8 {
    var cfg: nl.Options = .{};
    var patterns: Patterns = .{};
    defer patterns.deinit(ctx.gpa);
    var files: std.ArrayList([]const u8) = .empty;
    defer files.deinit(ctx.gpa);
    const args = ctx.args;
    var i: usize = 0;
    var only_operands = false;
    while (i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        if (only_operands or a.len < 2 or a[0] != '-') {
            files.append(ctx.gpa, a) catch return oom(ctx);
            continue;
        }
        if (std.mem.eql(u8, a, "--")) {
            only_operands = true;
            continue;
        }
        if (a[1] == '-') {
            const eq = std.mem.indexOfScalar(u8, a, '=');
            const m = cli.matchLong(a[2 .. eq orelse a.len], &long_names);
            const k = switch (m) {
                .found => |k| k,
                else => {
                    cli.badLong(ctx, a, m);
                    return 1;
                },
            };
            switch (k) {
                7 => cfg.renumber = false,
                11 => return help(ctx),
                12 => return if (cli.printVersion(ctx)) 0 else 1,
                else => {
                    var val: []const u8 = undefined;
                    if (eq) |e| {
                        val = a[e + 1 ..];
                    } else {
                        i += 1;
                        if (i >= args.len) {
                            cli.warn(ctx, "option '--{s}' requires an argument\nTry '{s} --help' for more information.", .{ long_names[k], ctx.name });
                            return 1;
                        }
                        val = args[i];
                    }
                    const letter: u8 = switch (k) {
                        0 => 'b',
                        1 => 'd',
                        2 => 'f',
                        3 => 'h',
                        4 => 'i',
                        5 => 'l',
                        6 => 'n',
                        8 => 's',
                        9 => 'v',
                        else => 'w',
                    };
                    if (!setOption(ctx, &cfg, &patterns, letter, val)) return 1;
                },
            }
            continue;
        }
        var j: usize = 1;
        while (j < a.len) : (j += 1) switch (a[j]) {
            'p' => cfg.renumber = false,
            'b', 'd', 'f', 'h', 'i', 'l', 'n', 's', 'v', 'w' => {
                var val: []const u8 = a[j + 1 ..];
                if (val.len == 0) {
                    i += 1;
                    if (i >= args.len) {
                        cli.warn(ctx, "option requires an argument -- '{c}'\nTry '{s} --help' for more information.", .{ a[j], ctx.name });
                        return 1;
                    }
                    val = args[i];
                }
                if (!setOption(ctx, &cfg, &patterns, a[j], val)) return 1;
                break;
            },
            else => {
                cli.invalidShort(ctx, a[j]);
                return 1;
            },
        };
    }

    var inputs: std.ArrayList(nl.Input) = .empty;
    defer inputs.deinit(ctx.gpa);
    if (files.items.len == 0) {
        inputs.append(ctx.gpa, .{ .name = "-", .source = .{ .file = Io.File.stdin() } }) catch return oom(ctx);
    }
    for (files.items) |path| {
        const in: nl.Input = if (std.mem.eql(u8, path, "-"))
            .{ .name = path, .source = .{ .file = Io.File.stdin() } }
        else
            .{ .name = path, .source = .{ .path = path } };
        inputs.append(ctx.gpa, in) catch return oom(ctx);
    }

    var buf: [8192]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: nl.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    if (patterns.header) |*p| cfg.header_pattern = p;
    if (patterns.body) |*p| cfg.body_pattern = p;
    if (patterns.footer) |*p| cfg.footer_pattern = p;
    const result = nl.run(env, cfg, inputs.items, &stdout.interface, .{
        .context = @constCast(&ctx),
        .func = report,
    }) catch |e| switch (e) {
        error.OutOfMemory => return oom(ctx),
        error.WriteFailed => {
            cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
            cli.writeErrorWarn(ctx);
            return 1;
        },
    };
    return if (result.failed) 1 else 0;
}

fn report(context: ?*anyopaque, ev: nl.Event) void {
    const ctx: *const cli.Context = @ptrCast(@alignCast(context.?));
    if (ev.err == error.LineNumberOverflow) return cli.warn(ctx.*, "line number overflow", .{});
    if (ev.err == error.OutOfMemory) return cli.warn(ctx.*, "memory exhausted", .{});
    cli.warn(ctx.*, "{f}: {s}", .{ cli.quoteName(ctx.*, ev.name), cli.errText(ev.err) });
}

const Patterns = struct {
    header: ?nl.Pattern = null,
    body: ?nl.Pattern = null,
    footer: ?nl.Pattern = null,

    fn deinit(p: *Patterns, gpa: std.mem.Allocator) void {
        if (p.header) |*x| x.deinit(gpa);
        if (p.body) |*x| x.deinit(gpa);
        if (p.footer) |*x| x.deinit(gpa);
    }
};

/// STYLE for one section; the last one given wins.
fn parseStyle(ctx: cli.Context, val: []const u8, what: []const u8, style: *nl.Style, pattern: *?nl.Pattern) bool {
    if (val.len > 0) switch (val[0]) {
        'a', 't', 'n' => {
            if (pattern.*) |*p| p.deinit(ctx.gpa);
            pattern.* = null;
            style.* = switch (val[0]) {
                'a' => .all,
                't' => .text,
                else => .none,
            };
            return true;
        },
        'p' => {
            const compiled = nl.Pattern.compile(ctx.gpa, val[1..]) catch |e| {
                if (e == error.OutOfMemory) {
                    _ = oom(ctx);
                } else {
                    cli.warn(ctx, "{s}", .{if (std.mem.eql(u8, val[1..], "[")) "Invalid regular expression" else posixre.diagnose(val[1..])});
                }
                return false;
            };
            if (pattern.*) |*p| p.deinit(ctx.gpa);
            pattern.* = compiled;
            return true;
        },
        else => {},
    };
    cli.warn(ctx, "invalid {s} numbering style: {f}\nTry '{s} --help' for more information.", .{ what, cli.quoteArg(ctx, val), ctx.name });
    return false;
}

fn parseInt(ctx: cli.Context, val: []const u8, what: []const u8) ?i64 {
    return numparse.parseInt(i64, val, 10) catch |e| {
        cli.warn(ctx, "invalid {s}: {f}{s}", .{ what, cli.quoteArg(ctx, val), if (e == error.Overflow) ": Value too large for defined data type" else "" });
        return null;
    };
}

fn setOption(ctx: cli.Context, cfg: *nl.Options, patterns: *Patterns, letter: u8, val: []const u8) bool {
    switch (letter) {
        'b' => return parseStyle(ctx, val, "body", &cfg.body, &patterns.body),
        'h' => return parseStyle(ctx, val, "header", &cfg.header, &patterns.header),
        'f' => return parseStyle(ctx, val, "footer", &cfg.footer, &patterns.footer),
        'd' => {
            // A single character is followed by the default ':' (resolved in main).
            cfg.delimiter = val;
        },
        'i' => cfg.increment = parseInt(ctx, val, "line number increment") orelse return false,
        'v' => cfg.start = parseInt(ctx, val, "starting line number") orelse return false,
        'l' => {
            // A group too large to be counted is one that is never filled.
            const v = numparse.parseInt(u64, val, 10) catch |e| if (e == error.Overflow and val[0] != '-') std.math.maxInt(u64) else {
                cli.warn(ctx, "invalid line number of blank lines: {f}{s}", .{ cli.quoteArg(ctx, val), rangeSuffix(val) });
                return false;
            };
            cfg.join_blank = v;
        },
        'w' => {
            const v = numparse.parseInt(usize, val, 10) catch {
                cli.warn(ctx, "invalid line number field width: {f}{s}", .{ cli.quoteArg(ctx, val), rangeSuffix(val) });
                return false;
            };
            if (v == 0) {
                cli.warn(ctx, "invalid line number field width: {f}: Numerical result out of range", .{cli.quoteArg(ctx, val)});
                return false;
            }
            if (v > std.math.maxInt(i32)) {
                cli.warn(ctx, "invalid line number field width: {f}: Value too large for defined data type", .{cli.quoteArg(ctx, val)});
                return false;
            }
            cfg.width = v;
        },
        'n' => {
            if (std.mem.eql(u8, val, "ln")) cfg.format = .ln else if (std.mem.eql(u8, val, "rn")) cfg.format = .rn else if (std.mem.eql(u8, val, "rz")) cfg.format = .rz else {
                cli.warn(ctx, "invalid line numbering format: {f}\nTry '{s} --help' for more information.", .{ cli.quoteArg(ctx, val), ctx.name });
                return false;
            }
        },
        's' => cfg.separator = val,
        else => unreachable,
    }
    return true;
}

/// GNU says "Numerical result out of range" for numbers that are well formed
/// but negative or too large for an unsigned option.
fn rangeSuffix(val: []const u8) []const u8 {
    _ = numparse.parseInt(i128, val, 10) catch return "";
    return ": Numerical result out of range";
}

fn oom(ctx: cli.Context) u8 {
    cli.warn(ctx, "memory exhausted", .{});
    return 1;
}

fn help(ctx: cli.Context) u8 {
    return if (cli.writeStdout(ctx.io, "Usage: nl [OPTION]... [FILE]...\n" ++
        "Write each FILE to standard output, with line numbers added.\n\n" ++
        "  -b, --body-numbering=STYLE      use STYLE for numbering body lines\n" ++
        "  -d, --section-delimiter=CC      use CC for logical page delimiters\n" ++
        "  -f, --footer-numbering=STYLE    use STYLE for numbering footer lines\n" ++
        "  -h, --header-numbering=STYLE    use STYLE for numbering header lines\n" ++
        "  -i, --line-increment=NUMBER     line number increment at each line\n" ++
        "  -l, --join-blank-lines=NUMBER   group of NUMBER empty lines counted as one\n" ++
        "  -n, --number-format=FORMAT      insert line numbers according to FORMAT\n" ++
        "  -p, --no-renumber               do not reset line numbers for each section\n" ++
        "  -s, --number-separator=STRING   add STRING after (possible) line number\n" ++
        "  -v, --starting-line-number=NUMBER  first line number for each section\n" ++
        "  -w, --number-width=NUMBER       use NUMBER columns for line numbers\n" ++
        "      --help        display this help and exit\n" ++
        "      --version     output version information and exit\n\n" ++
        "STYLE is one of: a (all lines), t (non-empty lines), n (no lines),\n" ++
        "pBRE (lines matching the basic regular expression BRE).\n" ++
        "FORMAT is one of: ln (left justified), rn (right justified), rz (zero filled).\n")) 0 else 1;
}
