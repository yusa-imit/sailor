//! `Theme`: styles by what they are for.

const std = @import("std");
const Color = @import("../color.zig").Color;
const Style = @import("../color.zig").Style;

/// Styles by what they are for. `var mine: Theme = .nord;` is a start for one of your own.
pub const Theme = struct {
    /// The text and what is behind it.
    text: Style,
    primary: Style,
    secondary: Style,
    success: Style,
    warning: Style,
    err: Style,
    info: Style,
    muted: Style,
    border: Style,
    /// What is selected in a list.
    selection: Style,

    /// With the colors that the terminal has.
    pub const dark: Theme = .of(.{
        .background = .reset,
        .text = .reset,
        .primary = .bright_blue,
        .secondary = .bright_cyan,
        .success = .bright_green,
        .warning = .bright_yellow,
        .err = .bright_red,
        .info = .bright_blue,
        .muted = .bright_black,
        .border = .white,
        .selection = .{ .black, .bright_blue },
    });
    /// With the colors that the terminal has, for a light background.
    pub const light: Theme = .of(.{
        .background = .white,
        .text = .black,
        .primary = .blue,
        .secondary = .cyan,
        .success = .green,
        .warning = .yellow,
        .err = .red,
        .info = .blue,
        .muted = .bright_black,
        .border = .black,
        .selection = .{ .white, .blue },
    });
    /// https://www.nordtheme.com
    pub const nord: Theme = .of(.{
        .background = .hex(0x2e3440),
        .text = .hex(0xd8dee9),
        .primary = .hex(0x88c0d0),
        .secondary = .hex(0x81a1c1),
        .success = .hex(0xa3be8c),
        .warning = .hex(0xebcb8b),
        .err = .hex(0xbf616a),
        .info = .hex(0x88c0d0),
        .muted = .hex(0x4c566a),
        .border = .hex(0x434c5e),
        .selection = .{ .hex(0x2e3440), .hex(0x88c0d0) },
    });
    /// https://draculatheme.com
    pub const dracula: Theme = .of(.{
        .background = .hex(0x282a36),
        .text = .hex(0xf8f8f2),
        .primary = .hex(0xbd93f9),
        .secondary = .hex(0x8be9fd),
        .success = .hex(0x50fa7b),
        .warning = .hex(0xf1fa8c),
        .err = .hex(0xff5555),
        .info = .hex(0x8be9fd),
        .muted = .hex(0x6272a4),
        .border = .hex(0x44475a),
        .selection = .{ .hex(0xf8f8f2), .hex(0x44475a) },
    });
    /// https://github.com/morhetz/gruvbox
    pub const gruvbox: Theme = .of(.{
        .background = .hex(0x282828),
        .text = .hex(0xebdbb2),
        .primary = .hex(0xfbb86c),
        .secondary = .hex(0x8ec07c),
        .success = .hex(0xb8bb26),
        .warning = .hex(0xfabd2f),
        .err = .hex(0xfb4934),
        .info = .hex(0x83a598),
        .muted = .hex(0x928374),
        .border = .hex(0x504945),
        .selection = .{ .hex(0xebdbb2), .hex(0x504945) },
    });
    /// https://ethanschoonover.com/solarized
    pub const solarized_dark: Theme = .of(.{
        .background = .hex(0x002b36),
        .text = .hex(0x839496),
        .primary = .hex(0x268bd2),
        .secondary = .hex(0x2aa198),
        .success = .hex(0x859900),
        .warning = .hex(0xb58900),
        .err = .hex(0xdc322f),
        .info = .hex(0x268bd2),
        .muted = .hex(0x586e75),
        .border = .hex(0x073642),
        .selection = .{ .hex(0x93a1a1), .hex(0x073642) },
    });
    /// In the themes with a high contrast, each text has 7 to 1, which is AAA in WCAG.
    pub const high_contrast_dark: Theme = .of(.{
        .background = .hex(0x000000),
        .text = .hex(0xffffff),
        .primary = .hex(0x64c8ff),
        .secondary = .hex(0x64ffff),
        .success = .hex(0x64ff64),
        .warning = .hex(0xffff64),
        .err = .hex(0xff6464),
        .info = .hex(0xc8c8ff),
        .muted = .hex(0xb4b4b4),
        .border = .hex(0xc8c8c8),
        .selection = .{ .hex(0x000000), .hex(0x64c8ff) },
    });
    pub const high_contrast_light: Theme = .of(.{
        .background = .hex(0xffffff),
        .text = .hex(0x000000),
        .primary = .hex(0x003296),
        .secondary = .hex(0x005a8c),
        .success = .hex(0x006400),
        .warning = .hex(0x645000),
        .err = .hex(0xb40000),
        .info = .hex(0x00468c),
        .muted = .hex(0x575757),
        .border = .hex(0x505050),
        .selection = .{ .hex(0xffffff), .hex(0x003296) },
    });
    pub const high_contrast_amber: Theme = .of(.{
        .background = .hex(0x000000),
        .text = .hex(0xffc800),
        .primary = .hex(0xffdc50),
        .secondary = .hex(0xffb400),
        .success = .hex(0xc8ff64),
        .warning = .hex(0xff9600),
        .err = .hex(0xff6464),
        .info = .hex(0xc8c864),
        .muted = .hex(0xb49650),
        .border = .hex(0xc8a050),
        .selection = .{ .hex(0x000000), .hex(0xffb400) },
    });
    pub const high_contrast_green: Theme = .of(.{
        .background = .hex(0x000000),
        .text = .hex(0x64ff64),
        .primary = .hex(0x96ff96),
        .secondary = .hex(0x64ffc8),
        .success = .hex(0x78ff78),
        .warning = .hex(0xffff64),
        .err = .hex(0xff6464),
        .info = .hex(0x96ffff),
        .muted = .hex(0x50c850),
        .border = .hex(0x64dc64),
        .selection = .{ .hex(0x000000), .hex(0x64c864) },
    });

    /// The theme with that name, for a setting: "nord", or "solarized-dark" with `-` or `_`.
    pub fn named(name: []const u8) ?Theme {
        inline for (names) |one| {
            if (one.len == name.len) {
                for (one, name) |expected, actual| {
                    if (expected != if (actual == '-') '_' else actual) break;
                } else return @field(Theme, one);
            }
        }
        return null;
    }

    const names = [_][]const u8{
        "dark",
        "light",
        "nord",
        "dracula",
        "gruvbox",
        "solarized_dark",
        "high_contrast_dark",
        "high_contrast_light",
        "high_contrast_amber",
        "high_contrast_green",
    };

    const Colors = struct {
        background: Color,
        text: Color,
        primary: Color,
        secondary: Color,
        success: Color,
        warning: Color,
        err: Color,
        info: Color,
        muted: Color,
        border: Color,
        /// The text and what is behind it.
        selection: [2]Color,
    };

    fn of(colors: Colors) Theme {
        return .{
            .text = .{ .fg = colors.text, .bg = colors.background },
            .primary = .{ .fg = colors.primary, .bold = true },
            .secondary = .{ .fg = colors.secondary },
            .success = .{ .fg = colors.success, .bold = true },
            .warning = .{ .fg = colors.warning, .bold = true },
            .err = .{ .fg = colors.err, .bold = true },
            .info = .{ .fg = colors.info },
            .muted = .{ .fg = colors.muted },
            .border = .{ .fg = colors.border },
            .selection = .{ .fg = colors.selection[0], .bg = colors.selection[1] },
        };
    }
};

test "Theme.named" {
    for (Theme.names) |name| try std.testing.expect(Theme.named(name) != null);
    // All that are there have a name.
    comptime var count = 0;
    inline for (@typeInfo(Theme).@"struct".decl_names) |name| {
        if (@TypeOf(@field(Theme, name)) == Theme) count += 1;
    }
    try std.testing.expectEqual(count, Theme.names.len);

    try std.testing.expectEqual(Theme.nord, Theme.named("nord"));
    try std.testing.expectEqual(Theme.solarized_dark, Theme.named("solarized-dark"));
    for ([_][]const u8{ "", "Nord", "nor", "nords" }) |name| {
        try std.testing.expectEqual(null, Theme.named(name));
    }
}

test "the themes with a high contrast have 7 to 1" {
    inline for (.{
        Theme.high_contrast_dark,
        Theme.high_contrast_light,
        Theme.high_contrast_amber,
        Theme.high_contrast_green,
    }) |theme| {
        inline for (@typeInfo(Theme).@"struct".field_names) |name| {
            const style: Style = @field(theme, name);
            const ratio = contrast(style.fg.?.rgb, (style.bg orelse theme.text.bg.?).rgb);
            errdefer std.log.err("{s}: {d:.2}", .{ name, ratio });
            try std.testing.expect(ratio >= 7);
        }
    }
}

/// https://www.w3.org/TR/WCAG22/#dfn-contrast-ratio
fn contrast(a: Color.Rgb, b: Color.Rgb) f64 {
    const light = @max(luminance(a), luminance(b));
    const dark = @min(luminance(a), luminance(b));
    return (light + 0.05) / (dark + 0.05);
}

fn luminance(color: Color.Rgb) f64 {
    var sum: f64 = 0;
    for ([_]u8{ color.r, color.g, color.b }, [_]f64{ 0.2126, 0.7152, 0.0722 }) |value, weight| {
        const part = @as(f64, @floatFromInt(value)) / 255;
        const is_dark = part <= 0.04045;
        const light = std.math.pow(f64, (part + 0.055) / 1.055, 2.4);
        const linear = if (is_dark) part / 12.92 else light;
        sum += weight * linear;
    }
    return sum;
}
