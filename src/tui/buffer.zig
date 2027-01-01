//! `Buffer` is what is on a screen, cell by cell. Widgets draw into one, and `writeChanges` sends a
//! terminal only the cells that differ from those of the frame before.

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const Rect = @import("layout.zig").Rect;
const Style = @import("../color.zig").Style;
const unicode = @import("../unicode.zig");
const UnicodeWidth = unicode.UnicodeWidth;

pub const Cell = struct {
    /// Of a character that takes two cells, the second one has a space.
    char: u21 = ' ',
    style: Style = .{},
};

pub const Buffer = struct {
    width: u16,
    height: u16,
    /// Row by row.
    cells: []Cell,
    allocator: Allocator,

    /// All cells are empty.
    pub fn init(allocator: Allocator, width: u16, height: u16) Allocator.Error!Buffer {
        const cells = try allocator.alloc(Cell, @as(usize, width) * height);
        @memset(cells, .{});
        return .{ .width = width, .height = height, .cells = cells, .allocator = allocator };
    }

    pub fn deinit(self: *Buffer) void {
        self.allocator.free(self.cells);
        self.* = undefined;
    }

    pub fn clear(self: *Buffer) void {
        @memset(self.cells, .{});
    }

    /// Null outside of the buffer.
    pub fn get(self: Buffer, x: u16, y: u16) ?Cell {
        if (x >= self.width or y >= self.height) return null;
        return self.rowAt(y)[x];
    }

    fn rowAt(self: Buffer, y: u16) []Cell {
        return self.cells[@as(usize, y) * self.width ..][0..self.width];
    }

    /// Does nothing outside of the buffer, as all functions that draw.
    ///
    /// A wide character has the cell to its right too, and does not stay when that is written.
    pub fn set(self: *Buffer, x: u16, y: u16, cell: Cell) void {
        if (x >= self.width or y >= self.height) return;
        const row = self.rowAt(y);
        uncover(row, x);
        row[x] = .{ .char = unicode.printable(cell.char), .style = cell.style };
        if (x + 1 < self.width and isWide(cell)) row[x + 1] = .{ .style = cell.style };
    }

    pub fn setString(self: *Buffer, x: u16, y: u16, text: []const u8, style: Style) void {
        _ = self.drawText(x, y, text, style, std.math.maxInt(u16));
    }

    /// Draws the start of `text` that fits into `width_max` cells, and returns how many it takes.
    /// Characters stay whole, and what takes no cell, such as a combining mark, is left out.
    pub fn drawText(
        self: *Buffer,
        x: u16,
        y: u16,
        text: []const u8,
        style: Style,
        width_max: u16,
    ) u16 {
        if (x >= self.width or y >= self.height) return 0;
        const row = self.rowAt(y);
        const available = @min(width_max, self.width - x);
        const cells = row[x..][0..available];
        var used: u16 = 0;
        var rest = text;
        while (rest.len > 0) {
            const next = unicode.decode(rest);
            rest = rest[next.length..];
            const width = UnicodeWidth.charWidth(next.char);
            if (width > available - used) break;
            if (width == 0) continue;
            cells[used] = .{ .char = unicode.printable(next.char), .style = style };
            if (width == 2) cells[used + 1] = .{ .style = style };
            used += width;
        }
        if (used > 0) uncover(row, x);
        return used;
    }

    /// Fills the part of `area` that is in the buffer. A wide character needs two cells, so a last
    /// one is a space if their number is odd.
    pub fn fill(self: *Buffer, area: Rect, char: u21, style: Style) void {
        const visible = area.intersection(.fromSize(self.width, self.height)) orelse return;
        const cell: Cell = .{ .char = unicode.printable(char), .style = style };
        for (visible.y..visible.y + visible.height) |y| {
            const row = self.rowAt(@intCast(y));
            uncover(row, visible.x);
            const cells = row[visible.x..][0..visible.width];
            @memset(cells, cell);
            if (!isWide(cell)) continue;
            for (cells, 0..) |*one, index| {
                if (index % 2 == 1 or index + 1 == cells.len) one.char = ' ';
            }
        }
    }

    /// Takes half a character away before the cell at `x` gets another one.
    fn uncover(row: []Cell, x: u16) void {
        if (x > 0 and isWide(row[x - 1])) row[x - 1].char = ' ';
    }

    /// The characters, a line for each row, without the spaces at its end.
    pub fn format(self: Buffer, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.height) |y| {
            const row = self.rowAt(@intCast(y));
            var end = row.len;
            while (end > 0 and row[end - 1].char == ' ') end -= 1;
            var x: usize = 0;
            while (x < end) : (x += if (isWide(row[x])) 2 else 1) {
                try writer.printUnicodeCodepoint(row[x].char);
            }
            try writer.writeByte('\n');
        }
    }

    /// Writes what has to change on a screen that shows `before`, which has the same size.
    pub fn writeChanges(
        self: Buffer,
        before: Buffer,
        writer: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        assert(self.width == before.width and self.height == before.height);
        var pen: Pen = .{ .writer = writer };
        for (0..self.height) |y| {
            const old = before.rowAt(@intCast(y));
            const new = self.rowAt(@intCast(y));
            // Most rows stay as they are. This is the fastest way to find out.
            if (std.mem.eql(u8, std.mem.sliceAsBytes(old), std.mem.sliceAsBytes(new))) continue;
            var old_hides_next = false;
            var new_hides_next = false;
            for (old, new, 0..) |old_cell, new_cell, x| {
                const was_hidden = old_hides_next;
                const is_hidden = new_hides_next;
                old_hides_next = !was_hidden and isWide(old_cell);
                new_hides_next = !is_hidden and isWide(new_cell);
                if (is_hidden) continue;
                // When a wide character goes, the terminal has nothing in its second cell.
                if (!was_hidden and std.meta.eql(old_cell, new_cell)) continue;
                var cell = new_cell;
                // At the end of the row, there is no place for its second half.
                if (new_hides_next and x + 1 == new.len) cell.char = ' ';
                try pen.put(x, y, cell);
            }
        }
        if (!std.meta.eql(pen.style, .{})) try Style.reset(writer);
    }
};

/// Writes cells, and only the codes that the terminal needs for them.
const Pen = struct {
    writer: *std.Io.Writer,
    style: Style = .{},
    /// Where the next character goes, once there was one.
    place: ?[2]usize = null,

    fn put(self: *Pen, x: usize, y: usize, cell: Cell) std.Io.Writer.Error!void {
        const is_there = if (self.place) |place| place[0] == x and place[1] == y else false;
        if (!is_there) try self.writer.print("\x1b[{d};{d}H", .{ y + 1, x + 1 });
        if (!std.meta.eql(self.style, cell.style)) {
            if (!std.meta.eql(self.style, .{})) try Style.reset(self.writer);
            try cell.style.write(self.writer);
            self.style = cell.style;
        }
        try self.writer.printUnicodeCodepoint(cell.char);
        // Behind a combining mark, that is never the next cell. Not every terminal moves for one.
        self.place = .{ x + UnicodeWidth.charWidth(cell.char), y };
    }
};

/// Whether `cell` hides the one to its right.
fn isWide(cell: Cell) bool {
    // No character before that is.
    return cell.char >= 0x1100 and UnicodeWidth.charWidth(cell.char) == 2;
}

const testing = std.testing;

/// A buffer full of dots.
fn dots(width: u16, height: u16) !Buffer {
    var buffer: Buffer = try .init(testing.allocator, width, height);
    buffer.fill(.fromSize(width, height), '.', .{});
    return buffer;
}

/// The second cell of a wide character has a space.
fn expectWhole(buffer: Buffer) !void {
    for (buffer.cells[0 .. buffer.cells.len - 1], buffer.cells[1..]) |cell, next| {
        if (isWide(cell)) try testing.expectEqual(' ', next.char);
    }
}

test "Buffer: a text" {
    const max = std.math.maxInt(u16);
    const cases = [_]struct { u16, u16, []const u8, u16, u16, []const u8 }{
        .{ 0, 0, "ab", max, 2, "ab....\n......\n" },
        .{ 4, 1, "abc", max, 2, "......\n....ab\n" },
        .{ 1, 0, "abc", 2, 2, ".ab...\n......\n" },
        .{ 1, 0, "abc", 0, 0, "......\n......\n" },
        .{ 1, 0, "", max, 0, "......\n......\n" },
        .{ 6, 0, "a", max, 0, "......\n......\n" },
        .{ 0, 2, "a", max, 0, "......\n......\n" },
        .{ max, max, "a", max, 0, "......\n......\n" },
        // A character stays whole.
        .{ 0, 0, "한글", max, 4, "한글..\n......\n" },
        .{ 0, 0, "a한b", 2, 1, "a.....\n......\n" },
        .{ 3, 0, "한글", max, 2, "...한.\n......\n" },
        // A mark without a letter for both is left out. What would move the cursor is a space.
        .{ 0, 0, "e\u{301}x\u{301}\tb", max, 4, "éx b..\n......\n" },
    };
    for (cases) |case| {
        const x, const y, const text, const width_max, const used, const expected = case;
        var buffer = try dots(6, 2);
        defer buffer.deinit();
        const style: Style = .{ .fg = .red };
        try testing.expectEqual(used, buffer.drawText(x, y, text, style, width_max));
        try testing.expectFmt(expected, "{f}", .{buffer});
        for (buffer.cells) |cell| {
            try testing.expectEqual(if (cell.char == '.') Style{} else style, cell.style);
        }
        try expectWhole(buffer);
    }
}

test "Buffer.fill" {
    const max = std.math.maxInt(u16);
    const cases = [_]struct { Rect, u21, []const u8 }{
        .{ .{ .x = 1, .y = 0, .width = 2, .height = 1 }, 'x', ".xx..\n.....\n" },
        .{ .{ .x = 3, .y = 1, .width = 9, .height = 9 }, 'x', ".....\n...xx\n" },
        .{ .{ .x = 4, .y = 0, .width = max, .height = max }, 'x', "....x\n....x\n" },
        .{ .{ .x = 5, .y = 0, .width = 1, .height = 1 }, 'x', ".....\n.....\n" },
        .{ .{ .x = 0, .y = 2, .width = 1, .height = 1 }, 'x', ".....\n.....\n" },
        .{ .{ .x = 1, .y = 1, .width = 0, .height = 1 }, 'x', ".....\n.....\n" },
        .{ .{ .x = 1, .y = 0, .width = 2, .height = 2 }, '\n', ".  ..\n.  ..\n" },
        .{ .{ .x = 1, .y = 0, .width = 2, .height = 1 }, '한', ".한..\n.....\n" },
        .{ .{ .x = 1, .y = 0, .width = 3, .height = 1 }, '한', ".한 .\n.....\n" },
        .{ .{ .x = 0, .y = 1, .width = 4, .height = 1 }, '한', ".....\n한한.\n" },
    };
    for (cases) |case| {
        const area, const char, const expected = case;
        var buffer = try dots(5, 2);
        defer buffer.deinit();
        buffer.fill(area, char, .{ .bold = true });
        try testing.expectFmt(expected, "{f}", .{buffer});
        for (buffer.cells) |cell| try testing.expectEqual(cell.char != '.', cell.style.bold);
        try expectWhole(buffer);
    }
}

test "Buffer: cells" {
    var buffer = try dots(3, 2);
    defer buffer.deinit();
    const cell: Cell = .{ .char = 'x', .style = .{ .fg = .red } };
    buffer.set(2, 1, cell);
    try testing.expectEqual(cell, buffer.get(2, 1).?);
    buffer.set(0, 0, .{ .char = 0x1b });
    try testing.expectEqual(Cell{}, buffer.get(0, 0).?);
    for ([_][2]u16{ .{ 3, 0 }, .{ 0, 2 }, .{ 9, 9 } }) |place| {
        buffer.set(place[0], place[1], cell);
        try testing.expectEqual(null, buffer.get(place[0], place[1]));
    }
    try testing.expectFmt(" ..\n..x\n", "{f}", .{buffer});
    // There is no cell for the second half of the last one.
    for ([_][2]u16{ .{ 1, 0 }, .{ 2, 1 } }) |place| {
        buffer.set(place[0], place[1], .{ .char = '한' });
    }
    try testing.expectFmt(" 한\n..한\n", "{f}", .{buffer});
    try expectWhole(buffer);
    buffer.clear();
    try testing.expectFmt("\n\n", "{f}", .{buffer});
    for (buffer.cells) |one| try testing.expectEqual(Cell{}, one);
}

test "Buffer: without a cell" {
    for ([_][2]u16{ .{ 0, 0 }, .{ 0, 9 }, .{ 9, 0 } }) |size| {
        var buffer: Buffer = try .init(testing.allocator, size[0], size[1]);
        defer buffer.deinit();
        buffer.fill(.fromSize(9, 9), 'x', .{});
        buffer.setString(0, 0, "abc", .{});
        buffer.set(0, 0, .{ .char = 'x' });
        var writer: std.Io.Writer = .fixed(&.{});
        try buffer.writeChanges(buffer, &writer);
    }
}

test "Buffer: half a character does not stay" {
    const style: Style = .{ .bold = true };
    const x: Cell = .{ .char = 'x' };
    var buffer: Buffer = try .init(testing.allocator, 4, 1);
    defer buffer.deinit();
    for (0..3) |way| {
        buffer.setString(0, 0, "한글", style);
        // As the border of a popup that begins in the middle of a character.
        switch (way) {
            0 => buffer.set(1, 0, x),
            1 => buffer.setString(1, 0, "x", .{}),
            else => buffer.fill(.{ .x = 1, .y = 0, .width = 1, .height = 1 }, 'x', .{}),
        }
        try testing.expectFmt(" x글\n", "{f}", .{buffer});
        // The empty half keeps its style.
        try testing.expect(buffer.get(0, 0).?.style.bold and !buffer.get(1, 0).?.style.bold);
    }
    buffer.set(1, 0, .{ .char = '한' });
    try testing.expectEqual(Cell{}, buffer.get(2, 0).?);
    buffer.setString(2, 0, "", .{});
    try testing.expectFmt(" 한\n", "{f}", .{buffer});
}

test "Buffer.writeChanges: what it writes" {
    const red: Style = .{ .fg = .red };
    const bold: Style = .{ .bold = true };
    const Part = struct { u16, u16, []const u8, Style };
    const cases = [_]struct { []const Part, []const Part, []const u8 }{
        .{ &.{}, &.{}, "" },
        .{ &.{}, &.{.{ 1, 1, "ab", .{} }}, "\x1b[2;2Hab" },
        .{ &.{.{ 0, 0, "abcd", .{} }}, &.{.{ 0, 0, "xbcy", .{} }}, "\x1b[1;1Hx\x1b[1;4Hy" },
        // The next row is another place, also behind the last column.
        .{ &.{}, &.{ .{ 7, 0, "a", .{} }, .{ 0, 1, "b", .{} } }, "\x1b[1;8Ha\x1b[2;1Hb" },
        // Each style once. It ends before the next one, and at the end.
        .{ &.{}, &.{.{ 0, 0, "ab", red }}, "\x1b[1;1H\x1b[31mab\x1b[0m" },
        .{
            &.{},
            &.{ .{ 0, 0, "a", red }, .{ 1, 0, "b", bold }, .{ 2, 0, "c", .{} } },
            "\x1b[1;1H\x1b[31ma\x1b[0m\x1b[1mb\x1b[0mc",
        },
        .{ &.{.{ 0, 0, "a", red }}, &.{.{ 0, 0, "a", .{} }}, "\x1b[1;1Ha" },
        // A wide character takes the place of two others, or of another wide one.
        .{ &.{.{ 0, 0, "abcd", .{} }}, &.{.{ 0, 0, "한cd", .{} }}, "\x1b[1;1H한" },
        .{ &.{.{ 0, 0, "한cd", .{} }}, &.{.{ 0, 0, "한글", .{} }}, "\x1b[1;3H글" },
        .{ &.{.{ 0, 0, "한cd", .{} }}, &.{.{ 0, 0, "abcd", .{} }}, "\x1b[1;1Hab" },
        // What it has hidden comes back.
        .{ &.{.{ 0, 0, "한cd", .{} }}, &.{.{ 0, 0, "a cd", .{} }}, "\x1b[1;1Ha " },
    };
    for (cases) |case| {
        const before, const after, const expected = case;
        var buffers: [2]Buffer = undefined;
        for (&buffers, [_][]const Part{ before, after }) |*buffer, parts| {
            // Never fails, because the two are small.
            buffer.* = try .init(testing.allocator, 8, 2);
            for (parts) |part| buffer.setString(part[0], part[1], part[2], part[3]);
        }
        defer for (&buffers) |*buffer| buffer.deinit();
        var output: [64]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&output);
        try buffers[1].writeChanges(buffers[0], &writer);
        try testing.expectEqualStrings(expected, writer.buffered());
    }
}

test "Buffer.writeChanges: cells that nobody has checked" {
    var before: Buffer = try .init(testing.allocator, 4, 1);
    defer before.deinit();
    var after: Buffer = try .init(testing.allocator, 4, 1);
    defer after.deinit();
    // No character, a mark for the letter before it, and a wide one without room for its half.
    after.cells[0].char = 0xd800;
    after.cells[1].char = 0x301;
    after.cells[2].char = 'a';
    after.cells[3].char = '한';
    var output: [64]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&output);
    try after.writeChanges(before, &writer);
    try testing.expectEqualStrings(
        "\x1b[1;1H\u{fffd}\u{301}\x1b[1;3Ha ",
        writer.buffered(),
    );
}

/// A terminal. Where half a character has lost the other half, it has something that is never in a
/// buffer.
const Screen = struct {
    const width = 9;
    const height = 3;
    const styles = [_]Style{ .{}, .{ .fg = .red }, .{ .bg = .{ .indexed = 7 }, .bold = true } };
    const empty: Cell = .{};
    const hidden: Cell = .{ .char = 0 };
    const broken: Cell = .{ .char = 1 };

    cells: [width * height]Cell = @splat(empty),

    fn put(self: *Screen, at: usize, cell: Cell) void {
        if (self.cells[at].char == hidden.char) self.cells[at - 1] = broken;
        const cells = UnicodeWidth.charWidth(cell.char);
        const after = at + cells;
        if (after < self.cells.len and self.cells[after].char == hidden.char) {
            self.cells[after] = broken;
        }
        self.cells[at] = cell;
        if (cells == 2) self.cells[at + 1] = hidden;
    }

    fn write(self: *Screen, output: []const u8) !void {
        var at: usize = 0;
        var style: Style = .{};
        var rest = output;
        next: while (rest.len > 0) {
            if (std.mem.cutPrefix(u8, rest, "\x1b[0m")) |behind| {
                style = .{};
                rest = behind;
                continue;
            }
            for (styles[1..]) |one| {
                var buffer: [32]u8 = undefined;
                var writer: std.Io.Writer = .fixed(&buffer);
                try one.write(&writer);
                rest = std.mem.cutPrefix(u8, rest, writer.buffered()) orelse continue;
                // It would add to the one before.
                try testing.expectEqual(Style{}, style);
                style = one;
                continue :next;
            }
            if (std.mem.cutPrefix(u8, rest, "\x1b[")) |place| {
                const row, const behind = std.mem.cutScalar(u8, place, ';').?;
                const column, rest = std.mem.cutScalar(u8, behind, 'H').?;
                const y = try std.fmt.parseInt(usize, row, 10) - 1;
                at = y * width + try std.fmt.parseInt(usize, column, 10) - 1;
                continue;
            }
            const next = unicode.decode(rest);
            rest = rest[next.length..];
            self.put(at, .{ .char = next.char, .style = style });
            at += UnicodeWidth.charWidth(next.char);
        }
        try testing.expectEqual(Style{}, style);
    }
};

test "Buffer.writeChanges: the screen shows the buffer" {
    var prng: std.Random.DefaultPrng = .init(testing.random_seed);
    const random = prng.random();
    var before: Buffer = try .init(testing.allocator, Screen.width, Screen.height);
    defer before.deinit();
    var after: Buffer = try .init(testing.allocator, Screen.width, Screen.height);
    defer after.deinit();
    var screen: Screen = .{};
    for (0..3_000) |_| {
        // Texts over each other, so that one can hide half a character of the other.
        if (random.boolean()) after.clear();
        for (0..random.uintAtMost(usize, 4)) |_| {
            var text: [24]u8 = undefined;
            var length: usize = 0;
            for (0..random.uintAtMost(usize, 6)) |_| {
                const chars = [_][]const u8{ "a", "b", " ", "한", "글", "\u{1f600}" };
                const char = chars[random.uintLessThan(usize, chars.len)];
                @memcpy(text[length..][0..char.len], char);
                length += char.len;
            }
            const x = random.uintLessThan(u16, Screen.width);
            const y = random.uintLessThan(u16, Screen.height);
            const style = Screen.styles[random.uintLessThan(usize, Screen.styles.len)];
            after.setString(x, y, text[0..length], style);
        }
        var output: [2048]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&output);
        try after.writeChanges(before, &writer);
        try screen.write(writer.buffered());

        var is_hidden = false;
        for (after.cells, screen.cells) |expected, found| {
            try testing.expectEqual(if (is_hidden) Screen.hidden else expected, found);
            is_hidden = !is_hidden and isWide(expected);
        }
        @memcpy(before.cells, after.cells);
    }
}
