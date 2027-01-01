//! `Tree`: texts below others, which hide them when they are not expanded.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../style.zig").Style;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const TreeNode = struct {
    label: []const u8,
    children: []const TreeNode = &.{},
    expanded: bool = true,
};

pub const Tree = struct {
    nodes: []const TreeNode,
    /// The number of a row, from 0. Nodes that are hidden do not count.
    selected: ?usize = null,
    /// The first row that is shown, as long as the selected one is among those that follow.
    offset: usize = 0,
    node_style: Style = .{},
    selected_style: Style = .{},
    /// It stands before the selected node. The others keep its place free.
    highlight_symbol: []const u8 = "> ",
    expanded_symbol: []const u8 = "▼ ",
    collapsed_symbol: []const u8 = "▶ ",
    /// Before a node without children.
    leaf_symbol: []const u8 = "  ",
    /// How many cells a node stands to the right of the one above it.
    indent: u16 = 2,
    block: ?Block = null,

    /// Nodes that are deeper are not shown.
    const depth_max = 64;

    /// Goes from row to row.
    const Walk = struct {
        /// What is left to do on each level.
        levels: [depth_max][]const TreeNode = undefined,
        depth: usize = 1,

        const Found = struct { node: *const TreeNode, depth: usize };

        fn next(self: *Walk) ?Found {
            while (self.levels[self.depth - 1].len == 0) {
                if (self.depth == 1) return null;
                self.depth -= 1;
            }
            const level = &self.levels[self.depth - 1];
            const found: Found = .{ .node = &level.*[0], .depth = self.depth - 1 };
            level.* = level.*[1..];
            if (found.node.expanded and self.depth < depth_max) {
                self.levels[self.depth] = found.node.children;
                self.depth += 1;
            }
            return found;
        }
    };

    fn walk(self: Tree) Walk {
        var result: Walk = .{};
        result.levels[0] = self.nodes;
        return result;
    }

    /// How many rows it takes to show all nodes that are not hidden.
    pub fn visibleCount(self: Tree) usize {
        var nodes = self.walk();
        var count: usize = 0;
        while (nodes.next() != null) count += 1;
        return count;
    }

    pub fn render(self: Tree, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        const count = self.visibleCount();
        const shown = rows.window(count, inside.height, self.offset, self.selected);
        var nodes = self.walk();
        for (0..shown.end) |index| {
            const found = nodes.next() orelse return;
            if (index < shown.start) continue;
            var row: rows.Row = .of(buffer, inside, index - shown.start);
            const is_selected = index == self.selected;
            const style = if (is_selected) self.selected_style else self.node_style;
            if (is_selected) {
                row.write(self.highlight_symbol, style);
            } else row.skipText(self.highlight_symbol);
            row.skip(found.depth * self.indent);
            row.write(self.symbolOf(found.node), style);
            row.write(found.node.label, style);
        }
    }

    fn symbolOf(self: Tree, node: *const TreeNode) []const u8 {
        if (node.children.len == 0) return self.leaf_symbol;
        return if (node.expanded) self.expanded_symbol else self.collapsed_symbol;
    }
};
