//! What `LineChart`, `TimeSeriesChart` and `ScatterPlot` share: the place of a value, the axes
//! around the values, and the names above them.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const line_iter = @import("../line_iter.zig");
const unicode = @import("../../unicode.zig");
const UnicodeWidth = unicode.UnicodeWidth;

pub const Point = line_iter.Point;

/// The values from one end of an axis to the other.
pub const Range = struct {
    min: f64 = std.math.inf(f64),
    max: f64 = -std.math.inf(f64),

    /// Moves an end so that `value` is in the range. NaN and the infinite values have no place.
    pub fn include(self: *Range, value: f64) void {
        if (!std.math.isFinite(value)) return;
        self.min = @min(self.min, value);
        self.max = @max(self.max, value);
    }

    /// The same range with the ends that a program sets.
    pub fn with(self: Range, min: ?f64, max: ?f64) Range {
        const found: Range = if (self.min > self.max) .{ .min = 0, .max = 0 } else self;
        return .{ .min = finite(min) orelse found.min, .max = finite(max) orelse found.max };
    }

    fn finite(value: ?f64) ?f64 {
        return if (std.math.isFinite(value orelse return null)) value else null;
    }

    /// Half of each, since the sum of two large numbers is infinite.
    pub fn middle(self: Range) f64 {
        return self.min / 2 + self.max / 2;
    }

    /// A number of the axis, with as many digits as it takes to tell the ends apart.
    pub fn text(self: Range, out: *[32]u8, value: f64) []const u8 {
        const span = self.max - self.min;
        const is_long = @max(@abs(self.min), @abs(self.max)) >= 1e7 or (span > 0 and span < 1e-5);
        if (is_long) return std.fmt.bufPrint(out, "{e:.1}", .{value}) catch "";
        const digits: usize = if (span > 0 and span < 1) @trunc(2 - @log10(span)) else 1;
        return std.fmt.bufPrint(out, "{d:.[1]}", .{ value, digits }) catch "";
    }

    /// Which of `cells` stands for `value`. Values beyond the ends stand there, and all stand in
    /// the middle if the ends are the same.
    pub fn cellOf(self: Range, value: f64, cells: u16) ?u16 {
        if (cells == 0 or !std.math.isFinite(value)) return null;
        const last: f64 = @floatFromInt(cells - 1);
        const whole = self.max / 2 - self.min / 2;
        if (!(whole > 0)) return (cells - 1) / 2;
        const part = value / 2 - self.min / 2;
        const exact = part * last / whole;
        const cell = if (std.math.isFinite(exact)) exact else part / whole * last;
        return @intFromFloat(std.math.clamp(cell, 0, last));
    }
};

/// The part of a chart that shows the values.
pub const Plot = struct {
    buffer: *Buffer,
    area: Rect,
    x: Range,
    y: Range,

    /// Nothing for a value that is not finite.
    pub fn placeOf(self: Plot, x: f64, y: f64) ?Point {
        const column = self.x.cellOf(x, self.area.width) orelse return null;
        const row = self.y.cellOf(y, self.area.height) orelse return null;
        return .{ .x = self.area.x +| column, .y = self.area.y +| (self.area.height - 1 - row) };
    }

    pub fn mark(self: Plot, place: ?Point, marker: u21, style: Style) void {
        const at = place orelse return;
        self.buffer.set(at.x, at.y, .{ .char = marker, .style = style });
    }

    /// Writes what stands at the ends of the axis and in its middle into the row under it. `format`
    /// has a `text`, like that of `Range`. What does not fit or would run into another one is left
    /// out.
    pub fn label(self: Plot, format: anytype, style: Style) void {
        const row = self.area.y +| self.area.height +| 1;
        const width = self.area.width;
        const center = (width - 1) / 2;
        var middle_text: [32]u8 = undefined;
        const middle = format.text(&middle_text, self.x.middle());
        if (!(self.x.max > self.x.min)) {
            if (middle.len > width) return;
            const before: u16 = @intCast(@min(center, width - middle.len));
            self.buffer.setString(self.area.x +| before, row, middle, style);
            return;
        }
        var text: [32]u8 = undefined;
        const first = format.text(&text, self.x.min);
        if (first.len > width) return;
        self.buffer.setString(self.area.x, row, first, style);
        const used = first.len;
        const last = format.text(&text, self.x.max);
        if (used + 1 + last.len > width) return;
        const end = width - @as(u16, @intCast(last.len));
        self.buffer.setString(self.area.x +| end, row, last, style);
        if (center <= used or center + middle.len >= end) return;
        self.buffer.setString(self.area.x +| center, row, middle, style);
    }

    /// A line from `from` to `to`, or a dot at `to` if the value before it is missing.
    pub fn connect(self: Plot, from: ?Point, to: ?Point, style: Style) void {
        const end = to orelse return;
        const start = from orelse end;
        var line: line_iter.LineIter = .init(start.x, start.y, end.x, end.y);
        while (line.next()) |point| self.mark(point, '·', style);
    }
};

/// The two lines beside the values, with their numbers and names.
pub const Axes = struct {
    y: Range,
    /// It stands from top to bottom, and is left out if it is longer than the axis.
    y_name: []const u8 = "",
    x_name: []const u8 = "",
    /// Whether the row under the axis is for labels, which the chart draws.
    has_labels: bool = true,
    style: Style = .{},

    /// Draws them at the left and at the lower edge of `area`, and returns the place that is left
    /// for the values. Without room for three rows and columns of them, it draws nothing.
    pub fn draw(self: Axes, buffer: *Buffer, area: Rect) ?Rect {
        const has_name = self.x_name.len > 0;
        const below = @as(u16, 1) + @intFromBool(self.has_labels) + @intFromBool(has_name);
        const rows = area.height -| below;
        if (rows < 3) return null;

        var texts: [3][32]u8 = undefined;
        const values = [_]f64{ self.y.max, self.y.middle(), self.y.min };
        var labels: [3][]const u8 = undefined;
        for (&labels, &texts, values) |*label, *text, value| label.* = self.y.text(text, value);
        const label_width: u16 = @intCast(@max(labels[0].len, labels[1].len, labels[2].len));
        const name = uprightSize(self.y_name);
        const name_width = if (name.width == 0 or name.height > rows) 0 else name.width + 1;
        const left = name_width + label_width + 1;
        const columns = area.width -| left;
        if (columns < 3) return null;

        const plot: Rect = .{ .x = area.x +| left, .y = area.y, .width = columns, .height = rows };
        const line_x = plot.x - 1;
        const line_y = plot.y +| rows;
        var line: Rect = .{ .x = line_x, .y = plot.y, .width = 1, .height = rows };
        buffer.fill(line, '│', self.style);
        line = .{ .x = plot.x, .y = line_y, .width = columns, .height = 1 };
        buffer.fill(line, '─', self.style);
        buffer.set(line_x, line_y, .{ .char = '└', .style = self.style });
        const last = rows - 1;
        for (labels, [_]u16{ 0, last - last / 2, last }, 0..) |label, row, index| {
            // All three are the same if the ends are.
            if (index != 1 and !(self.y.max > self.y.min)) continue;
            const x = line_x -| @as(u16, @intCast(label.len));
            buffer.setString(x, plot.y +| row, label, self.style);
        }
        if (name_width > 0) self.drawUpright(buffer, area.x, area.y +| (rows - name.height) / 2);
        if (has_name) {
            const width: u16 = @intCast(@min(UnicodeWidth.stringWidth(self.x_name), columns));
            const x = plot.x +| (columns - width) / 2;
            _ = buffer.drawText(x, line_y +| (below - 1), self.x_name, self.style, width);
        }
        return plot;
    }

    fn drawUpright(self: Axes, buffer: *Buffer, x: u16, top: u16) void {
        var y = top;
        var rest = self.y_name;
        while (rest.len > 0) {
            const next = unicode.decode(rest);
            rest = rest[next.length..];
            if (UnicodeWidth.charWidth(next.char) == 0) continue;
            buffer.set(x, y, .{ .char = next.char, .style = self.style });
            y +|= 1;
        }
    }
};

/// The cells that `text` takes with its characters one under the other.
fn uprightSize(text: []const u8) struct { width: u16, height: u16 } {
    var width: u16 = 0;
    var height: u16 = 0;
    var rest = text;
    while (rest.len > 0) {
        const next = unicode.decode(rest);
        rest = rest[next.length..];
        const cells = UnicodeWidth.charWidth(next.char);
        width = @max(width, cells);
        height +|= @intFromBool(cells > 0);
    }
    return .{ .width = width, .height = height };
}

/// Writes the marker and the name of each of `series` into the first row of `area`, and returns the
/// rows below it. They need more than one row.
pub fn drawLegend(buffer: *Buffer, area: Rect, series: anytype, style: Style) Rect {
    if (area.height < 2) return area;
    var used: u16 = 0;
    for (series) |one| {
        if (used >= area.width) break;
        buffer.set(area.x +| used, area.y, .{ .char = one.marker, .style = one.style });
        used +|= 2;
        const room = area.width -| used;
        used +|= buffer.drawText(area.x +| used, area.y, one.name, style, room) +| 2;
    }
    return .{ .x = area.x, .y = area.y +| 1, .width = area.width, .height = area.height - 1 };
}
