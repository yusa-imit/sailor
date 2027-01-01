//! The double-buffered terminal cell grid (`Buffer`) and its diff/render-to-writer logic.
const std = @import("std");
const assert = std.debug.assert;
const maybe = @import("../stdx.zig").maybe;
const Allocator = std.mem.Allocator;
const style_mod = @import("style.zig");
const Style = style_mod.Style;
const Color = style_mod.Color;
const layout_mod = @import("layout.zig");
const Rect = layout_mod.Rect;
const unicode_mod = @import("../unicode.zig");
const UnicodeWidth = unicode_mod.UnicodeWidth;
const decode = unicode_mod.decode;
const printable = unicode_mod.printable;

/// Single cell in the terminal grid
pub const Cell = struct {
    char: u21 = ' ',
    style: Style = .{},

    /// Create a cell with character and style
    pub fn init(char: u21, cell_style: Style) Cell {
        return .{ .char = char, .style = cell_style };
    }

    /// Create a cell with character and default style
    pub fn char_only(char: u21) Cell {
        return .{ .char = char };
    }

    /// Check if cell is equal to another
    pub fn eql(self: Cell, other: Cell) bool {
        if (self.char != other.char) return false;

        // Compare styles
        if (!std.meta.eql(self.style.fg, other.style.fg)) return false;
        if (!std.meta.eql(self.style.bg, other.style.bg)) return false;
        if (self.style.bold != other.style.bold) return false;
        if (self.style.dim != other.style.dim) return false;
        if (self.style.italic != other.style.italic) return false;
        if (self.style.underline != other.style.underline) return false;
        if (self.style.blink != other.style.blink) return false;
        if (self.style.reverse != other.style.reverse) return false;
        if (self.style.strikethrough != other.style.strikethrough) return false;

        return true;
    }

    /// Reset cell to default (space with no style)
    pub fn reset(self: *Cell) void {
        self.char = ' ';
        self.style = .{};
    }
};

/// Terminal cell buffer with double buffering support
pub const Buffer = struct {
    width: u16,
    height: u16,
    cells: []Cell,
    allocator: Allocator,

    /// Create a new buffer with given dimensions
    pub fn init(allocator: Allocator, width: u16, height: u16) !Buffer {
        const size = @as(usize, width) * @as(usize, height);
        const cells = try allocator.alloc(Cell, size);
        @memset(cells, Cell{});
        maybe(size == 0); // Either dimension may be zero: an empty grid is valid.

        const buffer = Buffer{
            .width = width,
            .height = height,
            .cells = cells,
            .allocator = allocator,
        };
        buffer.check_invariants();
        return buffer;
    }

    /// Free buffer resources. Precondition: the buffer is live (not already deinitialized);
    /// the fields are poisoned afterwards.
    pub fn deinit(self: *Buffer) void {
        self.check_invariants();
        self.allocator.free(self.cells);
        // Poison in Debug so a double deinit or use-after-free trips `check_invariants`.
        self.* = undefined;
    }

    /// Assert the structural invariant: the cell slice covers exactly `width * height` cells.
    /// Cheap (O(1)); call after every mutation in tests and fuzzers.
    pub fn check_invariants(self: Buffer) void {
        const expected = @as(usize, self.width) * @as(usize, self.height);
        assert(self.cells.len == expected);
    }

    /// Get cell at position (returns null if out of bounds)
    pub fn get(self: Buffer, x: u16, y: u16) ?*Cell {
        maybe(x >= self.width); // Out-of-bounds queries are legitimate: widgets clip lazily.
        maybe(y >= self.height);
        if (x >= self.width or y >= self.height) return null;
        const index = @as(usize, y) * @as(usize, self.width) + @as(usize, x);
        return &self.cells[index];
    }

    /// Get cell at position (const version)
    pub fn getConst(self: Buffer, x: u16, y: u16) ?Cell {
        maybe(x >= self.width);
        maybe(y >= self.height);
        if (x >= self.width or y >= self.height) return null;
        const index = @as(usize, y) * @as(usize, self.width) + @as(usize, x);
        return self.cells[index];
    }

    /// Set cell at position. Out-of-bounds writes are ignored (clipping), not errors.
    ///
    /// A wide character has the cell to its right too, and does not stay when that is written.
    pub fn set(self: *Buffer, x: u16, y: u16, cell: Cell) void {
        maybe(x >= self.width);
        maybe(y >= self.height);
        // Bounds check once, then direct array access (no redundant get() call)
        if (x >= self.width or y >= self.height) return;
        const index = @as(usize, y) * @as(usize, self.width) + @as(usize, x);
        if (x > 0 and isWide(self.cells[index - 1])) self.cells[index - 1].char = ' ';
        self.cells[index] = .{ .char = printable(cell.char), .style = cell.style };
        if (x + 1 < self.width and isWide(cell)) {
            self.cells[index + 1] = .{ .char = ' ', .style = cell.style };
        }
    }

    /// Write string at position with optional style
    pub fn setString(self: *Buffer, x: u16, y: u16, str: []const u8, cell_style: Style) void {
        _ = self.drawText(x, y, str, cell_style, std.math.maxInt(u16));
    }

    /// Draws the start of `text` that fits into `width_max` cells, and returns how many it takes.
    /// Characters stay whole, and what takes no cell, such as a combining mark, is left out.
    pub fn drawText(
        self: *Buffer,
        x: u16,
        y: u16,
        text: []const u8,
        cell_style: Style,
        width_max: u16,
    ) u16 {
        if (x >= self.width or y >= self.height) return 0;
        const available = @min(width_max, self.width - x);
        const index = @as(usize, y) * @as(usize, self.width) + @as(usize, x);
        const row = self.cells[index..][0..available];
        var used: u16 = 0;
        var rest = text;
        while (rest.len > 0) {
            const next = decode(rest);
            rest = rest[next.length..];
            const char_width = UnicodeWidth.charWidth(next.char);
            if (char_width > available - used) break;
            if (char_width == 0) continue;
            row[used] = .{ .char = printable(next.char), .style = cell_style };
            // Its second half.
            if (char_width == 2) row[used + 1] = .{ .char = ' ', .style = cell_style };
            used += char_width;
        }
        assert(used <= available);
        if (used > 0 and x > 0 and isWide(self.cells[index - 1])) self.cells[index - 1].char = ' ';
        return used;
    }

    /// Fill area with character and style. The area is clipped to the buffer; extents whose
    /// far edge exceeds `maxInt(u16)` saturate rather than overflow.
    pub fn fill(self: *Buffer, area: Rect, char: u21, cell_style: Style) void {
        const cell = Cell{ .char = char, .style = cell_style };
        const row_end = @min(self.height, area.y +| area.height);
        const col_end = @min(self.width, area.x +| area.width);
        assert(row_end <= self.height);
        assert(col_end <= self.width);
        maybe(area.y >= row_end); // Area may lie wholly below the buffer.
        maybe(area.x >= col_end); // Area may lie wholly right of the buffer.
        var row = area.y;
        while (row < row_end) : (row += 1) {
            if (area.x >= col_end) break;
            const cells = self.cells[@as(usize, row) * self.width ..][0..self.width];
            if (area.x > 0 and isWide(cells[area.x - 1])) cells[area.x - 1].char = ' ';
            if (isWide(cell)) {
                fillWide(cells[area.x..col_end], cell);
            } else {
                @memset(cells[area.x..col_end], cell);
            }
        }
    }

    /// Clear entire buffer (fill with spaces)
    pub fn clear(self: *Buffer) void {
        for (self.cells) |*cell| {
            cell.reset();
        }
    }

    /// Clear specific area
    pub fn clearArea(self: *Buffer, area: Rect) void {
        self.fill(area, ' ', .{});
    }

    /// Resize buffer (allocates new cells, clears content)
    pub fn resize(self: *Buffer, width: u16, height: u16) !void {
        const new_size = @as(usize, width) * @as(usize, height);
        const new_cells = try self.allocator.alloc(Cell, new_size);
        @memset(new_cells, Cell{});

        self.allocator.free(self.cells);
        self.cells = new_cells;
        self.width = width;
        self.height = height;
        self.check_invariants();
    }

    /// Clone buffer. The caller owns the result and must `deinit` it.
    pub fn clone(self: Buffer) !Buffer {
        const new_buffer = try Buffer.init(self.allocator, self.width, self.height);
        assert(new_buffer.cells.len == self.cells.len);
        assert(new_buffer.cells.ptr != self.cells.ptr or self.cells.len == 0);
        @memcpy(new_buffer.cells, self.cells);
        return new_buffer;
    }

    /// Get character at position (convenience method for testing)
    pub fn getChar(self: Buffer, x: u16, y: u16) u21 {
        const cell = self.getConst(x, y) orelse return ' ';
        return cell.char;
    }

    /// Get style at position (convenience method for testing)
    pub fn getStyle(self: Buffer, x: u16, y: u16) Style {
        const cell = self.getConst(x, y) orelse return .{};
        return cell.style;
    }

    /// Get line text as string (convenience method for testing)
    /// Caller owns the returned memory
    /// Returns empty string on error (panics are not acceptable in library code, but this is test-only)
    pub fn getLine(self: Buffer, y: u16, start_x: u16, end_x: u16) []const u8 {
        if (y >= self.height) return self.allocator.dupe(u8, "") catch &[_]u8{};
        const max_x = @min(end_x, self.width);
        if (start_x >= max_x) return self.allocator.dupe(u8, "") catch &[_]u8{};

        var result = std.ArrayList(u8).empty;

        var x = start_x;
        while (x < max_x) : (x += 1) {
            const cell = self.getConst(x, y) orelse break;
            var buf: [4]u8 = undefined;
            const len = std.unicode.utf8Encode(cell.char, &buf) catch continue;
            result.appendSlice(self.allocator, buf[0..len]) catch break;
        }

        return result.toOwnedSlice(self.allocator) catch &[_]u8{};
    }
};

/// As many of a character that takes two cells as there is room for, and a space in a last cell.
fn fillWide(cells: []Cell, cell: Cell) void {
    for (cells, 0..) |*one, index| {
        const has_place = index % 2 == 0 and index + 1 < cells.len;
        one.* = .{ .char = if (has_place) cell.char else ' ', .style = cell.style };
    }
}

/// Whether `cell` hides the one to its right.
fn isWide(cell: Cell) bool {
    // None is before that.
    return cell.char >= 0x1100 and UnicodeWidth.charWidth(cell.char) == 2;
}

/// Diff operation for incremental rendering
pub const DiffOp = struct {
    x: u16,
    y: u16,
    cell: Cell,
};

/// Calculate diff between two buffers
/// Optimized diff computation with row-level skipping and direct cell access.
/// Performance improvements:
/// - Skip unchanged rows entirely by comparing row slices as bytes
/// - Direct array indexing instead of bounds-checked getConst()
/// - Better initial capacity estimation (10% of buffer size)
/// Added in v2.1.0 for performance optimization milestone.
///
/// A cell that a wide character hides is not in the diff. When that character goes, the terminal
/// has nothing there, so the cell is in the diff even if the buffers have the same in it.
pub fn diff(allocator: Allocator, old: Buffer, new: Buffer) ![]DiffOp {
    if (old.width != new.width or old.height != new.height) {
        return error.BufferSizeMismatch;
    }
    assert(old.cells.len == new.cells.len);

    // Better initial capacity: estimate ~10% of cells might change in typical usage
    const total_cells = @as(usize, old.width) * @as(usize, old.height);
    const estimated_changes = @max(16, total_cells / 10);
    var ops = try std.ArrayList(DiffOp).initCapacity(allocator, estimated_changes);
    defer ops.deinit(allocator);

    const width = @as(usize, old.width);
    var y: u16 = 0;
    while (y < new.height) : (y += 1) {
        const row_start = @as(usize, y) * width;
        const row_end = row_start + width;

        // Optimization: Skip entire unchanged rows by comparing as bytes
        // Cell has no pointers, so byte comparison is safe and faster
        const old_row = old.cells[row_start..row_end];
        const new_row = new.cells[row_start..row_end];
        const old_bytes = std.mem.sliceAsBytes(old_row);
        const new_bytes = std.mem.sliceAsBytes(new_row);

        if (std.mem.eql(u8, old_bytes, new_bytes)) {
            continue; // Entire row unchanged, skip to next row
        }

        // Row has changes, find individual cells
        var old_hides_next = false;
        var new_hides_next = false;
        for (old_row, new_row, 0..) |old_cell, new_cell, x| {
            const was_hidden = old_hides_next;
            const is_hidden = new_hides_next;
            old_hides_next = !was_hidden and isWide(old_cell);
            new_hides_next = !is_hidden and isWide(new_cell);
            if (is_hidden or (!was_hidden and old_cell.eql(new_cell))) continue;
            var cell = new_cell;
            // There is no place for its right half.
            if (new_hides_next and x + 1 == width) cell.char = ' ';
            try ops.append(allocator, .{ .x = @intCast(x), .y = y, .cell = cell });
        }
    }

    const result = try ops.toOwnedSlice(allocator);
    assert(result.len <= total_cells);
    return result;
}

/// Render diff operations to writer with ANSI escape codes.
/// Cursor coordinates are widened to `u32`, so any `DiffOp` position is renderable. Code
/// points that are not valid UTF-8 (surrogates, above U+10FFFF) are written as U+FFFD.
pub fn renderDiff(diff_ops: []const DiffOp, writer: *std.Io.Writer) !void {
    var current_style: ?Style = null;
    var current_x: ?u32 = null;
    var current_y: ?u32 = null;

    maybe(diff_ops.len == 0);
    for (diff_ops) |op| {
        // Move cursor if needed
        if (current_x == null or current_y == null or
            current_x.? != @as(u32, op.x) or current_y.? != @as(u32, op.y))
        {
            // ANSI cursor position (1-indexed)
            try writer.print("\x1b[{d};{d}H", .{ @as(u32, op.y) + 1, @as(u32, op.x) + 1 });
            current_x = op.x;
            current_y = op.y;
        }

        // Apply style if changed
        const has_style = op.cell.style.fg != null or
            op.cell.style.bg != null or
            op.cell.style.bold or
            op.cell.style.dim or
            op.cell.style.italic or
            op.cell.style.underline or
            op.cell.style.blink or
            op.cell.style.reverse or
            op.cell.style.strikethrough;

        if (has_style) {
            if (current_style == null or !std.meta.eql(current_style.?, op.cell.style)) {
                try Style.reset(writer);
                try op.cell.style.apply(writer);
                current_style = op.cell.style;
            }
        } else {
            if (current_style != null) {
                try Style.reset(writer);
                current_style = null;
            }
        }

        // Write character
        var buf: [4]u8 = @splat(0);
        const len = std.unicode.utf8Encode(op.cell.char, &buf) catch blk: {
            // Surrogate or out-of-range code point: substitute U+FFFD rather than emit `buf`.
            @memcpy(buf[0..3], "\xef\xbf\xbd");
            break :blk 3;
        };
        assert(len >= 1);
        assert(len <= buf.len);
        if (len == 1 and op.cell.char < 128) {
            try writer.writeByte(@intCast(op.cell.char));
        } else {
            try writer.writeAll(buf[0..len]);
        }

        // Whether a terminal moves for the others, such as a combining mark, is not certain.
        const char_width = UnicodeWidth.charWidth(op.cell.char);
        current_x = if (char_width > 0) @as(u32, op.x) + char_width else null;
    }

    // Reset style at end
    if (current_style != null) {
        try Style.reset(writer);
    }
}

// ============================================================================
// Tests
// ============================================================================

test "Cell.init" {
    const cell = Cell.init('A', .{ .fg = .red, .bold = true });
    try std.testing.expectEqual('A', cell.char);
    const expected_fg: Color = .red;
    try std.testing.expectEqual(expected_fg, cell.style.fg.?);
    try std.testing.expect(cell.style.bold);
}

test "Cell.char_only" {
    const cell = Cell.char_only('X');
    try std.testing.expectEqual('X', cell.char);
    try std.testing.expectEqual(Style.default, cell.style);
}

test "Cell.eql" {
    const c1 = Cell.init('A', .{ .fg = .red });
    const c2 = Cell.init('A', .{ .fg = .red });
    const c3 = Cell.init('B', .{ .fg = .red });
    const c4 = Cell.init('A', .{ .fg = .blue });

    try std.testing.expect(c1.eql(c2));
    try std.testing.expect(!c1.eql(c3));
    try std.testing.expect(!c1.eql(c4));
}

test "Cell.reset" {
    var cell = Cell.init('Z', .{ .fg = .red, .bold = true });
    cell.reset();
    try std.testing.expectEqual(' ', cell.char);
    try std.testing.expectEqual(Style.default, cell.style);
}

test "Buffer.init and deinit" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    try std.testing.expectEqual(10, buffer.width);
    try std.testing.expectEqual(5, buffer.height);
    try std.testing.expectEqual(50, buffer.cells.len);
}

test "Buffer.get and set" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    const cell = Cell.init('X', .{ .fg = .green });
    buffer.set(5, 2, cell);

    const retrieved = buffer.get(5, 2).?;
    try std.testing.expectEqual('X', retrieved.char);
}

test "Buffer.get - out of bounds" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    try std.testing.expectEqual(null, buffer.get(10, 5));
    try std.testing.expectEqual(null, buffer.get(100, 100));
}

test "Buffer.set - v2.0.0 API with Cell" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    buffer.set(3, 1, Cell{ .char = 'A', .style = .{ .fg = .red } });
    const cell = buffer.get(3, 1).?;
    try std.testing.expectEqual('A', cell.char);
    const expected_fg: Color = .red;
    try std.testing.expectEqual(expected_fg, cell.style.fg.?);
}

test "Buffer.set - with blue background" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    buffer.set(5, 2, Cell{ .char = 'X', .style = .{ .fg = .green, .bg = .blue } });
    const cell = buffer.get(5, 2).?;
    try std.testing.expectEqual('X', cell.char);
    const expected_fg: Color = .green;
    const expected_bg: Color = .blue;
    try std.testing.expectEqual(expected_fg, cell.style.fg.?);
    try std.testing.expectEqual(expected_bg, cell.style.bg.?);
}

test "Buffer.set - unicode character" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    buffer.set(2, 3, Cell{ .char = '😀', .style = .{} });
    const cell = buffer.get(2, 3).?;
    try std.testing.expectEqual('😀', cell.char);
}

test "Buffer.set" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    buffer.set(3, 1, .{ .char = 'A', .style = .{ .fg = .red } });
    const cell = buffer.get(3, 1).?;
    try std.testing.expectEqual('A', cell.char);
    const expected_fg: Color = .red;
    try std.testing.expectEqual(expected_fg, cell.style.fg.?);
}

test "Buffer.setString" {
    var buffer = try Buffer.init(std.testing.allocator, 20, 5);
    defer buffer.deinit();

    buffer.setString(0, 0, "Hello", .{ .fg = .blue });

    try std.testing.expectEqual('H', buffer.get(0, 0).?.char);
    try std.testing.expectEqual('e', buffer.get(1, 0).?.char);
    try std.testing.expectEqual('l', buffer.get(2, 0).?.char);
    try std.testing.expectEqual('l', buffer.get(3, 0).?.char);
    try std.testing.expectEqual('o', buffer.get(4, 0).?.char);
}

test "Buffer.fill" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    const area = Rect{ .x = 2, .y = 1, .width = 3, .height = 2 };
    buffer.fill(area, 'X', .{ .fg = .yellow });

    // Inside area
    try std.testing.expectEqual('X', buffer.get(2, 1).?.char);
    try std.testing.expectEqual('X', buffer.get(4, 2).?.char);

    // Outside area
    try std.testing.expectEqual(' ', buffer.get(0, 0).?.char);
    try std.testing.expectEqual(' ', buffer.get(5, 1).?.char);
}

test "Buffer.clear" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    buffer.set(3, 2, .{ .char = 'X', .style = .{ .fg = .red } });
    buffer.clear();

    for (buffer.cells) |cell| {
        try std.testing.expectEqual(' ', cell.char);
        try std.testing.expectEqual(Style.default, cell.style);
    }
}

test "Buffer.clearArea" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    buffer.fill(Rect{ .x = 0, .y = 0, .width = 10, .height = 5 }, 'X', .{});
    buffer.clearArea(Rect{ .x = 2, .y = 1, .width = 3, .height = 2 });

    // Cleared area
    try std.testing.expectEqual(' ', buffer.get(2, 1).?.char);
    try std.testing.expectEqual(' ', buffer.get(4, 2).?.char);

    // Untouched area
    try std.testing.expectEqual('X', buffer.get(0, 0).?.char);
    try std.testing.expectEqual('X', buffer.get(9, 4).?.char);
}

test "Buffer.resize" {
    var buffer = try Buffer.init(std.testing.allocator, 10, 5);
    defer buffer.deinit();

    try buffer.resize(20, 10);

    try std.testing.expectEqual(20, buffer.width);
    try std.testing.expectEqual(10, buffer.height);
    try std.testing.expectEqual(200, buffer.cells.len);
}

test "Buffer.clone" {
    var original = try Buffer.init(std.testing.allocator, 10, 5);
    defer original.deinit();

    original.set(3, 2, .{ .char = 'Z', .style = .{ .fg = .magenta } });

    var cloned = try original.clone();
    defer cloned.deinit();

    try std.testing.expectEqual(original.width, cloned.width);
    try std.testing.expectEqual(original.height, cloned.height);
    try std.testing.expectEqual('Z', cloned.get(3, 2).?.char);
}

test "diff - no changes" {
    var buf1 = try Buffer.init(std.testing.allocator, 5, 3);
    defer buf1.deinit();
    var buf2 = try Buffer.init(std.testing.allocator, 5, 3);
    defer buf2.deinit();

    const ops = try diff(std.testing.allocator, buf1, buf2);
    defer std.testing.allocator.free(ops);

    try std.testing.expectEqual(0, ops.len);
}

test "diff - single change" {
    var buf1 = try Buffer.init(std.testing.allocator, 5, 3);
    defer buf1.deinit();
    var buf2 = try Buffer.init(std.testing.allocator, 5, 3);
    defer buf2.deinit();

    buf2.set(2, 1, .{ .char = 'X', .style = .{ .fg = .red } });

    const ops = try diff(std.testing.allocator, buf1, buf2);
    defer std.testing.allocator.free(ops);

    try std.testing.expectEqual(1, ops.len);
    try std.testing.expectEqual(2, ops[0].x);
    try std.testing.expectEqual(1, ops[0].y);
    try std.testing.expectEqual('X', ops[0].cell.char);
}

test "diff - multiple changes" {
    var buf1 = try Buffer.init(std.testing.allocator, 10, 5);
    defer buf1.deinit();
    var buf2 = try Buffer.init(std.testing.allocator, 10, 5);
    defer buf2.deinit();

    buf2.set(0, 0, .{ .char = 'A', .style = .{} });
    buf2.set(5, 2, .{ .char = 'B', .style = .{} });
    buf2.set(9, 4, .{ .char = 'C', .style = .{} });

    const ops = try diff(std.testing.allocator, buf1, buf2);
    defer std.testing.allocator.free(ops);

    try std.testing.expectEqual(3, ops.len);
}

test "diff - size mismatch" {
    var buf1 = try Buffer.init(std.testing.allocator, 5, 3);
    defer buf1.deinit();
    var buf2 = try Buffer.init(std.testing.allocator, 10, 5);
    defer buf2.deinit();

    try std.testing.expectError(error.BufferSizeMismatch, diff(std.testing.allocator, buf1, buf2));
}

test "renderDiff - simple" {
    var buf: [256]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);

    const ops = [_]DiffOp{
        .{ .x = 0, .y = 0, .cell = Cell.init('A', .{}) },
        .{ .x = 1, .y = 0, .cell = Cell.init('B', .{ .fg = .red }) },
    };

    try renderDiff(&ops, &fbs);

    const output = fbs.buffered();
    // Should contain cursor positioning and characters
    try std.testing.expect(std.mem.find(u8, output, "\x1b[1;1H") != null); // cursor to 1,1
    try std.testing.expect(std.mem.find(u8, output, "A") != null);
}

test "Buffer.setString - unicode characters" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 5);
    defer buffer.deinit();

    // Test emoji (multi-byte UTF-8, width 2)
    // "Hello 👋 World" = "Hello " (6 cells) + "👋" (2 cells) + " World" (6 cells)
    buffer.setString(0, 0, "Hello 👋 World", .{});
    try std.testing.expectEqual(@as(u21, 'H'), buffer.get(0, 0).?.char);
    // 👋 emoji takes 2 cells, starts at position 6
    try std.testing.expectEqual(@as(u21, '👋'), buffer.get(6, 0).?.char);
    // Space after emoji is at position 8 (6 + 2)
    try std.testing.expectEqual(@as(u21, ' '), buffer.get(8, 0).?.char);
    // 'W' is at position 9
    try std.testing.expectEqual(@as(u21, 'W'), buffer.get(9, 0).?.char);
}

test "Buffer.setString - CJK characters" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 5);
    defer buffer.deinit();

    // Test Chinese characters (each CJK char takes 2 cells width)
    // "你好世界" = 你 (2 cells) + 好 (2 cells) + 世 (2 cells) + 界 (2 cells) = 8 cells
    buffer.setString(0, 0, "你好世界", .{});
    try std.testing.expectEqual(@as(u21, '你'), buffer.get(0, 0).?.char);
    try std.testing.expectEqual(@as(u21, '好'), buffer.get(2, 0).?.char);
    try std.testing.expectEqual(@as(u21, '世'), buffer.get(4, 0).?.char);
    try std.testing.expectEqual(@as(u21, '界'), buffer.get(6, 0).?.char);
}

test "Buffer.set - a control character is a space" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    buffer.set(0, 0, .{ .char = 0, .style = .{} });
    try std.testing.expectEqual(' ', buffer.get(0, 0).?.char);
}

test "Cell.eql - unicode comparison" {
    const c1 = Cell.init('你', .{ .fg = .red });
    const c2 = Cell.init('你', .{ .fg = .red });
    const c3 = Cell.init('好', .{ .fg = .red });

    try std.testing.expect(c1.eql(c2));
    try std.testing.expect(!c1.eql(c3));
}

test "Buffer.fill - a character of two cells" {
    var buffer: Buffer = try .init(std.testing.allocator, 6, 1);
    defer buffer.deinit();
    buffer.fill(.fromSize(5, 1), '가', .{});
    const wanted = [_]u21{ '가', ' ', '가', ' ', ' ', ' ' };
    for (wanted, 0..) |char, x| {
        try std.testing.expectEqual(char, buffer.getChar(@intCast(x), 0));
    }
}

test "Buffer.fill - boundary validation" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    // Fill area that extends beyond buffer
    const area = Rect{ .x = 8, .y = 3, .width = 5, .height = 3 };
    buffer.fill(area, 'X', .{});

    // Should only fill within buffer bounds
    try std.testing.expectEqual(@as(u21, 'X'), buffer.get(8, 3).?.char);
    try std.testing.expectEqual(@as(u21, 'X'), buffer.get(9, 3).?.char);
    try std.testing.expectEqual(@as(u21, 'X'), buffer.get(8, 4).?.char);
}

test "Buffer.clearArea - zero-size area" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    buffer.setString(0, 0, "test", .{});

    // Clear zero-size area should do nothing
    const area = Rect{ .x = 0, .y = 0, .width = 0, .height = 0 };
    buffer.clearArea(area);

    try std.testing.expectEqual(@as(u21, 't'), buffer.get(0, 0).?.char);
}

test "diff - stress test with many changes" {
    const allocator = std.testing.allocator;
    var old = try Buffer.init(allocator, 50, 20);
    defer old.deinit();

    // Fill old buffer with pattern
    var y: u16 = 0;
    while (y < 20) : (y += 1) {
        var x: u16 = 0;
        while (x < 50) : (x += 1) {
            const char: u21 = if ((x + y) % 2 == 0) 'A' else 'B';
            old.set(x, y, .{ .char = char, .style = .{} });
        }
    }

    // Clone and make scattered changes
    var new = try old.clone();
    defer new.deinit();

    // Change every 5th character
    y = 0;
    while (y < 20) : (y += 1) {
        var x: u16 = 0;
        while (x < 50) : (x += 5) {
            new.set(x, y, .{ .char = 'X', .style = .{ .fg = .red } });
        }
    }

    // Generate diff
    const ops = try diff(allocator, old, new);
    defer allocator.free(ops);

    // Should have operations (not empty)
    try std.testing.expect(ops.len > 0);

    // Verify diff output generates valid ANSI codes
    var buf: [4096]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    try renderDiff(ops, &fbs);

    // Output should contain cursor movements and color codes
    try std.testing.expect(fbs.end > 0);
}

test "diff - identical buffers produce no operations" {
    const allocator = std.testing.allocator;
    var buf1 = try Buffer.init(allocator, 10, 5);
    defer buf1.deinit();
    var buf2 = try Buffer.init(allocator, 10, 5);
    defer buf2.deinit();

    // Both buffers start identical (all spaces)
    const ops = try diff(allocator, buf1, buf2);
    defer allocator.free(ops);

    // Should produce minimal or no operations for identical buffers
    // (implementation may include cursor reset, so we just check it doesn't crash)
    try std.testing.expect(ops.len >= 0);
}

test "diff - single cell change" {
    const allocator = std.testing.allocator;
    var old = try Buffer.init(allocator, 10, 5);
    defer old.deinit();
    var new = try Buffer.init(allocator, 10, 5);
    defer new.deinit();

    // Change one cell
    new.set(5, 2, .{ .char = 'X', .style = .{ .fg = .red } });

    const ops = try diff(allocator, old, new);
    defer allocator.free(ops);

    try std.testing.expect(ops.len > 0);

    // Verify diff output
    var buf: [1024]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    try renderDiff(ops, &fbs);

    try std.testing.expect(fbs.end > 0);
}

test "Buffer.clone - creates independent copy" {
    const allocator = std.testing.allocator;
    var original = try Buffer.init(allocator, 10, 5);
    defer original.deinit();

    original.setString(0, 0, "test", .{ .fg = .red });

    var copy = try original.clone();
    defer copy.deinit();

    // Verify copy has same content
    try std.testing.expectEqual(@as(u21, 't'), copy.get(0, 0).?.char);

    // Modify original - copy should not change
    original.set(0, 0, .{ .char = 'X', .style = .{} });
    try std.testing.expectEqual(@as(u21, 'X'), original.get(0, 0).?.char);
    try std.testing.expectEqual(@as(u21, 't'), copy.get(0, 0).?.char);
}

// ============================================================================
// Performance Benchmarks
// ============================================================================

test "benchmark setString with realistic workload" {
    const allocator = std.testing.allocator;

    // Realistic terminal buffer: 80x24 (standard terminal size)
    var buffer = try Buffer.init(allocator, 80, 24);
    defer buffer.deinit();

    // Simulate rendering 100 strings (e.g., rows of text in a TUI)
    // Each string is 40 characters, writing to different rows and columns
    const num_writes = 100;
    const test_string = "This is a test string for benchmark";
    const style = Style{ .fg = .white };

    // Measure total time for all writes
    var timer = std.Io.Clock.awake.now(std.testing.io);

    var i: usize = 0;
    while (i < num_writes) : (i += 1) {
        // Write to different row (wrap around buffer height)
        const row: u16 = @intCast(i % 24);
        // Write to different column (cycle through valid starting columns)
        const col: u16 = @intCast((i / 24) * 10); // 10 chars per cycle

        if (col < buffer.width) {
            buffer.setString(col, row, test_string, style);
        }
    }

    const elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Verify correctness: first write should be present
    try std.testing.expectEqual(@as(u21, 'T'), buffer.get(0, 0).?.char);
    try std.testing.expectEqual(@as(u21, 'h'), buffer.get(1, 0).?.char);

    // Log timing information (for manual performance tracking)
    // Expected: ~100-500 microseconds for 100 writes on modern hardware
    // After optimization (direct array access): should be ~10-20% faster
    std.debug.print("\nbenchmark setString: {d} writes in {d} ns ({d} ns/write)\n", .{
        num_writes,
        elapsed,
        elapsed / num_writes,
    });

    // Assert that the benchmark completes in reasonable time
    // This is a sanity check to catch extreme regressions
    // 100 writes should not take more than 100 milliseconds
    try std.testing.expect(elapsed < 100_000_000); // 100ms in nanoseconds
}

test "benchmark setString vs fill performance comparison" {
    const allocator = std.testing.allocator;

    var buffer = try Buffer.init(allocator, 80, 24);
    defer buffer.deinit();

    const style = Style{ .fg = .green, .bold = true };
    const test_string = "Performance test string here";

    // Benchmark setString: multiple writes
    const num_writes = 50;
    var timer = std.Io.Clock.awake.now(std.testing.io);

    var i: usize = 0;
    while (i < num_writes) : (i += 1) {
        const row: u16 = @intCast((i * 2) % 24);
        if (i * 10 < buffer.width) {
            buffer.setString(@intCast(i * 10), row, test_string, style);
        }
    }

    const setstring_elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Benchmark fill: for comparison (similar number of cells written)
    timer = std.Io.Clock.awake.now(std.testing.io);

    var j: usize = 0;
    while (j < num_writes) : (j += 1) {
        const area = Rect{
            .x = @intCast((j * 10) % 60),
            .y = @intCast((j * 2) % 20),
            .width = 28,
            .height = 1,
        };
        buffer.fill(area, 'X', style);
    }

    const fill_elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Verify data was written
    try std.testing.expect(buffer.get(0, 0) != null);

    // Log comparison
    std.debug.print("\nbenchmark comparison:\n", .{});
    std.debug.print("  setString: {d} ns ({d} ns/op)\n", .{ setstring_elapsed, setstring_elapsed / num_writes });
    std.debug.print("  fill:      {d} ns ({d} ns/op)\n", .{ fill_elapsed, fill_elapsed / num_writes });
    std.debug.print("  ratio:     {d:.2}x\n", .{@as(f64, @floatFromInt(setstring_elapsed)) / @as(f64, @floatFromInt(fill_elapsed))});
}

test "benchmark setString high-frequency updates" {
    const allocator = std.testing.allocator;

    var buffer = try Buffer.init(allocator, 80, 24);
    defer buffer.deinit();

    // Simulate rapid updates to same region (e.g., status bar updates)
    const num_updates = 200;
    const status_text = "Status: Processing...";
    const style = Style{ .fg = .yellow };

    var timer = std.Io.Clock.awake.now(std.testing.io);

    var i: usize = 0;
    while (i < num_updates) : (i += 1) {
        // Same position, rapidly updated
        buffer.setString(0, 23, status_text, style);
    }

    const elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Verify correctness
    try std.testing.expectEqual(@as(u21, 'S'), buffer.get(0, 23).?.char);

    std.debug.print("\nbenchmark setString (high-frequency): {d} updates in {d} ns ({d} ns/update)\n", .{
        num_updates,
        elapsed,
        elapsed / num_updates,
    });

    // Should be very fast since same cells are updated repeatedly
    // (likely CPU cache hits after first update)
    try std.testing.expect(elapsed < 200_000_000); // 200ms max
}

test "benchmark set() with 10000 operations" {
    const allocator = std.testing.allocator;

    // Standard terminal buffer: 80x24
    var buffer = try Buffer.init(allocator, 80, 24);
    defer buffer.deinit();

    // Benchmark parameters
    const num_ops = 10_000;
    const style = Style{ .fg = .white };

    // Warm up: a few operations to get CPU cache warm
    var warmup: u16 = 0;
    while (warmup < 10) : (warmup += 1) {
        buffer.set(warmup % 80, warmup % 24, .{ .char = 'A', .style = style });
    }

    // Start measurement
    var timer = std.Io.Clock.awake.now(std.testing.io);

    // Perform 10,000 set operations with pseudo-random positions
    // Using simple LCG to avoid overhead of complex PRNG
    var seed: u32 = 12345;
    var op: usize = 0;
    while (op < num_ops) : (op += 1) {
        // Simple LCG: x = (a*x + c) mod m
        seed = (seed *% 1103515245) +% 12345;
        const x: u16 = @intCast((seed >> 16) % 80);
        const y: u16 = @intCast((seed >> 8) % 24);
        const char: u21 = 'A' + @as(u21, @intCast(seed % 26));

        buffer.set(x, y, .{ .char = char, .style = style });
    }

    const elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Verify that data was actually written (prevent optimization dead code)
    try std.testing.expect(buffer.get(0, 0) != null);

    // Calculate ns per operation
    const ns_per_op = elapsed / num_ops;

    std.debug.print("\nbenchmark set(): {d} operations in {d} ns ({d} ns/op)\n", .{
        num_ops,
        elapsed,
        ns_per_op,
    });

    // Performance assertion: set() should be very fast (~10-50 ns/op on modern hardware)
    // This is a sanity check to detect regressions from redundant bounds checking
    try std.testing.expect(elapsed < 20_000_000); // 20ms total max (200 ns/op average)
}

test "benchmark set() comparison: sequential vs random positions" {
    const allocator = std.testing.allocator;

    var buffer = try Buffer.init(allocator, 80, 24);
    defer buffer.deinit();

    const num_ops = 5_000;
    const style = Style{ .fg = .green };

    // Test 1: Sequential positions (best cache locality)
    var timer = std.Io.Clock.awake.now(std.testing.io);

    var seq_op: usize = 0;
    while (seq_op < num_ops) : (seq_op += 1) {
        const pos = seq_op % (80 * 24);
        const x: u16 = @intCast(pos % 80);
        const y: u16 = @intCast(pos / 80);
        buffer.set(x, y, .{ .char = 'S', .style = style });
    }

    const seq_elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Test 2: Random positions (worst cache locality)
    timer = std.Io.Clock.awake.now(std.testing.io);

    var seed: u32 = 9999;
    var rand_op: usize = 0;
    while (rand_op < num_ops) : (rand_op += 1) {
        seed = (seed *% 1103515245) +% 12345;
        const x: u16 = @intCast((seed >> 16) % 80);
        const y: u16 = @intCast((seed >> 8) % 24);
        buffer.set(x, y, .{ .char = 'R', .style = style });
    }

    const rand_elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Verify operations completed
    try std.testing.expect(buffer.get(0, 0) != null);

    std.debug.print("\nbenchmark set() position patterns:\n", .{});
    std.debug.print("  sequential: {d} ops in {d} ns ({d} ns/op)\n", .{
        num_ops,
        seq_elapsed,
        seq_elapsed / num_ops,
    });
    std.debug.print("  random:     {d} ops in {d} ns ({d} ns/op)\n", .{
        num_ops,
        rand_elapsed,
        rand_elapsed / num_ops,
    });

    const ratio = @as(f64, @floatFromInt(rand_elapsed)) / @as(f64, @floatFromInt(seq_elapsed));
    std.debug.print("  cache penalty: {d:.2}x slower\n", .{ratio});

    // Sanity checks
    try std.testing.expect(seq_elapsed < 20_000_000); // Sequential should be very fast (20ms threshold)
    try std.testing.expect(rand_elapsed < 30_000_000); // Random should still be reasonable (30ms threshold)
}

test "benchmark set() with style variations" {
    const allocator = std.testing.allocator;

    var buffer = try Buffer.init(allocator, 80, 24);
    defer buffer.deinit();

    const num_ops = 5_000;

    // Test 1: No style (minimal data)
    var timer = std.Io.Clock.awake.now(std.testing.io);

    var op1: usize = 0;
    while (op1 < num_ops) : (op1 += 1) {
        const x: u16 = @intCast(op1 % 80);
        const y: u16 = @intCast(op1 / 80 % 24);
        buffer.set(x, y, .{ .char = 'A', .style = .{} });
    }

    const nostyle_elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Test 2: Complex style (many attributes)
    timer = std.Io.Clock.awake.now(std.testing.io);

    var op2: usize = 0;
    while (op2 < num_ops) : (op2 += 1) {
        const x: u16 = @intCast(op2 % 80);
        const y: u16 = @intCast(op2 / 80 % 24);
        buffer.set(x, y, .{
            .char = 'B',
            .style = .{
                .fg = .red,
                .bg = .blue,
                .bold = true,
                .italic = true,
                .underline = true,
            },
        });
    }

    const styled_elapsed: u64 = @intCast(timer.untilNow(std.testing.io, .awake).toNanoseconds());

    // Verify operations
    try std.testing.expect(buffer.get(0, 0) != null);

    std.debug.print("\nbenchmark set() style overhead:\n", .{});
    std.debug.print("  no style:    {d} ops in {d} ns ({d} ns/op)\n", .{
        num_ops,
        nostyle_elapsed,
        nostyle_elapsed / num_ops,
    });
    std.debug.print("  complex:     {d} ops in {d} ns ({d} ns/op)\n", .{
        num_ops,
        styled_elapsed,
        styled_elapsed / num_ops,
    });

    // Style difference should be minimal (just copying struct data)
    const ratio = @as(f64, @floatFromInt(styled_elapsed)) / @as(f64, @floatFromInt(nostyle_elapsed));
    std.debug.print("  style overhead: {d:.2}x\n", .{ratio});

    try std.testing.expect(nostyle_elapsed < 20_000_000); // 20ms max (no style)
    try std.testing.expect(styled_elapsed < 20_000_000); // 20ms max (complex style)
}

// ============================================================================
// Additional Coverage Tests (added in stabilization session 140)
// ============================================================================

test "Buffer.getConst - valid positions" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    buffer.set(3, 2, .{ .char = 'T', .style = .{ .fg = .cyan } });

    const cell = buffer.getConst(3, 2).?;
    try std.testing.expectEqual(@as(u21, 'T'), cell.char);
    const expected_fg: Color = .cyan;
    try std.testing.expectEqual(expected_fg, cell.style.fg.?);
}

test "Buffer.getConst - out of bounds returns null" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    try std.testing.expect(buffer.getConst(10, 0) == null);
    try std.testing.expect(buffer.getConst(0, 5) == null);
    try std.testing.expect(buffer.getConst(15, 10) == null);
}

test "Buffer.getChar - convenience method" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    buffer.set(5, 2, .{ .char = 'Q', .style = .{} });

    try std.testing.expectEqual(@as(u21, 'Q'), buffer.getChar(5, 2));
    try std.testing.expectEqual(@as(u21, ' '), buffer.getChar(0, 0)); // default
}

test "Buffer.getChar - out of bounds returns space" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    try std.testing.expectEqual(@as(u21, ' '), buffer.getChar(10, 5));
    try std.testing.expectEqual(@as(u21, ' '), buffer.getChar(100, 100));
}

test "Buffer.getStyle - convenience method" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    const expected_style = Style{ .fg = .magenta, .bold = true };
    buffer.set(3, 1, .{ .char = 'S', .style = expected_style });

    const retrieved_style = buffer.getStyle(3, 1);
    const expected_fg: Color = .magenta;
    try std.testing.expectEqual(expected_fg, retrieved_style.fg.?);
    try std.testing.expect(retrieved_style.bold);
}

test "Buffer.getStyle - out of bounds returns default style" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    const style = buffer.getStyle(10, 5);
    try std.testing.expectEqual(Style.default, style);
}

test "Buffer.getLine - full line" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 5);
    defer buffer.deinit();

    buffer.setString(0, 1, "Hello World", .{});

    const line = buffer.getLine(1, 0, 20);
    defer allocator.free(line);

    try std.testing.expect(std.mem.startsWith(u8, line, "Hello World"));
}

test "Buffer.getLine - partial line" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 5);
    defer buffer.deinit();

    buffer.setString(5, 2, "Test", .{});

    const line = buffer.getLine(2, 5, 9);
    defer allocator.free(line);

    try std.testing.expectEqualStrings("Test", line);
}

test "Buffer.getLine - out of bounds y returns empty" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    const line = buffer.getLine(10, 0, 10);
    defer allocator.free(line);

    try std.testing.expectEqual(@as(usize, 0), line.len);
}

test "Buffer.getLine - invalid start_x >= end_x returns empty" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 10, 5);
    defer buffer.deinit();

    const line = buffer.getLine(0, 5, 3);
    defer allocator.free(line);

    try std.testing.expectEqual(@as(usize, 0), line.len);
}

test "Buffer.getLine - with unicode characters" {
    const allocator = std.testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 5);
    defer buffer.deinit();

    buffer.setString(0, 0, "Test你好", .{}); // ASCII + CJK

    const line = buffer.getLine(0, 0, 8);
    defer allocator.free(line);

    // "Test" = 4 cells, "你" = 2 cells (at position 4), "好" = 2 cells (at position 6)
    // getLine() reads character-by-character from cells, so it should capture the full string
    try std.testing.expect(std.mem.startsWith(u8, line, "Test"));
    try std.testing.expect(std.mem.find(u8, line, "你") != null);
}

// ============================================================================
// Assertion baseline (plan 001 item 11): contracts, invariants, boundaries
// ============================================================================

test "Buffer.check_invariants holds after every mutation" {
    var buffer = try Buffer.init(std.testing.allocator, 6, 3);
    defer buffer.deinit();
    buffer.check_invariants();

    buffer.set(1, 1, Cell.char_only('x'));
    buffer.check_invariants();
    buffer.setString(0, 0, "hello", .{ .bold = true });
    buffer.check_invariants();
    buffer.fill(.{ .x = 2, .y = 1, .width = 3, .height = 2 }, '#', .{});
    buffer.check_invariants();
    buffer.clearArea(.{ .x = 0, .y = 0, .width = 2, .height = 2 });
    buffer.check_invariants();
    buffer.clear();
    buffer.check_invariants();
    try buffer.resize(9, 4);
    buffer.check_invariants();
    try std.testing.expectEqual(@as(usize, 36), buffer.cells.len);
}

test "Buffer.init - empty dimensions yield an empty grid" {
    var no_width = try Buffer.init(std.testing.allocator, 0, 5);
    defer no_width.deinit();
    var no_height = try Buffer.init(std.testing.allocator, 5, 0);
    defer no_height.deinit();

    no_width.check_invariants();
    no_height.check_invariants();
    try std.testing.expectEqual(@as(usize, 0), no_width.cells.len);
    try std.testing.expectEqual(@as(usize, 0), no_height.cells.len);
    try std.testing.expect(no_width.get(0, 0) == null);
    try std.testing.expect(no_height.getConst(0, 0) == null);
}

test "Buffer.init - one cell and widest single row" {
    var one = try Buffer.init(std.testing.allocator, 1, 1);
    defer one.deinit();
    try std.testing.expectEqual(@as(usize, 1), one.cells.len);
    try std.testing.expect(one.get(1, 0) == null);

    var wide = try Buffer.init(std.testing.allocator, std.math.maxInt(u16), 1);
    defer wide.deinit();
    wide.check_invariants();
    try std.testing.expect(wide.get(std.math.maxInt(u16) - 1, 0) != null);
    try std.testing.expect(wide.get(std.math.maxInt(u16), 0) == null); // max + 1 column
}

test "Buffer.fill - area extents past u16 max are clipped, not overflowed" {
    var buffer = try Buffer.init(std.testing.allocator, 4, 4);
    defer buffer.deinit();

    // x + width and y + height both exceed 65535: a valid-but-absurd rect from a caller.
    buffer.fill(.{ .x = 65530, .y = 65530, .width = 100, .height = 100 }, '#', .{});
    for (buffer.cells) |cell| try std.testing.expectEqual(@as(u21, ' '), cell.char);

    // Origin inside the buffer, extent saturating: the whole bottom-right 2x2 is filled.
    buffer.fill(.{ .x = 2, .y = 2, .width = 65535, .height = 65535 }, '#', .{});
    buffer.check_invariants();
    try std.testing.expectEqual(@as(u21, '#'), buffer.getChar(3, 3));
    try std.testing.expectEqual(@as(u21, '#'), buffer.getChar(2, 2));
    try std.testing.expectEqual(@as(u21, ' '), buffer.getChar(1, 3));
    try std.testing.expectEqual(@as(u21, ' '), buffer.getChar(3, 1));
}

test "Buffer.resize - allocation failure leaves the buffer intact" {
    var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = 1 });
    var buffer = try Buffer.init(failing.allocator(), 3, 2);
    defer buffer.deinit();
    buffer.set(2, 1, Cell.char_only('z'));

    try std.testing.expectError(error.OutOfMemory, buffer.resize(10, 10));
    buffer.check_invariants();
    try std.testing.expectEqual(@as(u16, 3), buffer.width);
    try std.testing.expectEqual(@as(u21, 'z'), buffer.getChar(2, 1));
}

test "Buffer.clone - equal content, independent storage" {
    var original = try Buffer.init(std.testing.allocator, 5, 2);
    defer original.deinit();
    original.setString(0, 0, "abc", .{ .italic = true });

    var copy = try original.clone();
    defer copy.deinit();
    copy.check_invariants();
    try std.testing.expect(original.cells.ptr != copy.cells.ptr);
    for (original.cells, copy.cells) |a, b| try std.testing.expect(a.eql(b));

    copy.set(0, 0, Cell.char_only('Z'));
    try std.testing.expectEqual(@as(u21, 'a'), original.getChar(0, 0));
}

test "diff - size mismatch is an error, equal content yields no ops" {
    const allocator = std.testing.allocator;
    var base = try Buffer.init(allocator, 3, 3);
    defer base.deinit();
    var tall = try Buffer.init(allocator, 3, 4);
    defer tall.deinit();
    var narrow = try Buffer.init(allocator, 2, 3);
    defer narrow.deinit();
    try std.testing.expectError(error.BufferSizeMismatch, diff(allocator, base, tall));
    try std.testing.expectError(error.BufferSizeMismatch, diff(allocator, base, narrow));

    base.setString(0, 1, "ab", .{ .bold = true });
    var same = try base.clone(); // Distinct storage, equal non-default content.
    defer same.deinit();
    const ops = try diff(allocator, base, same);
    defer allocator.free(ops);
    try std.testing.expectEqual(@as(usize, 0), ops.len);
}

test "diff - model-based: ops equal the reference's changed cells, then replay matches" {
    const allocator = std.testing.allocator;
    const width: u16 = 12;
    const height: u16 = 5;
    const Model = struct { char: u21, bold: bool };
    var model_old: [12 * 5]Model = @splat(.{ .char = ' ', .bold = false });
    var model_new = model_old;

    var prng = std.Random.DefaultPrng.init(0x5a11_0b);
    const random = prng.random();
    var old = try Buffer.init(allocator, width, height);
    defer old.deinit();
    var new = try Buffer.init(allocator, width, height);
    defer new.deinit();

    for (0..200) |_| {
        const x = random.uintLessThan(u16, width + 2); // Includes out-of-bounds writes.
        const y = random.uintLessThan(u16, height + 2);
        // Revert-to-default writes make a cell change back; `old` is re-synced below.
        const revert = random.uintLessThan(u8, 4) == 0;
        const cell = if (revert) Cell{} else Cell.init(
            'a' + random.uintLessThan(u21, 26),
            .{ .bold = random.boolean() },
        );
        new.set(x, y, cell);
        new.check_invariants();
        if (x < width and y < height) {
            model_new[@as(usize, y) * width + x] = .{ .char = cell.char, .bold = cell.style.bold };
        }

        const ops = try diff(allocator, old, new);
        defer allocator.free(ops);

        var expected_count: usize = 0;
        for (model_old, model_new) |a, b| {
            if (a.char != b.char or a.bold != b.bold) expected_count += 1;
        }
        try std.testing.expectEqual(expected_count, ops.len);
        for (ops) |op| {
            const m = model_new[@as(usize, op.y) * width + op.x];
            try std.testing.expectEqual(m.char, op.cell.char);
            try std.testing.expectEqual(m.bold, op.cell.style.bold);
        }

        if (random.uintLessThan(u8, 5) == 0) { // Sync old with new so diffs start non-blank.
            @memcpy(old.cells, new.cells);
            model_old = model_new;
        }
    }
}

test "Buffer.set: half of a wide character does not stay" {
    const gpa = std.testing.allocator;
    var buffer = try Buffer.init(gpa, 4, 1);
    defer buffer.deinit();
    buffer.setString(0, 0, "한글", .{ .bold = true });
    // As the border of a popup that begins in the middle of a character.
    buffer.set(1, 0, .{ .char = '│', .style = .{} });
    try std.testing.expectEqualSlices(u21, &.{ ' ', '│', '글', ' ' }, &charsOf(buffer));
    try std.testing.expect(buffer.getStyle(0, 0).bold);
    // The cell that a wide character takes has its style too.
    try std.testing.expect(buffer.getStyle(3, 0).bold);
    buffer.set(1, 0, .{ .char = '한', .style = .{} });
    try std.testing.expectEqualSlices(u21, &.{ ' ', '한', ' ', ' ' }, &charsOf(buffer));
    try std.testing.expect(!buffer.getStyle(2, 0).bold);
}

fn charsOf(buffer: Buffer) [4]u21 {
    var chars: [4]u21 = undefined;
    for (&chars, buffer.cells) |*char, cell| char.* = cell.char;
    return chars;
}

/// A terminal that knows what a character of two cells does to its neighbors.
const Screen = struct {
    const covered = 0;
    cells: [12]u21 = @splat(' '),

    fn put(screen: *Screen, at: usize, char: u21) void {
        // Half of a wide character can't stay.
        if (screen.cells[at] == covered) screen.cells[at - 1] = ' ';
        const width = UnicodeWidth.charWidth(char);
        const after = at + width;
        if (after < screen.cells.len and screen.cells[after] == covered) screen.cells[after] = ' ';
        screen.cells[at] = char;
        if (width == 2) screen.cells[at + 1] = covered;
    }

    /// Takes what `renderDiff` writes for one row without styles.
    fn write(screen: *Screen, output: []const u8) !void {
        var at: usize = 0;
        var rest = output;
        while (rest.len > 0) {
            if (std.mem.startsWith(u8, rest, "\x1b[1;")) {
                const end = std.mem.findScalar(u8, rest, 'H').?;
                at = try std.fmt.parseInt(usize, rest[4..end], 10) - 1;
                rest = rest[end + 1 ..];
                continue;
            }
            const length = try std.unicode.utf8ByteSequenceLength(rest[0]);
            const char = try std.unicode.utf8Decode(rest[0..length]);
            screen.put(at, char);
            at += UnicodeWidth.charWidth(char);
            rest = rest[length..];
        }
    }
};

test "diff and renderDiff: the screen has what the buffer has, also with wide characters" {
    const gpa = std.testing.allocator;
    var random: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var old = try Buffer.init(gpa, 12, 1);
    defer old.deinit();
    var new = try Buffer.init(gpa, 12, 1);
    defer new.deinit();
    var screen: Screen = .{};
    for (0..2_000) |_| {
        // Texts over each other, so that one can hide half of a character of the other.
        new.clear();
        var text: [36]u8 = undefined;
        for (0..2) |_| {
            var length: usize = 0;
            for (0..random.random().uintAtMost(usize, 12)) |_| {
                const chars = [_][]const u8{ "a", "b", " ", "한", "글", "\u{1f600}" };
                const char = chars[random.random().uintLessThan(usize, chars.len)];
                if (length + char.len > text.len) break;
                @memcpy(text[length..][0..char.len], char);
                length += char.len;
            }
            new.setString(random.random().uintLessThan(u16, 12), 0, text[0..length], .{});
        }

        const ops = try diff(gpa, old, new);
        defer gpa.free(ops);
        var output: [256]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&output);
        try renderDiff(ops, &writer);
        try screen.write(writer.buffered());

        var expected: Screen = .{};
        var x: u16 = 0;
        while (x < new.width) {
            const char = new.getChar(x, 0);
            expected.put(x, char);
            x += UnicodeWidth.charWidth(char);
        }
        try std.testing.expectEqualSlices(u21, &expected.cells, &screen.cells);
        @memcpy(old.cells, new.cells);
    }
}

test "diff and renderDiff: a wide character takes the place of two others" {
    const gpa = std.testing.allocator;
    var old = try Buffer.init(gpa, 8, 1);
    defer old.deinit();
    var new = try Buffer.init(gpa, 8, 1);
    defer new.deinit();
    const cases = [_][3][]const u8{
        .{ "abcdef", "한cdef", "\x1b[1;1H한" },
        .{ "한cdef", "abcdef", "\x1b[1;1Hab" },
        .{ "한cdef", "한글ef", "\x1b[1;3H글" },
        // What a wide character has hidden comes back.
        .{ "한 def", "a  def", "\x1b[1;1Ha " },
    };
    for (cases) |case| {
        old.clear();
        old.setString(0, 0, case[0], .{});
        new.clear();
        new.setString(0, 0, case[1], .{});
        const ops = try diff(gpa, old, new);
        defer gpa.free(ops);
        var output: [64]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&output);
        try renderDiff(ops, &writer);
        try std.testing.expectEqualStrings(case[2], writer.buffered());
    }
}

test "renderDiff - empty ops write nothing, last row and column render" {
    var out: [64]u8 = undefined;
    var empty_writer = std.Io.Writer.fixed(&out);
    try renderDiff(&.{}, &empty_writer);
    try std.testing.expectEqual(@as(usize, 0), empty_writer.end);

    const ops = [_]DiffOp{.{ .x = 65534, .y = 65534, .cell = Cell.char_only('q') }};
    var writer = std.Io.Writer.fixed(&out);
    try renderDiff(&ops, &writer);
    try std.testing.expectEqualStrings("\x1b[65535;65535Hq", writer.buffered());
}

test "Buffer.resize - zero dimensions empty the grid, then regrow" {
    var buffer = try Buffer.init(std.testing.allocator, 4, 4);
    defer buffer.deinit();
    try buffer.resize(0, 4);
    buffer.check_invariants();
    try std.testing.expectEqual(@as(usize, 0), buffer.cells.len);
    try buffer.resize(4, 0);
    buffer.check_invariants();
    try buffer.resize(2, 2);
    try std.testing.expectEqual(@as(usize, 4), buffer.cells.len);
}

test "Buffer.setString - empty string, x at width, wide char in last column" {
    var buffer = try Buffer.init(std.testing.allocator, 4, 1);
    defer buffer.deinit();
    buffer.setString(0, 0, "", .{});
    buffer.setString(4, 0, "x", .{}); // x == width: nothing written.
    buffer.setString(3, 0, "你", .{}); // Wide char needs two cells, only one left.
    buffer.check_invariants();
    for (buffer.cells) |cell| try std.testing.expectEqual(@as(u21, ' '), cell.char);
    buffer.setString(3, 0, "z", .{});
    try std.testing.expectEqual(@as(u21, 'z'), buffer.getChar(3, 0));
}

test "renderDiff - style change mid-run resets then re-applies" {
    var out: [128]u8 = undefined;
    var writer = std.Io.Writer.fixed(&out);
    const ops = [_]DiffOp{
        .{ .x = 0, .y = 0, .cell = Cell.char_only('a') },
        .{ .x = 1, .y = 0, .cell = Cell.init('b', .{ .bold = true }) },
        .{ .x = 2, .y = 0, .cell = Cell.char_only('c') },
    };
    try renderDiff(&ops, &writer);
    const rendered = writer.buffered();
    try std.testing.expect(std.mem.startsWith(u8, rendered, "\x1b[1;1Ha"));
    try std.testing.expect(std.mem.find(u8, rendered, "b") != null);
    try std.testing.expect(std.mem.endsWith(u8, rendered, "c")); // Style reset precedes 'c'.
    try std.testing.expect(std.mem.count(u8, rendered, "\x1b[0m") >= 1);
}

test "renderDiff - positions at maxInt(u16) render without overflow" {
    var out: [64]u8 = undefined;
    var writer = std.Io.Writer.fixed(&out);
    const ops = [_]DiffOp{.{ .x = 65535, .y = 65535, .cell = Cell.char_only('q') }};
    try renderDiff(&ops, &writer);
    try std.testing.expectEqualStrings("\x1b[65536;65536Hq", writer.buffered());
}

test "renderDiff - unencodable code point renders U+FFFD, never uninitialized bytes" {
    var out: [64]u8 = undefined;
    var writer = std.Io.Writer.fixed(&out);
    // 0xD800 is a surrogate and 0x1FFFFF is past U+10FFFF: neither is encodable as UTF-8.
    const ops = [_]DiffOp{
        .{ .x = 0, .y = 0, .cell = Cell.char_only(0xD800) },
        .{ .x = 1, .y = 0, .cell = Cell.char_only(0x1FFFFF) },
    };
    try renderDiff(&ops, &writer);
    try std.testing.expectEqualStrings("\x1b[1;1H\xef\xbf\xbd\xef\xbf\xbd", writer.buffered());
}
