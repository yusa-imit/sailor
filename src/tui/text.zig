//! Text with more than one style: a `Line` is made of `Span`s.

const std = @import("std");
const Style = @import("../color.zig").Style;
const UnicodeWidth = @import("../unicode.zig").UnicodeWidth;

pub const Span = struct {
    content: []const u8,
    style: Style = .{},
};

pub const Line = struct {
    spans: []const Span,

    /// The number of cells that it takes.
    pub fn width(self: Line) usize {
        var cells: usize = 0;
        for (self.spans) |span| cells += UnicodeWidth.stringWidth(span.content);
        return cells;
    }
};

test "Line.width" {
    const line: Line = .{ .spans = &.{ .{ .content = "ab " }, .{ .content = "한글" } } };
    try std.testing.expectEqual(7, line.width());
    try std.testing.expectEqual(0, (Line{ .spans = &.{} }).width());
}
