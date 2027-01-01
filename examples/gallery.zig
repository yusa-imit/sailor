//! All widgets, on five pages.
//!
//! Run with: zig build example-gallery && zig-out/bin/gallery

const std = @import("std");
const Allocator = std.mem.Allocator;
const sailor = @import("sailor");
const tui = sailor.tui;
const w = tui.widgets;
const Buffer = tui.Buffer;
const Rect = tui.Rect;
const Style = tui.Style;

const dim: Style = .{ .dim = true };
const marked: Style = .{ .reverse = true };

pub const App = struct {
    /// What is drawn lives as long as its frame.
    arena: std.heap.ArenaAllocator,
    page: usize = 0,
    /// What is selected in each of the lists.
    selected: usize = 1,
    typed: std.ArrayList(u8) = .empty,
    /// How often it was drawn.
    frame: usize = 0,
    is_done: bool = false,

    pub const pages = [_][]const u8{ "Choose", "Text", "Numbers", "Bars", "Above" };

    pub fn init(gpa: Allocator) App {
        return .{ .arena = .init(gpa) };
    }

    pub fn deinit(self: *App) void {
        self.typed.deinit(self.arena.child_allocator);
        self.arena.deinit();
    }

    pub fn handle(self: *App, event: tui.Event) !void {
        if (event != .key) return;
        switch (event.key.code) {
            .esc => self.is_done = true,
            .right, .tab => self.page = (self.page + 1) % pages.len,
            .left => self.page = (self.page + pages.len - 1) % pages.len,
            .down => self.selected += 1,
            .up => self.selected -|= 1,
            .backspace => {
                // A letter of several bytes goes as a whole.
                while (self.typed.pop()) |byte| if (byte & 0xc0 != 0x80) break;
            },
            .char => |char| {
                // In raw mode Ctrl+C is a key like the others.
                if (char == 'c' and event.key.modifiers.ctrl) self.is_done = true;
                if (event.key.modifiers.ctrl) return;
                try self.typed.print(self.arena.child_allocator, "{u}", .{char});
            },
            else => {},
        }
    }

    pub fn draw(self: *App, frame: *tui.Frame) anyerror!void {
        _ = self.arena.reset(.retain_capacity);
        self.frame += 1;
        const arena = self.arena.allocator();
        const parts = try tui.layout.split(arena, .vertical, frame.area, &.{
            .{ .length = 1 },
            .{ .min = 1 },
            .{ .length = 1 },
        });
        const tabs: w.Tabs = .{ .titles = &pages, .selected = self.page };
        tabs.render(frame.buffer, parts[0]);
        switch (self.page) {
            0 => try self.drawLists(arena, frame.buffer, parts[1]),
            1 => try self.drawTexts(arena, frame.buffer, parts[1]),
            2 => try self.drawCharts(arena, frame.buffer, parts[1]),
            3 => try self.drawBars(arena, frame.buffer, parts[1]),
            else => self.drawAbove(frame.buffer, parts[1]),
        }
        const status: w.StatusBar = .{
            .left = &.{.{ .content = " ←→ page  ↑↓ select" }},
            .right = &.{.{ .content = "Esc leaves " }},
        };
        status.render(frame.buffer, parts[2]);
    }

    fn drawLists(self: *App, arena: Allocator, buffer: *Buffer, area: Rect) !void {
        const fruits: []const []const u8 = &.{ "apple", "banana", "cherry", "date", "elderberry" };
        const row = self.selected % fruits.len;
        var checked: [5]bool = @splat(false);
        checked[row] = true;
        try drawAll(arena, buffer, area, 3, .{
            w.List{ .items = fruits, .selected = row, .selected_style = marked },
            w.Table{
                .columns = &.{
                    .{ .title = "fruit", .width = .{ .min = 6 } },
                    .{ .title = "price", .width = .{ .fixed = 5 }, .alignment = .right },
                },
                .rows = &.{
                    &.{ "apple", "0.20" }, &.{ "banana", "0.25" },     &.{ "cherry", "0.05" },
                    &.{ "date", "0.15" },  &.{ "elderberry", "0.02" },
                },
                .selected = row,
                .selected_style = marked,
            },
            w.Tree{
                .nodes = &.{
                    .{ .label = "fruit", .children = &.{
                        .{ .label = "apple" },
                        .{ .label = "berries", .children = &.{.{ .label = "elderberry" }} },
                    } },
                    .{ .label = "nuts", .expanded = false, .children = &.{.{ .label = "hazel" }} },
                },
                .selected = row,
                .selected_style = marked,
            },
            w.Menu{
                .items = &.{
                    .{ .label = "New", .hotkey = 'N' },
                    .{ .label = "Open", .hotkey = 'O' },
                    .{ .label = "Recent", .submenu = &.{ .{ .label = "a.txt" }, .{ .label = "b.txt" } } },
                    .{ .label = "Save" },
                    .{ .label = "Quit" },
                },
                .selected = &.{row},
                .selected_style = marked,
            },
            w.Select{ .items = fruits, .selected = &checked, .focused = row },
            w.RadioGroup{ .items = fruits, .selected = 2, .focused = row },
            w.CheckboxGroup{
                .items = &.{
                    .{ .label = "sweet", .checked = true },
                    .{ .label = "sour" },
                    .{ .label = "red", .checked = true },
                },
                .focused = row % 3,
            },
            w.Checkbox{ .label = "ripe", .checked = row % 2 == 1 },
            w.KeyValueViewer{
                .entries = &.{
                    .{ .key = "name", .value = "banana" },
                    .{ .key = "color", .value = "yellow" },
                    .{ .key = "length", .value = "18 cm" },
                },
                .selected = row % 3,
                .selected_key_style = marked,
            },
        });
    }

    fn drawTexts(self: *App, arena: Allocator, buffer: *Buffer, area: Rect) !void {
        const code: []const []const u8 = &.{
            "pub fn main() void {",
            "    // 한글 takes two cells.",
            "    work();",
            "}",
        };
        const line = self.selected % code.len;
        var content: Buffer = try .init(arena, 60, 30);
        for (0..30) |y| {
            const text = try std.fmt.allocPrint(arena, "row {d} of a buffer of 30 rows", .{y});
            _ = content.drawText(0, @intCast(y), text, .{}, 60);
        }
        try drawAll(arena, buffer, area, 3, .{
            w.Paragraph{
                .lines = &.{
                    .{ .spans = &.{
                        .{ .content = "A paragraph " },
                        .{ .content = "has styles", .style = .{ .fg = .green, .bold = true } },
                        .{ .content = " and goes on in the next row between two words." },
                    } },
                    .{ .spans = &.{.{ .content = "한글은 글자마다 두 칸을 씁니다." }} },
                },
            },
            w.TextArea{
                .lines = code,
                .cursor = .{ .line = line, .byte = code[line].len },
                .show_line_numbers = true,
            },
            w.Input{
                .value = self.typed.items,
                .cursor = self.typed.items.len,
                .placeholder = "type something",
            },
            w.LogViewer{
                .entries = &.{
                    .{ .level = .info, .message = "the server begins" },
                    .{ .level = .debug, .message = "3 files were read" },
                    .{ .level = .warn, .message = "the disk is nearly full" },
                    .{ .level = .err, .message = "the disk is full" },
                },
                .search_query = "disk",
            },
            w.ScrollView{ .content = &content, .scroll_y = @intCast(self.selected % 30) },
            w.MiniMap{ .lines = code, .viewport_top = line, .viewport_height = 1, .viewport_style = marked },
        });
    }

    fn drawCharts(_: *App, arena: Allocator, buffer: *Buffer, area: Rect) !void {
        var waves: [2][40]f64 = undefined;
        var samples: [12]w.TimeSeriesChart.Sample = undefined;
        for (0..40) |x| {
            const at = @as(f64, @floatFromInt(x)) / 6;
            waves[0][x] = @sin(at);
            waves[1][x] = @cos(at) / 2;
        }
        for (&samples, 0..) |*sample, hour| {
            const value: f64 = @floatFromInt((hour * 7) % 12);
            sample.* = .{ .time = 1_767_225_600 + @as(i64, @intCast(hour)) * 3600, .value = value };
        }
        var canvas: w.Canvas = try .init(arena, .fromSize(36, 8));
        canvas.drawCircle(20, 16, 12);
        canvas.drawRect(40, 4, 24, 24);
        canvas.drawLine(40, 4, 63, 27);
        try drawAll(arena, buffer, area, 2, .{
            w.LineChart{ .series = &.{
                .{ .name = "sine", .data = &waves[0], .style = .{ .fg = .green } },
                .{ .name = "cosine", .data = &waves[1], .style = .{ .fg = .yellow } },
            } },
            w.TimeSeriesChart{ .samples = &samples },
            w.ScatterPlot{ .series = &.{.{
                .name = "trees",
                .points = &.{
                    .{ .x = 1, .y = 2 }, .{ .x = 2, .y = 2.5 }, .{ .x = 3, .y = 4 },
                    .{ .x = 5, .y = 4 }, .{ .x = 6, .y = 7 },   .{ .x = 9, .y = 8 },
                },
                .style = .{ .fg = .cyan },
            }} },
            canvas,
        });
    }

    fn drawBars(self: *App, arena: Allocator, buffer: *Buffer, area: Rect) !void {
        const part = @as(f32, @floatFromInt(self.frame % 101)) / 100;
        try drawAll(arena, buffer, area, 3, .{
            w.Gauge{ .ratio = part, .filled_style = .{ .fg = .green } },
            w.Sparkline{ .data = &.{ 1, 4, 2, 8, 5, 7, 1, 3, 9, 6, 2, 5, 8, 4, 3, 7 } },
            w.Spinner{ .frame = self.frame, .label = "It goes on" },
            w.BarChart{ .bars = &.{
                .{ .label = "Mon", .value = 12 },
                .{ .label = "Tue", .value = 7 },
                .{ .label = "Wed", .value = 19 },
                .{ .label = "Thu", .value = 3 },
            } },
            w.Histogram{ .bins = &.{
                .{ .label = "0-9", .count = 4 },
                .{ .label = "-19", .count = 11 },
                .{ .label = "-29", .count = 7 },
            } },
            w.Scrollbar{ .total = 30, .viewport = 10, .position = self.selected % 30 },
        });
    }

    fn drawAbove(self: *App, buffer: *Buffer, area: Rect) void {
        const spans: [300]tui.Span = @splat(.{
            .content = "Others stand above this text, and hide it. ",
            .style = dim,
        });
        const text: w.Paragraph = .{ .lines = &.{.{ .spans = &spans }} };
        text.render(buffer, area);
        const popup: w.Popup = .{
            .text = "A popup has a text.",
            .x = 5,
            .y = 90,
            .block = .{ .title = "Popup" },
        };
        popup.render(buffer, area);
        const notification: w.Notification = .{
            .text = "It is done.",
            .level = .success,
            .block = .{ .title = "Notification" },
        };
        notification.render(buffer, area);
        const dialog: w.Dialog = .{
            .text = "Which answer is it?",
            .buttons = &.{ "Yes", "No", "Cancel" },
            .selected = self.selected % 3,
            .block = .{ .title = "Dialog" },
        };
        dialog.render(buffer, area);
        const tooltip: w.Tooltip = .{
            .text = "A tooltip is about a word.",
            .target = .{ .x = area.x + 20, .y = area.y + 1, .width = 5, .height = 1 },
        };
        tooltip.render(buffer, area);
    }
};

/// Draws each of them in a frame with its name, so many beside each other.
fn drawAll(
    arena: Allocator,
    buffer: *Buffer,
    area: Rect,
    columns: usize,
    widgets: anytype,
) !void {
    const count = try std.math.divCeil(usize, widgets.len, columns);
    const row_sizes = try arena.alloc(tui.Constraint, count);
    const column_sizes = try arena.alloc(tui.Constraint, columns);
    @memset(row_sizes, .{ .ratio = .{ .num = 1, .denom = @intCast(count) } });
    @memset(column_sizes, .{ .ratio = .{ .num = 1, .denom = @intCast(columns) } });
    const rows = try tui.layout.split(arena, .vertical, area, row_sizes);
    inline for (widgets, 0..) |widget, index| {
        const cells = try tui.layout.split(arena, .horizontal, rows[index / columns], column_sizes);
        const name = @typeName(@TypeOf(widget));
        const block: w.Block = .{
            .title = name[std.mem.findScalarLast(u8, name, '.').? + 1 ..],
            .border_style = dim,
        };
        widget.render(buffer, w.Block.around(block, buffer, cells[index % columns]));
    }
}

pub fn main(init: std.process.Init) !void {
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    const out = &stdout.interface;

    var raw = try sailor.term.RawMode.enter(init.io, std.Io.File.stdin().handle);
    defer raw.deinit();
    try out.writeAll("\x1b[?1049h\x1b[?25l");
    defer {
        out.writeAll("\x1b[?25h\x1b[?1049l") catch {};
        out.flush() catch {};
    }

    var terminal = try tui.Terminal.init(init.gpa);
    defer terminal.deinit();
    var loop: tui.AsyncEventLoop = .init(init.gpa, init.io);
    defer loop.deinit();

    var app: App = .init(init.gpa);
    defer app.deinit();
    while (!app.is_done) {
        try terminal.fit(out);
        try terminal.draw(out, &app, App.draw);
        if (try loop.pollEvent(.timeout, 100)) |event| try app.handle(event);
    }
}
