//! Measures how long it takes to draw widgets and to send a frame to the terminal.
//!
//! Usage: zig build benchmark -Doptimize=ReleaseFast
//!
//! `scripts/check_benchmarks.zig` reads what it prints.

const std = @import("std");
const sailor = @import("sailor");

const Buffer = sailor.tui.Buffer;
const Line = sailor.tui.Line;
const Rect = sailor.tui.Rect;
const Span = sailor.tui.Span;
const Style = sailor.tui.Style;
const widgets = sailor.tui.widgets;

const area: Rect = .{ .x = 0, .y = 0, .width = 80, .height = 24 };
const frame: widgets.Block = .{ .title = "Title", .borders = .all };

const spans = [_]Span{
    .{ .content = "This is a " },
    .{ .content = "test", .style = .{ .fg = .red, .bold = true } },
    .{ .content = " paragraph with 한글과 " },
    .{ .content = "several", .style = .{ .fg = .blue } },
    .{ .content = " styled spans that go on over the end of the line, so that it wraps." },
};
const long_text = "a text of more than seventy cells, 한글도 조금, and then the rest of it";
const items = [_][]const u8{ "Item 1", "Item 2", "세 번째", "Item 4", "Item 5" };
const rows: [16]widgets.Table.Row = @splat(&.{ "first", "두 번째", "a longer text for the third" });

/// A frame that differs from the one before in every row.
const Frames = struct {
    before: Buffer,
    after: Buffer,
    output: []u8,
    allocator: std.mem.Allocator,
};

/// What is measured. Each draws into a buffer that exists already, since making one takes longer
/// than most of them.
const Benchmark = union(enum) {
    draw: *const fn (*Buffer) void,
    send: *const fn (Frames) anyerror!void,
};

const benchmarks = [_]struct { []const u8, Benchmark }{
    .{ "Buffer.fill", .{ .draw = drawFill } },
    .{ "Buffer.setString", .{ .draw = drawStrings } },
    .{ "Block.render", .{ .draw = drawBlock } },
    .{ "Paragraph.render", .{ .draw = drawParagraph } },
    .{ "List.render", .{ .draw = drawList } },
    .{ "Table.render", .{ .draw = drawTable } },
    .{ "Input.render", .{ .draw = drawInput } },
    .{ "Tabs.render", .{ .draw = drawTabs } },
    .{ "StatusBar.render", .{ .draw = drawStatusBar } },
    .{ "Gauge.render", .{ .draw = drawGauge } },
    .{ "Sparkline.render", .{ .draw = drawSparkline } },
    .{ "diff and renderDiff", .{ .send = sendFrame } },
};

fn drawFill(buffer: *Buffer) void {
    buffer.fill(area, 'x', .{ .fg = .red });
}

fn drawStrings(buffer: *Buffer) void {
    for (0..area.height) |y| {
        buffer.setString(0, @intCast(y), long_text, .{});
    }
}

fn drawBlock(buffer: *Buffer) void {
    frame.render(buffer, area);
}

fn drawParagraph(buffer: *Buffer) void {
    const lines: [10]Line = @splat(.{ .spans = &spans });
    const paragraph: widgets.Paragraph = .{ .lines = &lines, .block = frame };
    paragraph.render(buffer, area);
}

fn drawList(buffer: *Buffer) void {
    const list: widgets.List = .{ .items = &(items ++ items ++ items), .selected = 2, .block = frame };
    list.render(buffer, area);
}

fn drawTable(buffer: *Buffer) void {
    const table: widgets.Table = .{
        .columns = &.{
            .{ .title = "First", .width = .{ .fixed = 10 } },
            .{ .title = "Second", .width = .{ .fixed = 10 }, .alignment = .right },
            .{ .title = "Third", .width = .{ .min = 10 } },
        },
        .rows = &rows,
        .block = frame,
    };
    table.render(buffer, area);
}

fn drawInput(buffer: *Buffer) void {
    const input: widgets.Input = .{ .value = "Test input value", .cursor = 5, .block = frame };
    input.render(buffer, .{ .x = 0, .y = 0, .width = 40, .height = 3 });
}

fn drawTabs(buffer: *Buffer) void {
    const tabs: widgets.Tabs = .{ .titles = &items, .selected = 1, .block = frame };
    tabs.render(buffer, .{ .x = 0, .y = 0, .width = 50, .height = 3 });
}

fn drawStatusBar(buffer: *Buffer) void {
    const status_bar: widgets.StatusBar = .{
        .left = &.{.{ .content = "Ready" }},
        .center = &.{.{ .content = "file.txt" }},
        .right = &.{.{ .content = "Ln 10, Col 5" }},
    };
    status_bar.render(buffer, .{ .x = 0, .y = 0, .width = 80, .height = 1 });
}

fn drawGauge(buffer: *Buffer) void {
    const gauge: widgets.Gauge = .{ .ratio = 0.65, .label = "65%", .block = frame };
    gauge.render(buffer, .{ .x = 0, .y = 0, .width = 40, .height = 3 });
}

fn drawSparkline(buffer: *Buffer) void {
    const data = [_]u64{ 10, 20, 15, 30, 25, 40, 35, 50, 45, 55 };
    const sparkline: widgets.Sparkline = .{ .data = &data, .block = frame };
    sparkline.render(buffer, .{ .x = 0, .y = 0, .width = 40, .height = 5 });
}

fn sendFrame(frames: Frames) !void {
    const ops = try sailor.tui.buffer.diff(frames.allocator, frames.before, frames.after);
    defer frames.allocator.free(ops);
    var writer: std.Io.Writer = .fixed(frames.output);
    try sailor.tui.buffer.renderDiff(ops, &writer);
    std.mem.doNotOptimizeAway(writer.end);
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    var buffer = try Buffer.init(gpa, area.width, area.height);
    defer buffer.deinit();
    var frames: Frames = .{
        .before = try Buffer.init(gpa, area.width, area.height),
        .after = try Buffer.init(gpa, area.width, area.height),
        .output = try gpa.alloc(u8, 1 << 20),
        .allocator = gpa,
    };
    defer {
        frames.before.deinit();
        frames.after.deinit();
        gpa.free(frames.output);
    }
    // The same text, one cell further to the right.
    for (0..area.height) |y| {
        frames.before.setString(0, @intCast(y), long_text, .{});
        frames.after.setString(1, @intCast(y), long_text, .{});
    }

    var output: [256]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &output);
    for (benchmarks) |benchmark| {
        const name, const kind = benchmark;
        try stdout.interface.print("{s}: {d} ns\n", .{ name, try measure(init.io, kind, &buffer, frames) });
        try stdout.interface.flush();
    }
}

/// The time of one call in nanoseconds, from the best of several rounds: whatever else the computer
/// does only adds to it.
fn measure(io: std.Io, benchmark: Benchmark, buffer: *Buffer, frames: Frames) !u64 {
    const round_count = 20;
    const call_count = 500;
    var best: u64 = std.math.maxInt(u64);
    for (0..round_count) |_| {
        const start = std.Io.Clock.awake.now(io);
        for (0..call_count) |_| {
            switch (benchmark) {
                .draw => |draw| {
                    draw(buffer);
                    std.mem.doNotOptimizeAway(buffer.cells.ptr);
                },
                .send => |send| try send(frames),
            }
        }
        const elapsed: u64 = @intCast(start.untilNow(io, .awake).toNanoseconds());
        best = @min(best, elapsed / call_count);
    }
    return best;
}
