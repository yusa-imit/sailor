//! Advanced widgets integration tests
//!
//! Tests for v1.6.0 (Data Visualization) and v1.7.0 (Advanced Layout) features.
//! Focuses on edge cases, integration patterns, and cross-feature interactions.

const std = @import("std");
const testing = std.testing;
const sailor = @import("sailor");

const Buffer = sailor.tui.Buffer;
const Rect = sailor.tui.Rect;
const Style = sailor.tui.Style;
const Color = sailor.tui.Color;
const Block = sailor.tui.widgets.Block;

// v1.6.0 widgets
const ScatterPlot = sailor.tui.widgets.ScatterPlot;
const Histogram = sailor.tui.widgets.Histogram;
const TimeSeriesChart = sailor.tui.widgets.TimeSeriesChart;

// v1.7.0 layout
const FlexBox = sailor.tui.flexbox.FlexBox;

// ============================================================================
// v1.6.0 Data Visualization Widget Integration Tests
// ============================================================================

test "ScatterPlot with Histogram stacked vertically" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 60, 40);
    defer buffer.deinit();

    // Top half: ScatterPlot
    const top = Rect{ .x = 0, .y = 0, .width = 60, .height = 20 };
    const series = [_]ScatterPlot.Series{
        .{
            .name = "Data",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 1, .y = 2 },
                .{ .x = 2, .y = 4 },
                .{ .x = 3, .y = 3 },
                .{ .x = 4, .y = 5 },
            },
            .style = .{ .fg = .{ .indexed = 2 } },
        },
    };
    const scatter = ScatterPlot.init(&series)
        .withBlock((Block{}).withBorders(.all).withTitle("Scatter", .top_left));

    scatter.render(&buffer, top);

    // Bottom half: Histogram
    const bottom = Rect{ .x = 0, .y = 20, .width = 60, .height = 20 };
    const bins = [_]Histogram.Bin{
        .{ .label = "0-2", .count = 1 },
        .{ .label = "2-4", .count = 2 },
        .{ .label = "4-6", .count = 1 },
    };
    const hist = Histogram.init(&bins)
        .withBlock((Block{}).withBorders(.all).withTitle("Distribution", .top_left));

    hist.render(&buffer, bottom);

    // Verify no overlap between widgets
    if (buffer.get(0, 19)) |scatter_bottom| {
        try testing.expect(scatter_bottom.char == '└' or scatter_bottom.char == '─');
    }
    if (buffer.get(0, 20)) |hist_top| {
        try testing.expect(hist_top.char == '┌' or hist_top.char == '─');
    }
}

test "TimeSeriesChart with zero-length data" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 50, 20);
    defer buffer.deinit();

    const timestamps: []const i64 = &.{};
    const values: []const f64 = &.{};

    var chart = try TimeSeriesChart.init(allocator, timestamps, values);
    defer chart.deinit();

    const area = Rect{ .x = 0, .y = 0, .width = 50, .height = 20 };
    chart.render(&buffer, area);

    // Should not crash with empty data
}

test "ScatterPlot with all points at same coordinate" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 40, 20);
    defer buffer.deinit();

    const series = [_]ScatterPlot.Series{
        .{
            .name = "Same",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 5, .y = 5 },
                .{ .x = 5, .y = 5 },
                .{ .x = 5, .y = 5 },
            },
        },
    };

    const scatter = ScatterPlot.init(&series);
    const area = Rect{ .x = 0, .y = 0, .width = 40, .height = 20 };

    scatter.render(&buffer, area);
    // Should handle zero range gracefully
}

test "Histogram with zero counts" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 40, 15);
    defer buffer.deinit();

    const bins = [_]Histogram.Bin{
        .{ .label = "A", .count = 0 },
        .{ .label = "B", .count = 0 },
        .{ .label = "C", .count = 0 },
    };

    const hist = Histogram.init(&bins);
    const area = Rect{ .x = 0, .y = 0, .width = 40, .height = 15 };

    hist.render(&buffer, area);
    // Should render empty bars gracefully
}

test "TimeSeriesChart with single data point" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 40, 15);
    defer buffer.deinit();

    const timestamps = [_]i64{1700000000};
    const values = [_]f64{42.0};

    var chart = try TimeSeriesChart.init(allocator, &timestamps, &values);
    defer chart.deinit();

    const area = Rect{ .x = 0, .y = 0, .width = 40, .height = 15 };
    chart.render(&buffer, area);
    // Should handle single point without crashing
}

// ============================================================================
// v1.7.0 FlexBox Layout Integration Tests
// ============================================================================

test "FlexBox vertical layout with charts" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 60, 60);
    defer buffer.deinit();

    const container = Rect{ .x = 0, .y = 0, .width = 60, .height = 60 };

    const flex = FlexBox.init(.vertical)
        .withJustifyContent(.space_evenly)
        .withGap(1);

    const items = [_]FlexBox.Item{
        .{ .flex_basis = 15 },
        .{ .flex_basis = 15 },
        .{ .flex_basis = 15 },
    };

    const rects = try flex.layout(allocator, container, &items);
    defer allocator.free(rects);

    try testing.expectEqual(3, rects.len);

    // Stack ScatterPlot, Histogram, TimeSeries vertically
    const scatter_series = [_]ScatterPlot.Series{
        .{ .name = "S", .points = &[_]ScatterPlot.Point{.{ .x = 1, .y = 1 }} },
    };
    const scatter = ScatterPlot.init(&scatter_series);
    scatter.render(&buffer, rects[0]);

    const bins = [_]Histogram.Bin{.{ .label = "H", .count = 5 }};
    const hist = Histogram.init(&bins);
    hist.render(&buffer, rects[1]);

    const timestamps = [_]i64{1700000000};
    const values = [_]f64{10.0};
    var ts = try TimeSeriesChart.init(allocator, &timestamps, &values);
    defer ts.deinit();
    ts.render(&buffer, rects[2]);

    // Verify vertical stacking
    try testing.expect(rects[0].y + rects[0].height <= rects[1].y);
    try testing.expect(rects[1].y + rects[1].height <= rects[2].y);
}
