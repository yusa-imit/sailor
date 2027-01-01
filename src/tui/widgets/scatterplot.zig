//! ScatterPlot widget — X-Y coordinate plotting with markers
//!
//! Example usage:
//!
//! ```zig
//! const series = [_]ScatterPlot.Series{
//!     .{
//!         .name = "Group A",
//!         .points = &[_]ScatterPlot.Point{
//!             .{ .x = 1.0, .y = 2.0 },
//!             .{ .x = 2.0, .y = 3.5 },
//!             .{ .x = 3.0, .y = 1.5 },
//!         },
//!         .style = .{ .fg = .{ .indexed = 2 } },
//!         .marker = "●",
//!     },
//! };
//!
//! const chart = ScatterPlot.init(&series)
//!     .withBlock(Block{ .borders = .all, .title = "Scatter" })
//!     .withXAxisLabel("Time (s)")
//!     .withYAxisLabel("Value");
//!
//! chart.render(&buffer, area);
//! ```

const std = @import("std");
const buffer_mod = @import("../buffer.zig");
const Buffer = buffer_mod.Buffer;
const layout_mod = @import("../layout.zig");
const Rect = layout_mod.Rect;
const style_mod = @import("../style.zig");
const Style = style_mod.Style;
const Color = style_mod.Color;
const block_mod = @import("block.zig");
const Block = block_mod.Block;
const assert = std.debug.assert;

/// ScatterPlot widget - X-Y coordinate plotting with markers
pub const ScatterPlot = struct {
    pub const Point = struct {
        x: f64,
        y: f64,
    };

    pub const Series = struct {
        name: []const u8,
        points: []const Point,
        style: Style = .{},
        marker: []const u8 = "•", // Default marker
    };

    series: []const Series,
    block: ?Block = null,
    x_axis_label: []const u8 = "",
    y_axis_label: []const u8 = "",
    min_x: ?f64 = null,
    max_x: ?f64 = null,
    min_y: ?f64 = null,
    max_y: ?f64 = null,
    show_legend: bool = true,
    show_axes: bool = true,
    legend_style: Style = .{},
    axis_style: Style = .{ .fg = .{ .indexed = 8 } }, // Dim gray

    /// Create a scatter plot with series
    pub fn init(series: []const Series) ScatterPlot {
        return .{ .series = series };
    }

    /// Set the block (border) for this scatter plot
    pub fn withBlock(self: ScatterPlot, new_block: Block) ScatterPlot {
        var result = self;
        result.block = new_block;
        return result;
    }

    /// Set X-axis label
    pub fn withXAxisLabel(self: ScatterPlot, label: []const u8) ScatterPlot {
        var result = self;
        result.x_axis_label = label;
        return result;
    }

    /// Set Y-axis label
    pub fn withYAxisLabel(self: ScatterPlot, label: []const u8) ScatterPlot {
        var result = self;
        result.y_axis_label = label;
        return result;
    }

    /// Set minimum X value for scaling
    pub fn withMinX(self: ScatterPlot, min: f64) ScatterPlot {
        var result = self;
        result.min_x = min;
        return result;
    }

    /// Set maximum X value for scaling
    pub fn withMaxX(self: ScatterPlot, max: f64) ScatterPlot {
        var result = self;
        result.max_x = max;
        return result;
    }

    /// Set minimum Y value for scaling
    pub fn withMinY(self: ScatterPlot, min: f64) ScatterPlot {
        var result = self;
        result.min_y = min;
        return result;
    }

    /// Set maximum Y value for scaling
    pub fn withMaxY(self: ScatterPlot, max: f64) ScatterPlot {
        var result = self;
        result.max_y = max;
        return result;
    }

    /// Show or hide legend
    pub fn withShowLegend(self: ScatterPlot, show: bool) ScatterPlot {
        var result = self;
        result.show_legend = show;
        return result;
    }

    /// Show or hide axes
    pub fn withShowAxes(self: ScatterPlot, show: bool) ScatterPlot {
        var result = self;
        result.show_axes = show;
        return result;
    }

    /// Set legend style
    pub fn withLegendStyle(self: ScatterPlot, new_style: Style) ScatterPlot {
        var result = self;
        result.legend_style = new_style;
        return result;
    }

    /// Set axis style
    pub fn withAxisStyle(self: ScatterPlot, new_style: Style) ScatterPlot {
        var result = self;
        result.axis_style = new_style;
        return result;
    }

    /// Calculate min and max values across all series
    const Range = struct { min_x: f64, max_x: f64, min_y: f64, max_y: f64 };

    fn calcRange(series: []const Series) Range {
        if (series.len == 0) return .{ .min_x = 0, .max_x = 0, .min_y = 0, .max_y = 0 };

        var min_x_val: f64 = std.math.floatMax(f64);
        var max_x_val: f64 = -std.math.floatMax(f64);
        var min_y_val: f64 = std.math.floatMax(f64);
        var max_y_val: f64 = -std.math.floatMax(f64);

        for (series) |s| {
            for (s.points) |point| {
                if (!std.math.isFinite(point.x) or !std.math.isFinite(point.y)) continue;
                if (point.x < min_x_val) min_x_val = point.x;
                if (point.x > max_x_val) max_x_val = point.x;
                if (point.y < min_y_val) min_y_val = point.y;
                if (point.y > max_y_val) max_y_val = point.y;
            }
        }

        if (min_x_val > max_x_val) return .{ .min_x = 0, .max_x = 0, .min_y = 0, .max_y = 0 };
        if (min_y_val > max_y_val) return .{ .min_x = 0, .max_x = 0, .min_y = 0, .max_y = 0 };

        return .{ .min_x = min_x_val, .max_x = max_x_val, .min_y = min_y_val, .max_y = max_y_val };
    }

    /// Plot every finite point of every series inside `plot_area`, scaled to `range`.
    fn plotPoints(self: ScatterPlot, buf: *Buffer, plot_area: Rect, range: Range) void {
        const min_x = range.min_x;
        const max_x = range.max_x;
        const min_y = range.min_y;
        const max_y = range.max_y;
        for (self.series) |s| {
            for (s.points) |point| {
                if (!std.math.isFinite(point.x) or !std.math.isFinite(point.y)) continue;
                // Map point to screen coordinates with bounds clamping
                const x_range = max_x - min_x;
                const y_range = max_y - min_y;

                const x_norm = (point.x - min_x) / x_range;
                const y_norm = (point.y - min_y) / y_range;

                // Clamp to valid u16 range before casting
                const x_offset_f = @min(@max(x_norm * @as(f64, @floatFromInt(plot_area.width - 1)), 0), @as(f64, @floatFromInt(plot_area.width - 1)));
                const y_offset_f = @min(@max(y_norm * @as(f64, @floatFromInt(plot_area.height - 1)), 0), @as(f64, @floatFromInt(plot_area.height - 1)));

                const screen_x = plot_area.x + @as(u16, @intFromFloat(x_offset_f));
                const screen_y = plot_area.y + plot_area.height - 1 - @as(u16, @intFromFloat(y_offset_f));

                // Draw marker
                if (screen_x >= plot_area.x and screen_x < plot_area.x + plot_area.width and
                    screen_y >= plot_area.y and screen_y < plot_area.y + plot_area.height)
                {
                    // Use first character of marker
                    const marker_char = markerChar(s.marker);
                    buf.set(screen_x, screen_y, .{ .char = marker_char, .style = s.style });
                }
            }
        }
    }

    /// Render the scatter plot
    pub fn render(self: ScatterPlot, buf: *Buffer, area: Rect) void {
        var render_area = area;

        // Render block border if present
        if (self.block) |block| {
            block.render(buf, area);
            render_area = block.inner(area);
        }

        // Clip to the buffer so coordinate arithmetic below cannot overflow u16.
        render_area = render_area.intersection(Rect.fromSize(buf.width, buf.height)) orelse return;
        if (render_area.width == 0 or render_area.height == 0) return;
        if (self.series.len == 0) return;

        // Calculate ranges
        const auto_range = calcRange(self.series);
        const min_x = self.min_x orelse auto_range.min_x;
        const max_x = self.max_x orelse auto_range.max_x;
        const min_y = self.min_y orelse auto_range.min_y;
        const max_y = self.max_y orelse auto_range.max_y;

        if (max_x <= min_x or max_y <= min_y) return;

        // Reserve space for axes and labels
        const y_axis_width: u16 = if (self.show_axes) 8 else 0; // Space for Y-axis labels
        const x_axis_height: u16 = if (self.show_axes) 2 else 0; // X-axis + label
        const legend_height: u16 = if (self.show_legend and self.series.len > 0) 1 else 0;

        const plot_area = Rect{
            .x = render_area.x + y_axis_width,
            .y = render_area.y,
            .width = if (render_area.width > y_axis_width) render_area.width - y_axis_width else 0,
            .height = if (render_area.height > x_axis_height + legend_height)
                render_area.height - x_axis_height - legend_height
            else
                0,
        };

        if (plot_area.width == 0 or plot_area.height == 0) return;

        // Draw Y-axis
        if (self.show_axes and y_axis_width > 0) {
            // Draw Y-axis line
            var y: u16 = plot_area.y;
            while (y < plot_area.y + plot_area.height) : (y += 1) {
                buf.set(render_area.x + y_axis_width - 1, y, .{ .char = '│', .style = self.axis_style });
            }

            // Y-axis labels (min, mid, max)
            const label_buf_size = 8;
            var label_buf: [label_buf_size]u8 = undefined;

            // Max label (top)
            const max_label = std.fmt.bufPrint(&label_buf, "{d:.1}", .{max_y}) catch "---";
            const max_x_pos = labelStartX(render_area.x, y_axis_width, max_label.len, 1);
            buf.setString(max_x_pos, plot_area.y, max_label, self.axis_style);

            // Mid label
            const mid_y = (max_y + min_y) / 2.0;
            const mid_label = std.fmt.bufPrint(&label_buf, "{d:.1}", .{mid_y}) catch "---";
            const mid_y_pos = plot_area.y + plot_area.height / 2;
            const mid_x_pos = labelStartX(render_area.x, y_axis_width, mid_label.len, 1);
            buf.setString(mid_x_pos, mid_y_pos, mid_label, self.axis_style);

            // Min label (bottom)
            const min_label = std.fmt.bufPrint(&label_buf, "{d:.1}", .{min_y}) catch "---";
            const min_y_pos = plot_area.y + plot_area.height - 1;
            const min_x_pos = labelStartX(render_area.x, y_axis_width, min_label.len, 1);
            buf.setString(min_x_pos, min_y_pos, min_label, self.axis_style);

            // Y-axis label (vertical text)
            if (self.y_axis_label.len > 0) {
                const label_y = plot_area.y + (plot_area.height / 2);
                buf.setString(render_area.x, label_y, self.y_axis_label, self.axis_style);
            }
        }

        // Draw X-axis
        if (self.show_axes and x_axis_height > 0) {
            // Draw X-axis line
            const x_axis_y = plot_area.y + plot_area.height;
            var x: u16 = plot_area.x;
            while (x < plot_area.x + plot_area.width) : (x += 1) {
                buf.set(x, x_axis_y, .{ .char = '─', .style = self.axis_style });
            }

            // X-axis labels (min, mid, max)
            var label_buf: [8]u8 = undefined;

            // Min label (left)
            const min_x_label = std.fmt.bufPrint(&label_buf, "{d:.1}", .{min_x}) catch "---";
            buf.setString(plot_area.x, x_axis_y + 1, min_x_label, self.axis_style);

            // Mid label
            const mid_x = (max_x + min_x) / 2.0;
            const mid_x_label = std.fmt.bufPrint(&label_buf, "{d:.1}", .{mid_x}) catch "---";
            const mid_x_pos = plot_area.x + plot_area.width / 2;
            if (mid_x_pos + mid_x_label.len <= plot_area.x + plot_area.width) {
                buf.setString(mid_x_pos, x_axis_y + 1, mid_x_label, self.axis_style);
            }

            // Max label (right)
            const max_x_label = std.fmt.bufPrint(&label_buf, "{d:.1}", .{max_x}) catch "---";
            const max_x_pos = labelStartX(plot_area.x, plot_area.width, max_x_label.len, 0);
            buf.setString(max_x_pos, x_axis_y + 1, max_x_label, self.axis_style);

            // X-axis label
            if (self.x_axis_label.len > 0) {
                const label_x = plot_area.x + (plot_area.width / 2) - @as(u16, @intCast(@min(self.x_axis_label.len / 2, plot_area.width / 2)));
                buf.setString(label_x, x_axis_y + 1, self.x_axis_label, self.axis_style);
            }
        }

        const range = Range{ .min_x = min_x, .max_x = max_x, .min_y = min_y, .max_y = max_y };
        self.plotPoints(buf, plot_area, range);

        // Draw legend
        if (self.show_legend and self.series.len > 0) {
            const legend_y = render_area.y + render_area.height - 1;
            var offset: u16 = 0;

            for (self.series) |s| {
                if (offset + s.name.len + 4 > render_area.width) break;

                // Draw marker
                const marker_char = markerChar(s.marker);
                buf.set(render_area.x + offset, legend_y, .{ .char = marker_char, .style = s.style });
                offset += 2;

                // Draw name
                buf.setString(render_area.x + offset, legend_y, s.name, self.legend_style);
                offset += @intCast(s.name.len + 2);
            }
        }
    }
};

// ============================================================================
// Tests
// ============================================================================

/// Left edge for a label right-aligned inside [base_x, base_x + width), or base_x if it
/// does not fit; `gap_cols` columns are kept free after the label.
fn labelStartX(base_x: u16, width: u16, label_len: usize, gap_cols: u16) u16 {
    assert(gap_cols <= 1);
    assert(label_len <= std.math.maxInt(u16));
    const label_cols: u16 = @intCast(label_len);
    const right_x = base_x + width;
    const x_pos = if (right_x > label_cols) right_x - label_cols - gap_cols else base_x;
    assert(x_pos <= right_x);
    return x_pos;
}

/// First code point of a marker string, or '•' if it is empty or not valid UTF-8.
pub fn markerChar(marker: []const u8) u21 {
    const first_len: usize = if (marker.len > 0)
        std.unicode.utf8ByteSequenceLength(marker[0]) catch 1
    else
        0;
    const marker_char = if (first_len > 0 and first_len <= marker.len)
        std.unicode.utf8Decode(marker[0..first_len]) catch '•'
    else
        '•';
    assert(marker_char <= 0x10FFFF);
    assert(marker.len > 0 or marker_char == '•');
    return marker_char;
}

test "ScatterPlot.init" {
    const series = [_]ScatterPlot.Series{
        .{
            .name = "A",
            .points = &[_]ScatterPlot.Point{.{ .x = 1, .y = 2 }},
        },
    };
    const plot = ScatterPlot.init(&series);
    try std.testing.expectEqual(1, plot.series.len);
    try std.testing.expect(plot.show_legend);
    try std.testing.expect(plot.show_axes);
}

test "ScatterPlot.withBlock" {
    const series = [_]ScatterPlot.Series{
        .{ .name = "A", .points = &[_]ScatterPlot.Point{} },
    };
    const plot = ScatterPlot.init(&series).withBlock(Block{});
    try std.testing.expect(plot.block != null);
}

test "ScatterPlot.withAxisLabels" {
    const series = [_]ScatterPlot.Series{
        .{ .name = "A", .points = &[_]ScatterPlot.Point{} },
    };
    const plot = ScatterPlot.init(&series)
        .withXAxisLabel("Time")
        .withYAxisLabel("Value");
    try std.testing.expectEqualStrings("Time", plot.x_axis_label);
    try std.testing.expectEqualStrings("Value", plot.y_axis_label);
}

test "ScatterPlot.withRange" {
    const series = [_]ScatterPlot.Series{
        .{ .name = "A", .points = &[_]ScatterPlot.Point{} },
    };
    const plot = ScatterPlot.init(&series)
        .withMinX(0)
        .withMaxX(100)
        .withMinY(-10)
        .withMaxY(10);
    try std.testing.expectEqual(0, plot.min_x.?);
    try std.testing.expectEqual(100, plot.max_x.?);
    try std.testing.expectEqual(-10, plot.min_y.?);
    try std.testing.expectEqual(10, plot.max_y.?);
}

test "ScatterPlot.withShowLegend" {
    const series = [_]ScatterPlot.Series{
        .{ .name = "A", .points = &[_]ScatterPlot.Point{} },
    };
    const plot = ScatterPlot.init(&series).withShowLegend(false);
    try std.testing.expect(!plot.show_legend);
}

test "ScatterPlot.withShowAxes" {
    const series = [_]ScatterPlot.Series{
        .{ .name = "A", .points = &[_]ScatterPlot.Point{} },
    };
    const plot = ScatterPlot.init(&series).withShowAxes(false);
    try std.testing.expect(!plot.show_axes);
}

test "ScatterPlot.calcRange single series" {
    const series = [_]ScatterPlot.Series{
        .{
            .name = "A",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 1, .y = 5 },
                .{ .x = 3, .y = 2 },
                .{ .x = 2, .y = 8 },
            },
        },
    };
    const range = ScatterPlot.calcRange(&series);
    try std.testing.expectEqual(1, range.min_x);
    try std.testing.expectEqual(3, range.max_x);
    try std.testing.expectEqual(2, range.min_y);
    try std.testing.expectEqual(8, range.max_y);
}

test "ScatterPlot.calcRange multiple series" {
    const series = [_]ScatterPlot.Series{
        .{
            .name = "A",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 1, .y = 5 },
                .{ .x = 3, .y = 2 },
            },
        },
        .{
            .name = "B",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 0, .y = 10 },
                .{ .x = 5, .y = 1 },
            },
        },
    };
    const range = ScatterPlot.calcRange(&series);
    try std.testing.expectEqual(0, range.min_x);
    try std.testing.expectEqual(5, range.max_x);
    try std.testing.expectEqual(1, range.min_y);
    try std.testing.expectEqual(10, range.max_y);
}

/// Assert that the cells of row `y` starting at `x` hold exactly the codepoints of `text`.
fn expectRow(buf: Buffer, x: u16, y: u16, text: []const u8) !void {
    var iter = std.unicode.Utf8View.initUnchecked(text).iterator();
    var i: u16 = 0;
    while (iter.nextCodepoint()) |cp| : (i += 1) {
        try std.testing.expectEqual(cp, buf.getChar(x + i, y));
    }
}

/// Assert that every cell of the buffer is the default blank cell.
fn expectBlank(buf: Buffer) !void {
    for (buf.cells) |cell| try std.testing.expect(cell.eql(.{}));
}

/// Count the cells of the buffer that hold `char`.
fn countChar(buf: Buffer, char: u21) usize {
    var count: usize = 0;
    for (buf.cells) |cell| {
        if (cell.char == char) count += 1;
    }
    return count;
}

test "ScatterPlot.render empty" {
    const series = [_]ScatterPlot.Series{};
    const plot = ScatterPlot.init(&series);

    var buf = try Buffer.init(std.testing.allocator, 20, 10);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 20, .height = 10 });
    try expectBlank(buf);
}

test "ScatterPlot.render with data" {
    const series = [_]ScatterPlot.Series{
        .{
            .name = "Group A",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 1, .y = 2 },
                .{ .x = 2, .y = 4 },
                .{ .x = 3, .y = 3 },
            },
            .style = .{ .fg = .{ .indexed = 2 } },
        },
    };
    const plot = ScatterPlot.init(&series);

    var buf = try Buffer.init(std.testing.allocator, 30, 15);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 30, .height = 15 });

    // Plot area is x 8..29, y 0..11; markers at the mapped cells and nowhere else.
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(8, 11));
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(18, 0));
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(29, 6));
    try std.testing.expectEqual(@as(?style_mod.Color, .{ .indexed = 2 }), buf.getStyle(8, 11).fg);
    try std.testing.expectEqual(@as(usize, 4), countChar(buf, '•')); // 3 points + legend
    // Y axis line and labels.
    try std.testing.expectEqual(@as(u21, '│'), buf.getChar(7, 0));
    try std.testing.expectEqual(@as(u21, '│'), buf.getChar(7, 11));
    try std.testing.expectEqual(@as(u21, ' '), buf.getChar(7, 12));
    try expectRow(buf, 4, 0, "4.0");
    try expectRow(buf, 4, 6, "3.0");
    try expectRow(buf, 4, 11, "2.0");
    // X axis line and labels.
    try std.testing.expectEqual(@as(u21, '─'), buf.getChar(8, 12));
    try std.testing.expectEqual(@as(u21, '─'), buf.getChar(29, 12));
    try expectRow(buf, 8, 13, "1.0");
    try expectRow(buf, 19, 13, "2.0");
    try expectRow(buf, 27, 13, "3.0");
    // Legend on the last row.
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(0, 14));
    try expectRow(buf, 2, 14, "Group A");
}

test "ScatterPlot.render with block" {
    const series = [_]ScatterPlot.Series{
        .{
            .name = "Test",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 0, .y = 0 },
                .{ .x = 10, .y = 10 },
            },
        },
    };
    const plot = ScatterPlot.init(&series)
        .withBlock(Block{ .borders = .all, .title = "Scatter", .title_position = .top_left });

    var buf = try Buffer.init(std.testing.allocator, 30, 15);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 30, .height = 15 });

    try expectRow(buf, 2, 0, "Scatter");
    // Inner area is 1,1 28x13: plot area x 9..28, y 1..10, legend on row 13.
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(9, 10));
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(28, 1));
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(1, 13));
    try expectRow(buf, 3, 13, "Test");
    try std.testing.expectEqual(@as(usize, 3), countChar(buf, '•'));
}

test "ScatterPlot.render zero-size area" {
    const series = [_]ScatterPlot.Series{
        .{ .name = "A", .points = &[_]ScatterPlot.Point{.{ .x = 1, .y = 1 }} },
    };
    const plot = ScatterPlot.init(&series);

    var buf = try Buffer.init(std.testing.allocator, 10, 10);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 0, .height = 0 });
    try expectBlank(buf);
}

test "ScatterPlot.render with axes disabled" {
    const series = [_]ScatterPlot.Series{
        .{
            .name = "NoAxes",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 1, .y = 2 },
                .{ .x = 3, .y = 4 },
            },
        },
    };
    const plot = ScatterPlot.init(&series).withShowAxes(false);

    var buf = try Buffer.init(std.testing.allocator, 20, 10);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 20, .height = 10 });

    // Plot area is the full width and 9 rows; the legend takes the last row.
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(0, 8));
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(19, 0));
    try std.testing.expectEqual(@as(usize, 3), countChar(buf, '•'));
    try std.testing.expectEqual(@as(usize, 0), countChar(buf, '│'));
    try std.testing.expectEqual(@as(usize, 0), countChar(buf, '─'));
    try expectRow(buf, 2, 9, "NoAxes");
}

test "ScatterPlot.render uses the first code point of a multi-character marker" {
    const series = [_]ScatterPlot.Series{
        .{
            .name = "M",
            .points = &[_]ScatterPlot.Point{ .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 1 } },
            .marker = "x●",
        },
    };
    const plot = ScatterPlot.init(&series).withShowAxes(false);

    var buf = try Buffer.init(std.testing.allocator, 10, 5);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 10, .height = 5 });

    try std.testing.expectEqual(@as(u21, 'x'), buf.getChar(0, 3));
    try std.testing.expectEqual(@as(u21, 'x'), buf.getChar(9, 0));
    try std.testing.expectEqual(@as(u21, 'x'), buf.getChar(0, 4)); // legend marker
    try std.testing.expectEqual(@as(usize, 3), countChar(buf, 'x'));
    try std.testing.expectEqual(@as(usize, 0), countChar(buf, '•'));
}

test "ScatterPlot.render falls back to the default marker for empty or truncated markers" {
    const points = [_]ScatterPlot.Point{ .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 1 } };
    const series = [_]ScatterPlot.Series{
        .{ .name = "E", .points = &points, .marker = "" },
        .{ .name = "T", .points = &points, .marker = "\xE2\x97" }, // '●' cut short
    };
    const plot = ScatterPlot.init(&series).withShowAxes(false).withShowLegend(false);

    var buf = try Buffer.init(std.testing.allocator, 10, 5);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 10, .height = 5 });

    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(0, 4));
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(9, 0));
    try std.testing.expectEqual(@as(usize, 2), countChar(buf, '•'));
}

test "ScatterPlot.render ignores an area outside the buffer without overflow" {
    const series = [_]ScatterPlot.Series{
        .{
            .name = "Far",
            .points = &[_]ScatterPlot.Point{ .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 1 } },
        },
    };
    const plot = ScatterPlot.init(&series);

    var buf = try Buffer.init(std.testing.allocator, 10, 10);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 65530, .y = 65530, .width = 100, .height = 100 });
    try expectBlank(buf);
    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 65535, .height = 65535 });
    try std.testing.expectEqual(@as(u21, '│'), buf.getChar(7, 0));
}

test "ScatterPlot.render skips non-finite points" {
    const nan = std.math.nan(f64);
    const inf = std.math.inf(f64);
    const series = [_]ScatterPlot.Series{
        .{
            .name = "N",
            .points = &[_]ScatterPlot.Point{
                .{ .x = 0, .y = 0 },
                .{ .x = nan, .y = 1 },
                .{ .x = 1, .y = inf },
                .{ .x = 10, .y = 10 },
            },
        },
    };
    const plot = ScatterPlot.init(&series).withShowAxes(false).withShowLegend(false);

    var buf = try Buffer.init(std.testing.allocator, 11, 5);
    defer buf.deinit();

    plot.render(&buf, Rect{ .x = 0, .y = 0, .width = 11, .height = 5 });

    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(0, 4));
    try std.testing.expectEqual(@as(u21, '•'), buf.getChar(10, 0));
    try std.testing.expectEqual(@as(usize, 2), countChar(buf, '•'));
}
