//! Breaks the text of a line into rows of a number of cells.

const std = @import("std");
const assert = std.debug.assert;
const style_mod = @import("style.zig");
const Line = style_mod.Line;
const Style = style_mod.Style;
const unicode = @import("../unicode.zig");

/// Where a text goes on in the next row. A line end in the text does it always.
pub const Wrap = enum {
    /// Nowhere: what is too long is not shown.
    none,
    /// Between words. A word that is longer than a row is broken like any text.
    word,
    /// Between any two characters.
    char,
};

/// A character of a line. Characters without a width have no place in a row.
pub const Glyph = struct { char: u21, cells: u8, style: Style };

/// A place in the text of a line.
pub const Cursor = struct {
    span: usize = 0,
    byte: usize = 0,

    /// The character at this place; the cursor goes on behind it. Null at the end of the line.
    pub fn next(cursor: *Cursor, line: Line) ?Glyph {
        while (cursor.span < line.spans.len) : (cursor.* = .{ .span = cursor.span + 1 }) {
            const span = line.spans[cursor.span];
            if (cursor.byte == span.content.len) continue;
            const decoded = unicode.decode(span.content[cursor.byte..]);
            cursor.byte += decoded.length;
            const cells = unicode.UnicodeWidth.charWidth(decoded.char);
            const char = if (decoded.char == '\t') ' ' else decoded.char;
            return .{ .char = char, .cells = cells, .style = span.style };
        }
        return null;
    }
};

pub const Row = struct {
    start: Cursor,
    /// Behind the last character.
    end: Cursor,
    cells: usize = 0,
    /// The number of U+0020 in it.
    spaces: usize = 0,
    /// Whether there was no more place, and not the end of a line.
    broken: bool = false,

    /// Adds a character that ends at `end`.
    fn add(row: *Row, glyph: Glyph, end: Cursor) void {
        row.end = end;
        row.cells += glyph.cells;
        if (glyph.char == ' ') row.spaces += 1;
    }
};

/// The rows of a line. Each can have its own width.
pub const Rows = struct {
    line: Line,
    wrap: Wrap,
    /// Where the next row begins.
    at: ?Cursor = .{},

    /// Takes the next row, of at most `width` cells. A line without text is one empty row.
    pub fn next(self: *Rows, width: usize) ?Row {
        assert(width > 0);
        const start = self.at orelse return null;
        var row: Row = .{ .start = start, .end = start };
        // The row as it was behind its last word.
        var words: ?Row = null;
        var in_word = false;
        var cursor = start;
        while (cursor.next(self.line)) |glyph| {
            if (glyph.char == '\n') {
                self.at = cursor;
                return row;
            }
            if (in_word and glyph.char == ' ') words = row;
            if (glyph.cells > width - row.cells) return self.finish(row, words, cursor);
            in_word = glyph.char != ' ';
            row.add(glyph, cursor);
        }
        self.at = null;
        return row;
    }

    /// Ends a row that has no place for the character before `behind`.
    fn finish(self: *Rows, full: Row, words: ?Row, behind: Cursor) Row {
        var row = full;
        switch (self.wrap) {
            .none => self.at = self.lineEnd(full.end),
            .char => self.at = full.end,
            .word => {
                row = words orelse full;
                self.at = if (words == null) full.end else self.afterSpaces(row.end);
            },
        }
        row.broken = self.at != null and self.wrap != .none;
        // A character that is wider than a whole row is left out, so that the rows have an end.
        if (full.cells == 0 and self.wrap != .none) {
            row.end = behind;
            self.at = behind;
        }
        return row;
    }

    /// Where the text goes on behind the spaces at `from`. Null when nothing else follows.
    fn afterSpaces(self: Rows, from: Cursor) ?Cursor {
        var cursor = from;
        var before = from;
        while (cursor.next(self.line)) |glyph| : (before = cursor) {
            if (glyph.char != ' ') return before;
        }
        return null;
    }

    /// Where the text goes on behind the next line end.
    fn lineEnd(self: Rows, from: Cursor) ?Cursor {
        var cursor = from;
        while (cursor.next(self.line)) |glyph| {
            if (glyph.char == '\n') return cursor;
        }
        return null;
    }
};

pub fn rows(line: Line, wrap: Wrap) Rows {
    return .{ .line = line, .wrap = wrap };
}
