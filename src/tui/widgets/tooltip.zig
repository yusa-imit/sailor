//! `Tooltip`: a text beside what it is about.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const Box = @import("overlay.zig").Box;

/// Draw it as long as it is to be seen.
pub const Tooltip = struct {
    pub const Position = enum { above, below, left, right };

    text: []const u8,
    /// What it is about.
    target: Rect,
    /// Null is for the first of `above`, `below`, `right` and `left` with enough room.
    position: ?Position = null,
    /// In a cell between the text and the target.
    show_arrow: bool = true,
    /// Of all of it. The styles of the block are added to it.
    style: Style = .{ .fg = .black, .bg = .bright_yellow },
    block: ?Block = null,

    pub fn render(self: Tooltip, buffer: *Buffer, area: Rect) void {
        const box: Box = .{ .text = self.text, .style = self.style, .block = self.block };
        var place = box.sizeIn(area);

        const target = self.target;
        const gap: u16 = @intFromBool(self.show_arrow);
        const middle: struct { x: u16, y: u16 } = .{
            .x = target.x +| target.width / 2,
            .y = target.y +| target.height / 2,
        };
        place.x = middle.x -| place.width / 2;
        place.y = middle.y -| place.height / 2;
        const char: u21, const x, const y = switch (self.position orelse self.roomy(place, area)) {
            .above => arrow: {
                place.y = target.y -| gap -| place.height;
                break :arrow .{ '▼', middle.x, target.y -| 1 };
            },
            .below => arrow: {
                place.y = target.y +| target.height +| gap;
                break :arrow .{ '▲', middle.x, target.y +| target.height };
            },
            .left => arrow: {
                place.x = target.x -| gap -| place.width;
                break :arrow .{ '▶', target.x -| 1, middle.y };
            },
            .right => arrow: {
                place.x = target.x +| target.width +| gap;
                break :arrow .{ '◀', target.x +| target.width, middle.y };
            },
        };
        place.x = std.math.clamp(place.x, area.x, area.x +| (area.width - place.width));
        place.y = std.math.clamp(place.y, area.y, area.y +| (area.height - place.height));
        _ = box.render(buffer, place);
        const has_cell = area.contains(x, y) and !place.contains(x, y) and !target.contains(x, y);
        if (!self.show_arrow or !has_cell) return;
        buffer.set(x, y, .{ .char = char, .style = .{ .fg = self.style.bg } });
    }

    /// The first side of the target with room for `size`.
    fn roomy(self: Tooltip, size: Rect, area: Rect) Position {
        const target = self.target;
        const gap: u16 = @intFromBool(self.show_arrow);
        const sides = [_]struct { Position, u16, u16 }{
            .{ .above, target.y -| area.y, size.height },
            .{ .below, area.y +| area.height -| target.y -| target.height, size.height },
            .{ .right, area.x +| area.width -| target.x -| target.width, size.width },
            .{ .left, target.x -| area.x, size.width },
        };
        for (sides) |side| {
            const position, const room, const needed = side;
            if (room >= needed +| gap) return position;
        }
        return .below;
    }
};
