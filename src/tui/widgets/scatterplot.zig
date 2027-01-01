//! `ScatterPlot`: points by two numbers.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const axes = @import("axes.zig");

pub const ScatterPlot = struct {
    /// One with a number that is NaN or infinite is left out.
    pub const Point = struct { x: f64, y: f64 };

    pub const Series = struct {
        name: []const u8,
        points: []const Point,
        style: Style = .{},
        /// What stands for each point. It has to take one cell.
        marker: u21 = '•',
    };

    series: []const Series,
    x_axis_label: []const u8 = "",
    y_axis_label: []const u8 = "",
    /// The numbers at the ends of the axes, in place of the smallest and the largest ones. What is
    /// beyond them stands at the edge.
    min_x: ?f64 = null,
    max_x: ?f64 = null,
    min_y: ?f64 = null,
    max_y: ?f64 = null,
    show_legend: bool = true,
    show_axes: bool = true,
    legend_style: Style = .{},
    axis_style: Style = .{ .fg = .{ .indexed = 8 } },
    block: ?Block = null,

    pub fn render(self: ScatterPlot, buffer: *Buffer, area: Rect) void {
        var inside = Block.around(self.block, buffer, area);
        if (self.series.len == 0) return;
        if (self.show_legend) {
            inside = axes.drawLegend(buffer, inside, self.series, self.legend_style);
        }
        var x: axes.Range = .{};
        var y: axes.Range = .{};
        for (self.series) |one| for (one.points) |point| {
            x.include(point.x);
            y.include(point.y);
        };
        y = y.with(self.min_y, self.max_y);
        const sides: axes.Axes = .{
            .y = y,
            .x_name = self.x_axis_label,
            .y_name = self.y_axis_label,
            .style = self.axis_style,
        };
        const room = if (self.show_axes) sides.draw(buffer, inside) else null;
        const plot: axes.Plot = .{
            .buffer = buffer,
            .area = room orelse inside,
            .x = x.with(self.min_x, self.max_x),
            .y = y,
        };
        if (room != null) plot.label(plot.x, self.axis_style);
        for (self.series) |one| for (one.points) |point| {
            plot.mark(plot.placeOf(point.x, point.y), one.marker, one.style);
        };
    }
};
