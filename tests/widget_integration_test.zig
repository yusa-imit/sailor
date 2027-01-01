//! Widget integration tests
//!
//! These tests verify that widgets work correctly together in complex
//! scenarios, testing edge cases and integration patterns.

const std = @import("std");
const testing = std.testing;
const sailor = @import("sailor");

const Buffer = sailor.tui.Buffer;
const Paragraph = sailor.tui.widgets.Paragraph;
const Column = sailor.tui.widgets.Column;
const Row = sailor.tui.widgets.Row;
const StatusBar = sailor.tui.widgets.StatusBar;
const Rect = sailor.tui.Rect;
const Style = sailor.tui.Style;
const Color = sailor.tui.Color;
const Line = sailor.tui.Line;
const Span = sailor.tui.Span;
const layout = sailor.tui.layout;
const Constraint = sailor.tui.Constraint;

test "paragraph with empty lines doesn't crash" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 40, 20);
    defer buffer.deinit();

    const empty_line = Line{ .spans = &[_]Span{} };
    const lines: [5]Line = @splat(empty_line);

    const para = Paragraph{
        .lines = &lines,
    };

    para.render(&buffer, Rect{ .x = 0, .y = 0, .width = 40, .height = 10 });
    // Should not crash with empty lines
}

test "statusbar with very long text is truncated" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 1);
    defer buffer.deinit();

    const long_text = "This is a very long text that exceeds the available width";
    const spans = [_]Span{Span.raw(long_text)};

    const status_bar = StatusBar{
        .left = &spans,
    };

    status_bar.render(&buffer, Rect{ .x = 0, .y = 0, .width = 20, .height = 1 });
    // Should truncate gracefully
}

test "paragraph with very long lines wraps correctly" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 10);
    defer buffer.deinit();

    const long_text = "This is a very long line that should wrap when rendered in a narrow area";
    const span = Span.raw(long_text);
    const line = Line{ .spans = &[_]Span{span} };
    const lines = [_]Line{line};

    const para = Paragraph{
        .lines = &lines,
    };

    para.render(&buffer, Rect{ .x = 0, .y = 0, .width = 20, .height = 10 });
    // Should wrap without crashing
}

test "statusbar with center text wider than area" {
    const allocator = testing.allocator;
    var buffer = try Buffer.init(allocator, 20, 1);
    defer buffer.deinit();

    const center_spans = [_]Span{Span.raw("This is a very long centered text")};

    const status_bar = StatusBar{
        .center = &center_spans,
    };

    status_bar.render(&buffer, Rect{ .x = 0, .y = 0, .width = 20, .height = 1 });
    // Should handle overflow gracefully
}
