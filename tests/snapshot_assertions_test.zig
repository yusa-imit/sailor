//! What `MockTerminal` compares.

const std = @import("std");
const sailor = @import("sailor");
const testing = std.testing;

const MockTerminal = sailor.tui.test_utils.MockTerminal;
const Style = sailor.tui.Style;

// ============================================================================
// Snapshot Assertion Helper Tests
// ============================================================================

test "assertSnapshot: detects mismatch" {
    var term = try MockTerminal.init(testing.allocator, 5, 2);
    defer term.deinit();

    // Write "Hello" to buffer
    term.current.setString(0, 0, "Hello", Style{});

    // This should fail because actual has "Hello" but expected is "World"
    // Use quiet mode to suppress debug output in this negative test
    const result = term.assertSnapshotQuiet("World", true);
    try testing.expectError(error.SnapshotMismatch, result);
}

test "assertSnapshot: passes on exact match" {
    var term = try MockTerminal.init(testing.allocator, 5, 1);
    defer term.deinit();

    // Write "Hello" to buffer
    term.current.setString(0, 0, "Hello", Style{});

    // Build expected with trailing spaces to match buffer width
    var expected_buf: [5]u8 = undefined;
    @memcpy(expected_buf[0..5], "Hello");

    try term.assertSnapshot(&expected_buf);
}

test "assertSnapshot: handles multi-line content" {
    var term = try MockTerminal.init(testing.allocator, 3, 2);
    defer term.deinit();

    term.current.setString(0, 0, "ABC", Style{});
    term.current.setString(0, 1, "DEF", Style{});

    var expected_buf: [7]u8 = undefined;
    @memcpy(expected_buf[0..3], "ABC");
    expected_buf[3] = '\n';
    @memcpy(expected_buf[4..7], "DEF");

    try term.assertSnapshot(&expected_buf);
}
