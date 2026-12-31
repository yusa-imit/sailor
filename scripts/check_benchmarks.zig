//! Compares two sets of benchmark results, and fails when something has become much slower.
//!
//! Usage: zig run scripts/check_benchmarks.zig -- HEAD_RESULTS BASE_RESULTS
//!
//! A file can hold the output of several runs of `examples/benchmark.zig`; the best of each counts.
//! Exits with 1 when a benchmark is slower than `slower_max` allows, and with 2 when there is
//! nothing to compare.

const std = @import("std");

/// How much slower a benchmark can be, in percent. Two runs of the same program on a runner of
/// GitHub differ by up to about ten. A change that has to be slower than this raises it.
const slower_max = 30;

const Results = std.array_hash_map.String(u64);

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 3) {
        std.debug.print("usage: check_benchmarks HEAD_RESULTS BASE_RESULTS\n", .{});
        return 2;
    }
    var texts: [2][]const u8 = undefined;
    for (&texts, args[1..]) |*text, path| {
        const limit: std.Io.Limit = .limited(1 << 20);
        text.* = try std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, limit);
    }
    var output: [256]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &output);
    const code = try compare(arena, texts[0], texts[1], &stdout.interface);
    try stdout.interface.flush();
    return code;
}

fn compare(
    arena: std.mem.Allocator,
    head_text: []const u8,
    base_text: []const u8,
    writer: *std.Io.Writer,
) !u8 {
    const head = try parse(arena, head_text);
    const base = try parse(arena, base_text);
    var compared: usize = 0;
    var slower: usize = 0;
    try writer.print("{s:<24} {s:>9} {s:>9}\n", .{ "", "base", "head" });
    for (head.keys(), head.values()) |name, now| {
        const before = base.get(name) orelse {
            try writer.print("{s:<24} {s:>9} {d:>6} ns\n", .{ name, "new", now });
            continue;
        };
        compared += 1;
        const is_slower = now * 100 > before * (100 + slower_max);
        if (is_slower) slower += 1;
        const mark = if (is_slower) "  SLOWER" else "";
        try writer.print("{s:<24} {d:>6} ns {d:>6} ns{s}\n", .{ name, before, now, mark });
    }
    if (compared == 0) {
        try writer.writeAll("There is nothing to compare.\n");
        return 2;
    }
    if (slower == 0) return 0;
    try writer.print("{d} of {d} are more than {d}% slower.\n", .{ slower, compared, slower_max });
    return 1;
}

/// The best time for each name, from lines such as `List.render: 1234 ns`.
fn parse(arena: std.mem.Allocator, text: []const u8) !Results {
    var results: Results = .empty;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const colon = std.mem.findScalarLast(u8, line, ':') orelse continue;
        const number = std.mem.cutSuffix(u8, line[colon + 1 ..], " ns") orelse continue;
        const time = std.fmt.parseInt(u64, std.mem.trim(u8, number, " "), 10) catch continue;
        const entry = try results.getOrPutValue(arena, line[0..colon], time);
        entry.value_ptr.* = @min(entry.value_ptr.*, time);
    }
    return results;
}

fn expectCode(code: u8, head: []const u8, base: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var discarding: std.Io.Writer.Discarding = .init(&.{});
    try std.testing.expectEqual(code, try compare(arena.allocator(), head, base, &discarding.writer));
}

test "slower by more than the limit fails" {
    try expectCode(0, "a: 130 ns\nb: 5 ns\n", "a: 100 ns\nb: 5 ns\n");
    try expectCode(1, "a: 131 ns\nb: 5 ns\n", "a: 100 ns\nb: 5 ns\n");
    try expectCode(0, "a: 10 ns\n", "a: 100 ns\n");
}

test "the best of several runs counts" {
    try expectCode(0, "a: 900 ns\na: 100 ns\n", "a: 100 ns\r\na: 300 ns\r\n");
    try expectCode(1, "a: 200 ns\na: 190 ns\n", "a: 300 ns\na: 100 ns\n");
}

test "a new benchmark passes, and no result at all does not" {
    try expectCode(0, "a: 1 ns\nnew: 9 ns\n", "a: 1 ns\nold: 1 ns\n");
    try expectCode(2, "", "a: 1 ns\n");
    try expectCode(2, "error: something\n", "a: 1 ns\n");
}
