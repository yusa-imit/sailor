//! Pictures of the charts with two axes, and of `Canvas`.

const std = @import("std");
const sailor = @import("sailor");
const LineChart = sailor.tui.widgets.LineChart;
const TimeSeriesChart = sailor.tui.widgets.TimeSeriesChart;
const ScatterPlot = sailor.tui.widgets.ScatterPlot;
const Canvas = sailor.tui.widgets.Canvas;
const Sample = TimeSeriesChart.Sample;
const pictures = @import("pictures.zig");
const expectDrawn = pictures.expectDrawn;
const expectStyles = pictures.expectStyles;
const nan = std.math.nan(f64);
const infinite = std.math.inf(f64);

const load: []const LineChart.Series = &.{
    .{ .name = "CPU", .data = &.{ 10, 20, 15, 30, 25 } },
    .{ .name = "Memory", .data = &.{ 5, 15, 10, 25, 20, 0, 9 }, .marker = '*' },
};

fn lineOf(comptime data: []const f64) LineChart {
    return .{ .series = &.{.{ .name = "", .data = data }}, .show_legend = false };
}

fn pointsOf(comptime points: []const ScatterPlot.Point) ScatterPlot {
    return .{ .series = &.{.{ .name = "", .points = points }}, .show_legend = false };
}

test "line chart" {
    try expectDrawn(LineChart{
        .series = load,
        .x_labels = &.{ "0s", "10s", "20s", "30s", "40s", "50s", "60s" },
        .x_axis_label = "time",
        .y_axis_label = "load",
    },
        \\•.CPU..*.Memory.........................
        \\..30.0│........................•··......
        \\......│......................··...····..
        \\l.....│................*··.··.........·•
        \\o.....│.......·•····.··..···*...........
        \\a.15.0│...··*··....····•·....·..........
        \\d.....│•···....··*·...........··......·*
        \\......│*·.......................·..···..
        \\...0.0│..........................*·.....
        \\......└─────────────────────────────────
        \\.......0s...10s..20s...30s..40s..50s.60s
        \\.....................time...............
    );
    try expectDrawn(LineChart{ .series = load, .block = .{ .title = "load" } },
        \\┌─load─────────────────┐
        \\│•.CPU..*.Memory.......│
        \\│.............··•···...│
        \\│..·*······*···*·...··•│
        \\│*··...·*·.......·*···*│
        \\└──────────────────────┘
    );
    try expectDrawn(LineChart{ .series = load, .show_axes = false },
        \\•.CPU..*.Memory.........
        \\................·•···...
        \\...··•···.·*···*·....··•
        \\•··*···*···•·....··.....
        \\*·.................*···*
    );
    try expectDrawn(LineChart{ .series = load, .show_axes = false, .show_legend = false },
        \\................·•···...
        \\...··•···.·*···*·....··•
        \\•··*···*···•·....··.....
        \\*·.................*···*
    );
    try expectDrawn(LineChart{ .series = &.{} },
        \\............
        \\............
        \\............
    );
}

test "line chart: what has no place" {
    // A gap, and a dot for a number between two of them.
    try expectDrawn(lineOf(&.{ 1, 5, nan, 3, infinite, 2, 4 }),
        \\5.0│..•..............
        \\...│.·..............•
        \\3.0│.·......•.....··.
        \\1.0│•............•...
        \\...└─────────────────
    );
    try expectDrawn(lineOf(&.{ nan, nan }),
        \\...│.........
        \\0.0│.........
        \\...│.........
        \\...└─────────
    );
    try expectDrawn(lineOf(&.{}),
        \\...│.........
        \\0.0│.........
        \\...│.........
        \\...└─────────
    );
}

test "line chart: one number" {
    try expectDrawn(lineOf(&.{7}),
        \\...│.........
        \\...│.........
        \\7.0│....•....
        \\...│.........
        \\...└─────────
    );
    try expectDrawn(lineOf(&.{ 7, 7, 7 }),
        \\...│.........
        \\...│.........
        \\7.0│•···•···•
        \\...│.........
        \\...└─────────
    );
    try expectDrawn(lineOf(&.{ 1e300, -1e300, 1e300 }),
        \\.1.0e300│•..•
        \\........│·.·.
        \\...0.0e0│.··.
        \\-1.0e300│.•..
        \\........└────
    );
    try expectDrawn(lineOf(&.{ 0.0012, 0.0017, 0.0011 }),
        \\0.00170│..•...
        \\.......│.·.·..
        \\0.00140│.·..·.
        \\0.00110│•....•
        \\.......└──────
    );
    try expectDrawn(lineOf(&.{ 12345678, 3 }),
        \\1.2e7│•·.......
        \\.....│..···....
        \\6.2e6│.....··..
        \\3.0e0│.......·•
        \\.....└─────────
    );
    // The number in the middle can be the longest.
    try expectDrawn(lineOf(&.{ -1e7, 9999999 }),
        \\..1.0e7│......•
        \\.......│....··.
        \\-5.0e-1│..··...
        \\.-1.0e7│•·.....
        \\.......└───────
    );
    try expectDrawn(lineOf(&.{ 9999999, 0 }),
        \\9999999.0│•....
        \\.........│.··..
        \\4999999.5│...·.
        \\......0.0│....•
        \\.........└─────
    );
}

test "line chart: limits" {
    var chart = lineOf(&.{ 1, 9, 5 });
    chart.min_y = 0;
    chart.max_y = 6;
    try expectDrawn(chart,
        \\6.0│.....•··...
        \\...│....·...··•
        \\3.0│..··.......
        \\...│.·.........
        \\0.0│•..........
        \\...└───────────
    );
    chart.max_y = nan;
    try expectDrawn(chart,
        \\9.0│.....•·....
        \\...│....·..··..
        \\4.5│..··.....·•
        \\...│.·.........
        \\0.0│•..........
        \\...└───────────
    );
    chart.max_y = -5;
    try expectDrawn(chart,
        \\....│..........
        \\....│..........
        \\-2.5│•···•····•
        \\....│..........
        \\....│..........
        \\....└──────────
    );
}

test "line chart: labels" {
    var chart = lineOf(&.{ 1, 2, 3, 4, 5 });
    chart.x_labels = &.{ "first", "second", "third", "fourth", "fifth", "sixth" };
    try expectDrawn(chart,
        \\5.0│...............................····•
        \\3.0│.............····•········•····.....
        \\1.0│•·······•····.......................
        \\...└────────────────────────────────────
        \\....first...second...third....fourth....
    );
    try expectDrawn(chart,
        \\5.0│.................··•
        \\3.0│.......··•····•··...
        \\1.0│•···•··.............
        \\...└────────────────────
        \\....first....third.fifth
    );
    try expectDrawn(chart,
        \\5.0│.......•
        \\3.0│...•·•·.
        \\1.0│••·.....
        \\...└────────
        \\....first...
    );
    chart.x_labels = &.{ "much too long", "b" };
    try expectDrawn(chart,
        \\5.0│.......•
        \\3.0│...•·•·.
        \\1.0│••·.....
        \\...└────────
        \\.....b......
    );
    chart.x_labels = &.{ "하나", "둘", "셋" };
    chart.y_axis_label = "속도";
    try expectDrawn(chart,
        \\속.5.0│.........·•
        \\도.3.0│....·•·•·..
        \\...1.0│•·•·.......
        \\......└───────────
        \\.......하나.셋....
    );
    chart.x_axis_label = "몇 번째 시험이었는지";
    try expectDrawn(chart,
        \\속.5.0│.........·•
        \\도.3.0│....·•·•·..
        \\...1.0│•·•·.......
        \\......└───────────
        \\.......하나.셋....
        \\.......몇 번째 시.
    );
    // What takes no cell counts for nothing.
    chart.y_axis_label = "a\u{200b}bc";
    try expectDrawn(chart,
        \\a.5.0│..........·•
        \\b.3.0│....·•··•·..
        \\c.1.0│•·•·........
        \\.....└────────────
        \\......하나.셋.....
        \\......몇 번째 시험
    );
}

test "line chart: little room" {
    try expectDrawn(LineChart{ .series = load },
        \\•.CPU..*.Memory.........
        \\...............··•···...
        \\..·*·······*···*··...··•
        \\*··...·*··........·*···*
    );
    try expectDrawn(LineChart{ .series = load },
        \\•.CPU..*.Memory.........
        \\...............··•···...
        \\*··*···*···*···*···*···*
    );
    try expectDrawn(LineChart{ .series = load },
        \\•.CPU..*.Memory.........
        \\*··*···*···*···*···*···*
    );
    try expectDrawn(LineChart{ .series = load },
        \\*··*···*···*···*···*···*
    );
    try expectDrawn(LineChart{ .series = load },
        \\•.CPU..*
        \\30.0│.•.
        \\....│•*•
        \\15.0│*·.
        \\.0.0│***
        \\....└───
    );
    try expectDrawn(LineChart{ .series = load },
        \\•.CPU..
        \\....•·.
        \\...*..•
        \\.*·•*..
        \\·.*.·.*
        \\*....*.
    );
    try expectDrawn(LineChart{ .series = load },
        \\•
        \\•
        \\*
    );
}

test "line chart: styles" {
    try expectStyles(LineChart{
        .series = &.{
            .{ .name = "up", .data = &.{ 0, 9 }, .style = .{ .fg = .red } },
            .{ .name = "down", .data = &.{ 9, 0 }, .style = .{ .fg = .green } },
        },
        .axis_style = .{ .fg = .blue },
        .legend_style = .{ .bold = true },
    }, &.{
        .{ 'a', .{ .fg = .blue } },
        .{ 'l', .{ .bold = true } },
        .{ 'r', .{ .fg = .red } },
        .{ 'g', .{ .fg = .green } },
    },
        \\r.ll..g.llll....
        \\aaaagg........rr
        \\...a..ggggrrrr..
        \\aaaa..rrrrgggg..
        \\aaaarr........gg
        \\...aaaaaaaaaaaaa
    );
}

test "line chart: names of two cells for each character" {
    try expectDrawn(LineChart{ .series = &.{
        .{ .name = "가격", .data = &.{1} },
        .{ .name = "양", .data = &.{2} },
    } },
        \\•.가격..•.양
        \\.....•......
        \\.....•......
    );
    try expectDrawn(LineChart{ .series = &.{
        .{ .name = "가격", .data = &.{1} },
        .{ .name = "양이 많다", .data = &.{2} },
    } },
        \\•.가격..•..
        \\.....•.....
        \\.....•.....
    );
}

test "scatter plot" {
    try expectDrawn(ScatterPlot{
        .series = &.{
            .{ .name = "old", .points = &.{ .{ .x = 1, .y = 3 }, .{ .x = 5, .y = 30 } } },
            .{
                .name = "new",
                .marker = '*',
                .points = &.{ .{ .x = 20, .y = 12 }, .{ .x = 3, .y = 4 } },
            },
        },
        .x_axis_label = "size",
        .y_axis_label = "time",
    },
        \\•.old..*.new............................
        \\..30.0│......•..........................
        \\......│.................................
        \\t.....│.................................
        \\i.....│.................................
        \\m.16.5│.................................
        \\e.....│................................*
        \\......│.................................
        \\...3.0│•..*.............................
        \\......└─────────────────────────────────
        \\.......1.0.............10.5.........20.0
        \\.....................size...............
    );
    try expectDrawn(pointsOf(&.{
        .{ .x = 1, .y = 3 },
        .{ .x = nan, .y = 5 },
        .{ .x = 9, .y = infinite },
    }),
        \\5.0│............
        \\...│............
        \\4.0│............
        \\3.0│•...........
        \\...└────────────
        \\....1.0..5.0.9.0
    );
    try expectDrawn(pointsOf(&.{ .{ .x = 1, .y = 3 }, .{ .x = 2, .y = 3 } }),
        \\...│............
        \\...│............
        \\3.0│•..........•
        \\...│............
        \\...└────────────
        \\....1.0..1.5.2.0
    );
    try expectDrawn(pointsOf(&.{}),
        \\...│............
        \\...│............
        \\0.0│............
        \\...│............
        \\...└────────────
        \\.........0.0....
    );
    try expectDrawn(ScatterPlot{ .series = &.{} },
        \\................
        \\................
        \\................
    );
}

test "scatter plot: numbers under the axis" {
    const ends = pointsOf(&.{ .{ .x = 0, .y = 1 }, .{ .x = 10, .y = 2 } });
    try expectDrawn(ends,
        \\2.0│.............•
        \\1.5│..............
        \\1.0│•.............
        \\...└──────────────
        \\....0.0...5.0.10.0
    );
    try expectDrawn(ends,
        \\2.0│............•
        \\1.5│.............
        \\1.0│•............
        \\...└─────────────
        \\....0.0......10.0
    );
    try expectDrawn(ends,
        \\2.0│...........•
        \\1.5│............
        \\1.0│•...........
        \\...└────────────
        \\....0.0.....10.0
    );
    try expectDrawn(ends,
        \\2.0│..........•
        \\1.5│...........
        \\1.0│•..........
        \\...└───────────
        \\....0.0....10.0
    );
    try expectDrawn(ends,
        \\2.0│.......•
        \\1.5│........
        \\1.0│•.......
        \\...└────────
        \\....0.0.10.0
    );
    try expectDrawn(ends,
        \\2.0│......•
        \\1.5│.......
        \\1.0│•......
        \\...└───────
        \\....0.0....
    );
    try expectDrawn(pointsOf(&.{ .{ .x = 12, .y = 1 }, .{ .x = 23, .y = 2 } }),
        \\2.0│..•
        \\1.5│...
        \\1.0│•..
        \\...└───
        \\.......
    );
    try expectDrawn(pointsOf(&.{.{ .x = 123, .y = 1 }}),
        \\...│.....
        \\1.0│..•..
        \\...│.....
        \\...└─────
        \\....123.0
    );
    try expectDrawn(pointsOf(&.{.{ .x = 1234, .y = 1 }}),
        \\...│.....
        \\1.0│..•..
        \\...│.....
        \\...└─────
        \\.........
    );
}

test "scatter plot: limits" {
    var plot = pointsOf(&.{ .{ .x = 1, .y = 1 }, .{ .x = 2, .y = 2 }, .{ .x = 9, .y = 9 } });
    plot.min_x = 0;
    plot.max_x = 4;
    plot.min_y = 0;
    plot.max_y = 4;
    try expectDrawn(plot,
        \\4.0│...............•
        \\...│................
        \\2.0│.......•........
        \\...│...•............
        \\0.0│................
        \\...└────────────────
        \\....0.0....2.0...4.0
    );
    plot.show_axes = false;
    try expectDrawn(plot,
        \\........•
        \\.........
        \\....•....
        \\..•......
        \\.........
    );
}

test "time series" {
    const samples: []const Sample = &.{
        .{ .time = 1700000000, .value = 10 },
        .{ .time = 1700003600, .value = 20 },
        .{ .time = 1700007200, .value = 15 },
        .{ .time = 1700014400, .value = 25 },
    };
    try expectDrawn(TimeSeriesChart{ .samples = samples, .y_axis_label = "°C" },
        \\..25.0│...............................·●
        \\......│............................···..
        \\......│.........................···.....
        \\°.....│........●··..........····........
        \\C.17.5│......··...····...···............
        \\......│....··.........·●·...............
        \\......│..··.............................
        \\..10.0│●·...............................
        \\......└─────────────────────────────────
        \\.......22:13...........00:13.......02:13
    );
    try expectDrawn(TimeSeriesChart{ .samples = samples, .marker = null, .block = .{} },
        \\┌──────────────────────┐
        \\│...................···│
        \\│....····.....······...│
        \\│..··....·····.........│
        \\│··....................│
        \\└──────────────────────┘
    );
    try expectDrawn(TimeSeriesChart{ .samples = samples, .time_format = .date_time },
        \\25.0│..............................····●
        \\17.5│.....···●····.........········.....
        \\10.0│●····........····●····.............
        \\....└───────────────────────────────────
        \\.....11/14 22:13.............11/15 02:13
    );
    try expectDrawn(TimeSeriesChart{ .samples = samples, .time_format = .iso8601, .max_y = 50 },
        \\50.0│...........................................................
        \\30.0│...........................................................
        \\10.0│●·············●··············●····························●
        \\....└───────────────────────────────────────────────────────────
        \\.....2023-11-14 22:13:20.....................2023-11-15 02:13:20
    );
    try expectDrawn(TimeSeriesChart{ .samples = samples, .time_format = .unix },
        \\25.0│.....................................·····●
        \\17.5│......····●·····...........··········......
        \\10.0│●·····..........·····●·····................
        \\....└───────────────────────────────────────────
        \\.....1700000000...........1700007200..1700014400
    );
    try expectDrawn(TimeSeriesChart{ .samples = samples[0..1] },
        \\....│.........................
        \\10.0│............●............
        \\....│.........................
        \\....└─────────────────────────
        \\.................22:13........
    );
    try expectDrawn(TimeSeriesChart{ .samples = &.{} },
        \\..............................
        \\..............................
        \\..............................
        \\..............................
        \\..............................
    );
}

test "time series: times" {
    // Samples stand at their time, in any order, and the calendar is from 1970 to 9999.
    try expectDrawn(TimeSeriesChart{ .time_format = .iso8601, .samples = &.{
        .{ .time = std.math.minInt(i64), .value = 1 },
        .{ .time = std.math.maxInt(i64), .value = 2 },
    } },
        \\2.0│...........................········●
        \\1.5│.........··················.........
        \\1.0│●········...........................
        \\...└────────────────────────────────────
        \\....1970-01-01 00:00:00.................
    );
    try expectDrawn(TimeSeriesChart{ .time_format = .iso8601, .samples = &.{
        .{ .time = -1, .value = 1 },
        .{ .time = std.math.maxInt(i64), .value = 2 },
    } },
        \\2.0│..................................···········●
        \\1.5│............······················............
        \\1.0│●···········..................................
        \\...└──────────────────────────────────────────────
        \\....1970-01-01 00:00:00........9999-12-31 23:59:59
    );
    try expectDrawn(TimeSeriesChart{ .samples = &.{
        .{ .time = 7200, .value = 1 },
        .{ .time = 0, .value = 2 },
        .{ .time = 3600, .value = nan },
        .{ .time = 5400, .value = 3 },
    } },
        \\3.0│...............●......
        \\2.0│●··········...........
        \\1.0│...........··········●
        \\...└──────────────────────
        \\....00:00.....01:00..02:00
    );
}

test "canvas" {
    var canvas: Canvas = try .init(std.testing.allocator, .fromSize(12, 5));
    defer canvas.deinit();
    canvas.drawRect(0, 0, 24, 20);
    try expectDrawn(canvas,
        \\⡏⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⢹⠀⠀
        \\⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢸⠀⠀
        \\⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢸⠀⠀
        \\⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢸⠀⠀
        \\⣇⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣸⠀⠀
        \\⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
    );
    canvas.drawCircle(11, 9, 7);
    canvas.drawLine(2, 17, 21, 2);
    try expectDrawn(canvas,
        \\⡏⠉⠉⠉⡩⠭⠭⡉⠉⠉⡩⢹
        \\⡇⠀⡠⠊⠀⠀⠀⢈⠶⡉⠀⢸
        \\⡇⠀⡇⠀⢀⡠⠊⠁⠀⡇⠀⢸
        \\⡇⠀⣈⠶⡁⠀⠀⡠⠊⠀⠀⢸
        \\⣇⣊⣀⣀⣈⣉⣉⣀⣀⣀⣀⣸
    );
    canvas.clear();
    for ([_]u16{ 1, 2, 3, 4, 6, 9 }, [_]u16{ 1, 5, 11, 18, 11, 9 }) |radius, x| {
        canvas.drawCircle(x, 9, radius);
    }
    try expectDrawn(canvas,
        \\⠀⢀⠔⠊⠉⣉⡒⢄⠀⠀⠀⠀
        \\⡰⠁⣀⡔⢉⠤⢌⢑⡵⡒⢄⠀
        \\⡯⠺⣸⡸⢇⠀⢀⢇⡸⡇⢀⠇
        \\⠘⢄⠀⠑⠤⣉⡡⢔⠝⠒⠁⠀
        \\⠀⠀⠑⠢⠤⠤⠒⠁⠀⠀⠀⠀
    );
    canvas.clear();
    canvas.drawRect(1, 1, 0, 5);
    canvas.drawRect(1, 1, 5, 0);
    canvas.drawRect(3, 3, 1, 1);
    try expectDrawn(canvas,
        \\⠀⢀⠀
        \\⠀⠀⠀
    );
    canvas.clear();
    canvas.fillRect(20, 16, 60000, 60000);
    canvas.fillRect(3, 2, 4, 5);
    canvas.clearDot(4, 3);
    canvas.setDot(11, 11);
    canvas.drawCircle(18, 4, 0);
    // Nothing of these is on the canvas.
    canvas.setDot(24, 0);
    canvas.clearDot(0, 20);
    canvas.drawRect(65535, 65535, 2, 2);
    try std.testing.expect(canvas.getDot(11, 11));
    try std.testing.expect(!canvas.getDot(4, 3));
    try std.testing.expect(!canvas.getDot(24, 0));
    try expectDrawn(canvas,
        \\⠀⢠⢤⡄⠀⠀⠀⠀⠀⠀⠀⠀
        \\⠀⠸⠿⠇⠀⠀⠀⠀⠀⠁⠀⠀
        \\⠀⠀⠀⠀⠀⢀⠀⠀⠀⠀⠀⠀
        \\⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
        \\⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣿⣿
    );
    try expectDrawn(canvas,
        \\⠀⢠⢤⡄⠀⠀
        \\⠀⠸⠿⠇⠀⠀
        \\⠀⠀⠀⠀⠀⢀
    );
}
