//! Reads the arguments of a program. Its flags are known at compile time, so a name that is not one
//! of them does not compile, and each value has its type.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const FlagDef = struct {
    /// Without the dashes.
    name: []const u8,
    short: ?u8 = null,
    /// A `bool` is given by its name alone. The others have a value behind it.
    type: Type,
    /// The value when the flag is not given, as somebody would type it.
    default: ?[]const u8 = null,
    help: []const u8 = "",
    /// What stands above it in the help, and above the others of the same group.
    group: []const u8 = "Options",

    pub const Type = enum { bool, string, int, float };
};

const Value = union(FlagDef.Type) {
    bool: bool,
    string: []const u8,
    int: i64,
    float: f64,

    fn parse(value_type: FlagDef.Type, text: []const u8) ?Value {
        return switch (value_type) {
            .bool => if (isOneOf(text, &.{ "true", "1" }))
                .{ .bool = true }
            else if (isOneOf(text, &.{ "false", "0" })) .{ .bool = false } else null,
            .string => .{ .string = text },
            .int => .{ .int = std.fmt.parseInt(i64, text, 10) catch return null },
            .float => .{ .float = std.fmt.parseFloat(f64, text) catch return null },
        };
    }
};

fn isOneOf(text: []const u8, texts: []const []const u8) bool {
    return for (texts) |other| {
        if (std.mem.eql(u8, text, other)) break true;
    } else false;
}

/// What is wrong with the arguments. `{f}` prints it as a sentence, without an end.
pub const Problem = union(enum) {
    none,
    unknown: struct {
        /// As it was given, such as `--jbos=4`.
        arg: []const u8,
        /// The name of the flag that may have been meant.
        suggestion: ?[]const u8 = null,
    },
    /// The flag at the end has no value.
    missing: FlagDef,
    invalid: struct { flag: FlagDef, value: []const u8 },

    pub fn format(self: Problem, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (self) {
            .none => {},
            .unknown => |it| {
                try writer.print("there is no option {s}", .{it.arg});
                if (it.suggestion) |name| try writer.print(". Did you mean --{s}?", .{name});
            },
            .missing => |flag| try writer.print("--{s} needs a value", .{flag.name}),
            .invalid => |it| {
                const expected = switch (it.flag.type) {
                    .bool => "true or false",
                    .int => "a whole number",
                    .float => "a number",
                    .string => "a text",
                };
                try writer.print("--{s} needs {s}", .{ it.flag.name, expected });
                try writer.print(", not \"{s}\"", .{it.value});
            },
        }
    }
};

pub const Error = error{
    /// `problem` says what is wrong.
    InvalidArgument,
} || Allocator.Error;

pub fn Parser(comptime flags: []const FlagDef) type {
    comptime check(flags);
    return struct {
        gpa: Allocator,
        given: std.ArrayList(Given) = .empty,
        /// The words, which are no flags and no values of one. Behind `--` are only words.
        positional: std.ArrayList([]const u8) = .empty,
        /// How many words stand before a `--`.
        dashes: ?usize = null,
        problem: Problem = .none,

        const Given = struct { flag: usize, value: Value };
        const ThisParser = @This();

        pub fn init(gpa: Allocator) ThisParser {
            return .{ .gpa = gpa };
        }

        pub fn deinit(self: *ThisParser) void {
            self.given.deinit(self.gpa);
            self.positional.deinit(self.gpa);
        }

        /// Reads all arguments, without the name of the program. Texts are not copied.
        pub fn parse(self: *ThisParser, args: []const []const u8) Error!void {
            var rest = try self.skipFlags(args);
            while (rest.len > 0) {
                if (std.mem.eql(u8, rest[0], "--")) {
                    self.dashes = self.positional.items.len;
                    return self.positional.appendSlice(self.gpa, rest[1..]);
                }
                try self.positional.append(self.gpa, rest[0]);
                rest = try self.skipFlags(rest[1..]);
            }
        }

        /// Reads the flags before the first word, and returns what follows, such as a command with
        /// flags of its own.
        pub fn parseFlags(self: *ThisParser, args: []const []const u8) Error![]const []const u8 {
            const rest = try self.skipFlags(args);
            const has_dashes = rest.len > 0 and std.mem.eql(u8, rest[0], "--");
            return rest[@intFromBool(has_dashes)..];
        }

        /// True if a switch is given, or the value of another flag. Without a default, that is null
        /// if it is not given. The last one counts.
        pub fn get(self: *const ThisParser, comptime name: []const u8) Result(name) {
            const index = comptime indexOf(flags, name);
            var count = self.given.items.len;
            while (count > 0) : (count -= 1) {
                const one = self.given.items[count - 1];
                if (one.flag == index) return @field(one.value, @tagName(flags[index].type));
            }
            return comptime defaultOf(flags[index]);
        }

        /// Each value of a flag that can be given several times.
        pub fn all(self: *const ThisParser, comptime name: []const u8) Values(name) {
            return .{ .rest = self.given.items };
        }

        fn Values(comptime name: []const u8) type {
            const index = indexOf(flags, name);
            const field = @tagName(flags[index].type);
            return struct {
                rest: []const Given,

                pub fn next(self: *@This()) ?@FieldType(Value, field) {
                    while (self.rest.len > 0) {
                        const one = self.rest[0];
                        self.rest = self.rest[1..];
                        if (one.flag == index) return @field(one.value, field);
                    }
                    return null;
                }
            };
        }

        fn Result(comptime name: []const u8) type {
            return @TypeOf(defaultOf(flags[indexOf(flags, name)]));
        }

        fn find(name: []const u8) ?usize {
            return for (flags, 0..) |flag, index| {
                if (std.mem.eql(u8, flag.name, name)) break index;
            } else null;
        }

        fn findShort(letter: u8) ?usize {
            return for (flags, 0..) |flag, index| {
                if (flag.short == letter) break index;
            } else null;
        }

        /// A dash alone is a word, and so is a negative number if no flag is a digit.
        fn isFlag(arg: []const u8) bool {
            if (arg.len < 2 or arg[0] != '-' or std.mem.eql(u8, arg, "--")) return false;
            const is_number = std.ascii.isDigit(arg[1]) or arg[1] == '.';
            return !is_number or findShort(arg[1]) != null;
        }

        fn skipFlags(self: *ThisParser, args: []const []const u8) Error![]const []const u8 {
            var rest = args;
            while (rest.len > 0 and isFlag(rest[0])) {
                const next = if (rest.len > 1) rest[1] else null;
                const has_used_next = try self.readFlag(rest[0], next);
                rest = rest[if (has_used_next) 2 else 1..];
            }
            return rest;
        }

        /// Returns whether `next` is the value.
        fn readFlag(self: *ThisParser, arg: []const u8, next: ?[]const u8) Error!bool {
            if (std.mem.cutPrefix(u8, arg, "--")) |long| {
                const name, const value: ?[]const u8 =
                    std.mem.cutScalar(u8, long, '=') orelse .{ long, null };
                const index = find(name) orelse {
                    var names: [flags.len][]const u8 = undefined;
                    for (&names, flags) |*other, flag| other.* = flag.name;
                    return self.fail(.{ .unknown = .{
                        .arg = arg,
                        .suggestion = closest(name, &names),
                    } });
                };
                if (value == null and flags[index].type == .bool) {
                    return self.keep(index, "true", false);
                }
                return self.keep(index, value orelse next, value == null);
            }
            for (arg[1..], 2..) |letter, end| {
                const index = findShort(letter) orelse {
                    return self.fail(.{ .unknown = .{ .arg = arg } });
                };
                if (flags[index].type == .bool) {
                    _ = try self.keep(index, "true", false);
                } else if (end < arg.len) {
                    return self.keep(index, arg[end..], false);
                } else {
                    return self.keep(index, next, true);
                }
            }
            return false;
        }

        fn keep(self: *ThisParser, index: usize, text: ?[]const u8, is_next: bool) Error!bool {
            const flag = flags[index];
            const given = text orelse return self.fail(.{ .missing = flag });
            const value = Value.parse(flag.type, given) orelse {
                return self.fail(.{ .invalid = .{ .flag = flag, .value = given } });
            };
            try self.given.append(self.gpa, .{ .flag = index, .value = value });
            return is_next;
        }

        fn fail(self: *ThisParser, problem: Problem) error{InvalidArgument} {
            self.problem = problem;
            return error.InvalidArgument;
        }

        /// Lists the flags, each group below its name.
        pub fn writeHelp(writer: *std.Io.Writer) std.Io.Writer.Error!void {
            for (flags, 0..) |first, index| {
                const is_known = for (flags[0..index]) |flag| {
                    if (std.mem.eql(u8, flag.group, first.group)) break true;
                } else false;
                if (is_known) continue;
                try writer.print("{s}:\n", .{first.group});
                for (flags[index..]) |flag| {
                    if (std.mem.eql(u8, flag.group, first.group)) try writeFlag(writer, flag);
                }
                try writer.writeByte('\n');
            }
        }
    };
}

fn indexOf(comptime flags: []const FlagDef, comptime name: []const u8) usize {
    // For a function that asks for all of them, one by one
    @setEvalBranchQuota(1_000 + flags.len * flags.len * 100);
    return for (flags, 0..) |flag, index| {
        if (std.mem.eql(u8, flag.name, name)) break index;
    } else @compileError("there is no flag " ++ name);
}

fn writeFlag(writer: *std.Io.Writer, flag: FlagDef) std.Io.Writer.Error!void {
    try writer.writeAll("  ");
    if (flag.short) |letter| try writer.print("-{c}, ", .{letter}) else try writer.writeAll("    ");
    try writer.print("--{s}", .{flag.name});
    if (flag.type != .bool) try writer.print(" <{t}>", .{flag.type});
    if (flag.help.len > 0) try writer.print("\n      {s}", .{flag.help});
    if (flag.default) |text| try writer.print(" [default: {s}]", .{text});
    try writer.writeByte('\n');
}

/// Finds mistakes of the program, and does not compile then.
fn check(comptime flags: []const FlagDef) void {
    @setEvalBranchQuota(1_000 + flags.len * flags.len * 100);
    for (flags, 0..) |flag, index| {
        const is_wrong = flag.name.len == 0 or flag.name[0] == '-' or
            std.mem.findScalar(u8, flag.name, '=') != null;
        if (is_wrong) @compileError("no name for a flag: \"" ++ flag.name ++ "\"");
        for (flags[0..index]) |other| {
            if (std.mem.eql(u8, flag.name, other.name) or
                (flag.short != null and flag.short == other.short))
                @compileError("--" ++ flag.name ++ " is there twice, or its letter is");
        }
        _ = defaultOf(flag);
    }
}

/// What `get` returns when the flag is not given.
fn defaultOf(comptime flag: FlagDef) Default(flag) {
    const text = flag.default orelse return if (flag.type == .bool) false else null;
    const value = comptime Value.parse(flag.type, text) orelse
        @compileError("the default of --" ++ flag.name ++ " is not of its type");
    return @field(value, @tagName(flag.type));
}

fn Default(comptime flag: FlagDef) type {
    const T = @FieldType(Value, @tagName(flag.type));
    return if (flag.type == .bool or flag.default != null) T else ?T;
}

/// The one of `names` that somebody may have meant who has typed `text`. At most three letters are
/// another or in another place, and no more than half of them.
pub fn closest(text: []const u8, names: []const []const u8) ?[]const u8 {
    var best: ?[]const u8 = null;
    var least: usize = 4;
    for (names) |name| {
        const count = distance(text, name);
        if (count >= least or count * 2 > @max(text.len, name.len)) continue;
        best = name;
        least = count;
    }
    return best;
}

/// How many letters have to be added, taken out, changed, or swapped with the next one to get from
/// one name to the other. Names that are too long to be typed have nothing in common.
pub fn distance(a: []const u8, b: []const u8) usize {
    const length_max = 64;
    if (a.len > length_max or b.len > length_max) return @max(a.len, b.len);
    // For the first letters of `a`, one less, and two less: how far they are from those of `b`.
    var rows: [3][length_max + 1]usize = undefined;
    for (0..b.len + 1) |j| rows[0][j] = j;
    for (a, 1..) |letter, i| {
        const row = &rows[i % 3];
        const before = &rows[(i - 1) % 3];
        row[0] = i;
        for (b, 1..) |other, j| {
            const change = before[j - 1] + @intFromBool(letter != other);
            row[j] = @min(change, before[j] + 1, row[j - 1] + 1);
            if (i < 2 or j < 2 or letter != b[j - 2] or other != a[i - 2]) continue;
            row[j] = @min(row[j], rows[(i - 2) % 3][j - 2] + 1);
        }
    }
    return rows[a.len % 3][b.len];
}

const testing = std.testing;

const test_flags = [_]FlagDef{
    .{ .name = "verbose", .short = 'v', .type = .bool, .help = "Say more" },
    .{ .name = "color", .type = .bool, .default = "true", .group = "Output" },
    .{ .name = "jobs", .short = 'j', .type = .int, .help = "How many at once", .default = "4" },
    .{ .name = "limit", .type = .int },
    .{ .name = "out", .short = 'o', .type = .string, .help = "Where to", .group = "Output" },
    .{ .name = "ratio", .short = 'r', .type = .float },
};

/// Writes all that the parser has found in the arguments, or what is wrong with them.
fn expectParsed(expected: []const u8, args: []const []const u8) !void {
    var parser: Parser(&test_flags) = .init(testing.allocator);
    defer parser.deinit();
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();
    const out = &output.writer;
    if (parser.parse(args)) {
        if (parser.get("verbose")) try out.writeAll("verbose ");
        if (!parser.get("color")) try out.writeAll("plain ");
        if (parser.get("jobs") != 4) try out.print("jobs={d} ", .{parser.get("jobs")});
        if (parser.get("limit")) |limit| try out.print("limit={d} ", .{limit});
        var outs = parser.all("out");
        while (outs.next()) |path| try out.print("out={s} ", .{path});
        if (parser.get("ratio")) |ratio| try out.print("ratio={d} ", .{ratio});
        for (parser.positional.items, 0..) |word, index| {
            if (parser.dashes == index) try out.writeAll("| ");
            try out.print("{s} ", .{word});
        }
    } else |err| {
        try testing.expectEqual(error.InvalidArgument, err);
        try out.print("{f}", .{parser.problem});
    }
    try testing.expectEqualStrings(expected, std.mem.trimEnd(u8, output.written(), " "));
}

test "Parser" {
    const cases = [_]struct { []const u8, []const []const u8 }{
        .{ "", &.{} },
        // A value behind a space, a sign, or the letter itself.
        .{ "jobs=8", &.{ "--jobs", "8" } },
        .{ "jobs=8", &.{"--jobs=8"} },
        .{ "jobs=8", &.{ "-j", "8" } },
        .{ "jobs=8 a", &.{ "-j8", "a" } },
        .{ "out=a=b out=", &.{ "--out=a=b", "--out=" } },
        .{ "jobs=-1 limit=-2 ratio=-0.5", &.{ "-j", "-1", "--limit=-2", "-r-.5" } },
        // Switches, also several in one.
        .{ "verbose", &.{"--verbose"} },
        .{ "verbose jobs=2", &.{"-vj2"} },
        .{ "verbose jobs=2 a", &.{ "-vj", "2", "a" } },
        .{ "verbose plain", &.{ "--verbose=1", "--color=false" } },
        .{ "", &.{ "-v", "--verbose=0", "--color=true" } },
        // The last one counts, and the others are not lost.
        .{ "jobs=3 out=a out=b", &.{ "-o", "a", "-j2", "-ob", "-j3" } },
        // Words, which may look like flags.
        .{ "verbose a - b", &.{ "a", "-v", "-", "b" } },
        .{ "-1 -.5", &.{ "-1", "-.5" } },
        .{ "a | -v -- b", &.{ "a", "--", "-v", "--", "b" } },
        .{ "| b", &.{ "--", "b" } },
        .{ "out=--", &.{ "-o", "--" } },
        // What is wrong.
        .{ "there is no option --jbos=4. Did you mean --jobs?", &.{"--jbos=4"} },
        .{ "there is no option --verb. Did you mean --verbose?", &.{"--verb"} },
        .{ "there is no option --quiet", &.{ "-v", "--quiet" } },
        .{ "there is no option -vx", &.{ "-vx", "--wrong" } },
        .{ "--jobs needs a value", &.{ "a", "-vj" } },
        .{ "--out needs a value", &.{"--out"} },
        .{ "--jobs needs a whole number, not \"many\"", &.{ "--jobs", "many" } },
        .{ "--ratio needs a number, not \"\"", &.{"--ratio="} },
        .{ "--verbose needs true or false, not \"yes\"", &.{"--verbose=yes"} },
    };
    for (cases) |case| try expectParsed(case[0], case[1]);
}

const many_flags = many: {
    @setEvalBranchQuota(100_000);
    var flags: [100]FlagDef = undefined;
    for (&flags, 0..) |*flag, index| {
        const name = std.fmt.comptimePrint("one-of-many-{d}", .{index});
        flag.* = .{ .name = name, .type = .int };
    }
    break :many flags;
};

test "Parser: a program can have many flags" {
    var parser: Parser(&many_flags) = .init(testing.allocator);
    defer parser.deinit();
    try parser.parse(&.{"--one-of-many-99=7"});
    inline for (many_flags, 0..) |flag, index| {
        try testing.expectEqual(if (index == 99) 7 else null, parser.get(flag.name));
    }
}

test "Parser.parseFlags" {
    const cases = [_]struct { usize, []const []const u8 }{
        .{ 0, &.{} },
        .{ 0, &.{"-v"} },
        .{ 2, &.{ "-v", "-j", "2", "add", "-j=x" } },
        .{ 1, &.{ "-v", "--", "-v" } },
        .{ 2, &.{ "--", "--", "-v" } },
    };
    for (cases) |case| {
        const count, const args = case;
        var parser: Parser(&test_flags) = .init(testing.allocator);
        defer parser.deinit();
        const rest = try parser.parseFlags(args);
        try testing.expectEqual(count, rest.len);
        try testing.expectEqual(args[args.len - count ..].ptr, rest.ptr);
        try testing.expectEqual(0, parser.positional.items.len);
    }
}

test "Parser: a digit can be a flag" {
    const flags = [_]FlagDef{.{ .name = "one", .short = '1', .type = .bool }};
    var parser: Parser(&flags) = .init(testing.allocator);
    defer parser.deinit();
    try parser.parse(&.{ "-1", "-2" });
    try testing.expect(parser.get("one"));
    try testing.expectEqualStrings("-2", parser.positional.items[0]);
}

test "Parser.writeHelp" {
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();
    try Parser(&test_flags).writeHelp(&output.writer);
    try testing.expectEqualStrings(
        \\Options:
        \\  -v, --verbose
        \\      Say more
        \\  -j, --jobs <int>
        \\      How many at once [default: 4]
        \\      --limit <int>
        \\  -r, --ratio <float>
        \\
        \\Output:
        \\      --color [default: true]
        \\  -o, --out <string>
        \\      Where to
        \\
        \\
    , output.written());
    output.clearRetainingCapacity();
    try Parser(&.{}).writeHelp(&output.writer);
    try testing.expectEqualStrings("", output.written());
}

test distance {
    const long: [65]u8 = @splat('a');
    const cases = [_]struct { []const u8, []const u8, usize }{
        .{ "", "", 0 },              .{ "run", "run", 0 },         .{ "", "run", 3 },
        .{ "helo", "hello", 1 },     .{ "hallo", "hello", 1 },     .{ "rnu", "run", 1 },
        .{ "kitten", "sitting", 3 }, .{ "verison", "version", 1 }, .{ long[0..64], long[0..63], 1 },
        .{ &long, long[0..64], 65 },
    };
    for (cases) |case| {
        try testing.expectEqual(case[2], distance(case[0], case[1]));
        try testing.expectEqual(case[2], distance(case[1], case[0]));
    }
}

test closest {
    const names = [_][]const u8{ "add", "list", "last", "remove" };
    const cases = [_]struct { []const u8, ?[]const u8 }{
        .{ "lsit", "list" }, .{ "lest", "list" }, .{ "laste", "last" }, .{ "rem", "remove" },
        .{ "re", null },     .{ "ad", "add" },    .{ "a", null },       .{ "", null },
        .{ "xyz", null },    .{ "list", "list" },
    };
    for (cases) |case| {
        const found = closest(case[0], &names) orelse "";
        try testing.expectEqualStrings(case[1] orelse "", found);
    }
    try testing.expectEqual(null, closest("list", &.{}));
}
