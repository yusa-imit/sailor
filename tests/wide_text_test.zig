//! Widgets draw text of characters with several bytes, of which some take two cells.

const std = @import("std");
const sailor = @import("sailor");
const Buffer = sailor.tui.Buffer;
const Rect = sailor.tui.Rect;
const Span = sailor.tui.style.Span;
const Line = sailor.tui.style.Line;
const UnicodeWidth = sailor.unicode.UnicodeWidth;
const widgets = sailor.tui.widgets;

const gpa = std.testing.allocator;

/// Expects that a terminal shows `expected`, a text for each row.
fn expectRows(buffer: Buffer, expected: []const []const u8) !void {
    for (expected, 0..) |text, y| {
        var shown: std.ArrayList(u8) = .empty;
        defer shown.deinit(gpa);
        var x: u16 = 0;
        while (x < buffer.width) {
            const char = buffer.getChar(x, @intCast(y));
            var bytes: [4]u8 = undefined;
            try shown.appendSlice(gpa, bytes[0..try std.unicode.utf8Encode(char, &bytes)]);
            x += @max(1, UnicodeWidth.charWidth(char));
        }
        try std.testing.expectEqualStrings(text, shown.items);
    }
}

fn expectDrawn(widget: anytype, width: u16, expected: []const []const u8) !void {
    var buffer = try Buffer.init(gpa, width, @intCast(expected.len));
    defer buffer.deinit();
    // So that a cell that nobody writes is seen.
    buffer.fill(.{ .x = 0, .y = 0, .width = width, .height = buffer.height }, '.', .{});
    const area: Rect = .{ .x = 0, .y = 0, .width = width, .height = buffer.height };
    var drawn = widget;
    const result = drawn.render(&buffer, area);
    if (@TypeOf(result) != void) try result;
    try expectRows(buffer, expected);
}

test "wide text: list" {
    var list = widgets.List.init(&.{ "사과", "배 pear", "포도송이" });
    list.selected = 1;
    list.highlight_symbol = "▶ ";
    try expectDrawn(list, 9, &.{ "..사과...", "▶ 배 pear", "..포도송." });
}

test "wide text: letters and their marks, as macOS writes the names of files" {
    const korean = "\u{1112}\u{1161}\u{11ab}\u{1100}\u{1173}\u{11af}.txt";
    const list = widgets.List.init(&.{ korean, "cafe\u{301}!", "か\u{3099}き" });
    try expectDrawn(list, 10, &.{ "..한글.txt", "..café!...", "..がき...." });
    try std.testing.expectEqual(8, UnicodeWidth.stringWidth(korean));
    // Neither a row nor a cut parts them.
    const paragraph = sailor.tui.widgets.Paragraph.fromLines(&.{.{ .spans = &.{Span.raw(korean)} }});
    try expectDrawn(paragraph, 4, &.{ "한글", ".txt" });
    try std.testing.expectEqualStrings(korean[0..9], korean[0..UnicodeWidth.truncate(korean, 3)]);
}

test "a tab and a line end in a row are a space" {
    try expectDrawn(widgets.List.init(&.{"a\tb\nc\r"}), 8, &.{"..a b c."});
    const text: Line = .{ .spans = &.{Span.raw("ab\tcd\r\ne\tf")} };
    const paragraph = widgets.Paragraph.fromLines(&.{text});
    try expectDrawn(paragraph, 6, &.{ "ab cd.", "e f..." });
    // A row can end there, as between words.
    try expectDrawn(paragraph, 4, &.{ "ab..", "cd..", "e f." });
    const area: widgets.TextArea = .{ .lines = &.{"\tx\ty"} };
    try expectDrawn(area, 5, &.{" x y."});
    // As wide as it is drawn.
    var popup = widgets.Popup.init("a\tb\ncd");
    popup.setPosition(0, 0);
    popup.borders = .none;
    var buffer = try Buffer.init(gpa, 20, 8);
    defer buffer.deinit();
    buffer.fill(.{ .x = 0, .y = 0, .width = 20, .height = 8 }, '.', .{});
    popup.render(&buffer, .{ .x = 0, .y = 0, .width = 20, .height = 8 });
    try expectRows(buffer, &.{ "a b    .............", "cd     ............." });
}

test "a cell never holds what moves a terminal" {
    var buffer = try Buffer.init(gpa, 4, 1);
    defer buffer.deinit();
    for ([_]u21{ '\t', 0x1b, 0x7f, 0x9b }, 0..) |char, x| {
        buffer.set(@intCast(x), 0, .{ .char = char });
    }
    try expectRows(buffer, &.{"    "});
}

test "wide text: table" {
    const table: widgets.Table = .{
        .columns = &.{
            .{ .title = "이름", .width = .{ .fixed = 6 } },
            .{ .title = "값", .width = .{ .fixed = 5 }, .alignment = .right },
        },
        .rows = &.{ &.{ "홍길동전", "십" }, &.{ "é", "12" } },
        .column_spacing = 1,
    };
    try expectDrawn(table, 12, &.{ "이름  .   값", "홍길동.   십", "é     .   12" });
}

test "wide text: status bar" {
    const bar: widgets.StatusBar = .{
        .left = &.{ Span.raw("저장"), Span.raw("됨") },
        .center = &.{Span.raw("é")},
        .right = &.{Span.raw("한글")},
    };
    try expectDrawn(bar, 15, &.{"저장됨  é  한글"});
}

test "wide text: gauge" {
    const gauge: widgets.Gauge = .{ .ratio = 0, .label = "반쯤", .empty_char = '-' };
    try expectDrawn(gauge, 10, &.{"---반쯤---"});
}

test "wide text: notification" {
    var notification = widgets.Notification.init("저장했다", .info);
    notification.position = .top_left;
    notification.title = "알림";
    const icon = notification.level.icon();
    var bytes: [4]u8 = undefined;
    const length = try std.unicode.utf8Encode(icon, &bytes);
    const row = try std.mem.concat(gpa, u8, &.{ "│", bytes[0..length], " 저장했다  │" });
    defer gpa.free(row);
    try expectDrawn(notification, 14, &.{ "┌─알림───────┐", row, "└────────────┘" });
}

test "wide text: the title of a block" {
    const block: widgets.Block = .{ .title = "제목이 길다", .borders = .all };
    try expectDrawn(block, 16, &.{ "┌─제목이 길다──┐", "└──────────────┘" });
    // Half of a character is not drawn.
    try expectDrawn(block, 9, &.{ "┌─제목──┐", "└───────┘" });
    const right: widgets.Block = .{ .title = "é글", .borders = .all, .title_position = .top_right };
    try expectDrawn(right, 9, &.{ "┌───é글─┐", "└───────┘" });
}

test "wide text: the buttons of a dialog" {
    var dialog = widgets.Dialog.init("제목", "", &.{ "예", "아니오" });
    dialog.width = 24;
    dialog.height = 6;
    var buffer = try Buffer.init(gpa, 24, 6);
    defer buffer.deinit();
    dialog.render(&buffer, .{ .x = 0, .y = 0, .width = 24, .height = 6 });
    var shown: std.ArrayList(u8) = .empty;
    defer shown.deinit(gpa);
    for (0..6) |y| {
        var x: u16 = 0;
        while (x < 24) {
            const char = buffer.getChar(x, @intCast(y));
            var bytes: [4]u8 = undefined;
            try shown.appendSlice(gpa, bytes[0..try std.unicode.utf8Encode(char, &bytes)]);
            x += @max(1, UnicodeWidth.charWidth(char));
        }
    }
    try std.testing.expect(std.mem.find(u8, shown.items, "[예]  [아니오]") != null);
}

test "wide text: input" {
    var input: widgets.Input = .{ .value = "안녕 a" };
    input.cursor = 4;
    input.cursor_style = .{ .reverse = true };
    try expectDrawn(input, 9, &.{"안녕 a   "});
    // The text moves to the left as far as the cursor needs it, by whole characters.
    try expectDrawn(input, 5, &.{"녕 a "});

    var buffer = try Buffer.init(gpa, 9, 1);
    defer buffer.deinit();
    input.cursor = 1;
    input.render(&buffer, .{ .x = 0, .y = 0, .width = 9, .height = 1 });
    try std.testing.expect(buffer.getStyle(2, 0).reverse);
}

test "wide text: log viewer" {
    var viewer: widgets.LogViewer = .{ .show_level_tags = false, .entries = &.{
        .{ .timestamp_ms = 0, .level = .info, .message = "연결 é 됨" },
        .{ .timestamp_ms = 0, .level = .info, .message = "연" },
    } };
    try expectDrawn(viewer, 9, &.{ "연결 é 됨", "연......." });
    try expectDrawn(viewer, 8, &.{ "연결 é .", "연......" });
    viewer.search_query = "결";
    try expectDrawn(viewer, 9, &.{ "연결 é 됨", "연......." });
}

test "wide text: keys and values" {
    const viewer: widgets.KeyValueViewer = .{ .separator = " → ", .entries = &.{
        .{ .key = "이름", .value = "홍길동" },
        .{ .key = "é", .value = "1" },
    } };
    try std.testing.expectEqual(4, viewer.computeKeyWidth());
    try expectDrawn(viewer, 12, &.{ "이름 → 홍길.", "é    → 1...." });
}

test "wide text: tooltip" {
    var tooltip = widgets.Tooltip.init("설명");
    tooltip.visible = true;
    tooltip.show_arrow = false;
    tooltip.position = .below;
    tooltip.target_area = .{ .x = 0, .y = 0, .width = 1, .height = 1 };
    var buffer = try Buffer.init(gpa, 8, 2);
    defer buffer.deinit();
    tooltip.render(&buffer, .{ .x = 0, .y = 0, .width = 8, .height = 2 });
    try expectRows(buffer, &.{ "        ", "설명    " });
}

test "wide text: popup" {
    var popup = widgets.Popup.init("가나다\n라");
    popup.setSize(100, 100);
    try expectDrawn(popup, 9, &.{ "┌───────┐", "│가나다 │", "│라     │", "└───────┘" });
    var small = widgets.Popup.init("가나다 라");
    small.borders = .none;
    small.setSize(100, 100);
    try expectDrawn(small, 5, &.{ "가나 ", "다 라" });
}

test "wide text: the names in a line chart" {
    var chart: widgets.LineChart = .{ .series = &.{
        .{ .name = "가격", .data = &.{ 1, 2 } },
        .{ .name = "양", .data = &.{ 2, 1 } },
    } };
    chart.show_legend = true;
    var buffer = try Buffer.init(gpa, 24, 10);
    defer buffer.deinit();
    chart.render(&buffer, .{ .x = 0, .y = 0, .width = 24, .height = 10 });
    var found: usize = 0;
    for (0..10) |y| for (0..24) |x| {
        const char = buffer.getChar(@intCast(x), @intCast(y));
        if (char == '격') {
            // Two blank cells, and the marker of the next.
            try std.testing.expectEqual(' ', buffer.getChar(@intCast(x + 2), @intCast(y)));
            try std.testing.expectEqual(' ', buffer.getChar(@intCast(x + 3), @intCast(y)));
            try std.testing.expectEqual('양', buffer.getChar(@intCast(x + 5), @intCast(y)));
            found += 1;
        }
    };
    try std.testing.expectEqual(1, found);
}

test "wide text: the width of a line" {
    const line: Line = .{ .spans = &.{ Span.raw("한글"), Span.raw("é") } };
    try std.testing.expectEqual(5, line.width());
}

test "Buffer.drawText returns the cells that it takes" {
    var buffer = try Buffer.init(gpa, 6, 1);
    defer buffer.deinit();
    try std.testing.expectEqual(4, buffer.drawText(1, 0, "한글", .{}, 5));
    try std.testing.expectEqual(2, buffer.drawText(1, 0, "한글", .{}, 3));
    try std.testing.expectEqual(1, buffer.drawText(5, 0, "ab", .{}, 9));
    try std.testing.expectEqual(0, buffer.drawText(5, 0, "한", .{}, 9));
    try std.testing.expectEqual(0, buffer.drawText(7, 0, "a", .{}, 9));
    // What is no UTF-8 shows as that, one for each byte.
    try std.testing.expectEqual(3, buffer.drawText(0, 0, "\xff\xed\x95", .{}, 9));
    try std.testing.expectEqual(0xfffd, buffer.getChar(0, 0));
}
