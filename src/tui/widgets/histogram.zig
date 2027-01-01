//! `Histogram`: how often something was in each of several ranges, as bars without gaps.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const partOf = @import("barchart.zig").partOf;

pub const Histogram = struct {
    pub const Bin = struct {
        label: []const u8,
        count: u64,
        /// In place of `bar_style`.
        style: ?Style = null,
    };

    /// Whether the bars stand, or lie below each other.
    pub const Orientation = enum { vertical, horizontal };

    bins: []const Bin,
    orientation: Orientation = .vertical,
    bar_char: u21 = '█',
    bar_style: Style = .{ .fg = .{ .indexed = 2 } },
    label_style: Style = .{},
    /// The count next to each bar that is at least one cell long.
    show_values: bool = true,
    /// The length of the longest bar, if it should be shorter than there is room for.
    max_bar_height: ?u16 = null,
    max_bar_width: ?u16 = null,
    block: ?Block = null,

    /// Labels of bars that lie are cut off there.
    const label_width_max = 20;

    /// Leaves out the bins that `area` has no room for.
    pub fn render(self: Histogram, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        var max: u64 = 0;
        for (self.bins) |bin| max = @max(max, bin.count);
        if (max == 0 or inside.height == 0) return;
        switch (self.orientation) {
            .vertical => self.drawStanding(buffer, inside, max),
            .horizontal => self.drawLying(buffer, inside, max),
        }
    }

    /// Labels are in the last row, and each count stands on its bar.
    fn drawStanding(self: Histogram, buffer: *Buffer, area: Rect, max: u64) void {
        const room = area.height -| 1 -| @intFromBool(self.show_values);
        if (room == 0) return;
        const height_max = @min(self.max_bar_height orelse room, room);
        const count: u16 = @intCast(@min(self.bins.len, area.width));
        if (count == 0) return;
        const width = area.width / count;
        const last = area.y +| (area.height - 1);
        for (self.bins[0..count], 0..) |*bin, index| {
            const x = area.x +| @as(u16, @intCast(index)) * width;
            const height = partOf(bin.count, max, height_max);
            self.drawBar(buffer, .{
                .x = x,
                .y = last -| height,
                .width = width,
                .height = height,
            }, bin);
            self.drawMiddle(buffer, x, last, width, bin.label);
            if (!self.show_values or height == 0) continue;
            var digits: [20]u8 = undefined;
            const value = std.fmt.bufPrint(&digits, "{d}", .{bin.count}) catch continue;
            // A part of a number would be another number.
            if (value.len > width) continue;
            self.drawMiddle(buffer, x, last -| height -| 1, width, value);
        }
    }

    /// Labels are in front of the bars, and counts behind them.
    fn drawLying(self: Histogram, buffer: *Buffer, area: Rect, max: u64) void {
        var label_width: u16 = 0;
        for (self.bins) |bin| {
            const width = @min(UnicodeWidth.stringWidth(bin.label), label_width_max);
            label_width = @max(label_width, @as(u16, @intCast(width)));
        }
        const before = label_width + 2;
        const value_width = if (self.show_values) std.fmt.count(" {d}", .{max}) else 0;
        const room = area.width -| before -| @as(u16, @intCast(value_width));
        if (room == 0) return;
        const width_max = @min(self.max_bar_width orelse room, room);
        for (self.bins[0..@min(self.bins.len, area.height)], 0..) |*bin, index| {
            const y = area.y +| @as(u16, @intCast(index));
            const width = partOf(bin.count, max, width_max);
            const x = area.x +| before;
            _ = buffer.drawText(area.x, y, bin.label, self.label_style, label_width);
            self.drawBar(buffer, .{ .x = x, .y = y, .width = width, .height = 1 }, bin);
            if (!self.show_values or width == 0) continue;
            var digits: [20]u8 = undefined;
            const value = std.fmt.bufPrint(&digits, "{d}", .{bin.count}) catch continue;
            buffer.setString(x +| width +| 1, y, value, self.label_style);
        }
    }

    fn drawBar(self: Histogram, buffer: *Buffer, area: Rect, bin: *const Bin) void {
        buffer.fill(area, self.bar_char, bin.style orelse self.bar_style);
    }

    /// As much of `text` as fits into `width` cells, in the middle of them.
    fn drawMiddle(
        self: Histogram,
        buffer: *Buffer,
        x: u16,
        y: u16,
        width: u16,
        text: []const u8,
    ) void {
        const taken = @min(UnicodeWidth.stringWidth(text), width);
        const before: u16 = @intCast(width / 2 - taken / 2);
        _ = buffer.drawText(x +| before, y, text, self.label_style, @intCast(taken));
    }
};
