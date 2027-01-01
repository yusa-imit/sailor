//! `LineChart`: one line for each series of numbers, over labels or none.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const Block = @import("block.zig").Block;
const axes = @import("axes.zig");

pub const LineChart = struct {
    pub const Series = struct {
        name: []const u8,
        /// They stand at the same distance from each other. The line has a gap where a number is
        /// NaN or infinite.
        data: []const f64,
        style: Style = .{},
        /// What stands for each number. It has to take one cell.
        marker: u21 = '•',
    };

    series: []const Series,
    /// One for each number. What would run into the label before it is left out.
    x_labels: []const []const u8 = &.{},
    x_axis_label: []const u8 = "",
    y_axis_label: []const u8 = "",
    /// The numbers at the ends of the axis, in place of the smallest and the largest one. What is
    /// beyond them stands at the edge.
    min_y: ?f64 = null,
    max_y: ?f64 = null,
    show_legend: bool = true,
    show_axes: bool = true,
    legend_style: Style = .{},
    axis_style: Style = .{ .fg = .{ .indexed = 8 } },
    block: ?Block = null,

    pub fn render(self: LineChart, buffer: *Buffer, area: Rect) void {
        var inside = Block.around(self.block, buffer, area);
        if (self.series.len == 0) return;
        if (self.show_legend) {
            inside = axes.drawLegend(buffer, inside, self.series, self.legend_style);
        }
        var y: axes.Range = .{};
        var longest: usize = 0;
        for (self.series) |one| {
            longest = @max(longest, one.data.len);
            for (one.data) |value| y.include(value);
        }
        y = y.with(self.min_y, self.max_y);

        const sides: axes.Axes = .{
            .y = y,
            .x_name = self.x_axis_label,
            .y_name = self.y_axis_label,
            .has_labels = self.x_labels.len > 0,
            .style = self.axis_style,
        };
        const room = if (self.show_axes) sides.draw(buffer, inside) else null;
        const x: axes.Range = .{ .min = 0, .max = @floatFromInt(longest -| 1) };
        if (room) |place| self.drawLabels(buffer, place, x);
        for (self.series) |one| {
            const last: f64 = @floatFromInt(one.data.len -| 1);
            const plot: axes.Plot = .{
                .buffer = buffer,
                .area = room orelse inside,
                .x = .{ .min = 0, .max = last },
                .y = y,
            };
            drawSeries(plot, one);
        }
    }

    fn drawSeries(plot: axes.Plot, series: Series) void {
        var before: ?axes.Point = null;
        for (series.data, 0..) |value, index| {
            const place = plot.placeOf(@floatFromInt(index), value);
            plot.connect(before, place, series.style);
            before = place;
        }
        for (series.data, 0..) |value, index| {
            plot.mark(plot.placeOf(@floatFromInt(index), value), series.marker, series.style);
        }
    }

    fn drawLabels(self: LineChart, buffer: *Buffer, plot: Rect, x: axes.Range) void {
        var free: usize = 0;
        for (self.x_labels, 0..) |label, index| {
            if (@as(f64, @floatFromInt(index)) > x.max) break;
            const width = UnicodeWidth.stringWidth(label);
            if (width > plot.width) continue;
            const column = x.cellOf(@floatFromInt(index), plot.width) orelse return;
            const start: u16 = @intCast(@min(column, plot.width - width));
            if (start < free) continue;
            buffer.setString(plot.x +| start, plot.y +| plot.height +| 1, label, self.axis_style);
            free = start + width + 1;
        }
    }
};
