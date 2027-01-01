//! Widget Snapshot Assertion Testing
//!
//! This test suite enhances widget_snapshots_test.zig by adding exact buffer
//! snapshot assertions using assertSnapshot(). These tests verify pixel-perfect
//! rendering by comparing complete buffer snapshots.
//!
//! Note: These tests use simplified scenarios with no trailing spaces to make
//! expected outputs maintainable. For content-based tests, see widget_snapshots_test.zig.

const std = @import("std");
const sailor = @import("sailor");
const testing = std.testing;

const MockTerminal = sailor.tui.test_utils.MockTerminal;
const Rect = sailor.tui.Rect;
const Style = sailor.tui.Style;
const Color = sailor.tui.Color;
const Line = sailor.tui.Line;
const Span = sailor.tui.Span;

// Widget imports
const Block = sailor.tui.widgets.Block;
const Borders = sailor.tui.widgets.Borders;
const Paragraph = sailor.tui.widgets.Paragraph;
const List = sailor.tui.widgets.List;
const Gauge = sailor.tui.widgets.Gauge;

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

// ============================================================================
// Visual Regression Tests (Structure Verification)
// ============================================================================

test "Paragraph: renders at correct position" {
    var term = try MockTerminal.init(testing.allocator, 12, 2);
    defer term.deinit();

    const line = Line{ .spans = &[_]Span{Span.raw("Hello")} };
    const lines = [_]Line{line};

    const para = Paragraph.fromLines(&lines);
    para.render(&term.current, term.size());

    // Verify text starts at (0, 0)
    try testing.expectEqual('H', term.getChar(0, 0).?);
    try testing.expectEqual('e', term.getChar(1, 0).?);
    try testing.expectEqual('l', term.getChar(2, 0).?);
    try testing.expectEqual('l', term.getChar(3, 0).?);
    try testing.expectEqual('o', term.getChar(4, 0).?);
}

test "List: items render sequentially" {
    var term = try MockTerminal.init(testing.allocator, 10, 3);
    defer term.deinit();

    const items = [_][]const u8{ "One", "Two", "Three" };
    const list = List.init(&items)
        .withHighlightSymbol(""); // No highlight symbol = no indent

    list.render(&term.current, term.size());

    // Verify each item appears in order starting at column 0
    try testing.expectEqual('O', term.getChar(0, 0).?);
    try testing.expectEqual('T', term.getChar(0, 1).?);
    try testing.expectEqual('T', term.getChar(0, 2).?);
}

test "List with highlight: symbol appears" {
    var term = try MockTerminal.init(testing.allocator, 10, 3);
    defer term.deinit();

    const items = [_][]const u8{ "One", "Two", "Three" };
    const list = List.init(&items)
        .withSelected(1)
        .withHighlightSymbol("> ");

    list.render(&term.current, term.size());

    // Verify highlight symbol on selected line
    try testing.expectEqual('>', term.getChar(0, 1).?);
    try testing.expectEqual(' ', term.getChar(1, 1).?);
    try testing.expectEqual('T', term.getChar(2, 1).?);
}

// ============================================================================
// Layout Integration Tests
// ============================================================================
