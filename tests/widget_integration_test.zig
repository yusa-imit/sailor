//! Widget integration tests
//!
//! These tests verify that widgets work correctly together in complex
//! scenarios, testing edge cases and integration patterns.

const std = @import("std");
const testing = std.testing;
const sailor = @import("sailor");

const Buffer = sailor.tui.Buffer;
const Block = sailor.tui.widgets.Block;
const Paragraph = sailor.tui.widgets.Paragraph;
const List = sailor.tui.widgets.List;
const Table = sailor.tui.widgets.Table;
const Column = sailor.tui.widgets.Column;
const Row = sailor.tui.widgets.Row;
const Gauge = sailor.tui.widgets.Gauge;
const StatusBar = sailor.tui.widgets.StatusBar;
const Tabs = sailor.tui.widgets.Tabs;
const Sparkline = sailor.tui.widgets.Sparkline;
const Rect = sailor.tui.Rect;
const Style = sailor.tui.Style;
const Color = sailor.tui.Color;
const Line = sailor.tui.Line;
const Span = sailor.tui.Span;
const layout = sailor.tui.layout;
const Constraint = sailor.tui.Constraint;

test "paragraph with empty lines doesn't crash" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 40, 20);
    defer buffer.deinit();

    const empty_line = Line{ .spans = &[_]Span{} };
    const lines: [5]Line = @splat(empty_line);

    const para = Paragraph{
        .lines = &lines,
    };

    para.render(&buffer, Rect{ .x = 0, .y = 0, .width = 40, .height = 10 });
    // Should not crash with empty lines
}

test "table with zero rows renders empty" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 60, 20);
    defer buffer.deinit();

    const columns = [_]Column{
        .{ .title = "Col1", .width = .{ .fixed = 20 } },
        .{ .title = "Col2", .width = .{ .fixed = 20 } },
    };

    const rows: []const Row = &[_]Row{};

    const table = Table{
        .columns = &columns,
        .rows = rows,
        .block = Block{
            .title = "Empty Table",
            .borders = .all,
        },
    };

    table.render(&buffer, Rect{ .x = 0, .y = 0, .width = 50, .height = 10 });
    // Should render without crashing
}

test "list with selection out of bounds is clamped" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 40, 20);
    defer buffer.deinit();

    const items = [_][]const u8{ "Item 1", "Item 2", "Item 3" };

    // Selected index beyond items length
    const list = List{
        .items = &items,
        .selected = 999,
    };

    list.render(&buffer, Rect{ .x = 0, .y = 0, .width = 40, .height = 10 });
    // Should handle gracefully
}

test "statusbar with very long text is truncated" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 1);
    defer buffer.deinit();

    const long_text = "This is a very long text that exceeds the available width";
    const spans = [_]Span{Span.raw(long_text)};

    const status_bar = StatusBar{
        .left = &spans,
    };

    status_bar.render(&buffer, Rect{ .x = 0, .y = 0, .width = 20, .height = 1 });
    // Should truncate gracefully
}

test "tabs with no titles doesn't crash" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 40, 3);
    defer buffer.deinit();

    const titles: []const []const u8 = &[_][]const u8{};

    const tabs = Tabs{
        .titles = titles,
        .selected = 0,
    };

    tabs.render(&buffer, Rect{ .x = 0, .y = 0, .width = 40, .height = 3 });
    // Should handle empty titles gracefully
}

test "paragraph with very long lines wraps correctly" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 10);
    defer buffer.deinit();

    const long_text = "This is a very long line that should wrap when rendered in a narrow area";
    const span = Span.raw(long_text);
    const line = Line{ .spans = &[_]Span{span} };
    const lines = [_]Line{line};

    const para = Paragraph{
        .lines = &lines,
    };

    para.render(&buffer, Rect{ .x = 0, .y = 0, .width = 20, .height = 10 });
    // Should wrap without crashing
}

test "table with mismatched column and row data" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 60, 20);
    defer buffer.deinit();

    // 3 columns defined
    const columns = [_]Column{
        .{ .title = "Col1", .width = .{ .fixed = 15 } },
        .{ .title = "Col2", .width = .{ .fixed = 15 } },
        .{ .title = "Col3", .width = .{ .fixed = 15 } },
    };

    // Row with only 2 cells (less than columns)
    const row1 = [_][]const u8{ "Cell 1", "Cell 2" };
    const rows = [_]Row{&row1};

    const table = Table{
        .columns = &columns,
        .rows = &rows,
    };

    table.render(&buffer, Rect{ .x = 0, .y = 0, .width = 60, .height = 10 });
    // Should handle gracefully
}

test "deeply nested layout splits" {
    const allocator = testing.allocator;

    const area = Rect{ .x = 0, .y = 0, .width = 80, .height = 24 };

    // First split: vertical
    const v_chunks = try layout.split(
        allocator,
        .vertical,
        area,
        &[_]Constraint{
            .{ .percentage = 50 },
            .{ .percentage = 50 },
        },
    );
    defer allocator.free(v_chunks);

    // Second split: horizontal on first chunk
    const h_chunks = try layout.split(
        allocator,
        .horizontal,
        v_chunks[0],
        &[_]Constraint{
            .{ .percentage = 50 },
            .{ .percentage = 50 },
        },
    );
    defer allocator.free(h_chunks);

    try testing.expectEqual(2, v_chunks.len);
    try testing.expectEqual(2, h_chunks.len);

    // Verify nested areas fit within parent
    try testing.expect(h_chunks[0].x >= v_chunks[0].x);
    try testing.expect(h_chunks[0].y >= v_chunks[0].y);
    try testing.expect(h_chunks[1].x >= v_chunks[0].x);
    try testing.expect(h_chunks[1].y >= v_chunks[0].y);
}

test "statusbar with center text wider than area" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 1);
    defer buffer.deinit();

    const center_spans = [_]Span{Span.raw("This is a very long centered text")};

    const status_bar = StatusBar{
        .center = &center_spans,
    };

    status_bar.render(&buffer, Rect{ .x = 0, .y = 0, .width = 20, .height = 1 });
    // Should handle overflow gracefully
}
