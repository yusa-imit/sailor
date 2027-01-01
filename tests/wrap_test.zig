//! Text that is longer than its place goes on in the next row.

const std = @import("std");
const sailor = @import("sailor");
const wrap = sailor.tui.wrap;
const Line = sailor.tui.Line;
const Span = sailor.tui.Span;
const UnicodeWidth = sailor.unicode.UnicodeWidth;

const gpa = std.testing.allocator;

fn expectRows(expected: []const []const u8, text: []const u8, width: usize, mode: wrap.Wrap) !void {
    const line: Line = .{ .spans = &.{.{ .content = text }} };
    var rows = wrap.rows(line, mode);
    for (expected) |row_expected| {
        const row = rows.next(width).?;
        try std.testing.expectEqualStrings(row_expected, text[row.start.byte..row.end.byte]);
        try std.testing.expectEqual(UnicodeWidth.stringWidth(row_expected), row.cells);
        try std.testing.expectEqual(std.mem.countScalar(u8, row_expected, ' '), row.spaces);
    }
    try std.testing.expectEqual(null, rows.next(width));
}

test "wrap: words stay whole, and the spaces between two rows go" {
    try expectRows(&.{ "the quick", "brown fox" }, "the quick brown fox", 9, .word);
    try expectRows(&.{ "the quick", "brown fox" }, "the quick   brown fox", 10, .word);
    try expectRows(&.{ "the", "quick" }, "the quick", 8, .word);
    try expectRows(&.{"the quick"}, "the quick", 9, .word);
    try expectRows(&.{"the"}, "the  ", 3, .word);
    try expectRows(&.{""}, "", 3, .word);
    // Spaces at the start are kept, as the indent that they are.
    try expectRows(&.{ "  the", "quick" }, "  the quick", 7, .word);
}

test "wrap: a word that is longer than a row goes on in the next" {
    try expectRows(&.{ "abcd", "efgh", "i jk" }, "abcdefghi jk", 4, .word);
    try expectRows(&.{ "x", "abcd", "ef" }, "x abcdef", 4, .word);
    try expectRows(&.{ "  ab", "cd" }, "  abcd", 4, .word);
}

test "wrap: any character" {
    try expectRows(&.{ "the q", "uick " }, "the quick ", 5, .char);
    try expectRows(&.{ "한글", "은 두", " 칸" }, "한글은 두 칸", 5, .char);
}

test "wrap: characters of two cells stay whole" {
    try expectRows(&.{ "한글은", "두 칸" }, "한글은 두 칸", 6, .word);
    try expectRows(&.{ "한", "글" }, "한글", 3, .word);
    // None of them has a place, and the rows come to an end all the same.
    const line: Line = .{ .spans = &.{.{ .content = "한a" }} };
    var rows = wrap.rows(line, .word);
    try std.testing.expectEqual(0, rows.next(1).?.cells);
    try std.testing.expectEqual(1, rows.next(1).?.cells);
    try std.testing.expectEqual(null, rows.next(1));
}

test "wrap: none, and the end of a line in the text" {
    try expectRows(&.{"the q"}, "the quick", 5, .none);
    try expectRows(&.{ "the q", "fox" }, "the quick\nfox", 5, .none);
    try expectRows(&.{ "ab", "", "cd", "" }, "ab\n\ncd\n", 5, .word);
}

test "wrap: a word goes over several spans" {
    const line: Line = .{ .spans = &.{ .{ .content = "one tw" }, .{ .content = "" }, .{ .content = "o thr" }, .{ .content = "ee" } } };
    var rows = wrap.rows(line, .word);
    const first = rows.next(6).?;
    try std.testing.expectEqual(wrap.Cursor{ .span = 0, .byte = 3 }, first.end);
    const second = rows.next(6).?;
    try std.testing.expectEqual(wrap.Cursor{ .span = 0, .byte = 4 }, second.start);
    try std.testing.expectEqual(3, second.cells);
    try std.testing.expectEqual(5, rows.next(6).?.cells);
    try std.testing.expectEqual(null, rows.next(6));
}

test "wrap: rows hold all characters but the spaces between them, for any text" {
    var random: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const chars = [_][]const u8{ "a", "bc", " ", "  ", "한", "é", "\n", "\xff" };
    for (0..3_000) |_| {
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(gpa);
        for (0..random.random().uintAtMost(usize, 20)) |_| {
            try text.appendSlice(gpa, chars[random.random().uintLessThan(usize, chars.len)]);
        }
        const line: Line = .{ .spans = &.{.{ .content = text.items }} };
        const mode: wrap.Wrap = if (random.random().boolean()) .word else .char;
        const width = random.random().intRangeAtMost(usize, 2, 9);
        var rows = wrap.rows(line, mode);
        var end: usize = 0;
        while (rows.next(width)) |row| {
            const between = text.items[end..row.start.byte];
            try std.testing.expect(std.mem.findNone(u8, between, " \n") == null);
            const shown = text.items[row.start.byte..row.end.byte];
            try std.testing.expect(row.cells <= width);
            try std.testing.expectEqual(UnicodeWidth.stringWidth(shown), row.cells);
            end = row.end.byte;
        }
        for (text.items[end..]) |rest| try std.testing.expect(rest == ' ');
    }
}
