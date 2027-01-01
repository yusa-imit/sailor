//! `Notification`: what has just happened, at the edge.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const Box = @import("overlay.zig").Box;
const Row = @import("rows.zig").Row;

/// Draw it as long as it is to be seen.
pub const Notification = struct {
    pub const Level = enum {
        info,
        success,
        warning,
        err,

        fn icon(self: Level) []const u8 {
            return switch (self) {
                .info => "ℹ",
                .success => "✓",
                .warning => "⚠",
                .err => "✗",
            };
        }

        fn style(self: Level) Style {
            return .{ .fg = switch (self) {
                .info => .bright_blue,
                .success => .bright_green,
                .warning => .bright_yellow,
                .err => .bright_red,
            } };
        }
    };

    pub const Position = enum {
        top_left,
        top_center,
        top_right,
        bottom_left,
        bottom_center,
        bottom_right,
    };

    text: []const u8,
    level: Level = .info,
    position: Position = .top_right,
    /// Null is for as many cells as it needs. A text goes over at most four of five columns.
    width: ?u16 = null,
    /// It is added to the color of the level, and the styles of the block to it.
    style: Style = .{},
    block: ?Block = .{},

    pub fn render(self: Notification, buffer: *Buffer, area: Rect) void {
        const style = self.level.style().merge(self.style);
        const box: Box = .{
            .text = self.text,
            .style = style,
            .block = self.block,
            .width = self.width,
            // The icon and a cell behind it.
            .before = 2,
        };
        const x: u8 = switch (self.position) {
            .top_left, .bottom_left => 0,
            .top_center, .bottom_center => 50,
            .top_right, .bottom_right => 100,
        };
        const y: u8 = switch (self.position) {
            .top_left, .top_center, .top_right => 0,
            .bottom_left, .bottom_center, .bottom_right => 100,
        };
        const inside = box.render(buffer, box.placeIn(area, x, y));
        if (inside.height == 0) return;
        var row: Row = .of(buffer, inside, 0);
        row.write(self.level.icon(), style);
    }
};
