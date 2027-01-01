//! `Paragraph`: a text in rows as wide as its area.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Line = @import("../style.zig").Line;
const wrapping = @import("../wrap.zig");
const Bidi = @import("../../bidi.zig").Bidi;
const Block = @import("block.zig").Block;
const Row = @import("rows.zig").Row;

const Wrap = wrapping.Wrap;

pub const Paragraph = struct {
    pub const Alignment = enum {
        left,
        center,
        right,
        /// Left and right, with wider spaces, in the rows that go on in the next one.
        justify,
    };

    lines: []const Line,
    alignment: Alignment = .left,
    wrap: Wrap = .word,
    /// The first row that is shown. `rowCount` tells how many there are.
    scroll: usize = 0,
    /// Has no effect yet: text is drawn from left to right (ADR 0001).
    direction: Bidi.Direction = .auto,
    /// The empty cells before the first line. One cell at least stays for the text.
    first_line_indent: u16 = 0,
    block: ?Block = null,

    pub fn render(self: Paragraph, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        var rows: Rows = .{ .text = self, .width = inside.width };
        for (0..self.scroll) |_| if (rows.next() == null) return;
        for (0..inside.height) |number| {
            const next = rows.next() orelse return;
            var row: Row = .of(buffer, inside, number);
            row.skip(next.indent);
            self.write(&row, next.line, next.row);
        }
    }

    /// How many rows the text takes in an area of `width`, without the ones of the block.
    pub fn rowCount(self: Paragraph, width: u16) usize {
        const area: Rect = .fromSize(width, std.math.maxInt(u16));
        const inside = if (self.block) |block| block.inner(area) else area;
        var rows: Rows = .{ .text = self, .width = inside.width };
        var count: usize = 0;
        while (rows.next()) |_| count += 1;
        return count;
    }

    fn write(self: Paragraph, row: *Row, line: Line, text: wrapping.Row) void {
        const free = row.left - text.cells;
        switch (self.alignment) {
            .left, .justify => {},
            .center => row.skip(free / 2),
            .right => row.skip(free),
        }
        const wider = if (self.alignment == .justify and text.broken) free else 0;
        var spaces: usize = 0;
        var at = text.start;
        while (!std.meta.eql(at, text.end)) {
            const glyph = at.next(line).?;
            row.put(glyph.char, glyph.cells, glyph.style);
            if (glyph.char != ' ' or wider == 0) continue;
            const more = wider / text.spaces + @intFromBool(spaces < wider % text.spaces);
            for (0..more) |_| row.write(" ", glyph.style);
            spaces += 1;
        }
    }
};

/// The rows of all lines, one after another.
const Rows = struct {
    text: Paragraph,
    width: u16,
    line: usize = 0,
    /// The ones of that line that are left.
    left: ?wrapping.Rows = null,

    const Next = struct { line: Line, row: wrapping.Row, indent: u16 };

    fn next(self: *Rows) ?Next {
        if (self.width == 0) return null;
        while (self.line < self.text.lines.len) {
            const line = self.text.lines[self.line];
            const is_first = self.line == 0 and self.left == null;
            const indent = if (is_first) @min(self.text.first_line_indent, self.width - 1) else 0;
            if (self.left == null) self.left = wrapping.rows(line, self.text.wrap);
            if (self.left.?.next(self.width - indent)) |row| {
                return .{ .line = line, .row = row, .indent = indent };
            }
            self.left = null;
            self.line += 1;
        }
        return null;
    }
};
