//! `StatusBar`: a row with texts at the left, in the middle and at the right.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const style_mod = @import("../style.zig");
const Style = style_mod.Style;
const Span = style_mod.Span;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const Row = @import("rows.zig").Row;

pub const StatusBar = struct {
    /// Without room for all three, the one in the middle is left out, and the one at the right
    /// stands over the end of the left one.
    left: []const Span = &.{},
    center: []const Span = &.{},
    right: []const Span = &.{},
    /// The spans have it too, as far as they have no own one.
    style: Style = .{ .bg = .bright_black },

    pub fn render(self: StatusBar, buffer: *Buffer, area: Rect) void {
        if (area.height == 0) return;
        const row: Row = .of(buffer, area, 0);
        var all = row;
        all.fill(self.style);
        const left = widthOf(self.left);
        const center = widthOf(self.center);
        const right = widthOf(self.right);
        self.write(row, 0, self.left);
        if (right < area.width) self.write(row, area.width - right, self.right);
        const free = area.width -| left -| right;
        if (center <= free) self.write(row, left + (free - center) / 2, self.center);
    }

    fn write(self: StatusBar, all: Row, start: usize, spans: []const Span) void {
        var row = all;
        row.skip(start);
        for (spans) |span| row.write(span.content, self.style.merge(span.style));
    }

    fn widthOf(spans: []const Span) usize {
        var width: usize = 0;
        for (spans) |span| width += UnicodeWidth.stringWidth(span.content);
        return width;
    }
};
