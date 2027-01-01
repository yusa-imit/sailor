//! `BarChart`: numbers as bars that stand next to each other.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;

pub const BarChart = struct {
    pub const Bar = struct {
        label: []const u8,
        value: u64,
        /// With a color, it counts in place of `bar_style`.
        style: Style = .{},
    };

    bars: []const Bar,
    /// What has a bar of full height. Without it, the largest value.
    max_value: ?u64 = null,
    bar_width: usize = 3,
    bar_gap: usize = 1,
    bar_style: Style = .{},
    value_style: Style = .{},
    label_style: Style = .{},
    block: ?Block = null,

    /// Values stand in the first row and labels in the last, with the bars between them. It leaves
    /// out a value that does not fit, and cuts bars and labels off at the end of `area`.
    pub fn render(self: BarChart, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        if (inside.height < 3) return;
        var max = self.max_value orelse 0;
        if (self.max_value == null) for (self.bars) |bar| {
            max = @max(max, bar.value);
        };
        if (max == 0) return;

        const step = self.bar_width +| self.bar_gap;
        var place: usize = (inside.width -| self.bars.len *| step) / 2;
        for (self.bars) |*bar| {
            if (place >= inside.width) return;
            const before: u16 = @intCast(place);
            self.drawBar(buffer, .{
                .x = inside.x +| before,
                .y = inside.y,
                .width = inside.width - before,
                .height = inside.height,
            }, bar, max);
            place +|= step;
        }
    }

    /// `room` begins where the bar does and ends where the chart does.
    fn drawBar(self: BarChart, buffer: *Buffer, room: Rect, bar: *const Bar, max: u64) void {
        const width: u16 = @intCast(@min(self.bar_width, room.width));
        const last = room.y +| (room.height - 1);
        const height = partOf(bar.value, max, room.height - 2);
        const has_color = bar.style.fg != null or bar.style.bg != null;
        const style = if (has_color) bar.style else self.bar_style;
        buffer.fill(
            .{ .x = room.x, .y = last -| height, .width = width, .height = height },
            '█',
            style,
        );
        _ = buffer.drawText(room.x, last, bar.label, self.label_style, width);

        var digits: [20]u8 = undefined;
        const value = std.fmt.bufPrint(&digits, "{d}", .{bar.value}) catch return;
        const before = self.bar_width / 2;
        if (before +| value.len > room.width) return;
        buffer.setString(room.x +| @as(u16, @intCast(before)), room.y, value, self.value_style);
    }
};

/// How many of `cells` a bar for `value` takes if one for `max` takes all.
pub fn partOf(value: u64, max: u64, cells: u16) u16 {
    return @intCast(@as(u128, @min(value, max)) * cells / max);
}
