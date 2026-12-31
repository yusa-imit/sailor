//! Unicode display-width calculation (UAX #11 East Asian Width, emoji) for terminal cells.

const std = @import("std");
const tables = @import("unicode_tables.zig");

/// A character of a text, and its length there in bytes.
pub const Decoded = struct { char: u21, length: u8 };

/// The first character of a text that is not empty. A byte that is no UTF-8 is a U+FFFD.
///
/// A letter and its marks, or the parts of a Korean syllable, are one character where Unicode has
/// one for them. The names of files on macOS are written so.
pub inline fn decode(text: []const u8) Decoded {
    std.debug.assert(text.len > 0);
    // ASCII without a mark, which most text is.
    if (text[0] < 0x80 and (text.len == 1 or text[1] < 0x80)) {
        return .{ .char = text[0], .length = 1 };
    }
    return decodeWithMarks(text);
}

fn decodeWithMarks(text: []const u8) Decoded {
    var decoded = decodeOne(text);
    while (decoded.length < text.len) {
        // The first bytes of all marks: most text has none, and is done here.
        switch (text[decoded.length]) {
            0xcc, 0xcd, 0xd9, 0xe0, 0xe1, 0xe3, 0xf0 => {},
            else => break,
        }
        const mark = decodeOne(text[decoded.length..]);
        const char = compose(decoded.char, mark.char) orelse break;
        decoded = .{ .char = char, .length = decoded.length + mark.length };
    }
    return decoded;
}

fn compose(char: u21, mark: u21) ?u21 {
    // A syllable is a first consonant, one of 21 vowels, and one of 27 last consonants or none.
    const syllables = 0xac00;
    const with_vowel = 28;
    const with_consonant = 21 * with_vowel;
    switch (mark) {
        0x1161...0x1175 => {
            if (char < 0x1100 or char > 0x1112) return null;
            return syllables + (char - 0x1100) * with_consonant + (mark - 0x1161) * with_vowel;
        },
        0x11a8...0x11c2 => {
            if (char < syllables or char > 0xd7a3) return null;
            const has_last = (char - syllables) % with_vowel != 0;
            return if (has_last) null else char + mark - 0x11a7;
        },
        else => {},
    }
    if (UnicodeWidth.charWidth(mark) == 2) return null;
    const index = std.sort.binarySearch(
        tables.Composition,
        &tables.compositions,
        [_]u21{ char, mark },
        orderOfPair,
    ) orelse return null;
    return tables.compositions[index][2];
}

fn orderOfPair(pair: [2]u21, item: tables.Composition) std.math.Order {
    const char, const mark = pair;
    return std.math.order(mark, item[1]).differ() orelse std.math.order(char, item[0]);
}

fn decodeOne(text: []const u8) Decoded {
    if (text[0] < 0x80) return .{ .char = text[0], .length = 1 };
    const invalid: Decoded = .{ .char = std.unicode.replacement_character, .length = 1 };
    const length = std.unicode.utf8ByteSequenceLength(text[0]) catch return invalid;
    if (length > text.len) return invalid;
    const char = std.unicode.utf8Decode(text[0..length]) catch return invalid;
    return .{ .char = char, .length = length };
}

/// What a cell shows for a character: a space for a control character, which would move the
/// terminal.
pub fn printable(char: u21) u21 {
    const is_control = char < ' ' or (char >= 0x7f and char < 0xa0);
    return if (is_control) ' ' else char;
}

/// Unicode character width calculation for terminal rendering.
/// Handles East Asian Width property (UAX #11) and emoji display width.
pub const UnicodeWidth = struct {
    /// The number of cells that a character takes: 0, 1 or 2 (`unicode_tables.zig`).
    /// Control characters take none, but a tab and a line end stand for a space.
    pub fn charWidth(codepoint: u21) u8 {
        return blocks[block_of[codepoint >> 8]][codepoint & 0xff];
    }

    /// The widths of 256 characters that follow each other.
    const Block = [256]u8;
    /// The blocks whose characters all have the same width, which are most of them, and the others.
    const blocks = table.blocks[0..table.block_count].*;
    const block_of = table.block_of;
    const table = makeTable();

    const Table = struct {
        blocks: [160]Block,
        block_count: usize,
        /// For every `u21`, though the last characters are before U+110000.
        block_of: [0x2000]u8,

        /// Gives the characters from `first` to `last` a width.
        fn fill(self: *Table, first: u21, last: u21, width: u8) void {
            var at: usize = first;
            while (at <= last) {
                const number = at >> 8;
                const end: usize = @min(last, number << 8 | 0xff);
                if (end - at == 0xff) {
                    self.block_of[number] = width;
                } else {
                    @memset(self.own(number)[at & 0xff .. (end & 0xff) + 1], width);
                }
                at = end + 1;
            }
        }

        /// The block at `number`, which no other place has.
        fn own(self: *Table, number: usize) *Block {
            if (self.block_of[number] < 3) {
                self.blocks[self.block_count] = self.blocks[self.block_of[number]];
                self.block_of[number] = self.block_count;
                self.block_count += 1;
            }
            return &self.blocks[self.block_of[number]];
        }
    };

    fn makeTable() Table {
        @setEvalBranchQuota(20_000);
        var result: Table = .{ .blocks = undefined, .block_count = 3, .block_of = @splat(1) };
        for (result.blocks[0..3], 0..) |*block, width| block.* = @splat(width);
        for (tables.wide) |range| result.fill(range[0], range[1], 2);
        for (tables.hidden) |range| result.fill(range[0], range[1], 0);
        // Control characters.
        result.fill(0, 0x1f, 0);
        result.fill(0x7f, 0x9f, 0);
        result.fill('\t', '\n', 1);
        return result;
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

    /// The number of cells that the widest line of a text takes.
    pub fn textWidth(text: []const u8) usize {
        var width: usize = 0;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| width = @max(width, stringWidth(line));
        return width;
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
};

// Tests
test "decode takes a letter with its marks" {
    const cases = [_]struct { []const u8, u21 }{
        // The three parts of a syllable, and a syllable with its last part.
        .{ "\u{1112}\u{1161}\u{11ab}", '한' },
        .{ "하\u{11ab}", '한' },
        .{ "\u{1112}\u{1161}", '하' },
        .{ "e\u{301}", 'é' },
        .{ "か\u{3099}", 'が' },
        // Two marks.
        .{ "e\u{323}\u{302}", 'ệ' },
        .{ "\u{1109b}\u{110ba}", 0x1109c },
    };
    for (cases) |case| {
        const text, const char = case;
        try expectDecoded(char, text.len, text);
    }
}

test "decode leaves the next character alone" {
    const cases = [_]struct { []const u8, u21, u8 }{
        .{ "한글", '한', 3 },
        .{ "한\u{11ab}", '한', 3 },
        .{ "가\u{1161}", '가', 3 },
        .{ "\u{1161}\u{11ab}", 0x1161, 3 },
        .{ "ab", 'a', 1 },
        // No letter for both.
        .{ "x\u{301}", 'x', 1 },
        .{ "e\xcc", 'e', 1 },
        .{ "かき", 'か', 3 },
    };
    for (cases) |case| {
        const text, const char, const length = case;
        try expectDecoded(char, length, text);
    }
}

test "decode composes every syllable and every pair of the table" {
    var bytes: [16]u8 = undefined;
    for (0xac00..0xd7a4) |syllable| {
        const index: u21 = @intCast(syllable - 0xac00);
        const last = index % 28;
        const parts = [_]u21{ 0x1100 + index / 588, 0x1161 + index % 588 / 28, 0x11a7 + last };
        const text = try encode(&bytes, parts[0..if (last == 0) 2 else 3]);
        try expectDecoded(@intCast(syllable), text.len, text);
    }
    for (tables.compositions) |pair| {
        const text = try encode(&bytes, &.{ pair[0], pair[1] });
        try expectDecoded(pair[2], text.len, text);
    }
}

fn expectDecoded(char: u21, length: usize, text: []const u8) !void {
    const expected: Decoded = .{ .char = char, .length = @intCast(length) };
    try std.testing.expectEqual(expected, decode(text));
}

fn encode(bytes: []u8, chars: []const u21) ![]const u8 {
    var length: usize = 0;
    for (chars) |char| length += try std.unicode.utf8Encode(char, bytes[length..]);
    return bytes[0..length];
}

test "UnicodeWidth.charWidth - ASCII" {
    try std.testing.expectEqual(@as(u8, 1), UnicodeWidth.charWidth('A'));
    try std.testing.expectEqual(@as(u8, 1), UnicodeWidth.charWidth('z'));
    try std.testing.expectEqual(@as(u8, 1), UnicodeWidth.charWidth('0'));
    try std.testing.expectEqual(@as(u8, 1), UnicodeWidth.charWidth(' '));
}

test "UnicodeWidth.charWidth - control characters" {
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth('\x00'));
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth(0x1b));
    try std.testing.expectEqual(@as(u8, 0), UnicodeWidth.charWidth('\r'));
    try std.testing.expectEqual(1, UnicodeWidth.charWidth('\t'));
    try std.testing.expectEqual(1, UnicodeWidth.charWidth('\n'));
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

test "UnicodeWidth.charWidth: every character has the width of its range" {
    var ranges: usize = 0;
    for (0xa0..0x200000) |value| {
        const char: u21 = @intCast(value);
        const expected: u8 = for (tables.wide) |range| {
            if (range[0] <= char and char <= range[1]) break 2;
        } else for (tables.hidden) |range| {
            if (range[0] <= char and char <= range[1]) break 0;
        } else 1;
        if (UnicodeWidth.charWidth(char) != expected) {
            std.log.err("U+{x}", .{char});
            return error.WrongWidth;
        }
        ranges += @intFromBool(expected != 1);
    }
    try std.testing.expect(ranges > 180_000);
}

test "the ranges of unicode_tables.zig are in order and apart" {
    for ([_][]const tables.Range{ &tables.wide, &tables.hidden }) |ranges| {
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
