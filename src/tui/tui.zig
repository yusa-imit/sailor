//! TUI Framework Core Module
//!
//! Full-screen terminal user interface framework with:
//! - Double-buffered rendering
//! - Constraint-based layout system
//! - Composable widget architecture
//! - Event handling (keyboard, mouse, resize)

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const term_mod = @import("../term.zig");

pub const style = @import("style.zig");
pub const buffer = @import("buffer.zig");
pub const layout = @import("layout.zig");
pub const symbols = @import("symbols.zig");
pub const theme = @import("theme.zig");
pub const flexbox = @import("flexbox.zig");
pub const viewport = @import("viewport.zig");

// v1.10.0+ — Mouse & Gamepad Input
pub const mouse = @import("mouse.zig");

// v1.5.0+ — State Management & Testing
pub const test_utils = @import("test_utils.zig");

// v1.8.0+ — Network & Async Integration
pub const async_loop = @import("async_loop.zig");
pub const input = @import("input.zig");

// v1.22.0+ — Line Breaking & Hyphenation
pub const line_iter = @import("line_iter.zig");
pub const wrap = @import("wrap.zig");

// Phase 4+ widgets
pub const widgets = struct {
    pub const Block = @import("widgets/block.zig").Block;
    pub const Borders = @import("widgets/block.zig").Borders;
    pub const TitlePosition = @import("widgets/block.zig").TitlePosition;
    pub const Paragraph = @import("widgets/paragraph.zig").Paragraph;
    pub const Alignment = @import("widgets/paragraph.zig").Alignment;
    pub const Wrap = @import("widgets/paragraph.zig").Wrap;
    pub const List = @import("widgets/list.zig").List;
    pub const Table = @import("widgets/table.zig").Table;
    pub const Column = @import("widgets/table.zig").Column;
    pub const ColumnWidth = @import("widgets/table.zig").ColumnWidth;
    pub const Input = @import("widgets/input.zig").Input;
    pub const Tabs = @import("widgets/tabs.zig").Tabs;
    pub const StatusBar = @import("widgets/statusbar.zig").StatusBar;
    pub const Gauge = @import("widgets/gauge.zig").Gauge;
    pub const Row = @import("widgets/table.zig").Row;

    // Phase 5 widgets
    pub const Tree = @import("widgets/tree.zig").Tree;
    pub const TreeNode = @import("widgets/tree.zig").TreeNode;
    pub const TextArea = @import("widgets/textarea.zig").TextArea;
    pub const Sparkline = @import("widgets/sparkline.zig").Sparkline;
    pub const BarChart = @import("widgets/barchart.zig").BarChart;
    pub const Bar = @import("widgets/barchart.zig").BarChart.Bar;
    pub const LineChart = @import("widgets/linechart.zig").LineChart;
    pub const Series = @import("widgets/linechart.zig").LineChart.Series;
    pub const Canvas = @import("widgets/canvas.zig").Canvas;
    pub const Dialog = @import("widgets/dialog.zig").Dialog;
    pub const Popup = @import("widgets/popup.zig").Popup;
    pub const Notification = @import("widgets/notification.zig").Notification;
    pub const NotificationLevel = @import("widgets/notification.zig").Level;
    pub const NotificationPosition = @import("widgets/notification.zig").Position;

    // Phase 6+ widgets (v1.2.0+)
    pub const ScrollView = @import("widgets/scrollview.zig").ScrollView;

    // v1.4.0+ widgets (Advanced Input & Forms)
    pub const Select = @import("widgets/select.zig").Select;
    pub const Checkbox = @import("widgets/checkbox.zig").Checkbox;
    pub const CheckboxGroup = @import("widgets/checkbox.zig").CheckboxGroup;
    pub const RadioGroup = @import("widgets/radio.zig").RadioGroup;

    // v1.6.0+ widgets (Data Visualization & Advanced Charts)
    pub const ScatterPlot = @import("widgets/scatterplot.zig").ScatterPlot;
    pub const Point = @import("widgets/scatterplot.zig").ScatterPlot.Point;
    pub const Histogram = @import("widgets/histogram.zig").Histogram;
    pub const Bin = @import("widgets/histogram.zig").Histogram.Bin;
    pub const Orientation = @import("widgets/histogram.zig").Histogram.Orientation;
    pub const TimeSeriesChart = @import("widgets/timeseries.zig").TimeSeriesChart;
    pub const TimeFormat = @import("widgets/timeseries.zig").TimeSeriesChart.TimeFormat;

    // v1.8.0+ widgets (Network & Async Integration)
    pub const LogViewer = @import("widgets/logviewer.zig").LogViewer;
    pub const LogLevel = @import("widgets/logviewer.zig").LogLevel;
    pub const LogEntry = @import("widgets/logviewer.zig").LogEntry;

    // v1.17.0+ widgets (Advanced UI Components)
    pub const Menu = @import("widgets/menu.zig").Menu;
    pub const MenuItem = Menu.MenuItem;

    // v1.33.0+ widgets (Specialized Widgets & Components)
    pub const Tooltip = @import("widgets/tooltip.zig").Tooltip;
    pub const TooltipPosition = @import("widgets/tooltip.zig").Position;
    pub const TooltipTrigger = @import("widgets/tooltip.zig").Trigger;

    // v2.19.0 — Scrollbar & Breadcrumb (Simple API)
    pub const Scrollbar = @import("widgets/scrollbar.zig").Scrollbar;
    pub const ScrollbarOrientation = @import("widgets/scrollbar.zig").Orientation;

    // v2.45.0 — KeyValueViewer Widget
    pub const KeyValueViewer = @import("widgets/keyvalue_viewer.zig").KeyValueViewer;

    // v2.46.0 — Spinner Widget
    pub const Spinner = @import("widgets/spinner.zig").Spinner;

    // v2.56.0 — MiniMap Widget
    pub const MiniMap = @import("widgets/minimap.zig").MiniMap;
};

// Export commonly used types
pub const Alignment = @import("widgets/paragraph.zig").Alignment;
pub const Color = style.Color;
pub const Style = style.Style;
pub const Span = style.Span;
pub const Line = style.Line;
pub const SpanBuilder = style.SpanBuilder;
pub const LineBuilder = style.LineBuilder;
pub const Buffer = buffer.Buffer;
pub const Cell = buffer.Cell;
pub const Rect = layout.Rect;

// v2.45.0 — KeyValueViewer Widget (top-level export)
pub const KeyValueViewer = @import("widgets/keyvalue_viewer.zig").KeyValueViewer;

// v2.46.0 — Spinner Widget (top-level export)
pub const Spinner = @import("widgets/spinner.zig").Spinner;

// v2.56.0 — MiniMap Widget (top-level export)
pub const MiniMap = @import("widgets/minimap.zig").MiniMap;

pub const Constraint = layout.Constraint;
pub const Direction = layout.Direction;
pub const BoxSet = symbols.BoxSet;
pub const Theme = theme.Theme;

// Export performance types (v1.3.0)

// Export performance types (v1.14.0)
pub const Viewport = viewport.Viewport;

// Export async types (v1.8.0)
pub const AsyncEventLoop = async_loop.AsyncEventLoop;
pub const TaskHandle = async_loop.TaskHandle;
pub const TaskState = async_loop.TaskState;
pub const PollMode = async_loop.PollMode;

// Export mouse types (v1.10.0)
pub const MouseEvent = mouse.MouseEvent;
pub const MouseButton = mouse.MouseButton;
pub const MouseEventType = mouse.MouseEventType;
pub const MouseTrackingMode = mouse.TrackingMode;
pub const DoubleClickDetector = mouse.DoubleClickDetector;

// Export mouse interaction traits (v1.10.0)

// Export app shell & keybinding types (v2.21.0)

// Export blur/transparency types (v1.11.0)

/// The screen: what is on it, and the frame that comes next.
pub const Terminal = struct {
    width: u16,
    height: u16,
    current: Buffer,
    previous: Buffer,
    allocator: Allocator,

    /// Initialize terminal
    pub fn init(allocator: Allocator) !Terminal {
        const term_size = try term_mod.getSize();
        const width = @min(term_size.cols, std.math.maxInt(u16));
        const height = @min(term_size.rows, std.math.maxInt(u16));
        return initSize(allocator, @intCast(width), @intCast(height));
    }

    /// For a part of the terminal, or without one.
    pub fn initSize(allocator: Allocator, width: u16, height: u16) !Terminal {
        var current = try Buffer.init(allocator, width, height);
        errdefer current.deinit();
        const previous = try Buffer.init(allocator, width, height);
        return .{
            .width = width,
            .height = height,
            .current = current,
            .previous = previous,
            .allocator = allocator,
        };
    }

    /// Clean up
    pub fn deinit(self: *Terminal) void {
        self.current.deinit();
        self.previous.deinit();
    }

    /// Takes the size that the screen has now. Call it before `draw`.
    pub fn fit(self: *Terminal, writer: *std.Io.Writer) !void {
        const term_size = try term_mod.getSize();
        const limit = std.math.maxInt(u16);
        const width: u16 = @intCast(@min(term_size.cols, limit));
        const height: u16 = @intCast(@min(term_size.rows, limit));
        try self.resize(writer, width, height);
    }

    /// Clears the screen, so that the next `draw` writes all of it, unless the size is the same.
    pub fn resize(self: *Terminal, writer: *std.Io.Writer, width: u16, height: u16) !void {
        if (width == self.width and height == self.height) return;
        const resized = try initSize(self.allocator, width, height);
        self.deinit();
        self.* = resized;
        try writer.writeAll("\x1b[2J");
    }

    /// Get terminal size as Rect
    pub fn size(self: Terminal) Rect {
        return Rect{ .x = 0, .y = 0, .width = self.width, .height = self.height };
    }

    /// Clear terminal
    pub fn clear(self: *Terminal) void {
        self.current.clear();
    }

    /// Lets `render` draw a whole frame, and writes to `writer` what is not on the screen yet. The
    /// first frame expects an empty screen.
    pub fn draw(
        self: *Terminal,
        writer: *std.Io.Writer,
        context: anytype,
        render: fn (@TypeOf(context), *Frame) anyerror!void,
    ) !void {
        self.current.clear();
        var frame: Frame = .{ .buffer = &self.current, .area = self.size() };
        try render(context, &frame);

        const ops = try buffer.diff(self.allocator, self.previous, self.current);
        defer self.allocator.free(ops);
        try buffer.renderDiff(ops, writer);
        try writer.flush();
        std.mem.swap(Buffer, &self.current, &self.previous);
    }
};

/// Frame represents a drawing context
pub const Frame = struct {
    buffer: *Buffer,
    area: Rect,

    /// Set string at position within frame area
    pub fn setString(self: *Frame, x: u16, y: u16, str: []const u8, style_val: Style) void {
        const abs_x = self.area.x + x;
        const abs_y = self.area.y + y;
        self.buffer.setString(abs_x, abs_y, str, style_val);
    }

    /// Fill area with character and style
    pub fn fill(self: *Frame, area: Rect, char: u21, style_val: Style) void {
        const abs_area = Rect{ .x = self.area.x + area.x, .y = self.area.y + area.y, .width = area.width, .height = area.height };
        self.buffer.fill(abs_area, char, style_val);
    }
};

/// Keyboard event
pub const KeyEvent = struct {
    code: KeyCode,
    modifiers: Modifiers = .{},
};

/// Key codes
pub const KeyCode = union(enum) {
    /// The character that it types.
    char: u21,
    enter,
    backspace,
    tab,
    esc,
    up,
    down,
    left,
    right,
    home,
    end,
    page_up,
    page_down,
    delete,
    insert,
    f: u8, // F1-F12
};

/// Keyboard modifiers
pub const Modifiers = struct {
    ctrl: bool = false,
    alt: bool = false,
    shift: bool = false,
};

/// Terminal events
pub const Event = union(enum) {
    key: KeyEvent,
    resize: struct { width: u16, height: u16 },
    mouse: mouse.MouseEvent,
};

// ============================================================================
// Tests
// ============================================================================

test "Terminal init and size" {
    if (!try term_mod.isatty(std.testing.io, std.Io.File.stdout())) return error.SkipZigTest;

    var term = try Terminal.init(std.testing.allocator);
    defer term.deinit();

    const rect = term.size();
    try std.testing.expect(rect.width > 0);
    try std.testing.expect(rect.height > 0);
}

test "Terminal clear" {
    if (!try term_mod.isatty(std.testing.io, std.Io.File.stdout())) return error.SkipZigTest;

    var term = try Terminal.init(std.testing.allocator);
    defer term.deinit();

    term.current.set(5, 5, .{ .char = 'X', .style = .{} });
    term.clear();

    const cell = term.current.getConst(5, 5).?;
    try std.testing.expectEqual(' ', cell.char);
}

test "Terminal.draw writes what has changed" {
    var terminal = try Terminal.initSize(std.testing.allocator, 10, 2);
    defer terminal.deinit();
    const render = struct {
        fn render(text: []const u8, frame: *Frame) anyerror!void {
            frame.setString(1, 1, text, .{});
        }
    }.render;

    const cases = [_][2][]const u8{
        .{ "abc", "\x1b[2;2Habc" },
        .{ "abd", "\x1b[2;4Hd" },
        .{ "abd", "" },
        // What is not drawn again goes away.
        .{ "a", "\x1b[2;3H  " },
    };
    for (cases) |case| {
        const text, const expected = case;
        var out: [64]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&out);
        try terminal.draw(&writer, text, render);
        try std.testing.expectEqualStrings(expected, writer.buffered());
    }
}

test "Terminal.resize clears the screen once" {
    var terminal = try Terminal.initSize(std.testing.allocator, 10, 2);
    defer terminal.deinit();
    const render = struct {
        fn render(text: []const u8, frame: *Frame) anyerror!void {
            frame.setString(frame.area.width - 1, 0, text, .{});
        }
    }.render;

    const cases = [_]struct { u16, []const u8 }{
        .{ 10, "\x1b[1;10Hx" },
        .{ 10, "" },
        // The terminal can have moved everything, so all of it is written again.
        .{ 4, "\x1b[2J\x1b[1;4Hx" },
        .{ 4, "" },
    };
    for (cases) |case| {
        const width, const expected = case;
        var out: [64]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&out);
        try terminal.resize(&writer, width, 2);
        try terminal.draw(&writer, @as([]const u8, "x"), render);
        try std.testing.expectEqualStrings(expected, writer.buffered());
    }
}

test "Frame setString" {
    var buf = try Buffer.init(std.testing.allocator, 20, 10);
    defer buf.deinit();

    var frame = Frame{
        .buffer = &buf,
        .area = Rect{ .x = 2, .y = 2, .width = 15, .height = 8 },
    };

    frame.setString(0, 0, "Test", .{});

    try std.testing.expectEqual('T', buf.get(2, 2).?.char);
    try std.testing.expectEqual('e', buf.get(3, 2).?.char);
}

test "Frame fill" {
    var buf = try Buffer.init(std.testing.allocator, 20, 10);
    defer buf.deinit();

    var frame = Frame{
        .buffer = &buf,
        .area = Rect{ .x = 5, .y = 5, .width = 10, .height = 5 },
    };

    frame.fill(Rect{ .x = 0, .y = 0, .width = 3, .height = 2 }, 'X', .{});

    try std.testing.expectEqual('X', buf.get(5, 5).?.char);
    try std.testing.expectEqual('X', buf.get(7, 6).?.char);
    try std.testing.expectEqual(' ', buf.get(10, 5).?.char);
}

test "KeyCode enum" {
    const key1: KeyCode = .{ .char = 'a' };
    const key2: KeyCode = .enter;
    const key3: KeyCode = .{ .f = 1 };

    try std.testing.expectEqual('a', key1.char);
    try std.testing.expectEqual(KeyCode.enter, key2);
    try std.testing.expectEqual(1, key3.f);
}

test "Event union" {
    const ev1 = Event{ .key = .{ .code = .{ .char = 'x' } } };
    const ev2 = Event{ .resize = .{ .width = 80, .height = 24 } };

    try std.testing.expectEqual('x', ev1.key.code.char);
    try std.testing.expectEqual(80, ev2.resize.width);
}

test {
    std.testing.refAllDecls(@This());
    // Pull in widget tests
    _ = @import("widgets/block.zig");
    _ = @import("widgets/paragraph.zig");
    _ = @import("widgets/list.zig");
    _ = @import("widgets/table.zig");
    _ = @import("widgets/tooltip.zig");
    _ = @import("widgets/notification.zig");
    // Widgets that were once orphaned (never analysed by any test root)
    _ = @import("widgets/dialog.zig");
    _ = @import("widgets/scrollbar.zig");
    _ = @import("widgets/statusbar.zig");
    _ = @import("widgets/popup.zig");
    _ = @import("widgets/scrollview.zig");
    _ = @import("widgets/tabs.zig");
    _ = @import("widgets/canvas.zig");
    _ = @import("widgets/sparkline.zig");
    _ = @import("widgets/checkbox.zig");
    _ = @import("widgets/radio.zig");
    _ = @import("widgets/histogram.zig");
    _ = @import("widgets/input.zig");
    _ = @import("widgets/barchart.zig");
    _ = @import("widgets/select.zig");
    _ = @import("widgets/tree.zig");
    _ = @import("widgets/scatterplot.zig");
    _ = @import("widgets/timeseries.zig");
    _ = @import("widgets/linechart.zig");
    _ = @import("widgets/menu.zig");
    _ = @import("widgets/textarea.zig");
}
