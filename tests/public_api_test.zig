//! All that is public compiles, also what no other test calls. Zig looks at a function only when
//! something uses it, so `Terminal.draw` could be broken for months.

const std = @import("std");
const sailor = @import("sailor");

test "everything public compiles" {
    const count = comptime use(sailor, &.{});
    try std.testing.expect(count > 500);
}

/// Uses each function in `T`, and in the types that are in it, and returns how many there are.
/// `around` holds the types around it. A generic function has no body before it has its arguments,
/// so it is left out.
fn use(comptime T: type, comptime around: []const type) usize {
    @setEvalBranchQuota(1_000_000);
    for (around) |one| if (one == T) return 0;
    var count: usize = 0;
    for (std.meta.declarations(T)) |name| {
        const value = @field(T, name);
        switch (@typeInfo(@TypeOf(value))) {
            .type => switch (@typeInfo(value)) {
                .@"struct", .@"enum", .@"union", .@"opaque" => count += use(value, around ++ .{T}),
                else => {},
            },
            .@"fn" => |function| if (!function.is_generic) {
                _ = &@field(T, name);
                count += 1;
            },
            else => {},
        }
    }
    return count;
}
