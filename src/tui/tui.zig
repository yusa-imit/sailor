//! Programs that fill the screen: `layout` divides it, `widgets` draw into a `Buffer`, `Terminal`
//! writes what has changed, and `Events` gives the keys.

const std = @import("std");
const Allocator = std.mem.Allocator;
const getSize = @import("../term.zig").getSize;

pub const buffer = @import("buffer.zig");
pub const input = @import("input.zig");
pub const layout = @import("layout.zig");
pub const line_iter = @import("line_iter.zig");
pub const mouse = @import("mouse.zig");
pub const wrap = @import("wrap.zig");

/// What a program draws. What belongs to one alone is in it, as `Table.Column` is.
pub const widgets = struct {
    pub const BarChart = @import("widgets/barchart.zig").BarChart;
    pub const Block = @import("widgets/block.zig").Block;
    pub const Canvas = @import("widgets/canvas.zig").Canvas;
    pub const Checkbox = @import("widgets/checkbox.zig").Checkbox;
    pub const CheckboxGroup = @import("widgets/checkbox.zig").CheckboxGroup;
    pub const Dialog = @import("widgets/dialog.zig").Dialog;
    pub const Gauge = @import("widgets/gauge.zig").Gauge;
    pub const Histogram = @import("widgets/histogram.zig").Histogram;
    pub const Input = @import("widgets/input.zig").Input;
    pub const KeyValueViewer = @import("widgets/keyvalue_viewer.zig").KeyValueViewer;
    pub const LineChart = @import("widgets/linechart.zig").LineChart;
    pub const List = @import("widgets/list.zig").List;
    pub const LogViewer = @import("widgets/logviewer.zig").LogViewer;
    pub const Menu = @import("widgets/menu.zig").Menu;
    pub const MiniMap = @import("widgets/minimap.zig").MiniMap;
    pub const Notification = @import("widgets/notification.zig").Notification;
    pub const Paragraph = @import("widgets/paragraph.zig").Paragraph;
    pub const Popup = @import("widgets/popup.zig").Popup;
    pub const RadioGroup = @import("widgets/radio.zig").RadioGroup;
    pub const ScatterPlot = @import("widgets/scatterplot.zig").ScatterPlot;
    pub const ScrollView = @import("widgets/scrollview.zig").ScrollView;
    pub const Scrollbar = @import("widgets/scrollbar.zig").Scrollbar;
    pub const Select = @import("widgets/select.zig").Select;
    pub const Sparkline = @import("widgets/sparkline.zig").Sparkline;
    pub const Spinner = @import("widgets/spinner.zig").Spinner;
    pub const StatusBar = @import("widgets/statusbar.zig").StatusBar;
    pub const Table = @import("widgets/table.zig").Table;
    pub const Tabs = @import("widgets/tabs.zig").Tabs;
    pub const TextArea = @import("widgets/textarea.zig").TextArea;
    pub const TimeSeriesChart = @import("widgets/timeseries.zig").TimeSeriesChart;
    pub const Tooltip = @import("widgets/tooltip.zig").Tooltip;
    pub const Tree = @import("widgets/tree.zig").Tree;
};

// What nearly every program needs has a short name.
pub const Buffer = buffer.Buffer;
pub const Cell = buffer.Cell;
pub const Color = @import("../color.zig").Color;
pub const Constraint = layout.Constraint;
pub const Events = @import("events.zig").Events;
pub const FlexBox = @import("flexbox.zig").FlexBox;
pub const Line = @import("text.zig").Line;
pub const Rect = layout.Rect;
pub const Span = @import("text.zig").Span;
pub const Style = @import("../color.zig").Style;
pub const Theme = @import("theme.zig").Theme;

/// The screen: what is on it, and the frame that comes next.
pub const Terminal = struct {
    width: u16,
    height: u16,
    current: Buffer,
    previous: Buffer,
    allocator: Allocator,

    /// Initialize terminal
    pub fn init(allocator: Allocator) !Terminal {
        const now = try getSize();
        return initSize(allocator, now.cols, now.rows);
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
        const now = try getSize();
        try self.resize(writer, now.cols, now.rows);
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

        try self.current.writeChanges(self.previous, writer);
        try writer.flush();
        std.mem.swap(Buffer, &self.current, &self.previous);
    }
};

/// Where a frame is drawn: all of `area`.
pub const Frame = struct {
    buffer: *Buffer,
    area: Rect,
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
    if (!try std.Io.File.stdout().isTty(std.testing.io)) return error.SkipZigTest;

    var term = try Terminal.init(std.testing.allocator);
    defer term.deinit();

    const rect = term.size();
    try std.testing.expect(rect.width > 0);
    try std.testing.expect(rect.height > 0);
}

test "Terminal.draw writes what has changed" {
    var terminal = try Terminal.initSize(std.testing.allocator, 10, 2);
    defer terminal.deinit();
    const render = struct {
        fn render(text: []const u8, frame: *Frame) anyerror!void {
            frame.buffer.setString(1, 1, text, .{});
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
            frame.buffer.setString(frame.area.width - 1, 0, text, .{});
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

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(widgets);
}
