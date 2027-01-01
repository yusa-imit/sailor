//! sailor — Zig TUI framework & CLI toolkit
//!
//! Composable modules for building interactive terminal applications.
//! Each module is independently usable.
//!
//! ## Modules
//!
//! - `term`     — Terminal backend (raw mode, key reading, TTY detection)
//! - `color`    — Styled output (ANSI codes, 256/truecolor, NO_COLOR)
//! - `arg`      — Argument parser (flags, subcommands, help generation)
//! - `repl`     — Interactive REPL (line editing, history, completion)
//! - `progress` — Progress indicators (bar, spinner, multi-progress)
//! - `fmt`      — Result formatting (table, JSON, CSV)
//! - `tui`      — Full-screen TUI framework (layout, widgets, double buffering)

const std = @import("std");

pub const arg = @import("arg.zig");
pub const bidi = @import("bidi.zig");
pub const color = @import("color.zig");
pub const env = @import("env.zig");
pub const fmt = @import("fmt.zig");
pub const grapheme = @import("grapheme.zig");
pub const profiler = @import("profiler.zig");
pub const progress = @import("progress.zig");
pub const repl = @import("repl.zig");
pub const term = @import("term.zig");
pub const tui = @import("tui/tui.zig");
pub const unicode = @import("unicode.zig");

test {
    std.testing.refAllDecls(@This());
}
