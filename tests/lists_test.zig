//! Pictures of the widgets with one entry in each row, and of `Tabs`.

const std = @import("std");
const sailor = @import("sailor");
const widgets = sailor.tui.widgets;
const List = widgets.List;
const Table = widgets.Table;
const Tree = widgets.Tree;
const KeyValueViewer = widgets.KeyValueViewer;
const Select = widgets.Select;
const RadioGroup = widgets.RadioGroup;
const Checkbox = widgets.Checkbox;
const CheckboxGroup = widgets.CheckboxGroup;
const Menu = widgets.Menu;
const Tabs = widgets.Tabs;
const pictures = @import("pictures.zig");
const expectDrawn = pictures.expectDrawn;
const expectStyles = pictures.expectStyles;

const fruits: []const []const u8 = &.{ "apple", "banana", "cherry", "date", "elder", "fig" };

test "list" {
    try expectDrawn(List{ .items = fruits[0..3] },
        \\..apple...
        \\..banana..
        \\..cherry..
        \\..........
    );
    try expectDrawn(List{ .items = fruits[0..3], .selected = 1 },
        \\..apple...
        \\> banana  
        \\..cherry..
        \\..........
    );
    try expectDrawn(List{ .items = fruits[0..3], .selected = 1, .block = .{ .title = "fruit" } },
        \\┌─fruit──┐
        \\│..apple.│
        \\│> banana│
        \\└────────┘
    );
    try expectDrawn(List{ .items = fruits, .selected = 1 },
        \\..appl
        \\> bana
        \\..cher
    );
    try expectDrawn(List{ .items = fruits[0..2], .selected = 0, .highlight_symbol = "" },
        \\apple     
        \\banana....
    );
    try expectDrawn(List{ .items = &.{} },
        \\..........
        \\..........
    );
}

test "list: which rows are shown" {
    try expectDrawn(List{ .items = fruits, .offset = 2 },
        \\..cherry..
        \\..date....
        \\..elder...
    );
    // The selected one is always among them.
    try expectDrawn(List{ .items = fruits, .offset = 2, .selected = 2 },
        \\> cherry  
        \\..date....
        \\..elder...
    );
    try expectDrawn(List{ .items = fruits, .offset = 2, .selected = 0 },
        \\> apple   
        \\..banana..
        \\..cherry..
    );
    try expectDrawn(List{ .items = fruits, .offset = 2, .selected = 5 },
        \\..date....
        \\..elder...
        \\> fig     
    );
    try expectDrawn(List{ .items = fruits, .selected = 3 },
        \\> date    
    );
    // No row is empty while there are more.
    try expectDrawn(List{ .items = fruits, .offset = 5 },
        \\..date....
        \\..elder...
        \\..fig.....
    );
    try expectDrawn(List{ .items = fruits, .offset = std.math.maxInt(usize) },
        \\..date....
        \\..elder...
        \\..fig.....
    );
    try expectDrawn(List{ .items = fruits, .offset = 1, .selected = 6 },
        \\..banana..
        \\..cherry..
        \\..date....
    );
}

test "list: styles" {
    try expectStyles(List{
        .items = fruits[0..2],
        .selected = 1,
        .item_style = .{ .fg = .red },
        .selected_style = .{ .reverse = true },
    }, &.{ .{ 'i', .{ .fg = .red } }, .{ 's', .{ .reverse = true } } },
        \\..iiiii...
        \\ssssssssss
        \\..........
    );
}

test "list: characters of two cells" {
    try expectDrawn(List{
        .items = &.{ "사과", "배 pear", "포도송이" },
        .selected = 1,
        .highlight_symbol = "▶ ",
    },
        \\..사과...
        \\▶ 배 pear
        \\..포도송.
    );
    try expectDrawn(List{ .items = &.{ "사과", "배" }, .selected = 1, .highlight_symbol = "가" },
        \\..사과...
        \\가배     
    );
    // Letters with their marks, as macOS writes the names of files.
    try expectDrawn(List{ .items = &.{
        "\u{1112}\u{1161}\u{11ab}\u{1100}\u{1173}\u{11af}.txt",
        "cafe\u{301}!",
        "か\u{3099}き",
    } },
        \\..한글.txt
        \\..café!...
        \\..がき....
    );
    // A tab and a line end are a space.
    try expectDrawn(List{ .items = &.{"a\tb\nc\r"} },
        \\..a b c..
    );
}

test "table" {
    const files: Table = .{
        .columns = &.{
            .{ .title = "name" },
            .{ .title = "size", .width = .{ .fixed = 6 }, .alignment = .right },
            .{ .title = "type", .width = .{ .percentage = 25 }, .alignment = .center },
        },
        .rows = &.{
            &.{ "main.zig", "12", "zig" },
            &.{ "a long name.txt", "1234567", "text" },
            &.{"empty"},
            &.{ "last", "1", "x", "more" },
        },
    };
    try expectDrawn(files,
        \\name         size  type 
        \\main.zig       12  zig  
        \\a long nam 123456  text 
        \\empty                   
        \\last            1   x   
        \\........................
    );
    try expectDrawn(files,
        \\name                     size    type   
        \\main.zig                   12    zig    
        \\a long name.txt        123456    text   
        \\empty                                   
        \\last                        1     x     
    );
    try expectDrawn(files,
        \\n   size typ
        \\m     12 zig
        \\a 123456 tex
        \\e           
        \\l      1  x 
    );
    try expectDrawn(files,
        \\n s 
        \\m 1 
        \\a 1 
    );
    var selected = files;
    selected.selected = 2;
    selected.block = .{ .title = "files" };
    try expectDrawn(selected,
        \\┌─files────────────────┐
        \\│name        size type │
        \\│main.zig      12  zig │
        \\│a long na 123456 text │
        \\│empty                 │
        \\│last           1   x  │
        \\└──────────────────────┘
    );
    try expectDrawn(selected,
        \\┌─files────────────────┐
        \\│name        size type │
        \\│a long na 123456 text │
        \\│empty                 │
        \\└──────────────────────┘
    );
    try expectDrawn(selected,
        \\┌─files────────────────┐
        \\│name        size type │
        \\└──────────────────────┘
    );
    try expectDrawn(Table{ .columns = &.{}, .rows = &.{&.{"a"}} },
        \\          
        \\          
        \\..........
    );
}

test "table: the width of columns" {
    const row: []const []const u8 = &.{ "aaaaaaaa", "bbbbbbbb", "cccccccc" };
    // What is left goes to those with a smallest width, in equal parts.
    try expectDrawn(Table{ .column_spacing = 1, .rows = &.{row}, .columns = &.{
        .{ .title = "one" },
        .{ .title = "two" },
        .{ .title = "three" },
    } },
        \\one    two    three 
        \\aaaaaa bbbbbb cccccc
    );
    try expectDrawn(Table{ .column_spacing = 0, .rows = &.{row}, .columns = &.{
        .{ .title = "one", .width = .{ .min = 7 } },
        .{ .title = "two", .width = .{ .fixed = 3 } },
        .{ .title = "three", .width = .{ .min = 2 } },
    } },
        \\one        twothree 
        \\aaaaaaaa   bbbcccccc
    );
    // The first ones come first if there is too little.
    try expectDrawn(Table{ .column_spacing = 2, .rows = &.{row}, .columns = &.{
        .{ .title = "one", .width = .{ .percentage = 50 } },
        .{ .title = "two", .width = .{ .percentage = 200 } },
        .{ .title = "three", .width = .{ .fixed = 3 } },
    } },
        \\one         two     
        \\aaaaaaaa    bbbbbb  
    );
    try expectDrawn(Table{ .column_spacing = 60000, .rows = &.{row}, .columns = &.{
        .{ .title = "one" },
        .{ .title = "two" },
        .{ .title = "three" },
    } },
        \\         
        \\         
    );
}

test "table: more columns than it can show" {
    const column: widgets.Table.Column = .{ .title = "ab", .width = .{ .fixed = 1 } };
    const columns: [70]widgets.Table.Column = @splat(column);
    try expectDrawn(Table{ .columns = &columns, .rows = &.{}, .column_spacing = 0 },
        \\aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa      
    );
}

test "table: styles" {
    try expectStyles(Table{
        .columns = &.{ .{ .title = "a" }, .{ .title = "b" } },
        .rows = &.{ &.{ "1", "2" }, &.{ "3", "4" } },
        .selected = 1,
        .header_style = .{ .bold = true },
        .row_style = .{ .fg = .red },
        .selected_style = .{ .reverse = true },
    }, &.{
        .{ 'h', .{ .bold = true } },
        .{ 'r', .{ .fg = .red } },
        .{ 's', .{ .reverse = true } },
    },
        \\hhhhhhhhhhhh
        \\rrrrrrrrrrrr
        \\ssssssssssss
        \\............
    );
}

test "table: characters of two cells" {
    try expectDrawn(Table{
        .columns = &.{
            .{ .title = "이름", .width = .{ .fixed = 6 } },
            .{ .title = "값", .width = .{ .fixed = 5 }, .alignment = .right },
        },
        .rows = &.{ &.{ "홍길동전", "십" }, &.{ "é", "12" } },
    },
        \\이름      값
        \\홍길동    십
        \\é         12
    );
}

test "tree" {
    const folders: []const widgets.Tree.Node = &.{
        .{ .label = "src", .children = &.{
            .{ .label = "tui", .children = &.{ .{ .label = "a.zig" }, .{ .label = "b.zig" } } },
            .{ .label = "cli", .expanded = false, .children = &.{.{ .label = "hidden" }} },
            .{ .label = "main.zig" },
        } },
        .{ .label = "README" },
    };
    try std.testing.expectEqual(7, (Tree{ .nodes = folders }).visibleCount());
    try expectDrawn(Tree{ .nodes = folders },
        \\..▼ src.........
        \\....▼ tui.......
        \\......  a.zig...
        \\......  b.zig...
        \\....▶ cli.......
        \\....  main.zig..
        \\..  README......
        \\................
    );
    try expectDrawn(Tree{ .nodes = folders, .selected = 5, .block = .{} },
        \\┌──────────────┐
        \\│......  b.zig.│
        \\│....▶ cli.....│
        \\│> ..  main.zig│
        \\└──────────────┘
    );
    try expectDrawn(Tree{ .nodes = folders, .offset = 2 },
        \\......  a.zig...
        \\......  b.zig...
        \\....▶ cli.......
    );
    try expectDrawn(Tree{ .nodes = folders, .offset = 99 },
        \\....▶ cli.......
        \\....  main.zig..
        \\..  README......
    );
    try expectDrawn(Tree{ .nodes = folders, .selected = 1 },
        \\..▼ src..
        \\> ..▼ tui
        \\......  a
        \\......  b
    );
    try expectDrawn(Tree{
        .nodes = folders,
        .highlight_symbol = "",
        .expanded_symbol = "- ",
        .collapsed_symbol = "+ ",
        .leaf_symbol = "",
        .indent = 1,
    },
        \\- src.......
        \\.- tui......
        \\..a.zig.....
        \\..b.zig.....
        \\.+ cli......
        \\.main.zig...
        \\README......
    );
    try expectDrawn(Tree{ .nodes = folders, .indent = 60000 },
        \\..▼
        \\...
        \\...
        \\...
        \\...
        \\...
        \\.. 
    );
    try expectDrawn(Tree{ .nodes = &.{} },
        \\.........
        \\.........
    );
    try expectStyles(Tree{
        .nodes = folders,
        .selected = 1,
        .node_style = .{ .fg = .red },
        .selected_style = .{ .reverse = true },
    }, &.{ .{ 'n', .{ .fg = .red } }, .{ 's', .{ .reverse = true } } },
        \\..nnnnn.....
        \\ss..sssss...
        \\......nnnnnn
    );
}

test "tree: more rows than there is room" {
    const many: [1000]widgets.Tree.Node = @splat(.{ .label = "node" });
    const wide: Tree = .{ .nodes = &.{.{ .label = "all", .children = &many }}, .selected = 1000 };
    try std.testing.expectEqual(1001, wide.visibleCount());
    try expectDrawn(wide,
        \\....  node
        \\....  node
        \\> ..  node
    );
    var deep: [80]widgets.Tree.Node = @splat(.{ .label = "node" });
    for (deep[0..79], deep[1..]) |*node, *child| node.children = child[0..1];
    try std.testing.expectEqual(64, (Tree{ .nodes = deep[0..1] }).visibleCount());
}

test "keys and values" {
    const settings: KeyValueViewer = .{ .entries = &.{
        .{ .key = "host", .value = "localhost" },
        .{ .key = "port", .value = "6379" },
        .{ .key = "password", .value = "" },
    } };
    try expectDrawn(settings,
        \\host    : localhost.
        \\port    : 6379......
        \\password: ..........
        \\....................
    );
    try expectDrawn(settings,
        \\host    : lo
        \\port    : 63
        \\password: ..
    );
    try expectDrawn(settings,
        \\host 
        \\port 
        \\passw
    );
    var selected = settings;
    selected.selected = 2;
    selected.key_width = 4;
    selected.separator = " → ";
    try expectDrawn(selected,
        \\port → 6379.........
        \\pass →              
    );
    selected.block = .{};
    try expectDrawn(selected,
        \\┌────────────┐
        \\│host → local│
        \\│port → 6379.│
        \\│pass →      │
        \\└────────────┘
    );
    try expectStyles(KeyValueViewer{
        .entries = settings.entries[0..2],
        .selected = 1,
        .key_style = .{ .bold = true },
        .value_style = .{ .fg = .red },
        .selected_key_style = .{ .dim = true },
        .selected_value_style = .{ .reverse = true },
    }, &.{
        .{ 'k', .{ .bold = true } },
        .{ 'v', .{ .fg = .red } },
        .{ 'K', .{ .dim = true } },
        .{ 'V', .{ .reverse = true } },
    },
        \\kkkkkkvvvvvvvvv.
        \\KKKKKKVVVVVVVVVV
        \\................
    );
    try expectDrawn(KeyValueViewer{ .entries = &.{
        .{ .key = "이름", .value = "홍길동" },
        .{ .key = "é", .value = "1" },
    } },
        \\이름: 홍길동
        \\é   : 1.....
    );
}

test "radio group" {
    try expectDrawn(RadioGroup{ .items = fruits[0..3], .selected = 1 },
        \\○ apple   
        \\● banana  
        \\○ cherry  
        \\          
    );
    try expectDrawn(RadioGroup{ .items = fruits[0..3], .block = .{ .title = "one" } },
        \\┌─one────┐
        \\│○ apple │
        \\│○ banana│
        \\└────────┘
    );
    try expectDrawn(RadioGroup{ .items = fruits, .selected = 4, .focused = 4 },
        \\○ dat
        \\● eld
    );
    try expectStyles(RadioGroup{
        .items = &.{ "a", "b", "c" },
        .selected = 1,
    }, &.{
        .{ '.', .{} },
        .{ 'g', .{ .fg = .green } },
        .{ 'f', .{ .bold = true, .reverse = true } },
    },
        \\fff.....
        \\ggg.....
        \\........
        \\........
    );
    try expectStyles(RadioGroup{
        .items = &.{ "a", "b", "c" },
        .selected = 1,
        .focused = null,
        .style = .{ .bg = .blue },
    }, &.{ .{ 'b', .{ .bg = .blue } }, .{ 'g', .{ .fg = .green } } },
        \\bbbbbbbb
        \\gggbbbbb
        \\bbbbbbbb
        \\bbbbbbbb
    );
}

test "checkbox" {
    try expectDrawn(Checkbox{ .label = "apple" },
        \\[ ] apple.
        \\..........
    );
    try expectDrawn(Checkbox{ .label = "apple", .checked = true },
        \\[✓] apple.
        \\..........
    );
    try expectDrawn(Checkbox{ .label = "사과" },
        \\[ ] 사.
    );
    try expectDrawn(Checkbox{ .label = "apple" },
        \\[ 
    );
    var box: Checkbox = .{ .label = "a", .style = .{ .dim = true } };
    try expectStyles(box, &.{.{ 's', .{ .dim = true } }},
        \\sssss.
    );
    box.checked = true;
    try expectStyles(box, &.{.{ 'c', .{ .fg = .green } }},
        \\ccccc.
    );
    box.is_focused = true;
    try expectStyles(box, &.{.{ 'f', .{ .bold = true } }},
        \\fffff.
    );
}

test "checkbox group" {
    const boxes: []const Checkbox = &.{
        .{ .label = "apple", .checked = true },
        .{ .label = "banana" },
        .{ .label = "cherry", .checked = true },
    };
    try expectDrawn(CheckboxGroup{ .items = boxes },
        \\[✓] apple   
        \\[ ] banana  
        \\[✓] cherry  
        \\            
    );
    try expectDrawn(CheckboxGroup{ .items = boxes, .focused = 2, .block = .{} },
        \\┌──────────┐
        \\│[ ] banana│
        \\│[✓] cherry│
        \\└──────────┘
    );
    try expectStyles(CheckboxGroup{
        .items = boxes,
        .focused = 1,
    }, &.{ .{ 'f', .{ .bold = true } }, .{ 'g', .{ .fg = .green } } },
        \\ggggggggg...
        \\ffffffffff..
        \\gggggggggg..
        \\............
    );
    try expectStyles(CheckboxGroup{
        .items = boxes,
        .focused = null,
    }, &.{.{ 'g', .{ .fg = .green } }},
        \\ggggggggg...
        \\............
        \\gggggggggg..
    );
}

test "select" {
    try expectDrawn(Select{ .items = fruits[0..3], .selected = &.{ false, true, false } },
        \\○ apple   
        \\● banana  
        \\○ cherry  
    );
    try expectDrawn(Select{ .items = fruits[0..3], .selected = &.{ true, true }, .multi = true },
        \\[✓] apple  
        \\[✓] banana 
        \\[ ] cherry 
    );
    try expectDrawn(Select{ .items = fruits },
        \\○ apple   
        \\○ banana  
        \\○ cherry ↓
    );
    try expectDrawn(Select{ .items = fruits, .focused = 3 },
        \\○ banana ↑
        \\○ cherry  
        \\○ date   ↓
    );
    try expectDrawn(Select{ .items = fruits, .focused = 5 },
        \\○ date   ↑
        \\○ elder   
        \\○ fig     
    );
    try expectDrawn(Select{ .items = fruits, .focused = null, .offset = 2 },
        \\○ cherry ↑
        \\○ date    
        \\○ elder  ↓
    );
    try expectDrawn(Select{ .items = fruits, .focused = 5, .block = .{ .title = "pick" } },
        \\┌─pick───┐
        \\│○ date ↑│
        \\│○ elder │
        \\│○ fig   │
        \\└────────┘
    );
    try expectDrawn(Select{ .items = fruits, .focused = 2 },
        \\↓
    );
    try expectStyles(Select{
        .items = &.{ "a", "b", "c" },
        .selected = &.{ true, true },
        .style = .{ .dim = true },
    }, &.{
        .{ 's', .{ .dim = true } },
        .{ 'g', .{ .fg = .green } },
        .{ 'f', .{ .bold = true, .underline = true } },
    },
        \\fffsssss
        \\gggsssss
        \\ssssssss
        \\ssssssss
    );
}

test "menu" {
    const menu: Menu = .{ .items = &.{
        .{ .label = "New", .hotkey = 'n' },
        .{ .label = "Open recent", .hotkey = 'r', .submenu = &.{
            .{ .label = "a.zig" },
            .{ .label = "older", .submenu = &.{ .{ .label = "b.zig" }, .{ .label = "c.zig" } } },
        } },
        .{ .label = "Quit", .hotkey = 'x' },
    } };
    try expectDrawn(menu,
        \\New                               
        \\Open recent >.....................
        \\Quit..............................
        \\..................................
        \\..................................
    );
    var open = menu;
    open.selected = &.{ 1, 1 };
    try expectDrawn(open,
        \\New...............................
        \\Open recent > a.zig               
        \\Quit..........older >             
        \\..................................
        \\..................................
    );
    open.selected = &.{ 1, 1, 0 };
    try expectDrawn(open,
        \\New...............................
        \\Open recent > a.zig               
        \\Quit..........older > b.zig       
        \\......................c.zig.......
        \\..................................
    );
    try expectDrawn(open,
        \\New.................
        \\Open recent > a.zig 
        \\Quit..........older 
        \\....................
    );
    try expectDrawn(open,
        \\New...............................
        \\Open recent > older > b.zig       
    );
    open.block = .{};
    try expectDrawn(open,
        \\┌────────────────────────────────┐
        \\│New.............................│
        \\│Open recent > a.zig             │
        \\│Quit..........older > b.zig     │
        \\│......................c.zig.....│
        \\└────────────────────────────────┘
    );
    // What has no submenu opens none.
    open.selected = &.{ 0, 1 };
    try expectDrawn(open,
        \\┌────────────────────────────────┐
        \\│New                             │
        \\│Open recent >...................│
        \\│Quit............................│
        \\│................................│
        \\└────────────────────────────────┘
    );
    open.selected = &.{9};
    try expectDrawn(open,
        \\┌──────────────┐
        \\│New...........│
        \\│Open recent >.│
        \\│Quit..........│
        \\└──────────────┘
    );
    open.selected = &.{};
    try expectDrawn(open,
        \\┌──────────────┐
        \\│New...........│
        \\│Open recent >.│
        \\│Quit..........│
        \\└──────────────┘
    );
    // A submenu begins one cell after the widest item.
    try expectDrawn(Menu{ .selected = &.{ 0, 0 }, .items = &.{
        .{ .label = "a", .submenu = &.{.{ .label = "b" }} },
        .{ .label = "much wider" },
    } },
        \\a >        b      
        \\much wider........
    );
}

test "menu: styles" {
    // The first letter that is the hotkey, in either case.
    try expectStyles(Menu{
        .items = &.{
            .{ .label = "Save as", .hotkey = 'A' },
            .{ .label = "Paste", .hotkey = 's' },
            .{ .label = "저장 s", .hotkey = 's' },
        },
        .selected = &.{1},
        .item_style = .{ .fg = .red },
        .selected_style = .{ .reverse = true },
        .hotkey_style = .{ .bold = true },
    }, &.{
        .{ 'i', .{ .fg = .red } },
        .{ 'h', .{ .fg = .red, .bold = true } },
        .{ 's', .{ .reverse = true } },
        .{ 'H', .{ .reverse = true, .bold = true } },
    },
        \\ihiiiii.....
        \\ssHsssssssss
        \\iiiiih......
        \\............
    );
}

test "tabs" {
    const views: Tabs = .{ .titles = &.{ "Files", "Search", "설정" } };
    try expectDrawn(views,
        \\Files │ Search │ 설정.....
        \\..........................
    );
    try expectDrawn(views,
        \\Files │ Search
    );
    try expectDrawn(views,
        \\Fil
    );
    var other = views;
    other.selected = 1;
    other.divider = "|";
    other.block = .{};
    try expectDrawn(other,
        \\┌──────────────────┐
        \\│Files|Search|설정.│
        \\└──────────────────┘
    );
    try expectDrawn(Tabs{ .titles = &.{} },
        \\.........
    );
    try expectStyles(Tabs{
        .titles = &.{ "a", "b", "c" },
        .selected = 1,
        .normal_style = .{ .dim = true },
    }, &.{
        .{ 'n', .{ .dim = true } },
        .{ 's', .{ .fg = .cyan, .bold = true } },
    },
        \\nnnnsnnnn...
    );
}
