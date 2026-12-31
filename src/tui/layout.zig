//! `Rect`, a part of the screen, and `split`, which divides one after the wishes of its parts.

const std = @import("std");
const Allocator = std.mem.Allocator;

/// The first cell is at `x` and `y`. The ones at `x + width` and `y + height` are outside.
pub const Rect = struct {
    x: u16,
    y: u16,
    width: u16,
    height: u16,

    /// At the top left.
    pub fn fromSize(width: u16, height: u16) Rect {
        return .{ .x = 0, .y = 0, .width = width, .height = height };
    }

    /// How many cells it has.
    pub fn area(self: Rect) u32 {
        return @as(u32, self.width) * self.height;
    }

    pub fn contains(self: Rect, x: u16, y: u16) bool {
        return x >= self.x and x < self.right() and y >= self.y and y < self.bottom();
    }

    /// What is left without `margin` cells on each side.
    pub fn inner(self: Rect, margin: u16) Rect {
        const both = @as(u32, margin) * 2;
        if (self.width <= both or self.height <= both) {
            return .{ .x = self.x, .y = self.y, .width = 0, .height = 0 };
        }
        return .{
            .x = self.x +| margin,
            .y = self.y +| margin,
            .width = @intCast(self.width - both),
            .height = @intCast(self.height - both),
        };
    }

    pub fn intersects(self: Rect, other: Rect) bool {
        return self.x < other.right() and other.x < self.right() and
            self.y < other.bottom() and other.y < self.bottom();
    }

    /// The cells that are in both.
    pub fn intersection(self: Rect, other: Rect) ?Rect {
        if (!self.intersects(other)) return null;
        const x = @max(self.x, other.x);
        const y = @max(self.y, other.y);
        return .{
            .x = x,
            .y = y,
            .width = @intCast(@min(self.right(), other.right()) - x),
            .height = @intCast(@min(self.bottom(), other.bottom()) - y),
        };
    }

    fn right(self: Rect) u32 {
        return @as(u32, self.x) + self.width;
    }

    fn bottom(self: Rect) u32 {
        return @as(u32, self.y) + self.height;
    }
};

/// How the parts lie: next to each other, or one below the other.
pub const Direction = enum { horizontal, vertical };

/// How many cells a part should get.
pub const Constraint = union(enum) {
    /// At least that many.
    min: u16,
    length: u16,
    /// That many, or fewer if there is no room.
    max: u16,
    /// Of all cells.
    percentage: u8,
    /// Of all cells, such as `.{ .num = 1, .denom = 3 }`.
    ratio: struct { num: u32, denom: u32 },

    /// What it gets if there is room.
    fn wish(self: Constraint, available: u16) u16 {
        return switch (self) {
            .min, .length, .max => |count| count,
            .percentage => |part| share(available, @min(part, 100), 100),
            .ratio => |ratio| share(available, @min(ratio.num, ratio.denom), ratio.denom),
        };
    }

    /// Whose turn it is when there is no room for all.
    const Turn = enum { min, length, others };

    fn turn(self: Constraint) Turn {
        return switch (self) {
            .min => .min,
            .length => .length,
            .max, .percentage, .ratio => .others,
        };
    }

    /// Whether it takes cells that nobody has asked for.
    fn canGrow(self: Constraint) bool {
        return switch (self) {
            .length, .max => false,
            .min, .percentage, .ratio => true,
        };
    }
};

/// `count * part / whole`, rounded down. `part` is not above `whole`.
fn share(count: u16, part: u64, whole: u64) u16 {
    return if (whole == 0) 0 else @intCast(count * part / whole);
}

/// Divides `area` into one part for each of `constraints`, without a gap between them. They never
/// need more cells than `area` has. If there is no room for all, each `.min` gets its cells first,
/// then each `.length`, and then the others. Those that come too late share what is left as they
/// would have shared more. Cells that nobody has asked for go to the last part that can grow, which
/// one with `.length` or `.max` can't. The caller frees the parts.
pub fn split(
    gpa: Allocator,
    direction: Direction,
    area: Rect,
    constraints: []const Constraint,
) Allocator.Error![]Rect {
    const available = switch (direction) {
        .horizontal => area.width,
        .vertical => area.height,
    };
    const parts = try gpa.alloc(Rect, constraints.len);
    @memset(parts, area);
    // Up to the end, the size of each part is in its width.
    var left = available;
    for (std.enums.values(Constraint.Turn)) |turn| {
        var wishes: u64 = 0;
        for (constraints) |one| if (one.turn() == turn) {
            wishes += one.wish(available);
        };
        const room: u16 = @intCast(@min(wishes, left));
        var before: u64 = 0;
        var given: u16 = 0;
        for (constraints, parts) |one, *part| if (one.turn() == turn) {
            before += one.wish(available);
            const end = share(room, before, wishes);
            part.width = end - given;
            given = end;
        };
        left -= room;
    }
    var index = constraints.len;
    while (index > 0) {
        index -= 1;
        if (!constraints[index].canGrow()) continue;
        parts[index].width += left;
        break;
    }

    var offset: u16 = 0;
    for (parts) |*part| {
        const size = part.width;
        switch (direction) {
            .horizontal => part.x +|= offset,
            .vertical => part.* = .{
                .x = area.x,
                .y = area.y +| offset,
                .width = area.width,
                .height = size,
            },
        }
        offset += size;
    }
    return parts;
}

const testing = std.testing;

test "Rect" {
    const rect: Rect = .{ .x = 2, .y = 3, .width = 4, .height = 2 };
    const max = std.math.maxInt(u16);
    try testing.expectEqual(8, rect.area());
    try testing.expectEqual(@as(u32, max) * max, Rect.fromSize(max, max).area());

    try testing.expect(rect.contains(2, 3) and rect.contains(5, 4));
    try testing.expect(!rect.contains(1, 3) and !rect.contains(6, 3) and !rect.contains(2, 5));
    try testing.expect(!Rect.fromSize(0, 9).contains(0, 0));
    try testing.expect((Rect{ .x = max, .y = 0, .width = 9, .height = 1 }).contains(max, 0));
}

test "Rect.inner" {
    const rect: Rect = .{ .x = 2, .y = 3, .width = 9, .height = 6 };
    const cases = [_]struct { u16, Rect }{
        .{ 0, rect },
        .{ 1, .{ .x = 3, .y = 4, .width = 7, .height = 4 } },
        .{ 2, .{ .x = 4, .y = 5, .width = 5, .height = 2 } },
        .{ 3, .{ .x = 2, .y = 3, .width = 0, .height = 0 } },
        .{ std.math.maxInt(u16), .{ .x = 2, .y = 3, .width = 0, .height = 0 } },
    };
    for (cases) |case| try testing.expectEqual(case[1], rect.inner(case[0]));
}

test "Rect.intersection" {
    const max = std.math.maxInt(u16);
    const cases = [_]struct { Rect, Rect, ?Rect }{
        .{
            .{ .x = 0, .y = 0, .width = 5, .height = 5 },
            .{ .x = 3, .y = 4, .width = 9, .height = 9 },
            .{ .x = 3, .y = 4, .width = 2, .height = 1 },
        },
        .{
            .{ .x = 0, .y = 0, .width = 9, .height = 9 },
            .{ .x = 3, .y = 4, .width = 2, .height = 1 },
            .{ .x = 3, .y = 4, .width = 2, .height = 1 },
        },
        // They touch.
        .{
            .{ .x = 0, .y = 0, .width = 5, .height = 5 },
            .{ .x = 5, .y = 0, .width = 5, .height = 5 },
            null,
        },
        .{
            .{ .x = 0, .y = 0, .width = 5, .height = 5 },
            .{ .x = 0, .y = 7, .width = 5, .height = 5 },
            null,
        },
        .{
            .{ .x = max, .y = 0, .width = max, .height = max },
            .{ .x = 1, .y = 1, .width = max, .height = max },
            .{ .x = max, .y = 1, .width = 1, .height = max - 1 },
        },
    };
    for (cases) |case| {
        const a, const b, const both = case;
        try testing.expectEqual(both, a.intersection(b));
        try testing.expectEqual(both, b.intersection(a));
        try testing.expectEqual(both != null, a.intersects(b));
    }
}

test "split: how many cells each part gets" {
    const third: Constraint = .{ .ratio = .{ .num = 1, .denom = 3 } };
    const wrong: Constraint = .{ .ratio = .{ .num = 1, .denom = 0 } };
    const above: Constraint = .{ .ratio = .{ .num = 3, .denom = 2 } };
    const cases = [_]struct { u16, []const Constraint, []const u16 }{
        .{ 9, &.{}, &.{} },
        // With room for all.
        .{ 9, &.{ .{ .length = 2 }, .{ .length = 3 } }, &.{ 2, 3 } },
        .{ 9, &.{ .{ .length = 2 }, .{ .max = 3 } }, &.{ 2, 3 } },
        .{ 9, &.{ .{ .length = 1 }, .{ .min = 1 }, .{ .length = 1 } }, &.{ 1, 7, 1 } },
        .{ 9, &.{ .{ .min = 1 }, .{ .min = 1 }, .{ .max = 1 } }, &.{ 1, 7, 1 } },
        .{ 9, &.{ .{ .percentage = 50 }, .{ .percentage = 50 } }, &.{ 4, 5 } },
        .{ 9, &.{ .{ .percentage = 30 }, .{ .length = 1 } }, &.{ 8, 1 } },
        .{ 10, &.{ third, third, third }, &.{ 3, 3, 4 } },
        .{ 10, &.{ wrong, .{ .length = 1 }, .{ .percentage = 0 } }, &.{ 0, 1, 9 } },
        .{ 10, &.{.{ .percentage = 200 }}, &.{10} },
        .{ 10, &.{above}, &.{10} },
        // The smallest numbers first, then the fixed ones, then the others.
        .{ 9, &.{ .{ .length = 5 }, .{ .min = 6 }, .{ .max = 3 } }, &.{ 3, 6, 0 } },
        .{ 9, &.{ .{ .percentage = 50 }, .{ .length = 7 }, .{ .max = 4 } }, &.{ 1, 7, 1 } },
        .{ 2, &.{ .{ .length = 1 }, .{ .min = 1 }, .{ .length = 1 } }, &.{ 0, 1, 1 } },
        // Those that come too late share what is left.
        .{ 9, &.{ .{ .min = 20 }, .{ .min = 10 }, .{ .length = 1 } }, &.{ 6, 3, 0 } },
        .{ 9, &.{ .{ .length = 5 }, .{ .length = 5 }, .{ .length = 5 } }, &.{ 3, 3, 3 } },
        .{ 5, &.{ .{ .length = 3 }, .{ .length = 3 } }, &.{ 2, 3 } },
        .{ 9, &.{ .{ .max = 20 }, .{ .max = 10 } }, &.{ 6, 3 } },
        .{ 10, &.{ .{ .percentage = 100 }, .{ .percentage = 100 } }, &.{ 5, 5 } },
        .{ 0, &.{ .{ .length = 5 }, .{ .min = 5 }, third }, &.{ 0, 0, 0 } },
    };
    for (cases) |case| {
        const count, const constraints, const sizes = case;
        const columns = try split(testing.allocator, .horizontal, .fromSize(count, 7), constraints);
        defer testing.allocator.free(columns);
        const rows = try split(testing.allocator, .vertical, .fromSize(7, count), constraints);
        defer testing.allocator.free(rows);
        var widths: [4]u16 = undefined;
        var heights: [4]u16 = undefined;
        for (columns, widths[0..columns.len]) |column, *width| width.* = column.width;
        for (rows, heights[0..rows.len]) |row, *height| height.* = row.height;
        try testing.expectEqualSlices(u16, sizes, widths[0..columns.len]);
        try testing.expectEqualSlices(u16, sizes, heights[0..rows.len]);
    }
}

test "split: the parts lie next to each other and fill the other side" {
    var prng: std.Random.DefaultPrng = .init(testing.random_seed);
    const random = prng.random();
    const max = std.math.maxInt(u16);
    for (0..2000) |_| {
        var buffer: [6]Constraint = undefined;
        const constraints = buffer[0..random.uintAtMost(usize, buffer.len)];
        for (constraints) |*constraint| {
            const count = random.uintAtMost(u16, if (random.boolean()) 9 else max);
            constraint.* = switch (random.enumValue(std.meta.Tag(Constraint))) {
                .percentage => .{ .percentage = random.int(u8) },
                .ratio => .{ .ratio = .{ .num = random.uintAtMost(u32, 9), .denom = count } },
                inline else => |tag| @unionInit(Constraint, @tagName(tag), count),
            };
        }
        const x = random.int(u16);
        const y = random.int(u16);
        const area: Rect = .{
            .x = x,
            .y = y,
            .width = random.uintAtMost(u16, max - x),
            .height = random.uintAtMost(u16, max - y),
        };
        for ([_]Direction{ .horizontal, .vertical }) |direction| {
            const parts = try split(testing.allocator, direction, area, constraints);
            defer testing.allocator.free(parts);
            var rest = area;
            for (parts) |part| {
                try testing.expectEqual(rest.x, part.x);
                try testing.expectEqual(rest.y, part.y);
                switch (direction) {
                    .horizontal => {
                        try testing.expectEqual(area.height, part.height);
                        rest.x += part.width;
                        rest.width -= part.width;
                    },
                    .vertical => {
                        try testing.expectEqual(area.width, part.width);
                        rest.y += part.height;
                        rest.height -= part.height;
                    },
                }
            }
        }
    }
}
