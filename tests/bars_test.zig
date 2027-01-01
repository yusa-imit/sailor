//! Pictures of `Block` and of the widgets that draw bars.

const std = @import("std");
const sailor = @import("sailor");
const Block = sailor.tui.widgets.Block;
const Gauge = sailor.tui.widgets.Gauge;
const Sparkline = sailor.tui.widgets.Sparkline;
const BarChart = sailor.tui.widgets.BarChart;
const Histogram = sailor.tui.widgets.Histogram;
const pictures = @import("pictures.zig");
const expectDrawn = pictures.expectDrawn;
const expectStyles = pictures.expectStyles;

test "block: borders" {
    try expectDrawn(Block{},
        \\┌────┐
        \\│....│
        \\└────┘
    );
    try expectDrawn(Block{ .borders = .horizontal },
        \\──────
        \\......
        \\──────
    );
    try expectDrawn(Block{ .borders = .vertical },
        \\│....│
        \\│....│
        \\│....│
    );
    try expectDrawn(Block{ .borders = .{ .top = true, .left = true } },
        \\┌─────
        \\│.....
        \\│.....
    );
    try expectDrawn(Block{ .borders = .{ .bottom = true, .right = true } },
        \\.....│
        \\.....│
        \\─────┘
    );
    try expectDrawn(Block{ .borders = .none, .title = "no" },
        \\......
        \\......
    );
    try expectDrawn(Block{ .borders = .{ .bottom = true }, .title = "no" },
        \\......
        \\──────
    );
    try expectDrawn(Block{
        .borders = .{ .bottom = true },
        .title = "yes",
        .title_position = .bottom_left,
    },
        \\......
        \\─yes──
    );
    try expectDrawn(Block{ .border_set = .rounded },
        \\╭────╮
        \\│....│
        \\╰────╯
    );
    try expectDrawn(Block{ .border_set = .double },
        \\╔════╗
        \\║....║
        \\╚════╝
    );
    try expectDrawn(Block{},
        \\└────┘
    );
    try expectDrawn(Block{},
        \\┐
        \\│
        \\┘
    );
    const each = [_]Block{
        .{ .border_set = .thick },
        .{ .border_set = .dashed },
        .{ .border_set = .dotted },
        .{ .border_set = .ascii },
        .{ .border_set = .of("=:<>{}") },
    };
    try expectDrawn(each[0],
        \\┏━━┓
        \\┃..┃
        \\┗━━┛
    );
    try expectDrawn(each[1],
        \\┌╌╌┐
        \\╎..╎
        \\└╌╌┘
    );
    try expectDrawn(each[2],
        \\····
        \\·..·
        \\····
    );
    try expectDrawn(each[3],
        \\+--+
        \\|..|
        \\+--+
    );
    try expectDrawn(each[4],
        \\<==>
        \\:..:
        \\{==}
    );
}

test "block: the title" {
    try expectDrawn(Block{ .title = "title" },
        \\┌─title────┐
        \\└──────────┘
    );
    try expectDrawn(Block{ .title = "title", .title_position = .top_center },
        \\┌──title───┐
        \\└──────────┘
    );
    try expectDrawn(Block{ .title = "title", .title_position = .top_right },
        \\┌────title─┐
        \\└──────────┘
    );
    try expectDrawn(Block{ .title = "title", .title_position = .bottom_left },
        \\┌──────────┐
        \\└─title────┘
    );
    try expectDrawn(Block{ .title = "title", .title_position = .bottom_center },
        \\┌──────────┐
        \\└──title───┘
    );
    try expectDrawn(Block{ .title = "title", .title_position = .bottom_right },
        \\┌──────────┐
        \\└────title─┘
    );
    try expectDrawn(Block{ .title = "title", .borders = .horizontal },
        \\─title──────
        \\────────────
    );
    // It needs a border to stand in, and is cut so that a part of that stays on both sides.
    try expectDrawn(Block{ .title = "title", .borders = .vertical },
        \\│..........│
        \\│..........│
    );
    try expectDrawn(Block{ .title = "title" },
        \\┌─tit─┐
        \\└─────┘
    );
    try expectDrawn(Block{ .title = "title", .title_position = .top_right },
        \\┌─t─┐
        \\└───┘
    );
    try expectDrawn(Block{ .title = "title" },
        \\┌──┐
        \\└──┘
    );
    try expectDrawn(Block{ .title = "제목이 길다" },
        \\┌─제목──┐
        \\└───────┘
    );
    try expectDrawn(Block{ .title = "제목", .title_position = .top_right },
        \\┌─────제목─┐
        \\└──────────┘
    );
    try expectStyles(Block{
        .title = "title",
        .border_style = .{ .fg = .red },
        .title_style = .{ .bold = true },
    }, &.{ .{ 'b', .{ .fg = .red } }, .{ 't', .{ .bold = true } } },
        \\bbtttttbbbbb
        \\bbbbbbbbbbbb
    );
}

test "block: around another widget" {
    try expectDrawn(Gauge{ .ratio = 0.5, .block = .{} },
        \\┌───────┐
        \\│███    │
        \\└───────┘
    );
    try expectDrawn(Gauge{ .ratio = 0.5, .block = .{ .borders = .vertical } },
        \\│███    │
        \\│.......│
        \\│.......│
    );
    try expectDrawn(Gauge{
        .ratio = 1,
        .block = .{ .padding_top = 1, .padding_left = 2, .padding_right = 1 },
    },
        \\┌───────┐
        \\│.......│
        \\│..████.│
        \\└───────┘
    );
    try expectDrawn(Gauge{
        .ratio = 1,
        .block = .{ .borders = .none, .padding_top = 1, .padding_bottom = 3 },
    },
        \\.........
        \\█████████
        \\.........
        \\.........
        \\.........
    );
    // Without room for the widget, the block is there.
    try expectDrawn(Gauge{ .ratio = 1, .block = .{} },
        \\┌───────┐
        \\└───────┘
    );
    try expectDrawn(Gauge{ .ratio = 1, .block = .{} },
        \\┌┐
        \\││
        \\└┘
    );
    try expectDrawn(Gauge{
        .ratio = 1,
        .block = .{ .padding_left = 60000, .padding_right = 60000 },
    },
        \\┌───────┐
        \\│.......│
        \\└───────┘
    );
}

test "gauge" {
    try expectDrawn(Gauge{},
        \\          
        \\..........
    );
    try expectDrawn(Gauge{ .ratio = 0.5 },
        \\█████     
        \\..........
    );
    try expectDrawn(Gauge{ .ratio = 0.69 },
        \\██████    
    );
    try expectDrawn(Gauge{ .ratio = 7 },
        \\██████████
    );
    try expectDrawn(Gauge{ .ratio = -7 },
        \\          
    );
    const nan = std.math.nan(f64);
    try expectDrawn(Gauge{ .ratio = nan, .empty_char = '-' },
        \\----------
    );
    try expectDrawn(Gauge{ .ratio = 0.3, .filled_char = '#', .empty_char = '-', .label = "30%" },
        \\###30%----
    );
    try expectDrawn(Gauge{ .ratio = 0.3, .filled_char = '#', .empty_char = '-', .label = "반쯤" },
        \\###반쯤----
    );
    // One that is too long is left out.
    try expectDrawn(Gauge{ .empty_char = '-', .label = "100%" },
        \\---
    );
    // Characters that take two cells.
    try expectDrawn(Gauge{ .ratio = 0.5, .filled_char = '가', .empty_char = '나' },
        \\가가  나나 
    );
}

test "gauge: the label takes the background of the bar" {
    try expectStyles(Gauge{
        .ratio = 0.5,
        .label = "half",
        .filled_style = .{ .bg = .green },
        .empty_style = .{ .bg = .blue },
    }, &.{
        .{ 'd', .{ .bg = .green } },
        .{ 'e', .{ .bg = .blue } },
        .{ 'D', .{ .bold = true, .bg = .green } },
        .{ 'E', .{ .bold = true, .bg = .blue } },
    },
        \\dddDDEEeee
    );
    try expectStyles(Gauge{
        .ratio = 0.5,
        .label = "half",
        .label_style = .{ .bg = .red },
    }, &.{ .{ 'd', .{ .fg = .green } }, .{ 'L', .{ .bg = .red } } },
        \\dddLLLL...
    );
}

test "sparkline" {
    try expectDrawn(Sparkline{ .data = &.{ 0, 1, 2, 3, 4, 5, 6, 7 } },
        \\..........
        \\▁▂▃▄▅▆▇█..
    );
    try expectDrawn(Sparkline{ .data = &.{ 0, 1, 2, 3, 4, 5, 6, 7 } },
        \\▁▂▃▄
    );
    try expectDrawn(Sparkline{ .data = &.{ 5, 5, 5 } },
        \\███.......
    );
    try expectDrawn(Sparkline{ .data = &.{ 0, 0, 0 } },
        \\▁▁▁.......
    );
    try expectDrawn(Sparkline{ .data = &.{} },
        \\..........
    );
    try expectDrawn(Sparkline{ .data = &.{ 1, 5, 10, 99 }, .max_value = 10 },
        \\▁▄██......
    );
    try expectDrawn(Sparkline{ .data = &.{ 0, 5, 10 }, .bars = &.{ ' ', '.', ':', '#' } },
        \\ .#.......
    );
    try expectDrawn(Sparkline{ .data = &.{ 0, 5, 10 }, .bars = &.{} },
        \\   .......
    );
    const most = std.math.maxInt(u64);
    try expectDrawn(Sparkline{ .data = &.{ 0, most / 2, most } },
        \\▁▄█.......
    );
    try expectDrawn(Sparkline{ .data = &.{ 1, 2, 3 }, .block = .{} },
        \\┌─────┐
        \\│▃▅█..│
        \\└─────┘
    );
    try expectStyles(Sparkline{
        .data = &.{ 1, 2, 3 },
        .style = .{ .fg = .red },
    }, &.{.{ 'r', .{ .fg = .red } }},
        \\rrr..
    );
}

test "bar chart" {
    const bars: []const BarChart.Bar = &.{
        .{ .label = "one", .value = 10 },
        .{ .label = "two words", .value = 5 },
        .{ .label = "셋넷", .value = 1 },
    };
    try expectDrawn(BarChart{ .bars = bars },
        \\...10..5...1....
        \\..███...........
        \\..███...........
        \\..███.███.......
        \\..███.███.......
        \\..one.two.셋....
    );
    try expectDrawn(BarChart{ .bars = bars, .max_value = 20 },
        \\...10..5...1....
        \\................
        \\..███...........
        \\..one.two.셋....
    );
    try expectDrawn(BarChart{ .bars = bars, .max_value = 5 },
        \\...10..5...1....
        \\..███.███.......
        \\..███.███.......
        \\..one.two.셋....
    );
    try expectDrawn(BarChart{ .bars = bars, .bar_width = 1 },
        \\.....105.1......
        \\.....█..........
        \\.....█..........
        \\.....█.█........
        \\.....o.t........
    );
    try expectDrawn(BarChart{ .bars = bars, .bar_width = 5, .bar_gap = 3 },
        \\..10......5.......1.....
        \\█████...................
        \\█████...................
        \\█████...█████...........
        \\one.....two w...셋넷....
    );
    try expectDrawn(BarChart{ .bars = bars, .bar_width = 0 },
        \\......151.......
        \\................
        \\................
        \\................
        \\................
    );
    try expectDrawn(BarChart{ .bars = bars, .block = .{} },
        \\┌──────────────┐
        \\│..10..5...1...│
        \\│.███..........│
        \\│.one.two.셋...│
        \\└──────────────┘
    );
    // What does not fit is cut off or left out.
    try expectDrawn(BarChart{ .bars = bars },
        \\.10..5...1
        \\███.......
        \\███.......
        \\███.███...
        \\one.two.셋
    );
    try expectDrawn(BarChart{ .bars = bars, .bar_width = 70000, .bar_gap = 0 },
        \\......
        \\██████
        \\██████
        \\██████
        \\one...
    );
    try expectDrawn(BarChart{ .bars = bars },
        \\................
        \\................
    );
    try expectDrawn(BarChart{ .bars = &.{.{ .label = "none", .value = 0 }} },
        \\......
        \\......
        \\......
    );
    try expectDrawn(BarChart{ .bars = &.{} },
        \\......
        \\......
        \\......
    );
    const most = std.math.maxInt(u64);
    try expectDrawn(BarChart{ .bars = &.{
        .{ .label = "a", .value = most },
        .{ .label = "b", .value = most / 2 },
    } },
        \\........................
        \\........███.............
        \\........███.............
        \\........a...b...........
    );
    try expectStyles(BarChart{
        .bars = &.{
            .{ .label = "one", .value = 10 },
            .{ .label = "two", .value = 10, .style = .{ .bg = .blue } },
        },
        .bar_style = .{ .fg = .red },
        .value_style = .{ .bold = true },
        .label_style = .{ .dim = true },
    }, &.{
        .{ 'b', .{ .fg = .red } },
        .{ 'o', .{ .bg = .blue } },
        .{ 'v', .{ .bold = true } },
        .{ 'l', .{ .dim = true } },
    },
        \\.vv..vv..
        \\bbb.ooo..
        \\bbb.ooo..
        \\lll.lll..
    );
}

test "histogram: standing" {
    const bins: []const Histogram.Bin = &.{
        .{ .label = "0-9", .count = 12 },
        .{ .label = "10-19", .count = 6 },
        .{ .label = "스물", .count = 0 },
        .{ .label = "30-39", .count = 3 },
    };
    try expectDrawn(Histogram{ .bins = bins },
        \\.12.................
        \\█████...............
        \\█████..6............
        \\██████████.......3..
        \\██████████.....█████
        \\.0-9.10-19스물.30-39
    );
    try expectDrawn(Histogram{ .bins = bins, .show_values = false, .bar_char = '#' },
        \\#####...............
        \\#####...............
        \\#####...............
        \\##########..........
        \\##########.....#####
        \\.0-9.10-19스물.30-39
    );
    try expectDrawn(Histogram{ .bins = bins, .max_bar_height = 2 },
        \\....................
        \\....................
        \\.12.................
        \\█████..6............
        \\██████████..........
        \\.0-9.10-19스물.30-39
    );
    try expectDrawn(Histogram{ .bins = bins, .max_bar_height = 200 },
        \\.12.................
        \\█████...............
        \\█████..6............
        \\██████████.......3..
        \\██████████.....█████
        \\.0-9.10-19스물.30-39
    );
    try expectDrawn(Histogram{ .bins = bins, .block = .{ .title = "count" } },
        \\┌─count──────────────┐
        \\│.12.................│
        \\│█████..6............│
        \\│██████████..........│
        \\│.0-9.10-19스물.30-39│
        \\└────────────────────┘
    );
    // Labels are cut, and a count that is wider than its bar is left out.
    try expectDrawn(Histogram{ .bins = bins },
        \\12........
        \\██........
        \\██.6......
        \\████...3..
        \\████..██..
        \\0-10스30..
    );
    try expectDrawn(Histogram{ .bins = bins },
        \\.......
        \\█......
        \\█6.....
        \\██.3...
        \\██.█...
        \\01.3...
    );
    try expectDrawn(Histogram{ .bins = bins },
        \\...
        \\█..
        \\█6.
        \\██.
        \\██.
        \\01.
    );
    try expectDrawn(Histogram{ .bins = bins },
        \\....................
        \\....................
    );
    try expectDrawn(Histogram{ .bins = &.{} },
        \\.........
        \\.........
        \\.........
        \\.........
    );
    try expectDrawn(Histogram{ .bins = &.{.{ .label = "none", .count = 0 }} },
        \\.........
        \\.........
        \\.........
        \\.........
    );
    try expectStyles(Histogram{
        .bins = &.{
            .{ .label = "ab", .count = 1 },
            .{ .label = "cd", .count = 1, .style = .{ .fg = .red } },
        },
        .label_style = .{ .bold = true },
    }, &.{
        .{ 'b', .{ .fg = .{ .indexed = 2 } } },
        .{ 'o', .{ .fg = .red } },
        .{ 'l', .{ .bold = true } },
    },
        \\..l...l.
        \\bbbboooo
        \\bbbboooo
        \\.ll..ll.
    );
}

test "histogram: lying" {
    const bins: []const Histogram.Bin = &.{
        .{ .label = "0-9", .count = 12 },
        .{ .label = "10-19", .count = 6 },
        .{ .label = "스물", .count = 0 },
        .{ .label = "30-39", .count = 3 },
    };
    try expectDrawn(Histogram{ .bins = bins, .orientation = .horizontal },
        \\0-9....██████████████.12
        \\10-19..███████.6........
        \\스물....................
        \\30-39..███.3............
        \\........................
    );
    try expectDrawn(Histogram{ .bins = bins, .orientation = .horizontal, .show_values = false },
        \\0-9....█████████████████
        \\10-19..████████.........
        \\스물....................
        \\30-39..████.............
        \\........................
    );
    try expectDrawn(Histogram{ .bins = bins, .orientation = .horizontal, .max_bar_width = 4 },
        \\0-9....████.12..........
        \\10-19..██.6.............
        \\스물....................
        \\30-39..█.3..............
        \\........................
    );
    try expectDrawn(Histogram{ .bins = bins, .orientation = .horizontal },
        \\0-9....██████████████.12
        \\10-19..███████.6........
        \\스물....................
    );
    try expectDrawn(Histogram{ .bins = bins, .orientation = .horizontal },
        \\..........
        \\..........
        \\..........
    );
    const most = std.math.maxInt(u64);
    try expectDrawn(Histogram{
        .orientation = .horizontal,
        .bins = &.{
            .{ .label = "longer than twenty characters", .count = most },
            .{ .label = "half", .count = most / 2 },
        },
    },
        \\longer than twenty c..███.18446744073709551615
        \\half..................█.9223372036854775807...
    );
}
