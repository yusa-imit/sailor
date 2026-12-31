//! Text that is longer than its place goes on in the next row.

const std = @import("std");
const sailor = @import("sailor");
const wrap = sailor.tui.wrap;
const Buffer = sailor.tui.Buffer;
const Line = sailor.tui.style.Line;
const Rect = sailor.tui.Rect;
const Span = sailor.tui.style.Span;
const UnicodeWidth = sailor.unicode.UnicodeWidth;
const Paragraph = sailor.tui.widgets.Paragraph;

const gpa = std.testing.allocator;

fn expectRows(expected: []const []const u8, text: []const u8, width: usize, mode: wrap.Wrap) !void {
    const line: Line = .{ .spans = &.{Span.raw(text)} };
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
    const line: Line = .{ .spans = &.{Span.raw("한a")} };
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
    const line: Line = .{ .spans = &.{ Span.raw("one tw"), Span.raw(""), Span.raw("o thr"), Span.raw("ee") } };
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
        const line: Line = .{ .spans = &.{Span.raw(text.items)} };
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

/// Expects that a terminal shows `expected`, a text for each row.
fn expectDrawn(paragraph: Paragraph, width: u16, expected: []const []const u8) !void {
    var buffer = try Buffer.init(gpa, width, @intCast(expected.len));
    defer buffer.deinit();
    paragraph.render(&buffer, .{ .x = 0, .y = 0, .width = width, .height = buffer.height });
    for (expected, 0..) |text, y| {
        var shown: std.ArrayList(u8) = .empty;
        defer shown.deinit(gpa);
        var x: u16 = 0;
        while (x < width) {
            const char = buffer.getChar(x, @intCast(y));
            var bytes: [4]u8 = undefined;
            try shown.appendSlice(gpa, bytes[0..try std.unicode.utf8Encode(char, &bytes)]);
            x += @max(1, UnicodeWidth.charWidth(char));
        }
        try std.testing.expectEqualStrings(text, shown.items);
    }
}

test "Paragraph wraps" {
    const lines = [_]Line{
        .{ .spans = &.{ Span.raw("한글은 두 "), Span.raw("칸이다") } },
        .{ .spans = &.{Span.raw("two")} },
    };
    const paragraph = Paragraph.fromLines(&lines);
    try expectDrawn(paragraph, 9, &.{ "한글은 두", "칸이다   ", "two      " });
    try expectDrawn(paragraph.withAlignment(.right), 10, &.{ " 한글은 두", "    칸이다", "       two" });
    try expectDrawn(paragraph.withAlignment(.center), 11, &.{ " 한글은 두 ", "  칸이다   ", "    two    " });
    try expectDrawn(paragraph.withWrap(.none), 8, &.{ "한글은  ", "two     " });
    try expectDrawn(paragraph.withWrap(.char), 7, &.{ "한글은 ", "두 칸이", "다     ", "two    " });
    // Only the first row of all has the indent.
    try expectDrawn(paragraph.withFirstLineIndent(2), 9, &.{ "  한글은 ", "두 칸이다", "two      " });
}

test "Popup and Dialog wrap their text, and grow with it" {
    var buffer = try Buffer.init(gpa, 16, 9);
    defer buffer.deinit();
    const area: Rect = .{ .x = 0, .y = 0, .width = 16, .height = 9 };
    const popup = sailor.tui.widgets.Popup.init("한글은 두칸이다\nand more");
    try popup.render(&buffer, area);
    try expectShown(buffer, &.{ "한글은", "두칸이다", "and more", "┘" });
    buffer.clear();
    var dialog = sailor.tui.widgets.Dialog.init("제목", "한글은 두 칸이다", &.{"예"});
    dialog.width = 12;
    dialog.render(&buffer, area);
    try expectShown(buffer, &.{ "제목", "한글은 두", "칸이다", "[예]" });
}

/// Expects texts from the top to the bottom, each in a row of its own.
fn expectShown(buffer: Buffer, texts: []const []const u8) !void {
    var found: usize = 0;
    for (0..buffer.height) |y| {
        var shown: std.ArrayList(u8) = .empty;
        defer shown.deinit(gpa);
        var x: u16 = 0;
        while (x < buffer.width) {
            const char = buffer.getChar(x, @intCast(y));
            var bytes: [4]u8 = undefined;
            try shown.appendSlice(gpa, bytes[0..try std.unicode.utf8Encode(char, &bytes)]);
            x += @max(1, UnicodeWidth.charWidth(char));
        }
        if (found < texts.len and std.mem.find(u8, shown.items, texts[found]) != null) found += 1;
    }
    errdefer if (found < texts.len) std.log.err("not shown: {s}", .{texts[found]});
    try std.testing.expectEqual(texts.len, found);
}

test "Paragraph: scroll counts the rows that are seen" {
    const lines = [_]Line{
        .{ .spans = &.{Span.raw("one two three")} },
        .{ .spans = &.{Span.raw("four")} },
    };
    const paragraph = Paragraph.fromLines(&lines);
    const area: Rect = .{ .x = 0, .y = 0, .width = 5, .height = 2 };
    try std.testing.expectEqual(4, paragraph.rowCount(area));
    try std.testing.expectEqual(2, paragraph.withWrap(.none).rowCount(area));
    try expectDrawn(paragraph.withScroll(1), 5, &.{ "two  ", "three" });
    try expectDrawn(paragraph.withScroll(3), 5, &.{ "four ", "     " });
    try expectDrawn(paragraph.withScroll(9), 5, &.{ "     ", "     " });
    // The borders of a block take their cells first.
    const framed = paragraph.withBlock(.{ .borders = .all });
    try std.testing.expectEqual(4, framed.rowCount(.{ .x = 0, .y = 0, .width = 7, .height = 4 }));
    try std.testing.expectEqual(0, framed.rowCount(.{ .x = 0, .y = 0, .width = 2, .height = 4 }));
}

test "Paragraph: justify fills the rows that go on, not the last one" {
    const lines = [_]Line{.{ .spans = &.{Span.raw("a bb c dd ee f")} }};
    const paragraph = Paragraph.fromLines(&lines).withAlignment(.justify);
    try expectDrawn(paragraph, 8, &.{ "a  bb  c", "dd ee f " });
    try expectDrawn(paragraph, 9, &.{ "a bb c dd", "ee f     " });
}

test "Paragraph: a style goes with its characters into the next row" {
    const lines = [_]Line{.{ .spans = &.{ Span.raw("ab "), Span.styled("cd ef", .{ .bold = true }) } }};
    var buffer = try Buffer.init(gpa, 5, 2);
    defer buffer.deinit();
    Paragraph.fromLines(&lines).render(&buffer, .{ .x = 0, .y = 0, .width = 5, .height = 2 });
    try std.testing.expect(!buffer.getStyle(0, 0).bold);
    try std.testing.expect(buffer.getStyle(3, 0).bold);
    try std.testing.expect(buffer.getStyle(0, 1).bold);
}
