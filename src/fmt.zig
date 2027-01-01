//! Results for people, as a `Table`, and for programs, as `Csv`. For JSON there is
//! `std.json.Stringify`.

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Span = @import("tui/text.zig").Span;
const unicode = @import("unicode.zig");
const UnicodeWidth = unicode.UnicodeWidth;
const wrap = @import("tui/wrap.zig");

/// Texts in columns that are as wide as what is in them.
pub const Table = struct {
    columns: []const Column,
    rows: []const Row,
    /// A frame, and lines between the columns.
    borders: bool = true,

    pub const Column = struct {
        title: []const u8,
        alignment: Alignment = .left,
        /// A text with more cells goes on in the next line.
        max_width: usize = std.math.maxInt(usize),
    };

    pub const Alignment = enum { left, center, right };

    /// One text for each column. Without one, the cell stays empty.
    pub const Row = []const []const u8;

    /// A cell of the row that is written, and the width of its column.
    const Cell = struct { width: usize, spans: [1]Span, rows: wrap.Rows };

    pub fn write(
        self: Table,
        gpa: Allocator,
        writer: *Writer,
    ) (Allocator.Error || Writer.Error)!void {
        const cells = try gpa.alloc(Cell, self.columns.len);
        defer gpa.free(cells);
        for (self.columns, cells, 0..) |column, *cell, index| {
            cell.width = UnicodeWidth.textWidth(column.title);
            for (self.rows) |row| {
                cell.width = @max(cell.width, UnicodeWidth.textWidth(textAt(row, index)));
            }
            cell.width = @min(cell.width, column.max_width);
            cell.spans = .{.{ .content = column.title }};
        }

        if (self.borders) try writeBorder(writer, cells, .{ "┌─", "─┬─", "─┐" });
        try self.writeCells(writer, cells);
        const between: [3][]const u8 = .{ "├─", "─┼─", "─┤" };
        try writeBorder(writer, cells, if (self.borders) between else .{ "", "  ", "" });
        for (self.rows) |row| {
            for (cells, 0..) |*cell, index| cell.spans = .{.{ .content = textAt(row, index) }};
            try self.writeCells(writer, cells);
        }
        if (self.borders) try writeBorder(writer, cells, .{ "└─", "─┴─", "─┘" });
    }

    fn textAt(row: Row, index: usize) []const u8 {
        return if (index < row.len) row[index] else "";
    }

    fn writeBorder(writer: *Writer, cells: []const Cell, parts: [3][]const u8) Writer.Error!void {
        try writer.writeAll(parts[0]);
        for (cells, 0..) |cell, index| {
            if (index > 0) try writer.writeAll(parts[1]);
            try writer.splatBytesAll("─", cell.width);
        }
        try writer.writeAll(parts[2]);
        try writer.writeByte('\n');
    }

    /// Writes as many lines as the longest text needs.
    fn writeCells(self: Table, writer: *Writer, cells: []Cell) Writer.Error!void {
        for (cells) |*cell| cell.rows = wrap.rows(.{ .spans = &cell.spans }, .word);
        var is_end = false;
        while (!is_end) {
            is_end = true;
            // Spaces that come before the next text or border, if there is one.
            var gap: usize = 0;
            if (self.borders) try writer.writeAll("│ ");
            for (cells, self.columns, 0..) |*cell, column, index| {
                if (index > 0 and self.borders) {
                    try writer.splatByteAll(' ', gap);
                    try writer.writeAll(" │ ");
                    gap = 0;
                } else if (index > 0) gap += 2;
                gap = try writeCell(writer, cell, column.alignment, gap);
                if (cell.rows.at != null) is_end = false;
            }
            if (self.borders) {
                try writer.splatByteAll(' ', gap);
                try writer.writeAll(" │");
            }
            try writer.writeByte('\n');
        }
    }

    /// Writes the next line of a cell behind `gap` spaces, and returns how many are behind it.
    fn writeCell(
        writer: *Writer,
        cell: *Cell,
        alignment: Alignment,
        gap: usize,
    ) Writer.Error!usize {
        // A column without any text has no cells, but its texts have a line.
        const row = cell.rows.next(@max(1, cell.width)) orelse return gap + cell.width;
        // Also when a character is wider than the column.
        if (row.cells == 0) return gap + cell.width;
        const free = cell.width - row.cells;
        const before = switch (alignment) {
            .left => 0,
            .center => free / 2,
            .right => free,
        };
        try writer.splatByteAll(' ', gap + before);
        try writeText(writer, cell.spans[0].content[row.start.byte..row.end.byte]);
        return free - before;
    }

    /// Leaves out what would move the cursor, and all other control characters.
    fn writeText(writer: *Writer, text: []const u8) Writer.Error!void {
        var rest = text;
        while (rest.len > 0) {
            const next = unicode.decode(rest);
            const bytes = rest[0..next.length];
            rest = rest[next.length..];
            if (next.char == '\t') {
                try writer.writeByte(' ');
            } else if (next.char == std.unicode.replacement_character) {
                try writer.writeAll("\u{fffd}");
            } else if (next.char == unicode.printable(next.char)) {
                try writer.writeAll(bytes);
            }
        }
    }
};

/// Writes rows of CSV while they come, as in RFC 4180 but with `\n` at the end of a row.
pub const Csv = struct {
    writer: *Writer,
    /// Not a quote, and not a part of a line end.
    delimiter: u8 = ',',
    /// Of the row that is not ended yet.
    fields: usize = 0,
    bytes: usize = 0,

    pub fn writeField(self: *Csv, text: []const u8) Writer.Error!void {
        for ([_]u8{ '"', '\n', '\r' }) |byte| assert(self.delimiter != byte);
        if (self.fields > 0) try self.writer.writeByte(self.delimiter);
        self.fields += 1;
        self.bytes += text.len;
        if (std.mem.findAny(u8, text, &.{ self.delimiter, '"', '\n', '\r' }) == null) {
            return self.writer.writeAll(text);
        }
        try self.writer.writeByte('"');
        var parts = std.mem.splitScalar(u8, text, '"');
        try self.writer.writeAll(parts.first());
        while (parts.next()) |part| {
            try self.writer.writeAll("\"\"");
            try self.writer.writeAll(part);
        }
        try self.writer.writeByte('"');
    }

    pub fn endRow(self: *Csv) Writer.Error!void {
        // An empty line would be no row for many programs.
        if (self.fields == 1 and self.bytes == 0) try self.writer.writeAll("\"\"");
        try self.writer.writeByte('\n');
        self.fields = 0;
        self.bytes = 0;
    }
};

const columns: []const Table.Column = &.{
    .{ .title = "name" },
    .{ .title = "size", .alignment = .right },
    .{ .title = "what it is", .alignment = .center },
};

test "Table" {
    try expectTable(.{
        .columns = columns,
        .rows = &.{ &.{ "서울", "605", "a city" }, &.{ "Busan", "770.1" }, &.{} },
    },
        \\┌───────┬───────┬────────────┐
        \\│ name  │  size │ what it is │
        \\├───────┼───────┼────────────┤
        \\│ 서울  │   605 │   a city   │
        \\│ Busan │ 770.1 │            │
        \\│       │       │            │
        \\└───────┴───────┴────────────┘
        \\
    );
    try expectTable(.{
        .columns = columns,
        .rows = &.{&.{ "Busan", "770", "city", "more" }},
        .borders = false,
    },
        \\name   size  what it is
        \\─────  ────  ──────────
        \\Busan   770     city
        \\
    );
    try expectTable(.{ .columns = &.{.{ .title = "" }}, .rows = &.{} },
        \\┌──┐
        \\│  │
        \\├──┤
        \\└──┘
        \\
    );
    try expectTable(.{ .columns = &.{}, .rows = &.{&.{"no column"}}, .borders = false }, "\n\n\n");
}

test "Table: a text with several lines" {
    try expectTable(.{
        .columns = &.{
            .{ .title = "a", .alignment = .right },
            .{ .title = "a long title", .max_width = 6 },
            .{ .title = "", .max_width = 1 },
        },
        .rows = &.{
            &.{ "one\n\nthree", "two words, and alongone", "한a" },
            &.{ "1", "2", "" },
        },
    },
        \\┌───────┬────────┬───┐
        \\│     a │ a long │   │
        \\│       │ title  │   │
        \\├───────┼────────┼───┤
        \\│   one │ two    │   │
        \\│       │ words, │ a │
        \\│ three │ and    │   │
        \\│       │ alongo │   │
        \\│       │ ne     │   │
        \\│     1 │ 2      │   │
        \\└───────┴────────┴───┘
        \\
    );
}

test "Table: nothing in a text moves the cursor" {
    try expectTable(.{
        .columns = &.{ .{ .title = "a\tb" }, .{ .title = "c" } },
        .rows = &.{&.{ "1\r\n\x1b[2J\x08\u{9b}\xff2", "3" }},
        .borders = false,
    }, "a b    c\n─────  ─\n1      3\n[2J\u{fffd}2\n");
}

fn expectTable(table: Table, expected: []const u8) !void {
    const check = std.testing.checkAllAllocationFailures;
    try check(std.testing.allocator, tryTable, .{ table, expected });
}

fn tryTable(gpa: Allocator, table: Table, expected: []const u8) !void {
    var buffer: [2048]u8 = undefined;
    var writer: Writer = .fixed(&buffer);
    try table.write(gpa, &writer);
    try std.testing.expectEqualStrings(expected, writer.buffered());
}

test "Csv" {
    const Row = []const []const u8;
    const cases = [_]struct { u8, []const Row, []const u8 }{
        .{ ',', &.{}, "" },
        .{ ',', &.{ &.{ "a", "b c", "" }, &.{ "1", "2", "3" } }, "a,b c,\n1,2,3\n" },
        .{ ',', &.{&.{ "a,b", "say \"hi\"", "\"", "a\nb", "a\rb", "a;b" }}, "\"a,b\"," ++
            "\"say \"\"hi\"\"\",\"\"\"\",\"a\nb\",\"a\rb\",a;b\n" },
        .{ ';', &.{&.{ "a,b", "a;b" }}, "a,b;\"a;b\"\n" },
        .{ ',', &.{ &.{""}, &.{ "", "" }, &.{""}, &.{} }, "\"\"\n,\n\"\"\n\n" },
    };
    for (cases) |case| {
        const delimiter, const rows, const expected = case;
        var buffer: [256]u8 = undefined;
        var writer: Writer = .fixed(&buffer);
        var csv: Csv = .{ .writer = &writer, .delimiter = delimiter };
        for (rows) |row| {
            for (row) |text| try csv.writeField(text);
            try csv.endRow();
        }
        try std.testing.expectEqualStrings(expected, writer.buffered());
    }
}
