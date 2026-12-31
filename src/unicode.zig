//! Unicode display-width calculation (UAX #11 East Asian Width, emoji) for terminal cells.

const std = @import("std");
const widths = @import("unicode_widths.zig");

/// A character of a text, and its length there in bytes.
pub const Decoded = struct { char: u21, length: u3 };

/// The first character of a text that is not empty. A byte that is no UTF-8 is a U+FFFD.
pub fn decode(text: []const u8) Decoded {
    std.debug.assert(text.len > 0);
    const invalid: Decoded = .{ .char = std.unicode.replacement_character, .length = 1 };
    const length = std.unicode.utf8ByteSequenceLength(text[0]) catch return invalid;
    if (length > text.len) return invalid;
    const char = std.unicode.utf8Decode(text[0..length]) catch return invalid;
    return .{ .char = char, .length = length };
}

/// Unicode character width calculation for terminal rendering.
/// Handles East Asian Width property (UAX #11) and emoji display width.
pub const UnicodeWidth = struct {
    /// The number of cells that a character takes: 0, 1 or 2 (`unicode_widths.zig`).
    /// Control characters take none.
    pub fn charWidth(codepoint: u21) u8 {
        if (codepoint < 0x20 or (codepoint >= 0x7F and codepoint < 0xA0)) return 0;
        // The first of the ranges begins there.
        if (codepoint < 0x300) return 1;
        if (within(&widths.wide, codepoint)) return 2;
        return if (within(&widths.hidden, codepoint)) 0 else 1;
    }

    /// The number of cells that a text takes.
    pub fn stringWidth(str: []const u8) usize {
        var total: usize = 0;
        var rest = str;
        while (rest.len > 0) {
            const next = decode(rest);
            rest = rest[next.length..];
            total += charWidth(next.char);
        }
        return total;
    }

    /// The length in bytes of the start of `str` that fits into `max_width` cells. Characters stay
    /// whole: "Hello 你好" in 7 cells is "Hello ", and in 8 cells "Hello 你".
    pub fn truncate(str: []const u8, max_width: usize) usize {
        var width: usize = 0;
        var end: usize = 0;
        while (end < str.len) {
            const next = decode(str[end..]);
            width += charWidth(next.char);
            if (width > max_width) break;
            end += next.length;
        }
        return end;
    }

    fn within(ranges: []const widths.Range, codepoint: u21) bool {
        const place = std.sort.partitionPoint(widths.Range, ranges, codepoint, isBefore);
        return place < ranges.len and ranges[place][0] <= codepoint;
    }

    fn isBefore(codepoint: u21, range: widths.Range) bool {
        return range[1] < codepoint;
    }
};

// Tests
test "UnicodeWidth.charWidth - ASCII" {
    try std.testing.expectEqual(@as(u8, 1), UnicodeWidth.charWidth('A'));
    try std.testing.expectEqual(@as(u8, 1), UnicodeWidth.charWidth('z'));
    try std.testing.expectEqual(@as(u8, 1), UnicodeWidth.charWidth('0'));
    try std.testing.expectEqual(@as(u8, 1), UnicodeWidth.charWidth(' '));
}

test "UnicodeWidth.charWidth - control characters" {
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth('\x00'));
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth('\n'));
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth('\t'));
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth(0x7F)); // DEL
}

test "UnicodeWidth.charWidth - CJK characters" {
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('你')); // U+4F60
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('好')); // U+597D
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('世')); // U+4E16
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('界')); // U+754C
}

test "UnicodeWidth.charWidth - Hangul" {
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('안')); // U+C548
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('녕')); // U+B155
}

test "UnicodeWidth.charWidth - Japanese Hiragana" {
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('あ')); // U+3042
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('い')); // U+3044
}

test "UnicodeWidth.charWidth - Japanese Katakana" {
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('ア')); // U+30A2
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('イ')); // U+30A4
}

test "UnicodeWidth.charWidth - emoji" {
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('😀')); // U+1F600
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('👋')); // U+1F44B
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('🚀')); // U+1F680
    try std.testing.expectEqual(@as(u8, 2), UnicodeWidth.charWidth('🎉')); // U+1F389
}

test "UnicodeWidth.charWidth - combining marks" {
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth(0x0301)); // Combining acute
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth(0x0300)); // Combining grave
}

test "UnicodeWidth.charWidth - zero-width characters" {
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth(0x200B)); // ZWSP
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth(0x200C)); // ZWNJ
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth(0x200D)); // ZWJ
}

test "UnicodeWidth.charWidth: characters that the blocks of the common ones leave out" {
    const wide = [_]u21{ 'ㅋ', 'ㅏ', '㈜', '㎏', '✅', '⚡', '⭐', '〜', 0x20000, 0x1f7e2 };
    for (wide) |char| try std.testing.expectEqual(2, UnicodeWidth.charWidth(char));
    // A vowel and a final consonant join the consonant before them; the marks have no place.
    const hidden = [_]u21{ 0x1161, 0x11ab, 0x200e, 0x0e31, 0x064b, 0x3099, 0xe0100 };
    for (hidden) |char| try std.testing.expectEqual(0, UnicodeWidth.charWidth(char));
    const narrow = [_]u21{ '─', '█', '✓', 'ｱ', '〿', 0xad, 0xe0b0, 0x1f321, 0x10ffff };
    for (narrow) |char| try std.testing.expectEqual(1, UnicodeWidth.charWidth(char));
}

test "the ranges of unicode_widths.zig are in order and apart" {
    for ([_][]const widths.Range{ &widths.wide, &widths.hidden }) |ranges| {
        var after: u21 = 0x300;
        for (ranges) |range| {
            try std.testing.expect(after <= range[0] and range[0] <= range[1]);
            after = range[1] + 1;
        }
    }
}

test "UnicodeWidth.stringWidth - ASCII" {
    try std.testing.expectEqual(@as(usize, 5), UnicodeWidth.stringWidth("Hello"));
    try std.testing.expectEqual(@as(usize, 13), UnicodeWidth.stringWidth("Hello, World!"));
}

test "UnicodeWidth.stringWidth - mixed content" {
    // "Hello 你好" = "Hello " (6 cells) + "你好" (2 chars × 2 cells) = 10 cells
    try std.testing.expectEqual(@as(usize, 10), UnicodeWidth.stringWidth("Hello 你好"));

    // "Hi 👋" = "Hi " (3 cells) + "👋" (1 char × 2 cells) = 5 cells
    try std.testing.expectEqual(@as(usize, 5), UnicodeWidth.stringWidth("Hi 👋"));
}

test "UnicodeWidth.stringWidth - pure CJK" {
    // 你好世界 = 4 chars × 2 cells = 8
    try std.testing.expectEqual(@as(usize, 8), UnicodeWidth.stringWidth("你好世界"));
}

test "UnicodeWidth.stringWidth - pure emoji" {
    // 😀😃😄 = 3 emoji × 2 cells = 6
    try std.testing.expectEqual(@as(usize, 6), UnicodeWidth.stringWidth("😀😃😄"));
}

test "UnicodeWidth.truncate - ASCII" {
    const str = "Hello, World!";
    try std.testing.expectEqual(@as(usize, 5), UnicodeWidth.truncate(str, 5));
    try std.testing.expectEqual(@as(usize, 7), UnicodeWidth.truncate(str, 7));
    try std.testing.expectEqual(@as(usize, 13), UnicodeWidth.truncate(str, 20));
}

test "UnicodeWidth.truncate - CJK" {
    const str = "你好世界";
    // 你好 = 4 cells, can't fit 世 (would be 6 cells)
    try std.testing.expectEqual(@as(usize, 6), UnicodeWidth.truncate(str, 4));
    // 你好世 = 6 cells
    try std.testing.expectEqual(@as(usize, 9), UnicodeWidth.truncate(str, 6));
}

test "UnicodeWidth.truncate - mixed" {
    const str = "Hi 你好";
    // "Hi " = 3 cells, can't fit 你 (would be 5 cells)
    try std.testing.expectEqual(@as(usize, 3), UnicodeWidth.truncate(str, 3));
    // "Hi 你" = 5 cells
    try std.testing.expectEqual(@as(usize, 6), UnicodeWidth.truncate(str, 5));
}

test "UnicodeWidth.truncate - emoji" {
    const str = "Hi 👋🌍";
    // "Hi " = 3 cells, can't fit 👋 (would be 5 cells)
    try std.testing.expectEqual(@as(usize, 3), UnicodeWidth.truncate(str, 3));
    // "Hi 👋" = 5 cells
    const hi_wave_len = 3 + "👋".len;
    try std.testing.expectEqual(@as(usize, hi_wave_len), UnicodeWidth.truncate(str, 5));
}

test "UnicodeWidth.truncate - zero width" {
    const str = "a\u{0301}b"; // a + combining acute + b
    // a = 1 cell, combining acute = 0 cells, so can fit both in 1 cell
    try std.testing.expectEqual(@as(usize, 3), UnicodeWidth.truncate(str, 1));
}
