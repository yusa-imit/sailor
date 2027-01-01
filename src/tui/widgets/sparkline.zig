//! `Sparkline`: numbers as a row of small bars, one cell for each.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;

pub const Sparkline = struct {
    data: []const u64,
    /// What has the highest bar. Without it, the largest number in `data`.
    max_value: ?u64 = null,
    /// The bars from the lowest to the highest. Each has to take one cell.
    bars: []const u21 = &.{ '▁', '▂', '▃', '▄', '▅', '▆', '▇', '█' },
    style: Style = .{},
    block: ?Block = null,

    /// Draws into the last row of `area`, and leaves out what does not fit.
    pub fn render(self: Sparkline, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        if (inside.height == 0 or self.data.len == 0) return;
        const y = inside.y +| (inside.height - 1);
        const max = self.max_value orelse std.mem.max(u64, self.data);
        for (self.data[0..@min(self.data.len, inside.width)], 0..) |value, index| {
            const x = inside.x +| @as(u16, @intCast(index));
            buffer.set(x, y, .{ .char = self.barOf(value, max), .style = self.style });
        }
    }

    fn barOf(self: Sparkline, value: u64, max: u64) u21 {
        if (self.bars.len == 0) return ' ';
        // As `u128`, or the largest numbers would not fit.
        const last: u128 = self.bars.len - 1;
        return self.bars[if (max == 0) 0 else @intCast(@min(value, max) * last / max)];
    }
};
