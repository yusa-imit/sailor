//! Widget Snapshot Testing
//!
//! Comprehensive snapshot tests for all widgets to ensure rendering output
//! matches expected visual appearance. Uses MockTerminal for TTY-free testing.
//!
//! Note: This tests basic rendering behavior and key visual elements rather than
//! exact character-by-character output, as widget rendering details may evolve.

const std = @import("std");
const sailor = @import("sailor");
const testing = std.testing;

const MockTerminal = sailor.tui.test_utils.MockTerminal;
const Buffer = sailor.tui.Buffer;
const Rect = sailor.tui.Rect;
const Style = sailor.tui.Style;
const Color = sailor.tui.Color;
const Line = sailor.tui.Line;
const Span = sailor.tui.Span;
const BoxSet = sailor.tui.BoxSet;

// Widget imports
const Block = sailor.tui.widgets.Block;
const Borders = sailor.tui.widgets.Borders;
const Paragraph = sailor.tui.widgets.Paragraph;
const Column = sailor.tui.widgets.Column;

// ============================================================================
// Block Widget Snapshots
// ============================================================================

// ============================================================================
// Paragraph Widget Snapshots
// ============================================================================

test "Paragraph: renders simple text" {
    var term = try MockTerminal.init(testing.allocator, 15, 3);
    defer term.deinit();

    const line = Line{ .spans = &[_]Span{Span.raw("Hello, world!")} };
    const lines = [_]Line{line};

    const para = Paragraph.fromLines(&lines);
    para.render(&term.current, term.size());

    const snapshot = try term.getSnapshot(testing.allocator);
    defer testing.allocator.free(snapshot);

    try testing.expect(std.mem.find(u8, snapshot, "Hello, world!") != null);
}

test "Paragraph: renders multiple lines" {
    var term = try MockTerminal.init(testing.allocator, 10, 3);
    defer term.deinit();

    const line1 = Line{ .spans = &[_]Span{Span.raw("Line 1")} };
    const line2 = Line{ .spans = &[_]Span{Span.raw("Line 2")} };
    const lines = [_]Line{ line1, line2 };

    const para = Paragraph.fromLines(&lines);
    para.render(&term.current, term.size());

    const snapshot = try term.getSnapshot(testing.allocator);
    defer testing.allocator.free(snapshot);

    try testing.expect(std.mem.find(u8, snapshot, "Line 1") != null);
    try testing.expect(std.mem.find(u8, snapshot, "Line 2") != null);
}

test "Paragraph: with block border" {
    var term = try MockTerminal.init(testing.allocator, 14, 4);
    defer term.deinit();

    const block = Block{ .borders = Borders.all, .title = "Text", .title_position = .top_left };

    const line = Line{ .spans = &[_]Span{Span.raw("Content")} };
    const lines = [_]Line{line};

    const para = Paragraph.fromLines(&lines)
        .withBlock(block);

    para.render(&term.current, term.size());

    const snapshot = try term.getSnapshot(testing.allocator);
    defer testing.allocator.free(snapshot);

    // Both border and content should appear
    try testing.expectEqual('┌', term.getChar(0, 0).?);
    try testing.expect(std.mem.find(u8, snapshot, "Text") != null);
    try testing.expect(std.mem.find(u8, snapshot, "Content") != null);
}

// ============================================================================
// List Widget Snapshots
// ============================================================================

// ============================================================================
// Table Widget Snapshots
// ============================================================================

// ============================================================================
// Gauge Widget Snapshots
// ============================================================================

// ============================================================================
// Sparkline Widget Snapshots
// ============================================================================

// ============================================================================
// Integration Tests
// ============================================================================

// ============================================================================
// Edge Cases
// ============================================================================

test "Edge case: single-char area renders content" {
    var term = try MockTerminal.init(testing.allocator, 5, 3);
    defer term.deinit();

    const line = Line{ .spans = &[_]Span{Span.raw("X")} };
    const lines = [_]Line{line};

    const para = Paragraph.fromLines(&lines);
    para.render(&term.current, Rect{ .x = 2, .y = 1, .width = 1, .height = 1 });

    // Should render single char at position
    try testing.expectEqual('X', term.getChar(2, 1).?);
}

// ============================================================================
// Style Testing
// ============================================================================

test "Style: Paragraph with styled spans" {
    var term = try MockTerminal.init(testing.allocator, 20, 2);
    defer term.deinit();

    const spans = [_]Span{
        Span.styled("Bold ", Style{ .bold = true }),
        Span.styled("Italic", Style{ .italic = true }),
    };

    const line = Line{ .spans = &spans };
    const lines = [_]Line{line};

    const para = Paragraph.fromLines(&lines);
    para.render(&term.current, term.size());

    // Check bold style at position 0
    const bold_style = term.getStyle(0, 0).?;
    try testing.expect(bold_style.bold);

    // Check italic style at position 5
    const italic_style = term.getStyle(5, 0).?;
    try testing.expect(italic_style.italic);
}
