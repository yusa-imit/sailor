//! Reads numbers and switches from the environment. A text needs no function for it:
//! `environ_map.get("EDITOR") orelse "vi"`.

const std = @import("std");
const Map = std.process.Environ.Map;

/// `1`, `true`, `yes`, `on` and `y` are true, `0`, `false`, `no`, `off` and `n` are false, in upper
/// or lower case. It is `default` if there is no such variable, or something else in it.
pub fn getBool(environ_map: *const Map, key: []const u8, default: bool) bool {
    const value = environ_map.get(key) orelse return default;
    const words = [_]struct { []const u8, bool }{
        .{ "1", true },      .{ "true", true }, .{ "yes", true }, .{ "on", true },
        .{ "0", false },     .{ "no", false },  .{ "n", false },  .{ "off", false },
        .{ "false", false }, .{ "y", true },
    };
    return for (words) |word| {
        if (std.ascii.eqlIgnoreCase(word[0], value)) break word[1];
    } else default;
}

/// A decimal number, or `default` if there is no such variable, or nothing in it that is a `T`.
pub fn getInt(comptime T: type, environ_map: *const Map, key: []const u8, default: T) T {
    const value = environ_map.get(key) orelse return default;
    return std.fmt.parseInt(T, value, 10) catch default;
}

test getBool {
    const cases = [_]struct { ?bool, []const u8 }{
        .{ true, "1" },  .{ true, "true" }, .{ true, "yes" },    .{ true, "on" },
        .{ false, "0" }, .{ false, "no" },  .{ false, "n" },     .{ false, "off" },
        .{ true, "On" }, .{ true, "y" },    .{ false, "False" }, .{ true, "YES" },
        .{ null, "" },   .{ null, "2" },    .{ null, "yes " },
    };
    var map: Map = .init(std.testing.allocator);
    defer map.deinit();
    for (cases) |case| {
        const expected, const value = case;
        try map.put("SWITCH", value);
        try std.testing.expectEqual(expected orelse true, getBool(&map, "SWITCH", true));
        try std.testing.expectEqual(expected orelse false, getBool(&map, "SWITCH", false));
    }
    try std.testing.expect(getBool(&map, "OTHER", true) and !getBool(&map, "OTHER", false));
}

test getInt {
    const cases = [_]struct { ?u8, ?i64, []const u8 }{
        .{ 0, 0, "0" },        .{ 80, 80, "80" },                      .{ 255, 255, "255" },
        .{ 7, 7, "+7" },       .{ null, -1, "-1" },                    .{ null, 256, "256" },
        .{ null, null, "" },   .{ null, null, "x" },                   .{ null, null, "1.5" },
        .{ null, null, " 7" }, .{ null, null, "9223372036854775808" },
    };
    var map: Map = .init(std.testing.allocator);
    defer map.deinit();
    for (cases) |case| {
        const small, const large, const value = case;
        try map.put("NUMBER", value);
        try std.testing.expectEqual(small orelse 3, getInt(u8, &map, "NUMBER", 3));
        try std.testing.expectEqual(large orelse 3, getInt(i64, &map, "NUMBER", 3));
    }
    try std.testing.expectEqual(3, getInt(u8, &map, "OTHER", 3));
}
