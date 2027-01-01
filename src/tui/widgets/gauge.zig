//! `Gauge`: a bar that shows how much of something is done.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;

pub const Gauge = struct {
    /// From 0 to 1.
    ratio: f64 = 0.0,
    /// Stands in the middle if it fits, such as `50%`.
    label: ?[]const u8 = null,
    filled_char: u21 = '█',
    empty_char: u21 = ' ',
    filled_style: Style = .{ .fg = .green },
    empty_style: Style = .{},
    /// Without a background it takes the one of the bar.
    label_style: Style = .{ .bold = true },
    block: ?Block = null,

    pub fn render(self: Gauge, buffer: *Buffer, area: Rect) void {
        var row = Block.around(self.block, buffer, area);
        row.height = @min(row.height, 1);
        const ratio = if (std.math.isNan(self.ratio)) 0 else std.math.clamp(self.ratio, 0, 1);
        const filled: u16 = @intFromFloat(@as(f64, @floatFromInt(row.width)) * ratio);
        var done = row;
        done.width = filled;
        buffer.fill(row, self.empty_char, self.empty_style);
        buffer.fill(done, self.filled_char, self.filled_style);

        const label = self.label orelse return;
        const width = UnicodeWidth.stringWidth(label);
        if (width > row.width or row.height == 0) return;
        const before: u16 = @intCast((row.width - width) / 2);
        // The part of it that stands over what is done, and the other one.
        const split = UnicodeWidth.truncate(label, filled -| before);
        var x = row.x +| before;
        for ([_][]const u8{ label[0..split], label[split..] }, [_]Style{
            self.filled_style, self.empty_style,
        }) |part, bar| {
            var style = self.label_style;
            style.bg = style.bg orelse bar.bg;
            x +|= buffer.drawText(x, row.y, part, style, row.width);
        }
    }
};
