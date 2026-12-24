//! Kitty graphics protocol support for high-performance image rendering.
//!
//! The Kitty graphics protocol is a modern terminal image protocol supporting:
//! - RGB24 and RGBA32 pixel formats
//! - Base64-encoded image data
//! - Direct display, virtual placements, and Unicode placeholders
//! - Image placement with positioning, scaling, and cropping
//! - 24-bit color without palette quantization (unlike Sixel)
//!
//! Reference: https://sw.kovidgoyal.net/kitty/graphics-protocol/
//!
//! ## Usage Example
//!
//! ```zig
//! const kitty = @import("kitty.zig");
//!
//! // Create an image from RGBA pixel data
//! var img = kitty.KittyImage{
//!     .width = 100,
//!     .height = 50,
//!     .pixels = rgba_buffer,
//!     .format = .rgba32,
//! };
//!
//! // Encode and write to terminal
//! var encoder = kitty.KittyEncoder.init(allocator);
//! defer encoder.deinit();
//! try encoder.encode(img, writer);
//! ```

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;

/// Pixel format for Kitty images
pub const PixelFormat = enum {
    /// 24-bit RGB (3 bytes per pixel)
    rgb24,
    /// 32-bit RGBA with alpha channel (4 bytes per pixel)
    rgba32,
};

/// Transmission medium for encoded image data
pub const TransmissionMedium = enum {
    /// Direct base64-encoded data in escape sequence (default)
    direct,
    /// Temporary file path (for large images)
    file,
    /// Shared memory object (fastest, requires OS support)
    shared_mem,
};

/// Kitty image structure
pub const KittyImage = struct {
    /// Image width in pixels
    width: u32,
    /// Image height in pixels
    height: u32,
    /// Pixel data in row-major order (RGB24 or RGBA32)
    pixels: []const u8,
    /// Pixel format (rgb24 or rgba32)
    format: PixelFormat = .rgba32,

    /// Get bytes per pixel based on format
    pub fn bytesPerPixel(self: KittyImage) u8 {
        return switch (self.format) {
            .rgb24 => 3,
            .rgba32 => 4,
        };
    }

    /// Validate image dimensions and pixel buffer size
    pub fn validate(self: KittyImage) !void {
        const expected_len = self.width * self.height * self.bytesPerPixel();
        if (self.pixels.len != expected_len) {
            return error.InvalidPixelBufferSize;
        }
    }
};

/// Kitty graphics encoder
pub const KittyEncoder = struct {
    allocator: Allocator,
    /// Maximum chunk size for base64 data (4096 bytes recommended by spec)
    chunk_size: usize = 4096,

    /// Initialize Kitty graphics encoder with allocator.
    pub fn init(allocator: Allocator) KittyEncoder {
        return .{ .allocator = allocator };
    }

    /// Free resources (currently a no-op).
    pub fn deinit(_: *KittyEncoder) void {
        // No state to clean up currently
    }

    /// Encode image to Kitty graphics protocol and write to output
    pub fn encode(
        self: *KittyEncoder,
        image: KittyImage,
        writer: anytype,
        transmission: TransmissionMedium,
    ) !void {
        try image.validate();

        // Encode pixel data to base64
        const encoder = std.base64.standard.Encoder;
        const encoded_len = encoder.calcSize(image.pixels.len);
        const encoded_data = try self.allocator.alloc(u8, encoded_len);
        defer self.allocator.free(encoded_data);

        _ = encoder.encode(encoded_data, image.pixels);

        // Write Kitty graphics control sequence with chunking
        try self.writeImageData(writer, image, encoded_data, transmission);
    }

    /// Write image data in chunks using Kitty graphics protocol
    fn writeImageData(
        self: *KittyEncoder,
        writer: anytype,
        image: KittyImage,
        encoded_data: []const u8,
        transmission: TransmissionMedium,
    ) !void {
        const format_code: u8 = switch (image.format) {
            .rgb24 => 24,
            .rgba32 => 32,
        };

        const transmission_code: u8 = switch (transmission) {
            .direct => 'd',
            .file => 'f',
            .shared_mem => 's',
        };

        var offset: usize = 0;
        var chunk_id: u32 = 0;

        while (offset < encoded_data.len) {
            const chunk_end = @min(offset + self.chunk_size, encoded_data.len);
            const chunk = encoded_data[offset..chunk_end];
            const is_first = chunk_id == 0;
            const is_last = chunk_end >= encoded_data.len;

            // Write control sequence: ESC _G <control data> ; <payload> ESC \
            try writer.writeAll("\x1b_G");

            // Write control data on first chunk
            if (is_first) {
                try writer.print("a=T,f={d},s={d},v={d},t={c}", .{
                    format_code,
                    image.width,
                    image.height,
                    transmission_code,
                });
            }

            // Add 'm' parameter for chunking (m=0: more data, m=1: last chunk)
            if (encoded_data.len > self.chunk_size) {
                if (is_first) try writer.writeAll(",");
                try writer.print("m={d}", .{@as(u8, if (is_last) 1 else 0)});
            }

            // Write payload
            try writer.writeAll(";");
            try writer.writeAll(chunk);
            try writer.writeAll("\x1b\\");

            offset = chunk_end;
            chunk_id += 1;
        }
    }

    /// Place a previously transmitted image at specific cell coordinates
    pub fn placeImage(
        _: *KittyEncoder,
        writer: anytype,
        image_id: u32,
        x: u16,
        y: u16,
        cols: ?u16,
        rows: ?u16,
    ) !void {
        // ESC _G a=p,i=<id>,X=<x>,Y=<y>[,c=<cols>,r=<rows>] ESC \
        try writer.writeAll("\x1b_Ga=p");
        try writer.print(",i={d},X={d},Y={d}", .{ image_id, x, y });
        if (cols) |c| try writer.print(",c={d}", .{c});
        if (rows) |r| try writer.print(",r={d}", .{r});
        try writer.writeAll("\x1b\\");
    }

    /// Delete image by ID
    pub fn deleteImage(_: *KittyEncoder, writer: anytype, image_id: u32) !void {
        // ESC _G a=d,i=<id> ESC \
        try writer.print("\x1b_Ga=d,i={d}\x1b\\", .{image_id});
    }

    /// Delete all images
    pub fn deleteAllImages(_: *KittyEncoder, writer: anytype) !void {
        // ESC _G a=d,d=a ESC \
        try writer.writeAll("\x1b_Ga=d,d=a\x1b\\");
    }
};

/// Detect if terminal supports Kitty graphics protocol
pub fn detectKittySupport(
    environ_map: *const std.process.Environ.Map,
    io: std.Io,
) std.Io.Cancelable!bool {
    const term_mod = @import("../term.zig");

    // Try XTGETTCAP query first (most reliable)
    var gpa = std.heap.DebugAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Query "TN" (terminal name) capability with 100ms timeout
    // Kitty terminals typically identify as "xterm-kitty"
    const stdout_fd: std.posix.fd_t = if (builtin.os.tag == .windows) blk: {
        const win32 = @import("../term/win32.zig");
        const handle = win32.GetStdHandle(win32.STD_OUTPUT_HANDLE) catch return false;
        break :blk @ptrCast(handle);
    } else std.posix.STDOUT_FILENO;

    if (term_mod.queryTerminalCapability(allocator, io, stdout_fd, "TN", 100)) |value| {
        defer allocator.free(value);
        const has_kitty = std.mem.find(u8, value, "kitty") != null;
        if (has_kitty) return true;
    } else |err| {
        // Cancellation must propagate; the Windows query path has no `Canceled` in its error
        // set, so compare through `anyerror`. Any other failure (XTGETTCAP unsupported, not a
        // TTY, ...) falls back to the environment variables below.
        if (@as(anyerror, err) == error.Canceled) return error.Canceled;
    }

    // Fallback: Check for TERM_PROGRAM=kitty or KITTY_WINDOW_ID environment variable.
    if (environ_map.get("TERM_PROGRAM")) |prog| {
        if (std.mem.eql(u8, prog, "kitty")) return true;
    }

    if (environ_map.get("KITTY_WINDOW_ID") != null) return true;

    // Check for TERM containing "kitty".
    if (environ_map.get("TERM")) |t| {
        if (std.mem.find(u8, t, "kitty") != null) return true;
    }

    return false;
}

// ============================================================================
// Tests
// ============================================================================

const testing = std.testing;

test "KittyImage: bytes per pixel" {
    const img_rgb = KittyImage{
        .width = 10,
        .height = 10,
        .pixels = &[_]u8{},
        .format = .rgb24,
    };
    try testing.expectEqual(@as(u8, 3), img_rgb.bytesPerPixel());

    const img_rgba = KittyImage{
        .width = 10,
        .height = 10,
        .pixels = &[_]u8{},
        .format = .rgba32,
    };
    try testing.expectEqual(@as(u8, 4), img_rgba.bytesPerPixel());
}

test "KittyImage: validate dimensions" {
    // Valid RGBA image
    const valid_pixels: [4 * 4 * 4]u8 = @splat(0); // 4x4 RGBA
    const valid_img = KittyImage{
        .width = 4,
        .height = 4,
        .pixels = &valid_pixels,
        .format = .rgba32,
    };
    try valid_img.validate();

    // Invalid: pixel buffer too small
    const invalid_pixels: [10]u8 = @splat(0);
    const invalid_img = KittyImage{
        .width = 4,
        .height = 4,
        .pixels = &invalid_pixels,
        .format = .rgba32,
    };
    try testing.expectError(error.InvalidPixelBufferSize, invalid_img.validate());
}

test "KittyEncoder: init and deinit" {
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();
    try testing.expectEqual(@as(usize, 4096), encoder.chunk_size);
}

test "KittyEncoder: encode small RGBA image (direct)" {
    const pixels = [_]u8{
        255, 0, 0, 255, // Red pixel
        0, 255, 0, 255, // Green pixel
        0, 0, 255, 255, // Blue pixel
        255, 255, 255, 255, // White pixel
    };
    const img = KittyImage{
        .width = 2,
        .height = 2,
        .pixels = &pixels,
        .format = .rgba32,
    };

    var buf: [1024]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.encode(img, &fbs, .direct);

    const output = fbs.buffered();
    // Should contain Kitty control sequence
    try testing.expect(std.mem.find(u8, output, "\x1b_G") != null);
    try testing.expect(std.mem.find(u8, output, "a=T") != null);
    try testing.expect(std.mem.find(u8, output, "f=32") != null); // RGBA32
    try testing.expect(std.mem.find(u8, output, "s=2") != null); // width
    try testing.expect(std.mem.find(u8, output, "v=2") != null); // height
    try testing.expect(std.mem.find(u8, output, "t=d") != null); // direct transmission
    try testing.expect(std.mem.find(u8, output, "\x1b\\") != null);
}

test "KittyEncoder: encode RGB24 image" {
    const pixels = [_]u8{
        255, 0, 0, // Red
        0, 255, 0, // Green
        0, 0, 255, // Blue
    };
    const img = KittyImage{
        .width = 3,
        .height = 1,
        .pixels = &pixels,
        .format = .rgb24,
    };

    var buf: [1024]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.encode(img, &fbs, .direct);

    const output = fbs.buffered();
    try testing.expect(std.mem.find(u8, output, "f=24") != null); // RGB24
    try testing.expect(std.mem.find(u8, output, "s=3") != null); // width
    try testing.expect(std.mem.find(u8, output, "v=1") != null); // height
}

test "KittyEncoder: chunked encoding for large image" {
    const allocator = testing.allocator;
    // Create image larger than chunk_size (4096 bytes)
    // 64x64 RGBA = 16384 bytes, will need multiple chunks
    const pixels = try allocator.alloc(u8, 64 * 64 * 4);
    defer allocator.free(pixels);
    @memset(pixels, 128); // Gray image

    const img = KittyImage{
        .width = 64,
        .height = 64,
        .pixels = pixels,
        .format = .rgba32,
    };

    var buf: std.Io.Writer.Allocating = .init(allocator);
    defer buf.deinit();
    var encoder = KittyEncoder.init(allocator);
    defer encoder.deinit();
    encoder.chunk_size = 4096;

    try encoder.encode(img, &buf.writer, .direct);

    const output = buf.written();
    // Should have multiple chunks (m=0 for continuation, m=1 for last)
    const first_chunk = std.mem.find(u8, output, "m=0");
    const last_chunk = std.mem.find(u8, output, "m=1");
    try testing.expect(first_chunk != null);
    try testing.expect(last_chunk != null);
}

test "KittyEncoder: placeImage" {
    var buf: [256]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.placeImage(&fbs, 42, 10, 5, 20, 15);

    const output = fbs.buffered();
    try testing.expect(std.mem.find(u8, output, "\x1b_Ga=p") != null);
    try testing.expect(std.mem.find(u8, output, "i=42") != null);
    try testing.expect(std.mem.find(u8, output, "X=10") != null);
    try testing.expect(std.mem.find(u8, output, "Y=5") != null);
    try testing.expect(std.mem.find(u8, output, "c=20") != null);
    try testing.expect(std.mem.find(u8, output, "r=15") != null);
}

test "KittyEncoder: placeImage without cols/rows" {
    var buf: [256]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.placeImage(&fbs, 42, 10, 5, null, null);

    const output = fbs.buffered();
    try testing.expect(std.mem.find(u8, output, "i=42") != null);
    try testing.expect(std.mem.find(u8, output, "X=10") != null);
    try testing.expect(std.mem.find(u8, output, "Y=5") != null);
    // Should NOT contain cols/rows
    try testing.expect(std.mem.find(u8, output, "c=") == null);
    try testing.expect(std.mem.find(u8, output, "r=") == null);
}

test "KittyEncoder: deleteImage" {
    var buf: [128]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.deleteImage(&fbs, 99);

    const output = fbs.buffered();
    try testing.expectEqualStrings("\x1b_Ga=d,i=99\x1b\\", output);
}

test "KittyEncoder: deleteAllImages" {
    var buf: [128]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.deleteAllImages(&fbs);

    const output = fbs.buffered();
    try testing.expectEqualStrings("\x1b_Ga=d,d=a\x1b\\", output);
}

test "KittyEncoder: file transmission medium" {
    const pixels: [16]u8 = @splat(255); // 2x2 RGBA
    const img = KittyImage{
        .width = 2,
        .height = 2,
        .pixels = &pixels,
        .format = .rgba32,
    };

    var buf: [1024]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.encode(img, &fbs, .file);

    const output = fbs.buffered();
    try testing.expect(std.mem.find(u8, output, "t=f") != null); // file transmission
}

test "KittyEncoder: shared memory transmission medium" {
    const pixels: [16]u8 = @splat(255); // 2x2 RGBA
    const img = KittyImage{
        .width = 2,
        .height = 2,
        .pixels = &pixels,
        .format = .rgba32,
    };

    var buf: [1024]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.encode(img, &fbs, .shared_mem);

    const output = fbs.buffered();
    try testing.expect(std.mem.find(u8, output, "t=s") != null); // shared mem transmission
}

test "detectKittySupport: no environment variables" {
    // Skip when stdout is not a TTY (e.g., zig build test --listen=- mode)
    // detectKittySupport() writes escape sequences to STDOUT_FILENO which
    // would corrupt the --listen=- IPC pipe
    const term_mod = @import("../term.zig");
    if (!try term_mod.isatty(std.testing.io, std.Io.File.stdout())) return error.SkipZigTest;
    var environ_map = std.process.Environ.Map.init(std.testing.allocator);
    defer environ_map.deinit();

    _ = try detectKittySupport(&environ_map, std.testing.io);
}

test "KittyEncoder: zero-sized image validation" {
    const img = KittyImage{
        .width = 0,
        .height = 0,
        .pixels = &[_]u8{},
        .format = .rgba32,
    };
    try img.validate(); // 0*0*4 = 0 bytes, should be valid
}

test "KittyEncoder: single pixel image" {
    const pixels = [_]u8{ 255, 128, 64, 255 }; // 1x1 RGBA
    const img = KittyImage{
        .width = 1,
        .height = 1,
        .pixels = &pixels,
        .format = .rgba32,
    };

    var buf: [512]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();

    try encoder.encode(img, &fbs, .direct);

    const output = fbs.buffered();
    try testing.expect(std.mem.find(u8, output, "s=1") != null);
    try testing.expect(std.mem.find(u8, output, "v=1") != null);
}

test "KittyEncoder: wide image (1000x1 RGB24)" {
    const allocator = testing.allocator;
    const pixels = try allocator.alloc(u8, 1000 * 1 * 3);
    defer allocator.free(pixels);
    @memset(pixels, 200);

    const img = KittyImage{
        .width = 1000,
        .height = 1,
        .pixels = pixels,
        .format = .rgb24,
    };

    var buf: std.Io.Writer.Allocating = .init(allocator);
    defer buf.deinit();
    var encoder = KittyEncoder.init(allocator);
    defer encoder.deinit();

    try encoder.encode(img, &buf.writer, .direct);

    const output = buf.written();
    try testing.expect(std.mem.find(u8, output, "s=1000") != null);
    try testing.expect(std.mem.find(u8, output, "v=1") != null);
}

test "KittyEncoder: tall image (1x500 RGBA32)" {
    const allocator = testing.allocator;
    const pixels = try allocator.alloc(u8, 1 * 500 * 4);
    defer allocator.free(pixels);
    @memset(pixels, 50);

    const img = KittyImage{
        .width = 1,
        .height = 500,
        .pixels = pixels,
        .format = .rgba32,
    };

    var buf: std.Io.Writer.Allocating = .init(allocator);
    defer buf.deinit();
    var encoder = KittyEncoder.init(allocator);
    defer encoder.deinit();

    try encoder.encode(img, &buf.writer, .direct);

    const output = buf.written();
    try testing.expect(std.mem.find(u8, output, "s=1") != null);
    try testing.expect(std.mem.find(u8, output, "v=500") != null);
}

test "KittyEncoder: custom chunk size" {
    const pixels: [10 * 10 * 4]u8 = @splat(255); // 10x10 RGBA
    const img = KittyImage{
        .width = 10,
        .height = 10,
        .pixels = &pixels,
        .format = .rgba32,
    };

    var buf: [2048]u8 = undefined;
    var fbs: std.Io.Writer = .fixed(&buf);
    var encoder = KittyEncoder.init(testing.allocator);
    defer encoder.deinit();
    encoder.chunk_size = 128; // Small chunk size to force multiple chunks

    try encoder.encode(img, &fbs, .direct);

    const output = fbs.buffered();
    // With small chunk size, should have chunking markers
    try testing.expect(output.len > 0);
}

// ============================================================================
// KittyGraphics — high-level protocol API (transmit/display/delete)
// ============================================================================

/// High-level Kitty graphics protocol API.
/// All output goes through a user-provided writer (no stdout/stderr).
pub const KittyGraphics = struct {
    pub const ImageFormat = enum(u8) {
        rgba = 32,
        rgb = 24,
        png = 100,
    };

    pub const ScaleMode = enum { none, contain, cover, fill };

    pub const TransmitOptions = struct {
        image_id: ?u32 = null,
        format: ImageFormat = .png,
        quiet: bool = false,
        chunk_size: usize = 4096,
    };

    pub const DisplayOptions = struct {
        image_id: u32,
        placement_id: ?u32 = null,
        x: ?u32 = null,
        y: ?u32 = null,
        w: ?u32 = null,
        h: ?u32 = null,
        z_index: i32 = 0,
        unicode_placeholder: bool = false,
    };

    pub const DeleteScope = enum { image, placement, all };

    pub const DeleteOptions = struct {
        scope: DeleteScope = .image,
        image_id: ?u32 = null,
        placement_id: ?u32 = null,
    };

    /// Write a single Kitty APC escape sequence.
    /// payload: raw bytes that are base64-encoded into the sequence.
    ///   null  → no semicolon, no payload  (e.g. pure control commands)
    ///   slice → semicolon + base64(slice)  (even if slice is empty)
    pub fn writeApc(params: []const u8, payload: ?[]const u8, writer: anytype) !void {
        try writer.writeAll("\x1b_G");
        try writer.writeAll(params);
        if (payload) |p| {
            try writer.writeByte(';');
            try writeBase64(p, writer);
        }
        try writer.writeAll("\x1b\\");
    }

    /// Transmit image data to the terminal.
    /// Splits into 3-byte-aligned raw chunks (so each chunk's base64 has no
    /// internal padding) and wraps each in an APC sequence.
    /// Returns the image_id used (from options, or 1 if not specified).
    pub fn transmit(allocator: Allocator, data: []const u8, options: TransmitOptions, writer: anytype) !u32 {
        _ = allocator;

        const image_id = options.image_id orelse 1;
        const format_val = @backingInt(options.format);

        // Align to multiples of 3 so each chunk base64-encodes without padding
        // (avoids invalid concatenated base64 across chunk boundaries).
        const aligned = (options.chunk_size / 3) * 3;
        const raw_chunk_size: usize = if (aligned == 0) 3 else aligned;

        const total_chunks: usize = if (data.len == 0)
            1
        else
            (data.len + raw_chunk_size - 1) / raw_chunk_size;

        var offset: usize = 0;
        var chunk_idx: usize = 0;
        while (chunk_idx < total_chunks) : (chunk_idx += 1) {
            const chunk_end = @min(offset + raw_chunk_size, data.len);
            const chunk = data[offset..chunk_end];
            const is_last = (chunk_idx + 1 == total_chunks);
            const m_val: u8 = if (is_last) 0 else 1;

            var params_buf: [128]u8 = undefined;
            const params: []u8 = if (chunk_idx == 0) blk: {
                if (options.quiet) {
                    break :blk try std.fmt.bufPrint(&params_buf, "a=T,f={},i={},m={},q=2", .{ format_val, image_id, m_val });
                } else {
                    break :blk try std.fmt.bufPrint(&params_buf, "a=T,f={},i={},m={}", .{ format_val, image_id, m_val });
                }
            } else blk: {
                break :blk try std.fmt.bufPrint(&params_buf, "m={}", .{m_val});
            };

            try writeApc(params, chunk, writer);
            offset = chunk_end;
        }

        return image_id;
    }

    /// Display a previously transmitted image.
    /// Returns error.InvalidImageId if image_id == 0.
    pub fn display(options: DisplayOptions, writer: anytype) !void {
        if (options.image_id == 0) return error.InvalidImageId;

        var params_buf: [256]u8 = undefined;
        var fbs: std.Io.Writer = .fixed(&params_buf);

        try fbs.writeAll("a=p");
        try fbs.print(",i={}", .{options.image_id});
        if (options.placement_id) |pid| try fbs.print(",p={}", .{pid});
        if (options.x) |x| try fbs.print(",x={}", .{x});
        if (options.y) |y| try fbs.print(",y={}", .{y});
        if (options.w) |w| try fbs.print(",w={}", .{w});
        if (options.h) |h| try fbs.print(",h={}", .{h});
        if (options.z_index != 0) try fbs.print(",z={}", .{options.z_index});
        if (options.unicode_placeholder) try fbs.writeAll(",U=1");

        try writeApc(fbs.buffered(), null, writer);
    }

    /// Delete image(s) from terminal memory.
    /// Returns error.MissingImageId if scope is .image and no image_id given.
    pub fn delete(options: DeleteOptions, writer: anytype) !void {
        var params_buf: [128]u8 = undefined;
        var fbs: std.Io.Writer = .fixed(&params_buf);

        try fbs.writeAll("a=d");
        switch (options.scope) {
            .image => {
                const img_id = options.image_id orelse return error.MissingImageId;
                try fbs.writeAll(",d=I");
                try fbs.print(",i={}", .{img_id});
                if (options.placement_id) |pid| try fbs.print(",p={}", .{pid});
            },
            .placement => {
                try fbs.writeAll(",d=p");
                if (options.placement_id) |pid| try fbs.print(",p={}", .{pid});
                if (options.image_id) |iid| try fbs.print(",i={}", .{iid});
            },
            .all => {
                try fbs.writeAll(",d=A");
            },
        }

        try writeApc(fbs.buffered(), null, writer);
    }

    /// Allocation-free base64 encoder writing directly to the writer.
    fn writeBase64(data: []const u8, writer: anytype) !void {
        const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var i: usize = 0;
        while (i + 3 <= data.len) : (i += 3) {
            const b0 = data[i];
            const b1 = data[i + 1];
            const b2 = data[i + 2];
            const group: [4]u8 = .{
                chars[b0 >> 2],
                chars[((b0 & 3) << 4) | (b1 >> 4)],
                chars[((b1 & 0xf) << 2) | (b2 >> 6)],
                chars[b2 & 0x3f],
            };
            try writer.writeAll(&group);
        }
        const rem = data.len % 3;
        if (rem == 1) {
            const b0 = data[i];
            try writer.writeByte(chars[b0 >> 2]);
            try writer.writeByte(chars[(b0 & 3) << 4]);
            try writer.writeAll("==");
        } else if (rem == 2) {
            const b0 = data[i];
            const b1 = data[i + 1];
            try writer.writeByte(chars[b0 >> 2]);
            try writer.writeByte(chars[((b0 & 3) << 4) | (b1 >> 4)]);
            try writer.writeByte(chars[(b1 & 0xf) << 2]);
            try writer.writeByte('=');
        }
    }
};

// ============================================================================
// KittyImageManager — virtual image lifecycle management
// ============================================================================

/// Manages virtual images transmitted to a Kitty-compatible terminal.
///
/// Virtual images are transmitted once and stored in the terminal's image cache.
/// They can be displayed at multiple positions without re-transmitting the pixel
/// data, which is critical for animations and repeated image use.
///
/// Usage:
/// ```zig
/// var mgr = KittyImageManager.init(allocator);
/// defer mgr.deinit();
///
/// const id = try mgr.store(png_data, .png, &buf_writer);
/// // Display same image at two positions
/// try mgr.place(id, .{ .image_id = id, .x = 0, .y = 0 }, &buf_writer);
/// try mgr.place(id, .{ .image_id = id, .x = 20, .y = 0 }, &buf_writer);
/// // Remove from terminal when done
/// try mgr.evict(id, &buf_writer);
/// ```
pub const KittyImageManager = struct {
    allocator: Allocator,
    /// Set of image IDs currently resident in the terminal's image cache.
    tracked: std.AutoHashMap(u32, void),
    /// Monotonically increasing ID counter; wraps around at u32 max.
    next_id: u32,

    pub fn init(allocator: Allocator) KittyImageManager {
        return .{
            .allocator = allocator,
            .tracked = std.AutoHashMap(u32, void).init(allocator),
            .next_id = 1,
        };
    }

    pub fn deinit(self: *KittyImageManager) void {
        self.tracked.deinit();
    }

    /// Transmit image data to the terminal without displaying it.
    /// Returns the image ID assigned to this image.
    /// The caller must call `evict` (or `evictAll`) when the image is no longer needed.
    pub fn store(
        self: *KittyImageManager,
        data: []const u8,
        format: KittyGraphics.ImageFormat,
        writer: anytype,
    ) !u32 {
        const id = self.next_id;
        self.next_id +%= 1;
        if (self.next_id == 0) self.next_id = 1;

        _ = try KittyGraphics.transmit(self.allocator, data, .{
            .image_id = id,
            .format = format,
            .quiet = true,
        }, writer);

        try self.tracked.put(id, {});
        return id;
    }

    /// Display a previously stored image at the given position.
    /// Returns `error.UnknownImageId` if the ID has not been stored via `store`.
    pub fn place(
        self: *KittyImageManager,
        image_id: u32,
        options: KittyGraphics.DisplayOptions,
        writer: anytype,
    ) !void {
        if (!self.tracked.contains(image_id)) return error.UnknownImageId;
        var opts = options;
        opts.image_id = image_id;
        try KittyGraphics.display(opts, writer);
    }

    /// Remove a single image from the terminal's cache.
    /// No-ops gracefully if the ID is not tracked.
    pub fn evict(
        self: *KittyImageManager,
        image_id: u32,
        writer: anytype,
    ) !void {
        if (self.tracked.remove(image_id)) {
            try KittyGraphics.delete(.{ .scope = .image, .image_id = image_id }, writer);
        }
    }

    /// Remove all tracked images from the terminal's cache in one command.
    pub fn evictAll(self: *KittyImageManager, writer: anytype) !void {
        try KittyGraphics.delete(.{ .scope = .all }, writer);
        self.tracked.clearRetainingCapacity();
    }

    /// Number of images currently tracked (resident in terminal cache).
    pub fn count(self: *const KittyImageManager) usize {
        return self.tracked.count();
    }

    /// Returns true if the given image ID is currently tracked.
    pub fn contains(self: *const KittyImageManager, image_id: u32) bool {
        return self.tracked.contains(image_id);
    }
};
