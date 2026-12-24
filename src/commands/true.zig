// SPDX-License-Identifier: GPL-3.0-or-later
//! true: thin wrapper over `util_core.true` (decision 0004). Ignores all
//! arguments except a sole --help or --version.

const cli = @import("../cli.zig");
const help_text = @embedFile("../help/true.txt");
const lib = @import("../lib/true.zig");

pub const exit_status: u8 = lib.exit_status;

pub fn main(ctx: cli.Context) u8 {
    var written = true;
    if (cli.soleArg(ctx.args, "--help")) {
        written = cli.writeStdout(ctx.io, help_text ++ "\n");
    } else if (cli.soleArg(ctx.args, "--version")) {
        written = cli.printVersion(ctx);
    }
    // A help text that could not be written is a failure, as in GNU.
    return if (written) lib.run(.{}) else 1;
}
