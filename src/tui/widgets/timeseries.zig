//! `TimeSeriesChart`: a line through numbers that were measured at some time.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const axes = @import("axes.zig");

pub const TimeSeriesChart = struct {
    /// The time is in seconds since 1970. The line has a gap where a value is NaN or infinite.
    pub const Sample = struct { time: i64, value: f64 };

    /// How the times under the axis are written, all of them in UTC.
    pub const TimeFormat = enum {
        /// The number of seconds.
        unix,
        /// 22:13
        hour_minute,
        /// 11/14 22:13
        date_time,
        /// 2023-11-14 22:13:20
        iso8601,

        pub fn text(self: TimeFormat, out: *[32]u8, value: f64) []const u8 {
            return self.print(out, std.math.lossyCast(i64, value)) catch "";
        }

        fn print(self: TimeFormat, out: []u8, time: i64) std.fmt.BufPrintError![]const u8 {
            if (self == .unix) return std.fmt.bufPrint(out, "{d}", .{time});
            // The calendar of Zig ends with its years. These are from 1970 to 9999.
            const seconds: std.time.epoch.EpochSeconds = .{
                .secs = @intCast(std.math.clamp(time, 0, 253402300799)),
            };
            const clock = seconds.getDaySeconds();
            const hour = clock.getHoursIntoDay();
            const minute = clock.getMinutesIntoHour();
            if (self == .hour_minute) {
                return std.fmt.bufPrint(out, "{d:0>2}:{d:0>2}", .{ hour, minute });
            }
            const year = seconds.getEpochDay().calculateYearDay();
            const date = year.calculateMonthDay();
            const month = date.month.numeric();
            const day = date.day_index + 1;
            if (self == .date_time) {
                const format = "{d:0>2}/{d:0>2} {d:0>2}:{d:0>2}";
                return std.fmt.bufPrint(out, format, .{ month, day, hour, minute });
            }
            const format = "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}";
            const second = clock.getSecondsIntoMinute();
            return std.fmt.bufPrint(out, format, .{ year.year, month, day, hour, minute, second });
        }
    };

    samples: []const Sample,
    time_format: TimeFormat = .hour_minute,
    y_axis_label: []const u8 = "",
    /// The numbers at the ends of the axis, in place of the smallest and the largest one. What is
    /// beyond them stands at the edge.
    min_y: ?f64 = null,
    max_y: ?f64 = null,
    line_style: Style = .{ .fg = .{ .indexed = 2 } },
    /// What stands for each sample, if anything does. It has to take one cell.
    marker: ?u21 = '●',
    axis_style: Style = .{ .fg = .{ .indexed = 8 } },
    block: ?Block = null,

    pub fn render(self: TimeSeriesChart, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        if (self.samples.len == 0) return;
        var x: axes.Range = .{};
        var y: axes.Range = .{};
        for (self.samples) |sample| {
            x.include(@floatFromInt(sample.time));
            y.include(sample.value);
        }
        y = y.with(self.min_y, self.max_y);
        const sides: axes.Axes = .{
            .y = y,
            .y_name = self.y_axis_label,
            .style = self.axis_style,
        };
        const room = sides.draw(buffer, inside);
        const plot: axes.Plot = .{ .buffer = buffer, .area = room orelse inside, .x = x, .y = y };
        if (room != null) plot.label(self.time_format, self.axis_style);

        var before: ?axes.Point = null;
        for (self.samples) |sample| {
            const place = plot.placeOf(@floatFromInt(sample.time), sample.value);
            plot.connect(before, place, self.line_style);
            before = place;
        }
        const marker = self.marker orelse return;
        for (self.samples) |sample| {
            const place = plot.placeOf(@floatFromInt(sample.time), sample.value);
            plot.mark(place, marker, self.line_style);
        }
    }
};
