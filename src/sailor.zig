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
pub const KanbanBoard = tui.widgets.KanbanBoard;
pub const kanban = tui.widgets.kanban;
pub const BracketViewer = tui.widgets.BracketViewer;
pub const bracket_viewer = tui.widgets.bracket_viewer;
pub const ActivityFeed = tui.widgets.ActivityFeed;
pub const activity_feed = tui.widgets.activity_feed;
pub const gantt = tui.widgets.gantt;
pub const FlowChart = tui.widgets.FlowChart;
pub const FlowNode = tui.widgets.FlowNode;
pub const FlowEdge = tui.widgets.FlowEdge;
pub const NodeKind = tui.widgets.NodeKind;
pub const RadarChart = tui.widgets.RadarChart;
pub const RadarSeries = tui.widgets.RadarSeries;
pub const radar_chart = tui.widgets.radar_chart;
pub const HexEditor = tui.widgets.HexEditor;
pub const hex_editor = tui.widgets.hex_editor;
pub const Treemap = tui.widgets.Treemap;
pub const TreemapItem = tui.widgets.TreemapItem;
pub const treemap = tui.widgets.treemap;
pub const MatrixView = tui.widgets.MatrixView;
pub const matrix_view = tui.widgets.matrix_view;
pub const BubbleChart = tui.widgets.BubbleChart;
pub const Bubble = tui.widgets.Bubble;
pub const bubble_chart = tui.widgets.bubble_chart;
pub const ChordDiagram = tui.widgets.ChordDiagram;
pub const chord_diagram = tui.widgets.chord_diagram;
pub const WaterfallChart = tui.widgets.WaterfallChart;
pub const WaterfallBar = tui.widgets.WaterfallBar;
pub const WaterfallKind = tui.widgets.WaterfallKind;
pub const waterfall_chart = tui.widgets.waterfall_chart;
pub const FunnelChart = tui.widgets.FunnelChart;
pub const FunnelStage = tui.widgets.FunnelStage;
pub const funnel_chart = tui.widgets.funnel_chart;
pub const DotPlot = tui.widgets.DotPlot;
pub const DotPlotItem = tui.widgets.DotPlotItem;
pub const dot_plot = tui.widgets.dot_plot;

pub const RadialBar = tui.widgets.RadialBar;
pub const RadialArc = tui.widgets.RadialArc;
pub const radial_bar = tui.widgets.radial_bar;
pub const StreamGraph = tui.widgets.StreamGraph;
pub const StreamLayer = tui.widgets.StreamLayer;
pub const stream_graph = tui.widgets.stream_graph;
pub const ViolinPlot = tui.widgets.ViolinPlot;
pub const ViolinSeries = tui.widgets.ViolinSeries;
pub const violin_plot = tui.widgets.violin_plot;
pub const SunburstChart = tui.widgets.SunburstChart;
pub const SunburstNode = tui.widgets.SunburstNode;
pub const sunburst_chart = tui.widgets.sunburst_chart;
pub const BoxPlot = tui.widgets.BoxPlot;
pub const BoxPlotSeries = tui.widgets.BoxPlotSeries;
pub const FiveNumberSummary = tui.widgets.FiveNumberSummary;
pub const box_plot = tui.widgets.box_plot;

pub const Viewport = tui.viewport.Viewport;

// Convenient re-exports from event system

// v2.21.0 — App Shell, Status Line & Keybindings

test {
    // Pull in all module tests
    std.testing.refAllDecls(@This());
}
