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
const builtin = @import("builtin");

// Phase 1 modules (v0.1.0)
pub const term = @import("term.zig");
pub const color = @import("color.zig");
pub const arg = @import("arg.zig");
pub const env = @import("env.zig");

// Phase 2 modules (v0.2.0)
pub const repl = @import("repl.zig");
pub const progress = @import("progress.zig");
pub const fmt = @import("fmt.zig");

// Phase 3+ modules (v0.3.0+)
pub const tui = @import("tui/tui.zig");

// Post-v1.0 modules (v1.1.0 — Accessibility & Internationalization)
pub const unicode = @import("unicode.zig");
pub const bidi = @import("bidi.zig");

// v2.5.0 — iTerm2 Protocol & Unicode Grapheme Support
pub const grapheme = @import("grapheme.zig");

// v1.14.0 — Performance & Memory Optimization
pub const profiler = @import("profiler.zig");

// Convenient re-exports from tui submodules
pub const Buffer = tui.buffer.Buffer;
pub const Cell = tui.buffer.Cell;
pub const Color = tui.style.Color;
pub const layout = tui.layout;
pub const Rect = tui.layout.Rect;
pub const Style = tui.style.Style;
pub const widgets = tui.widgets;
pub const Viewport = tui.viewport.Viewport;

test {
    // Pull in all module tests
    std.testing.refAllDecls(@This());
}
