//! `Input`: a row in which a text is written.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const TextArea = @import("textarea.zig").TextArea;

pub const Input = struct {
    value: []const u8,
    /// The byte of `value` before which the next character goes. Null shows none.
    cursor: ?usize = null,
    /// What stands there as long as `value` is empty.
    placeholder: []const u8 = "",
    /// Of the whole row.
    style: Style = .{},
    cursor_style: Style = .{ .reverse = true },
    placeholder_style: Style = .{ .fg = .bright_black },
    block: ?Block = null,

    pub fn render(self: Input, buffer: *Buffer, area: Rect) void {
        var inside = Block.around(self.block, buffer, area);
        inside.height = @min(inside.height, 1);
        buffer.fill(inside, ' ', self.style);
        var text: TextArea = .{
            .lines = &.{self.value},
            .cursor = if (self.cursor) |byte| .{ .byte = byte } else null,
            .text_style = self.style,
            .cursor_style = self.cursor_style,
        };
        if (self.value.len == 0 and self.placeholder.len > 0) {
            text.lines = &.{self.placeholder};
            text.text_style = self.style.merge(self.placeholder_style);
            if (text.cursor) |*place| place.byte = 0;
        }
        text.render(buffer, inside);
    }
};
