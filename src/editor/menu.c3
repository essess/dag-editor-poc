module editor;

import graph;
import sim;
import raylib6::rl;
import std::core::mem;
import std::io;

struct MenuItem {
    String label;
    NodeKind kind;
}

fn void spawn_node(Editor* e, NodeKind kind, float[2] pos) {
    NodeId id = 0;
    switch (kind) {
        case NodeKind.CONST: id = graph::add_const_node(&e.g, pos, 1.0f, "Const");
        case NodeKind.INPUT: id = graph::add_input_node(&e.g, pos, "in", 0);
        case NodeKind.OUTPUT: id = graph::add_output_node(&e.g, pos, "out");
        case NodeKind.ADD: id = graph::add_binary_node(&e.g, NodeKind.ADD, pos, "Add");
        case NodeKind.SUB: id = graph::add_binary_node(&e.g, NodeKind.SUB, pos, "Sub");
        case NodeKind.MUL: id = graph::add_binary_node(&e.g, NodeKind.MUL, pos, "Mul");
        case NodeKind.DIV: id = graph::add_binary_node(&e.g, NodeKind.DIV, pos, "Div");
        case NodeKind.MOD: id = graph::add_binary_node(&e.g, NodeKind.MOD, pos, "Mod");
        case NodeKind.NEG: id = graph::add_unary_node(&e.g, NodeKind.NEG, pos, "Neg");
        case NodeKind.ABS: id = graph::add_unary_node(&e.g, NodeKind.ABS, pos, "Abs");
        case NodeKind.MIN: id = graph::add_binary_node(&e.g, NodeKind.MIN, pos, "Min");
        case NodeKind.MAX: id = graph::add_binary_node(&e.g, NodeKind.MAX, pos, "Max");
        case NodeKind.CLAMP: id = graph::add_clamp_node(&e.g, pos, 0, 100);
        case NodeKind.SCALE: id = graph::add_scale_node(&e.g, pos, 1, 0);
        case NodeKind.MUX: id = graph::add_mux_node(&e.g, pos);
        case NodeKind.CMP_EQ: id = graph::add_cmp_node(&e.g, NodeKind.CMP_EQ, pos, "==");
        case NodeKind.CMP_NE: id = graph::add_cmp_node(&e.g, NodeKind.CMP_NE, pos, "!=");
        case NodeKind.CMP_LT: id = graph::add_cmp_node(&e.g, NodeKind.CMP_LT, pos, "<");
        case NodeKind.CMP_LE: id = graph::add_cmp_node(&e.g, NodeKind.CMP_LE, pos, "<=");
        case NodeKind.CMP_GT: id = graph::add_cmp_node(&e.g, NodeKind.CMP_GT, pos, ">");
        case NodeKind.CMP_GE: id = graph::add_cmp_node(&e.g, NodeKind.CMP_GE, pos, ">=");
        case NodeKind.AND: id = graph::add_logic_binary_node(&e.g, NodeKind.AND, pos, "And");
        case NodeKind.OR:  id = graph::add_logic_binary_node(&e.g, NodeKind.OR, pos, "Or");
        case NodeKind.XOR: id = graph::add_logic_binary_node(&e.g, NodeKind.XOR, pos, "Xor");
        case NodeKind.NOT: id = graph::add_not_node(&e.g, pos);
        case NodeKind.HYSTERESIS: id = graph::add_hysteresis_node(&e.g, pos, 2, 4);
        case NodeKind.EDGE_RISE: id = graph::add_edge_node(&e.g, NodeKind.EDGE_RISE, pos, "Edge Rise");
        case NodeKind.EDGE_FALL: id = graph::add_edge_node(&e.g, NodeKind.EDGE_FALL, pos, "Edge Fall");
        case NodeKind.DELAY_ON: id = graph::add_delay_node(&e.g, NodeKind.DELAY_ON, pos, "Delay On", 500);
        case NodeKind.DELAY_OFF: id = graph::add_delay_node(&e.g, NodeKind.DELAY_OFF, pos, "Delay Off", 500);
        case NodeKind.SR_LATCH: id = graph::add_sr_latch_node(&e.g, pos);
        case NodeKind.TOGGLE: id = graph::add_toggle_node(&e.g, pos);
        case NodeKind.PULSE: id = graph::add_pulse_node(&e.g, pos);
        case NodeKind.FLASH: id = graph::add_flash_node(&e.g, pos);
        case NodeKind.CHANGED: id = graph::add_changed_node(&e.g, pos);
        case NodeKind.TABLE_1D: id = graph::add_table1d_node(&e.g, pos);
        case NodeKind.TABLE_2D: id = graph::add_table2d_node(&e.g, pos);
    }
    e.selected_node = id;
    e.selected_link = -1;
    graph_changed(e);
    e.status = "Added node";
}

fn void draw_add_menu(Editor* e) {
    if (!e.show_add_menu) return;

    MenuItem[37] items = {
        { "Const", NodeKind.CONST },
        { "Input", NodeKind.INPUT },
        { "Output", NodeKind.OUTPUT },
        { "Add", NodeKind.ADD },
        { "Sub", NodeKind.SUB },
        { "Mul", NodeKind.MUL },
        { "Div", NodeKind.DIV },
        { "Mod", NodeKind.MOD },
        { "Neg", NodeKind.NEG },
        { "Abs", NodeKind.ABS },
        { "Min", NodeKind.MIN },
        { "Max", NodeKind.MAX },
        { "Clamp", NodeKind.CLAMP },
        { "Scale", NodeKind.SCALE },
        { "Mux", NodeKind.MUX },
        { "==", NodeKind.CMP_EQ },
        { "!=", NodeKind.CMP_NE },
        { "<", NodeKind.CMP_LT },
        { "<=", NodeKind.CMP_LE },
        { ">", NodeKind.CMP_GT },
        { ">=", NodeKind.CMP_GE },
        { "And", NodeKind.AND },
        { "Or", NodeKind.OR },
        { "Xor", NodeKind.XOR },
        { "Not", NodeKind.NOT },
        { "Hysteresis", NodeKind.HYSTERESIS },
        { "Edge Rise", NodeKind.EDGE_RISE },
        { "Edge Fall", NodeKind.EDGE_FALL },
        { "Delay On", NodeKind.DELAY_ON },
        { "Delay Off", NodeKind.DELAY_OFF },
        { "SR Latch", NodeKind.SR_LATCH },
        { "Toggle", NodeKind.TOGGLE },
        { "Pulse", NodeKind.PULSE },
        { "Flash", NodeKind.FLASH },
        { "Changed", NodeKind.CHANGED },
        { "Table 1D", NodeKind.TABLE_1D },
        { "Table 2D", NodeKind.TABLE_2D },
    };

    int cols = 2;
    int rows_per_col = (items.len + cols - 1) / cols;
    int col_w = 160;
    int item_h = 22;
    int pad = 8;
    int w = cols * col_w + pad * 2;
    int h = rows_per_col * item_h + pad * 2;

    int x = (int)e.add_menu_pos[0];
    int y = (int)e.add_menu_pos[1];

    // Keep on screen
    int sw = rl::get_screen_width();
    int sh = rl::get_screen_height();
    if (x + w > sw) x = sw - w - 4;
    if (y + h > sh) y = sh - h - 4;
    if (x < 4) x = 4;
    if (y < 4) y = 4;

    rl::draw_rectangle_rounded((rl::RLRectangle){ (float)x, (float)y, (float)w, (float)h }, 0.03f, 4, (rl::RLColor){ 38, 40, 48, 250 });
    rl::draw_rectangle_rounded_lines_ex((rl::RLRectangle){ (float)x, (float)y, (float)w, (float)h }, 0.03f, 4, 1, (rl::RLColor){ 100, 106, 120, 255 });

    rl::RLVector2 mouse = rl::get_mouse_position();
    bool clicked = rl::is_mouse_button_pressed((RLMouseButton)0);

    for (int i = 0; i < (int)items.len; i++) {
        int col = i / rows_per_col;
        int row = i % rows_per_col;
        int ix = x + pad + col * col_w;
        int iy = y + pad + row * item_h;
        rl::RLRectangle r = { (float)(ix + 2), (float)iy, (float)(col_w - 4), (float)(item_h - 2) };
        bool hover = rl::check_collision_point_rec(mouse, r);
        if (hover) {
            rl::draw_rectangle_rounded(r, 0.2f, 4, (rl::RLColor){ 70, 90, 130, 255 });
        }
        rl::draw_text((ZString)items[i].label.ptr, ix + 8, iy + 3, 16, (rl::RLColor){ 235, 238, 242, 255 });
        if (hover && clicked) {
            spawn_node(e, items[i].kind, e.add_menu_world);
            e.show_add_menu = false;
            return;
        }
    }

    // Click outside closes
    if (clicked) {
        rl::RLRectangle menu_r = { (float)x, (float)y, (float)w, (float)h };
        if (!rl::check_collision_point_rec(mouse, menu_r)) {
            e.show_add_menu = false;
        }
    }
    if (rl::is_key_pressed((RLKeyboardKey)27)) {
        e.show_add_menu = false;
    }
}
