//! `TextArea`: lines of a text with a cursor in it.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const unicode = @import("../../unicode.zig");
const UnicodeWidth = unicode.UnicodeWidth;
const Wrap = @import("../wrap.zig").Wrap;
const Block = @import("block.zig").Block;
const Row = @import("rows.zig").Row;

pub const TextArea = struct {
    /// Without line ends.
    lines: []const []const u8,
    /// Where the next character goes. Null shows none.
    cursor: ?Place = null,
    /// The first line and the first cell of the lines that are shown. As far as it takes to have
    /// the cursor there, others are.
    scroll_y: usize = 0,
    /// Without effect when lines are wrapped.
    scroll_x: usize = 0,
    /// Wrapped lines leave the last cell of a row to the cursor.
    wrap: Wrap = .none,
    /// From one place to another one, in any order.
    selection: ?[2]Place = null,
    /// The style of the character at a byte of a line, for the colors of a language.
    highlighter: ?*const fn (line: []const u8, byte: usize) Style = null,
    show_line_numbers: bool = false,
    text_style: Style = .{},
    /// This one and the one of the cursor are added to the style of the text.
    selection_style: Style = .{ .reverse = true },
    cursor_style: Style = .{ .reverse = true },
    line_number_style: Style = .{ .dim = true },
    block: ?Block = null,

    pub const Place = struct {
        line: usize = 0,
        byte: usize = 0,

        fn isBefore(self: Place, other: Place) bool {
            return if (self.line == other.line) self.byte < other.byte else self.line < other.line;
        }
    };

    pub fn render(self: TextArea, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        const number_width = self.numberWidth();
        if (inside.height == 0 or inside.width <= number_width) return;
        const width = inside.width - number_width;

        var shown = self;
        if (shown.cursor) |*place| place.line = @min(place.line, self.lines.len -| 1);
        shown.scroll_x = shown.firstCell(width);
        var parts: Parts = .{ .text = &shown, .width = width, .line = self.scroll_y };
        if (shown.cursor) |place| parts.goTo(place, inside.height);
        for (0..inside.height) |number| {
            const part = parts.next() orelse return;
            var row: Row = .of(buffer, inside, number);
            if (number_width > 0 and part.start == 0) shown.writeNumber(row, part.line);
            row.skip(number_width);
            shown.write(&row, part);
        }
    }

    /// With the cell between the numbers and the text.
    fn numberWidth(self: TextArea) u16 {
        if (!self.show_line_numbers) return 0;
        return @intCast(std.fmt.count("{d}", .{@max(1, self.lines.len)}) + 1);
    }

    fn writeNumber(self: TextArea, all: Row, line: usize) void {
        var buffer: [20]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, "{d}", .{line + 1}) catch unreachable; // proof: u64
        var row = all;
        row.skip(self.numberWidth() - 1 - text.len);
        row.write(text, self.line_number_style);
    }

    fn lineAt(self: TextArea, number: usize) []const u8 {
        return if (self.lines.len == 0) "" else self.lines[number];
    }

    /// The cell of the lines that is shown at the left.
    fn firstCell(self: TextArea, width: u16) usize {
        if (self.wrap != .none) return 0;
        const cursor = self.cursor orelse return self.scroll_x;
        const line = self.lineAt(cursor.line);
        var before: usize = 0;
        var cells: u16 = 1;
        var at: usize = 0;
        while (at < line.len) {
            const char: Char = .at(line, at);
            if (char.end > cursor.byte) {
                cells = char.cells;
                break;
            }
            before += char.cells;
            at = char.end;
        }
        return @min(before, @max(self.scroll_x, (before + cells) -| width));
    }

    fn write(self: TextArea, row: *Row, part: Part) void {
        const line = self.lineAt(part.line);
        var skipped: usize = 0;
        var at = part.start;
        while (at < part.end) {
            const char: Char = .at(line, at);
            if (char.cells > row.left) return;
            const style = self.styleAt(.{ .line = part.line, .byte = at }, char.end);
            if (skipped < self.scroll_x) {
                skipped += char.cells;
                // The second half of a character of two cells.
                if (skipped > self.scroll_x) row.put(' ', 1, style);
            } else row.put(char.first, char.cells, style);
            at = char.end;
        }
        const cursor = self.cursor orelse return;
        if (at < line.len or cursor.line != part.line or cursor.byte < at) return;
        row.put(' ', 1, self.text_style.merge(self.cursor_style));
    }

    /// The style of the character from `place` to the byte `end`.
    fn styleAt(self: TextArea, place: Place, end: usize) Style {
        var style = self.text_style;
        if (self.highlighter) |styleOf| {
            style = style.merge(styleOf(self.lineAt(place.line), place.byte));
        }
        if (self.selection) |ends| {
            const first = @intFromBool(ends[1].isBefore(ends[0]));
            const is_selected = !place.isBefore(ends[first]) and place.isBefore(ends[1 - first]);
            if (is_selected) style = style.merge(self.selection_style);
        }
        if (self.cursor) |cursor| {
            const is_here = !cursor.isBefore(place) and
                cursor.isBefore(.{ .line = place.line, .byte = end });
            if (is_here) style = style.merge(self.cursor_style);
        }
        return style;
    }
};

/// A character with the marks over it.
const Char = struct {
    first: u21,
    /// Behind the marks.
    end: usize,
    cells: u16,

    fn at(line: []const u8, start: usize) Char {
        const first = unicode.decode(line[start..]);
        var end = start + first.length;
        // No mark is ASCII.
        while (end < line.len and !std.ascii.isAscii(line[end])) {
            const next = unicode.decode(line[end..]);
            if (UnicodeWidth.charWidth(next.char) > 0) break;
            end += next.length;
        }
        return .{
            .first = first.char,
            .end = end,
            .cells = UnicodeWidth.charWidth(first.char),
        };
    }
};

/// What stands in one row.
const Part = struct { line: usize, start: usize, end: usize };

/// The rows that the lines take.
const Parts = struct {
    text: *const TextArea,
    width: u16,
    line: usize,
    start: usize = 0,

    fn next(self: *Parts) ?Part {
        if (self.line >= @max(1, self.text.lines.len)) return null;
        const line = self.text.lineAt(self.line);
        var part: Part = .{ .line = self.line, .start = self.start, .end = line.len };
        if (self.text.wrap != .none) {
            part.end = part.start + lengthOf(line[part.start..], self.width, self.text.wrap);
        }
        const is_last = part.end == line.len;
        self.start = if (is_last) 0 else part.end;
        self.line += @intFromBool(is_last);
        return part;
    }

    /// Goes back or on until the cursor is in the next `height` rows.
    fn goTo(self: *Parts, cursor: TextArea.Place, height: u16) void {
        self.line = @min(cursor.line, @max(self.line, (cursor.line + 1) -| height));
        var ahead = self.*;
        var count: usize = 0;
        while (ahead.next()) |part| {
            count += 1;
            // The next row is one of another line, or begins behind the cursor.
            if (part.line == cursor.line and (ahead.start == 0 or ahead.start > cursor.byte)) break;
        }
        for (0..count -| height) |_| _ = self.next();
    }

    /// How many bytes of a line go into a row of `width` cells. At least one character does.
    fn lengthOf(line: []const u8, width: u16, wrap: Wrap) usize {
        if (line.len == 0) return 0;
        const fitting = UnicodeWidth.truncate(line, @max(width - 1, 1));
        if (fitting == line.len) return fitting;
        if (wrap == .word) {
            // Behind the last word. The space behind it can stand in the last cell, but not at the
            // end of the line, where the cursor needs that cell.
            const space = std.mem.findScalarLast(u8, line[0 .. fitting + 1], ' ') orelse 0;
            const has_word = std.mem.trimStart(u8, line[0..space], " ").len > 0;
            if (has_word and space + 1 < line.len) return space + 1;
        }
        return @max(fitting, unicode.decode(line).length);
    }
};
