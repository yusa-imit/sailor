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
