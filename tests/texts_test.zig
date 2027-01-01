//! Pictures of the widgets that show a text or take one, and of the ones that say which part of
//! something is shown.

const std = @import("std");
const sailor = @import("sailor");
const Buffer = sailor.tui.Buffer;
const Line = sailor.tui.style.Line;
const Span = sailor.tui.style.Span;
const Style = sailor.tui.Style;
const widgets = sailor.tui.widgets;
const Input = widgets.Input;
const LogViewer = widgets.LogViewer;
const MiniMap = widgets.MiniMap;
const Paragraph = widgets.Paragraph;
const ScrollView = widgets.ScrollView;
const Scrollbar = widgets.Scrollbar;
const Spinner = widgets.Spinner;
const StatusBar = widgets.StatusBar;
const TextArea = widgets.TextArea;
const pictures = @import("pictures.zig");
const expectDrawn = pictures.expectDrawn;
const expectStyles = pictures.expectStyles;

const red: Style = .{ .fg = .red };
const green: Style = .{ .fg = .green };
const on_blue: Style = .{ .bg = .blue };
const reverse: Style = .{ .reverse = true };
const dim: Style = .{ .dim = true };

const story: []const Line = &.{
    .{ .spans = &.{.{ .content = "the quick brown fox" }} },
    .{ .spans = &.{} },
    .{ .spans = &.{ .{ .content = "jumps " }, .{ .content = "over it", .style = red } } },
};

const code: []const []const u8 = &.{ "one", "two words", "", "한글 four", "five" };

/// The digits are red.
fn digits(line: []const u8, byte: usize) Style {
    return if (std.ascii.isDigit(line[byte])) red else .{};
}

test "paragraph: alignment" {
    try expectDrawn(Paragraph{ .lines = story },
        \\the quick...
        \\brown fox...
        \\............
        \\jumps over..
        \\it..........
        \\............
    );
    try expectDrawn(Paragraph{ .lines = story, .alignment = .center },
        \\.the quick..
        \\.brown fox..
        \\............
        \\.jumps over.
        \\.....it.....
        \\............
    );
    try expectDrawn(Paragraph{ .lines = story, .alignment = .right },
        \\...the quick
        \\...brown fox
        \\............
        \\..jumps over
        \\..........it
        \\............
    );
    // Only the rows that go on in the next one get wider spaces.
    try expectDrawn(Paragraph{ .lines = story, .alignment = .justify },
        \\the    quick
        \\brown fox...
        \\............
        \\jumps   over
        \\it..........
        \\............
    );
    try expectDrawn(Paragraph{
        .lines = &.{.{ .spans = &.{.{ .content = "a b c d e f seventeen" }} }},
        .alignment = .justify,
    },
        \\a   b  c  d  e  f
        \\seventeen........
        \\.................
    );
    try expectDrawn(Paragraph{
        .lines = &.{.{ .spans = &.{.{ .content = "a b c d e f seventeen" }} }},
        .alignment = .justify,
    },
        \\a   b   c  d  e  f
        \\seventeen.........
        \\..................
    );
    try expectDrawn(Paragraph{
        .lines = &.{.{ .spans = &.{.{ .content = "longword longword" }} }},
        .alignment = .justify,
    },
        \\longword.
        \\longword.
        \\.........
    );
}

test "paragraph: rows" {
    try expectDrawn(Paragraph{ .lines = story },
        \\the.....
        \\quick...
        \\brown...
        \\fox.....
    );
    try expectDrawn(Paragraph{ .lines = story, .wrap = .char },
        \\the quic
        \\k brown 
        \\fox.....
        \\........
    );
    try expectDrawn(Paragraph{ .lines = story, .wrap = .none },
        \\the quic
        \\........
        \\jumps ov
        \\........
    );
    try expectDrawn(Paragraph{ .lines = story, .block = .{ .title = "story" } },
        \\┌─story──┐
        \\│the.....│
        \\│quick...│
        \\└────────┘
    );
    try expectDrawn(Paragraph{ .lines = story, .scroll = 1 },
        \\brown fox...
        \\............
        \\jumps over..
    );
    try expectDrawn(Paragraph{ .lines = story, .scroll = 4 },
        \\it..........
        \\............
        \\............
    );
    try expectDrawn(Paragraph{ .lines = story, .scroll = std.math.maxInt(usize) },
        \\............
        \\............
        \\............
    );
    try expectDrawn(Paragraph{ .lines = story, .first_line_indent = 4 },
        \\....the.....
        \\quick brown.
        \\fox.........
        \\............
        \\jumps over..
        \\it..........
    );
    try expectDrawn(Paragraph{ .lines = story, .first_line_indent = 4, .alignment = .center },
        \\......the...
        \\quick brown.
        \\....fox.....
        \\............
        \\.jumps over.
        \\.....it.....
    );
    // One cell stays for the text.
    try expectDrawn(Paragraph{ .lines = story, .first_line_indent = 9, .wrap = .char },
        \\...t
        \\he q
        \\uick
    );
    try expectDrawn(Paragraph{ .lines = &.{.{ .spans = &.{.{ .content = "한글은 두 칸" }} }} },
        \\한글은..
        \\두 칸...
        \\........
    );
    try expectDrawn(Paragraph{ .lines = &.{} },
        \\...
    );
}

test "paragraph: characters of several bytes" {
    try expectDrawn(Paragraph{ .lines = &.{
        .{ .spans = &.{ .{ .content = "한글은 두 " }, .{ .content = "칸이다" } } },
        .{ .spans = &.{.{ .content = "é" }} },
    } },
        \\한글은 두
        \\칸이다...
        \\é........
    );
    // Letters with their marks, as macOS writes the names of files, stay together.
    try expectDrawn(Paragraph{ .lines = &.{
        .{ .spans = &.{.{ .content = "\u{1112}\u{1161}\u{11ab}\u{1100}\u{1173}\u{11af}.txt" }} },
    } },
        \\한글
        \\.txt
    );
    // A tab is a space, and a line can end in the text.
    try expectDrawn(Paragraph{ .lines = &.{.{ .spans = &.{.{ .content = "ab\tcd\r\ne\tf" }} }} },
        \\ab cd.
        \\e f...
        \\......
    );
    try expectDrawn(Paragraph{ .lines = &.{.{ .spans = &.{.{ .content = "ab\tcd\r\ne\tf" }} }} },
        \\ab..
        \\cd..
        \\e f.
    );
}

test "paragraph: styles" {
    try expectStyles(Paragraph{ .lines = story }, &.{.{ 'r', red }},
        \\............
        \\............
        \\............
        \\......rrrr..
        \\rr..........
        \\............
    );
    // A wider space has the style of its space.
    try expectStyles(Paragraph{
        .lines = &.{.{ .spans = &.{.{ .content = "a b cccc", .style = on_blue }} }},
        .alignment = .justify,
        .first_line_indent = 1,
    }, &.{.{ 'b', on_blue }},
        \\.bbbbbbb
        \\bbbb....
    );
}

test "paragraph: the number of its rows" {
    const text: Paragraph = .{ .lines = story, .block = .{} };
    try std.testing.expectEqual(5, text.rowCount(14));
    try std.testing.expectEqual(3, text.rowCount(30));
    try std.testing.expectEqual(0, text.rowCount(2));
}

test "text area" {
    try expectDrawn(TextArea{ .lines = code },
        \\one........
        \\two words..
        \\...........
        \\한글 four..
        \\five.......
        \\...........
    );
    try expectDrawn(TextArea{ .lines = code, .scroll_y = 1 },
        \\two words..
        \\...........
        \\한글 four..
    );
    try expectDrawn(TextArea{ .lines = code, .scroll_y = 4 },
        \\five.......
        \\...........
        \\...........
    );
    try expectDrawn(TextArea{ .lines = code, .scroll_y = std.math.maxInt(usize) },
        \\...........
        \\...........
        \\...........
    );
    try expectDrawn(TextArea{ .lines = code, .block = .{ .title = "notes" } },
        \\┌─notes───┐
        \\│one......│
        \\│two words│
        \\└─────────┘
    );
    try expectDrawn(TextArea{ .lines = code, .show_line_numbers = true },
        \\1.one......
        \\2.two words
        \\3..........
        \\4.한글 four
        \\5.five.....
        \\...........
    );
    try expectDrawn(TextArea{
        .lines = &@as([10][]const u8, @splat("abcdefgh")),
        .show_line_numbers = true,
        .scroll_y = 8,
    },
        \\.9.abcd
        \\10.abcd
        \\.......
    );
    try expectDrawn(TextArea{ .lines = &.{"\tx\ty"} },
        \\ x y.
    );
    // No cell would be left for the text.
    try expectDrawn(TextArea{ .lines = code, .show_line_numbers = true },
        \\..
        \\..
    );
    try expectDrawn(TextArea{ .lines = &.{}, .show_line_numbers = true },
        \\1.....
        \\......
    );
}

test "text area: the first cell of all lines" {
    try expectDrawn(TextArea{ .lines = code, .scroll_x = 1 },
        \\ne....
        \\wo wor
        \\......
        \\ 글 fo
    );
    // The second half of a character.
    try expectDrawn(TextArea{ .lines = code, .scroll_x = 3 },
        \\......
        \\ words
        \\......
        \\  four
    );
    try expectDrawn(TextArea{ .lines = code, .scroll_x = std.math.maxInt(usize) },
        \\......
        \\......
        \\......
        \\......
    );
}

test "text area: cursor" {
    try expectStyles(TextArea{ .lines = code, .cursor = .{} }, &.{.{ 'c', reverse }},
        \\c..........
        \\...........
        \\...........
        \\...........
        \\...........
    );
    try expectStyles(TextArea{
        .lines = code,
        .cursor = .{ .line = 1, .byte = 9 },
    }, &.{.{ 'c', reverse }},
        \\...........
        \\.........c.
        \\...........
        \\...........
        \\...........
    );
    try expectStyles(TextArea{
        .lines = code,
        .cursor = .{ .line = 2 },
    }, &.{.{ 'c', reverse }},
        \\...........
        \\...........
        \\c..........
        \\...........
        \\...........
    );
    // In the middle of a character, it is on that character.
    try expectStyles(TextArea{
        .lines = code,
        .cursor = .{ .line = 3, .byte = 4 },
    }, &.{.{ 'c', reverse }},
        \\...........
        \\...........
        \\...........
        \\..cc.......
        \\...........
    );
    // A mark over a character is a part of it.
    try expectStyles(TextArea{
        .lines = &.{"ax\u{301}b"},
        .cursor = .{ .byte = 2 },
    }, &.{.{ 'c', reverse }},
        \\.c...
    );
    try expectStyles(TextArea{
        .lines = &.{"ax\u{301}b"},
        .cursor = .{ .byte = 4 },
    }, &.{.{ 'c', reverse }},
        \\..c..
    );
    // Behind the end, it is at the end.
    try expectStyles(TextArea{
        .lines = code,
        .cursor = .{ .line = 3, .byte = 99 },
    }, &.{.{ 'c', reverse }},
        \\...........
        \\...........
        \\...........
        \\.........c.
        \\...........
    );
    try expectStyles(TextArea{
        .lines = code,
        .cursor = .{ .line = 99, .byte = 2 },
    }, &.{.{ 'c', reverse }},
        \\...........
        \\...........
        \\...........
        \\...........
        \\..c........
    );
    try expectStyles(TextArea{
        .lines = &.{},
        .cursor = .{ .line = 2, .byte = 2 },
    }, &.{.{ 'c', reverse }},
        \\c..
    );
}

test "text area: the cursor is always shown" {
    try expectDrawn(TextArea{ .lines = code, .cursor = .{ .line = 3 } },
        \\...........
        \\한글 four..
    );
    try expectDrawn(TextArea{ .lines = code, .scroll_y = 3, .cursor = .{ .line = 1 } },
        \\two words..
        \\...........
    );
    try expectDrawn(TextArea{ .lines = code, .scroll_y = 1, .cursor = .{ .line = 1 } },
        \\two words..
        \\...........
    );
    try expectDrawn(TextArea{ .lines = code, .cursor = .{ .line = 1, .byte = 5 } },
        \\ne...
        \\wo wo
    );
    try expectDrawn(TextArea{ .lines = code, .cursor = .{ .line = 1, .byte = 9 } },
        \\.....
        \\ords 
    );
    try expectDrawn(TextArea{ .lines = code, .scroll_x = 4, .cursor = .{ .line = 1, .byte = 2 } },
        \\e....
        \\o wor
    );
    try expectDrawn(TextArea{ .lines = code, .scroll_x = 1, .cursor = .{ .line = 1, .byte = 2 } },
        \\ne...
        \\wo wo
    );
    try expectDrawn(TextArea{ .lines = &.{"가나다"}, .cursor = .{ .byte = 3 } },
        \\ 나
    );
    try expectDrawn(TextArea{ .lines = &.{"가나다"}, .cursor = .{ .byte = 3 } },
        \\.
    );
}

test "text area: wrapped lines" {
    try expectDrawn(TextArea{ .lines = code[0..2], .wrap = .word },
        \\one...
        \\two ..
        \\words.
        \\......
        \\......
        \\......
    );
    try expectDrawn(TextArea{ .lines = &.{ "a longword of it", "b" }, .wrap = .word },
        \\a ......
        \\longwor.
        \\d of it.
        \\b.......
        \\........
        \\........
    );
    try expectDrawn(TextArea{ .lines = &.{ "a longword of it", "b" }, .wrap = .char },
        \\a longw.
        \\ord of .
        \\it......
        \\b.......
        \\........
        \\........
    );
    try expectDrawn(TextArea{ .lines = &.{ "a longword of it", "b" }, .wrap = .none },
        \\a longwo
        \\b.......
        \\........
        \\........
        \\........
        \\........
    );
    try expectDrawn(TextArea{ .lines = &.{"abcde f"}, .wrap = .word },
        \\abcde 
        \\f.....
        \\......
    );
    // The spaces at the start of a line are no word.
    try expectDrawn(TextArea{ .lines = &.{"  abcdef"}, .wrap = .word },
        \\  abc.
        \\def...
        \\......
    );
    try expectDrawn(TextArea{ .lines = &.{"한글은 두 칸"}, .wrap = .char },
        \\한글..
        \\은 두.
        \\ 칸...
    );
    try expectDrawn(TextArea{ .lines = &.{"ab"}, .wrap = .char },
        \\a
        \\b
        \\.
    );
    try expectDrawn(TextArea{ .lines = code[0..2], .wrap = .word, .show_line_numbers = true },
        \\1.one....
        \\2.two ...
        \\..words..
        \\.........
        \\.........
    );
    try expectDrawn(TextArea{ .lines = code[0..2], .wrap = .word, .scroll_x = 2 },
        \\one...
        \\two ..
        \\words.
        \\......
        \\......
        \\......
    );
}

test "text area: the cursor in wrapped lines" {
    // The space behind a word, and the end of a full row, stand in the last cell.
    try expectStyles(TextArea{
        .lines = &.{"abcde fgh"},
        .wrap = .word,
        .cursor = .{ .byte = 5 },
    }, &.{.{ 'c', reverse }},
        \\.....c
        \\......
        \\......
    );
    try expectStyles(TextArea{
        .lines = &.{"abcde fgh"},
        .wrap = .word,
        .cursor = .{ .byte = 6 },
    }, &.{.{ 'c', reverse }},
        \\......
        \\c.....
        \\......
    );
    try expectStyles(TextArea{
        .lines = &.{"abcdefghij"},
        .wrap = .char,
        .cursor = .{ .byte = 10 },
    }, &.{.{ 'c', reverse }},
        \\......
        \\.....c
        \\......
    );
    try expectStyles(TextArea{
        .lines = &.{"abcde "},
        .wrap = .word,
        .cursor = .{ .byte = 6 },
    }, &.{.{ 'c', reverse }},
        \\......
        \\.c....
        \\......
    );
    try expectDrawn(TextArea{
        .lines = &.{ "a", "abcdefghijklmnopq" },
        .wrap = .char,
        .cursor = .{ .line = 1 },
    },
        \\a.....
        \\abcde.
    );
    try expectDrawn(TextArea{
        .lines = &.{ "a", "abcdefghijklmnopq" },
        .wrap = .char,
        .cursor = .{ .line = 1, .byte = 9 },
    },
        \\abcde.
        \\fghij.
    );
    try expectDrawn(TextArea{
        .lines = &.{ "a", "abcdefghijklmnopq" },
        .wrap = .char,
        .cursor = .{ .line = 1, .byte = 10 },
    },
        \\fghij.
        \\klmno.
    );
    try expectDrawn(TextArea{
        .lines = &.{ "a", "abcdefghijklmnopq", "b" },
        .wrap = .char,
        .cursor = .{ .line = 1, .byte = 17 },
    },
        \\klmno.
        \\pq ...
    );
    try expectDrawn(TextArea{
        .lines = &.{ "a", "abcdefghijklmnopq", "b" },
        .wrap = .char,
        .scroll_y = 1,
        .cursor = .{ .line = 2 },
    },
        \\pq....
        \\b.....
    );
    // A number stands before the first row of its line.
    try expectDrawn(TextArea{
        .lines = &.{ "a", "abcdefghijklmnopq", "b" },
        .wrap = .char,
        .show_line_numbers = true,
        .cursor = .{ .line = 2 },
    },
        \\..pq....
        \\3.b.....
    );
}

test "text area: selection" {
    try expectStyles(TextArea{
        .lines = code,
        .selection = .{ .{ .byte = 1 }, .{ .line = 1, .byte = 3 } },
    }, &.{.{ 's', reverse }},
        \\.ss........
        \\sss........
        \\...........
        \\...........
    );
    try expectStyles(TextArea{
        .lines = code,
        .selection = .{ .{ .line = 1, .byte = 3 }, .{ .byte = 1 } },
    }, &.{.{ 's', reverse }},
        \\.ss........
        \\sss........
        \\...........
        \\...........
    );
    try expectStyles(TextArea{
        .lines = code,
        .selection = .{ .{ .line = 1, .byte = 5 }, .{ .line = 1, .byte = 2 } },
    }, &.{.{ 's', reverse }},
        \\...........
        \\..sss......
        \\...........
        \\...........
    );
    try expectStyles(TextArea{
        .lines = code,
        .selection = .{ .{ .line = 1, .byte = 2 }, .{ .line = 1, .byte = 2 } },
    }, &.{.{ 's', reverse }},
        \\...........
        \\...........
        \\...........
        \\...........
    );
    try expectStyles(TextArea{
        .lines = code,
        .selection = .{ .{ .line = 1, .byte = 7 }, .{ .line = 3, .byte = 3 } },
    }, &.{.{ 's', reverse }},
        \\...........
        \\.......ss..
        \\...........
        \\ss.........
    );
}

test "text area: styles" {
    try expectStyles(TextArea{
        .lines = &.{ "a1 22 b", "3" },
        .highlighter = digits,
        .text_style = green,
        .show_line_numbers = true,
        .cursor = .{ .byte = 7 },
        .cursor_style = .{ .bold = true },
    }, &.{
        .{ 't', green },
        .{ 'r', red },
        .{ 'n', dim },
        .{ 'c', .{ .fg = .green, .bold = true } },
    },
        \\n.rtrrttc
        \\n........
    );
    // Each style adds to the ones before it.
    try expectStyles(TextArea{
        .lines = &.{"12345"},
        .highlighter = digits,
        .selection = .{ .{ .byte = 1 }, .{ .byte = 4 } },
        .selection_style = on_blue,
        .cursor = .{ .byte = 2 },
        .cursor_style = .{ .bold = true },
    }, &.{
        .{ 'a', red },
        .{ 'b', .{ .fg = .red, .bg = .blue } },
        .{ 'c', .{ .fg = .red, .bg = .blue, .bold = true } },
    },
        \\abcba
    );
}

test "input" {
    try expectDrawn(Input{ .value = "hello" },
        \\hello   
    );
    try expectDrawn(Input{ .value = "hello" },
        \\hello   
        \\........
        \\........
    );
    try expectDrawn(Input{ .value = "hello", .block = .{ .title = "name" } },
        \\┌─name─┐
        \\│hello │
        \\└──────┘
    );
    try expectDrawn(Input{ .value = "", .placeholder = "name" },
        \\name    
    );
    try expectDrawn(Input{ .value = "hi", .placeholder = "name" },
        \\hi      
    );
    try expectDrawn(Input{ .value = "hello world", .cursor = 5 },
        \\ello 
    );
    try expectDrawn(Input{ .value = "hello world", .cursor = 11 },
        \\orld 
    );
    try expectDrawn(Input{ .value = "hello world", .cursor = 2 },
        \\hello
    );
    try expectDrawn(Input{ .value = "가나다", .cursor = 9 },
        \\나다 
    );
}

test "input: styles" {
    try expectStyles(Input{
        .value = "hello",
        .cursor = 1,
        .style = on_blue,
    }, &.{
        .{ 'i', on_blue },
        .{ 'c', .{ .bg = .blue, .reverse = true } },
    },
        \\iciiiiii
    );
    try expectStyles(Input{
        .value = "hello",
        .cursor = 5,
        .style = on_blue,
    }, &.{
        .{ 'i', on_blue },
        .{ 'c', .{ .bg = .blue, .reverse = true } },
    },
        \\iiiiicii
    );
    try expectStyles(Input{
        .value = "",
        .placeholder = "name",
        .style = on_blue,
    }, &.{
        .{ 'i', on_blue },
        .{ 'p', .{ .fg = .bright_black, .bg = .blue } },
    },
        \\ppppiiii
    );
    // The cursor stands at the start of the placeholder.
    try expectStyles(Input{
        .value = "",
        .placeholder = "name",
        .cursor = 3,
        .cursor_style = .{ .bold = true },
    }, &.{
        .{ 'c', .{ .fg = .bright_black, .bold = true } },
        .{ 'p', .{ .fg = .bright_black } },
    },
        \\cppp....
    );
    try expectStyles(Input{ .value = "", .cursor = 0 }, &.{.{ 'c', reverse }},
        \\c.......
    );
}

test "log viewer" {
    const entries: []const widgets.LogViewer.Entry = &.{
        .{ .level = .trace, .message = "enter" },
        .{ .level = .debug, .message = "a = 1" },
        .{ .level = .info, .message = "started" },
        .{ .level = .warn, .message = "slow disk, a very slow one" },
        .{ .level = .err, .message = "no Disk" },
        .{ .level = .fatal, .message = "디스크 disk" },
    };
    try expectDrawn(LogViewer{ .entries = entries },
        \\[TRACE] enter.......
        \\[DEBUG] a = 1.......
        \\[INFO]  started.....
        \\[WARN]  slow disk, a
        \\[ERR]   no Disk.....
        \\[FATAL] 디스크 disk.
        \\....................
    );
    try expectDrawn(LogViewer{ .entries = entries, .offset = 2, .show_level_tags = false },
        \\started.............
        \\slow disk, a very sl
        \\no Disk.............
    );
    try expectDrawn(LogViewer{ .entries = entries, .offset = 9 },
        \\[WARN]  slow disk, a
        \\[ERR]   no Disk.....
        \\[FATAL] 디스크 disk.
    );
    try expectDrawn(LogViewer{ .entries = entries, .offset = 1, .tail_mode = true },
        \\[WARN]  slow disk, a
        \\[ERR]   no Disk.....
        \\[FATAL] 디스크 disk.
    );
    try expectDrawn(LogViewer{ .entries = entries, .block = .{ .title = "log" } },
        \\┌─log──────────────┐
        \\│[TRACE] enter.....│
        \\│[DEBUG] a = 1.....│
        \\└──────────────────┘
    );
    try expectDrawn(LogViewer{ .entries = &.{} },
        \\....................
        \\....................
    );
    try expectStyles(LogViewer{
        .entries = entries,
        .search_query = "disk",
        .search_style = reverse,
        .default_style = on_blue,
    }, &.{
        .{ 't', .{ .fg = .bright_black } },
        .{ 'd', .{ .fg = .cyan } },
        .{ 'i', .{ .fg = .green } },
        .{ 'w', .{ .fg = .yellow } },
        .{ 'e', .{ .fg = .red } },
        .{ 'f', .{ .fg = .magenta } },
        .{ 'm', on_blue },
        .{ 's', reverse },
    },
        \\ttttttttmmmmm.......
        \\ddddddddmmmmm.......
        \\iiiiiiiimmmmmmm.....
        \\wwwwwwwwmmmmmssssmmm
        \\eeeeeeeemmmssss.....
        \\ffffffffmmmmmmmssss.
    );
    try expectStyles(LogViewer{
        .entries = entries,
        .level_style = .{ .fg = .blue, .bold = true },
    }, &.{.{ 'l', .{ .fg = .blue, .bold = true } }},
        \\llllllll............
        \\llllllll............
    );
    try expectStyles(LogViewer{
        .entries = entries,
        .level_style = .{ .bold = true },
    }, &.{.{ 'l', .{ .fg = .bright_black, .bold = true } }},
        \\llllllll............
    );
    try expectDrawn(LogViewer{
        .entries = &.{
            .{ .level = .info, .message = "연결 é 됨" },
            .{ .level = .info, .message = "길이 아홉칸" },
        },
        .show_level_tags = false,
        .search_query = "결",
    },
        \\연결 é 됨
        \\길이 아홉
    );
    // A match at the end, and two beside each other.
    try expectStyles(LogViewer{
        .entries = &.{.{ .level = .info, .message = "abcabcxab" }},
        .search_query = "ab",
        .show_level_tags = false,
        .search_style = reverse,
        .default_style = dim,
    }, &.{ .{ 's', reverse }, .{ 'm', dim } },
        \\ssmssmmss
    );
}

test "status bar" {
    try expectDrawn(StatusBar{
        .left = &.{ .{ .content = "NORMAL" }, .{ .content = " x" } },
        .center = &.{.{ .content = "mid" }},
        .right = &.{.{ .content = "1:5" }},
    },
        \\NORMAL x   mid   1:5
        \\....................
    );
    // Without room for it, the middle is left out. The right one stands over the left one.
    try expectDrawn(StatusBar{
        .left = &.{.{ .content = "NORMAL" }},
        .center = &.{.{ .content = "mid" }},
        .right = &.{.{ .content = "1:5" }},
    },
        \\NORMAL  1:5
    );
    try expectDrawn(StatusBar{
        .left = &.{.{ .content = "NORMAL" }},
        .center = &.{.{ .content = "mid" }},
        .right = &.{.{ .content = "1:5" }},
    },
        \\NORMALmid1:5
    );
    try expectDrawn(StatusBar{
        .left = &.{.{ .content = "NORMAL" }},
        .right = &.{.{ .content = "1:5" }},
    },
        \\NORMA1:5
    );
    try expectDrawn(StatusBar{
        .left = &.{.{ .content = "NORMAL" }},
        .right = &.{.{ .content = "1:5" }},
    },
        \\NOR
    );
    try expectDrawn(StatusBar{
        .left = &.{ .{ .content = "저장" }, .{ .content = "됨" } },
        .center = &.{.{ .content = "é" }},
        .right = &.{.{ .content = "한글" }},
    },
        \\저장됨  é  한글
    );
    try expectDrawn(StatusBar{
        .left = &.{.{ .content = "편집" }},
        .right = &.{.{ .content = "한글" }},
    },
        \\편집      한글
    );
    try expectStyles(StatusBar{
        .left = &.{ .{ .content = "ab" }, .{ .content = "cd", .style = red } },
        .right = &.{.{ .content = "e", .style = .{ .bg = .green } }},
        .style = on_blue,
    }, &.{
        .{ 'b', on_blue },
        .{ 'r', .{ .fg = .red, .bg = .blue } },
        .{ 'g', .{ .bg = .green } },
    },
        \\bbrrbbbbg
    );
}

test "spinner" {
    try expectDrawn(Spinner{},
        \\⣾........
        \\.........
    );
    try expectDrawn(Spinner{ .frames = &.{ "|", "/", "-" }, .frame = 1, .label = "wait" },
        \\/ wait...
    );
    try expectDrawn(Spinner{ .frames = &.{ "|", "/", "-" }, .frame = 5, .label = "wait a bit" },
        \\- wait a 
    );
    try expectDrawn(Spinner{ .frames = &.{}, .label = "wait" },
        \\ wait....
    );
    try expectDrawn(Spinner{ .frames = &.{"|"}, .label = "go", .block = .{} },
        \\┌───────┐
        \\│| go...│
        \\└───────┘
    );
    try expectStyles(Spinner{
        .label = "wait",
        .style = red,
        .label_style = dim,
    }, &.{ .{ 's', red }, .{ 'l', dim } },
        \\ssllll...
    );
}

test "scroll view" {
    var content: Buffer = try .init(std.testing.allocator, 9, 6);
    defer content.deinit();
    for (0..6) |y| {
        var text = "a0 가b0 cd".*;
        text[1] += @intCast(y);
        _ = content.drawText(0, @intCast(y), &text, .{}, 9);
    }
    try expectDrawn(ScrollView{ .content = &content },
        \\a0 가b0 c█
        \\a1 가b0 c█
        \\a2 가b0 c│
        \\a3 가b0 c│
    );
    try expectDrawn(ScrollView{ .content = &content, .scroll_y = 2 },
        \\a2 가b0 c│
        \\a3 가b0 c│
        \\a4 가b0 c█
        \\a5 가b0 c█
    );
    try expectDrawn(ScrollView{ .content = &content, .scroll_y = 9 },
        \\a2 가b0 c│
        \\a3 가b0 c│
        \\a4 가b0 c█
        \\a5 가b0 c█
    );
    try expectDrawn(ScrollView{ .content = &content, .scroll_x = 1 },
        \\0 가b█
        \\1 가b█
        \\2 가b│
        \\3 가b│
    );
    // No half of a character, at the left and at the right.
    try expectDrawn(ScrollView{ .content = &content, .scroll_x = 4, .show_scrollbar = false },
        \\ b0 c
        \\ b0 c
    );
    try expectDrawn(ScrollView{ .content = &content, .show_scrollbar = false },
        \\a0  
        \\a1  
    );
    try expectDrawn(ScrollView{ .content = &content, .scroll_x = 9, .show_scrollbar = false },
        \\가b0 c
        \\가b0 c
    );
    try expectDrawn(ScrollView{ .content = &content, .show_scrollbar = false },
        \\a0 가b0 c..
        \\a1 가b0 c..
        \\a2 가b0 c..
        \\a3 가b0 c..
        \\a4 가b0 c..
        \\a5 가b0 c..
        \\...........
    );
    try expectDrawn(ScrollView{ .content = &content },
        \\a0 가b0 c.█
        \\a1 가b0 c.█
        \\a2 가b0 c.█
        \\a3 가b0 c.█
        \\a4 가b0 c.█
        \\a5 가b0 c.█
        \\..........█
    );
    try expectDrawn(ScrollView{ .content = &content, .block = .{ .title = "all" } },
        \\┌─all────┐
        \\│a0 가b0█│
        \\│a1 가b0││
        \\│a2 가b0││
        \\└────────┘
    );
    try expectDrawn(ScrollView{ .content = &content },
        \\a█
        \\a│
    );
    // One column is for the text.
    try expectDrawn(ScrollView{ .content = &content },
        \\a
        \\a
    );
    try expectStyles(ScrollView{
        .content = &content,
        .thumb_style = red,
        .track_style = dim,
        .scroll_y = 2,
    }, &.{ .{ 't', dim }, .{ 'b', red } },
        \\.....t
        \\.....t
        \\.....b
        \\.....b
    );
}

test "scrollbar" {
    try expectDrawn(Scrollbar{ .total = 20, .viewport = 5 },
        \\█.
        \\│.
        \\│.
        \\│.
        \\│.
    );
    try expectDrawn(Scrollbar{ .total = 20, .viewport = 5, .position = 5 },
        \\│.
        \\█.
        \\│.
        \\│.
        \\│.
    );
    try expectDrawn(Scrollbar{ .total = 20, .viewport = 5, .position = 15 },
        \\│.
        \\│.
        \\│.
        \\│.
        \\█.
    );
    try expectDrawn(Scrollbar{ .total = 20, .viewport = 5, .position = 99 },
        \\│.
        \\│.
        \\│.
        \\│.
        \\█.
    );
    try expectDrawn(Scrollbar{ .total = 20, .viewport = 10, .position = 10 },
        \\│.
        \\│.
        \\│.
        \\█.
        \\█.
    );
    try expectDrawn(Scrollbar{ .total = 5, .viewport = 5, .position = 1 },
        \\█.
        \\█.
        \\█.
        \\█.
        \\█.
    );
    try expectDrawn(Scrollbar{ .total = 0, .viewport = 5 },
        \\│.
        \\│.
        \\│.
        \\│.
        \\│.
    );
    try expectDrawn(Scrollbar{
        .total = std.math.maxInt(usize),
        .viewport = 9,
        .position = 1 << 63,
    },
        \\│.
        \\│.
        \\█.
        \\│.
        \\│.
    );
    try expectDrawn(Scrollbar{
        .total = 20,
        .viewport = 5,
        .position = 7,
        .orientation = .horizontal,
    },
        \\──██────
        \\........
    );
    try expectStyles(Scrollbar{
        .total = 20,
        .viewport = 5,
        .position = 7,
        .orientation = .horizontal,
        .track_style = red,
        .thumb_style = reverse,
    }, &.{ .{ 't', red }, .{ 'b', reverse } },
        \\ttbbtttt
    );
}

test "mini map" {
    const lines: []const []const u8 = &.{ "a", "", "b", "", "", "", "c" };
    try expectDrawn(MiniMap{ .lines = lines, .empty_char = '-' },
        \\▌▌▌
        \\---
        \\▌▌▌
        \\---
        \\---
        \\---
        \\▌▌▌
        \\---
    );
    // A row stands for two lines.
    try expectDrawn(MiniMap{ .lines = lines, .empty_char = '-', .highlight_char = '#' },
        \\###
        \\###
        \\---
        \\###
    );
    try expectDrawn(MiniMap{ .lines = &.{}, .empty_char = '-' },
        \\---
        \\---
    );
    try expectDrawn(MiniMap{ .lines = lines, .empty_char = '-', .block = .{} },
        \\┌───┐
        \\│▌▌▌│
        \\│▌▌▌│
        \\└───┘
    );
    try expectStyles(MiniMap{
        .lines = lines,
        .viewport_top = 2,
        .viewport_height = 3,
        .style = dim,
        .viewport_style = reverse,
    }, &.{ .{ 's', dim }, .{ 'v', reverse } },
        \\ss
        \\ss
        \\vv
        \\vv
        \\vv
        \\ss
        \\ss
        \\ss
    );
    try expectStyles(MiniMap{
        .lines = lines,
        .viewport_top = 3,
        .viewport_height = 2,
        .style = dim,
        .viewport_style = reverse,
    }, &.{ .{ 's', dim }, .{ 'v', reverse } },
        \\ss
        \\vv
        \\vv
        \\ss
    );
    // A viewport that is longer than the text goes on behind it.
    try expectStyles(MiniMap{
        .lines = lines[0..2],
        .viewport_top = 1,
        .viewport_height = std.math.maxInt(usize),
        .style = dim,
        .viewport_style = reverse,
    }, &.{ .{ 's', dim }, .{ 'v', reverse } },
        \\ss
        \\vv
        \\vv
        \\vv
    );
}

test "an area without cells" {
    var content: Buffer = try .init(std.testing.allocator, 2, 2);
    defer content.deinit();
    var buffer: Buffer = try .init(std.testing.allocator, 2, 2);
    defer buffer.deinit();
    buffer.fill(.fromSize(2, 2), '.', .{});
    inline for (.{
        Input{ .value = "a", .cursor = 1 },
        LogViewer{ .entries = &.{.{ .level = .info, .message = "a" }} },
        MiniMap{ .lines = code },
        Paragraph{ .lines = story },
        ScrollView{ .content = &content },
        Scrollbar{ .total = 9, .viewport = 1 },
        Scrollbar{ .total = 9, .viewport = 1, .orientation = .horizontal },
        Spinner{ .label = "a" },
        StatusBar{ .left = &.{.{ .content = "a" }} },
        TextArea{ .lines = code, .cursor = .{}, .show_line_numbers = true },
    }) |widget| {
        widget.render(&buffer, .{ .x = 1, .y = 1, .width = 0, .height = 1 });
        widget.render(&buffer, .{ .x = 1, .y = 1, .width = 1, .height = 0 });
    }
    for (buffer.cells) |cell| try std.testing.expectEqual('.', cell.char);
}
