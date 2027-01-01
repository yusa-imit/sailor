//! `Spinner`: a character that changes as long as something goes on.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const spinners = @import("../../progress.zig").spinners;
const Block = @import("block.zig").Block;
const Row = @import("rows.zig").Row;

pub const Spinner = struct {
    /// `sailor.progress.spinners` has more of them.
    frames: []const []const u8 = spinners.braille,
    /// Count it up for each picture. After the last frame, the first one follows.
    frame: usize = 0,
    label: []const u8 = "",
    style: Style = .{},
    label_style: Style = .{},
    block: ?Block = null,

    pub fn render(self: Spinner, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        if (inside.height == 0) return;
        var row: Row = .of(buffer, inside, 0);
        if (self.frames.len > 0) {
            row.write(self.frames[self.frame % self.frames.len], self.style);
        }
        if (self.label.len == 0) return;
        row.write(" ", self.style);
        row.write(self.label, self.label_style);
    }
};
