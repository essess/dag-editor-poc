package editor

import "core:fmt"
import rl "vendor:raylib"

import "../graph"
import "../sim"

Menu_Item :: struct {
    label: string,
    kind:  graph.Node_Kind,
    special: string, // for special constructors
}

menu_items :: proc() -> [dynamic]Menu_Item {
    items := make([dynamic]Menu_Item, context.temp_allocator)
    append(&items, Menu_Item{"Const", .Const, ""})
    append(&items, Menu_Item{"Input", .Input, ""})
    append(&items, Menu_Item{"Output", .Output, ""})
    append(&items, Menu_Item{"Add", .Add, ""})
    append(&items, Menu_Item{"Sub", .Sub, ""})
    append(&items, Menu_Item{"Mul", .Mul, ""})
    append(&items, Menu_Item{"Div", .Div, ""})
    append(&items, Menu_Item{"Neg", .Neg, ""})
    append(&items, Menu_Item{"Min", .Min, ""})
    append(&items, Menu_Item{"Max", .Max, ""})
    append(&items, Menu_Item{"Clamp", .Clamp, ""})
    append(&items, Menu_Item{"Scale", .Scale, ""})
    append(&items, Menu_Item{"Cmp >", .Cmp_Gt, ""})
    append(&items, Menu_Item{"Cmp <", .Cmp_Lt, ""})
    append(&items, Menu_Item{"Cmp ==", .Cmp_Eq, ""})
    append(&items, Menu_Item{"And", .And, ""})
    append(&items, Menu_Item{"Or", .Or, ""})
    append(&items, Menu_Item{"Not", .Not, ""})
    append(&items, Menu_Item{"Mux", .Mux, ""})
    append(&items, Menu_Item{"Hysteresis", .Hysteresis, ""})
    append(&items, Menu_Item{"Edge Rise", .Edge_Rise, ""})
    append(&items, Menu_Item{"Edge Fall", .Edge_Fall, ""})
    append(&items, Menu_Item{"Delay On", .Delay_On, ""})
    append(&items, Menu_Item{"Delay Off", .Delay_Off, ""})
    append(&items, Menu_Item{"SR Latch", .SR_Latch, ""})
    append(&items, Menu_Item{"Toggle", .Toggle, ""})
    append(&items, Menu_Item{"Pulse", .Pulse, ""})
    append(&items, Menu_Item{"Flash", .Flash, ""})
    append(&items, Menu_Item{"Changed", .Changed, ""})
    append(&items, Menu_Item{"Table1D", .Table_1D, ""})
    append(&items, Menu_Item{"Table2D", .Table_2D, ""})
    return items
}

draw_add_menu :: proc(e: ^Editor) {
    if !e.show_add_menu { return }
    items := menu_items()
    w: f32 = 180
    item_h: f32 = 24
    h := f32(len(items)) * item_h + 10
    x := e.add_menu_pos.x
    y := e.add_menu_pos.y

    // Keep on screen.
    sw := f32(rl.GetScreenWidth())
    sh := f32(rl.GetScreenHeight())
    if x + w > sw { x = sw - w - 4 }
    if y + h > sh { y = sh - h - 4 }

    rl.DrawRectangleRounded({x, y, w, h}, 0.05, 4, rl.Color{38, 40, 48, 250})
    rl.DrawRectangleRoundedLinesEx({x, y, w, h}, 0.05, 4, 1, rl.Color{100, 106, 120, 255})

    mouse := rl.GetMousePosition()
    clicked := rl.IsMouseButtonPressed(.LEFT)

    for item, i in items {
        iy := y + 5 + f32(i)*item_h
        r := rl.Rectangle{x + 4, iy, w - 8, item_h - 2}
        hover := rl.CheckCollisionPointRec(mouse, r)
        if hover {
            rl.DrawRectangleRounded(r, 0.2, 4, rl.Color{70, 90, 130, 255})
        }
        rl.DrawText(fmt.ctprintf("%s", item.label), i32(x + 10), i32(iy + 3), 20, rl.Color{235, 238, 242, 255})

        if hover && clicked {
            spawn_node(e, item, e.add_menu_world)
            e.show_add_menu = false
            return
        }
    }

    // Click outside closes.
    if clicked {
        r := rl.Rectangle{x, y, w, h}
        if !rl.CheckCollisionPointRec(mouse, r) {
            e.show_add_menu = false
        }
    }
    if rl.IsKeyPressed(.ESCAPE) {
        e.show_add_menu = false
    }
}

spawn_node :: proc(e: ^Editor, item: Menu_Item, pos: [2]f32) {
    id: graph.Node_Id
    #partial switch item.kind {
    case .Const:
        id = graph.add_const_node(&e.g, pos, 1.0, "Const")
    case .Input:
        id = graph.add_input_node(&e.g, pos, fmt.tprintf("in_%d", e.g.next_node_id), 0)
    case .Output:
        id = graph.add_output_node(&e.g, pos, fmt.tprintf("out_%d", e.g.next_node_id))
    case .Add:
        id = graph.add_binary_node(&e.g, .Add, pos, "Add")
    case .Sub:
        id = graph.add_binary_node(&e.g, .Sub, pos, "Sub")
    case .Mul:
        id = graph.add_binary_node(&e.g, .Mul, pos, "Mul")
    case .Div:
        id = graph.add_binary_node(&e.g, .Div, pos, "Div")
    case .Neg:
        id = graph.add_unary_node(&e.g, .Neg, pos, "Neg")
    case .Min:
        id = graph.add_binary_node(&e.g, .Min, pos, "Min")
    case .Max:
        id = graph.add_binary_node(&e.g, .Max, pos, "Max")
    case .Clamp:
        id = graph.add_clamp_node(&e.g, pos, 0, 1)
    case .Scale:
        id = graph.add_scale_node(&e.g, pos, 1, 0)
    case .Cmp_Gt:
        id = graph.add_cmp_node(&e.g, .Cmp_Gt, pos, ">")
    case .Cmp_Lt:
        id = graph.add_cmp_node(&e.g, .Cmp_Lt, pos, "<")
    case .Cmp_Eq:
        id = graph.add_cmp_node(&e.g, .Cmp_Eq, pos, "==")
    case .And:
        id = graph.add_logic_binary_node(&e.g, .And, pos, "And")
    case .Or:
        id = graph.add_logic_binary_node(&e.g, .Or, pos, "Or")
    case .Not:
        id = graph.add_not_node(&e.g, pos)
    case .Mux:
        id = graph.add_mux_node(&e.g, pos)
    case .Hysteresis:
        id = graph.add_hysteresis_node(&e.g, pos, 2, 4)
    case .Edge_Rise:
        id = graph.add_edge_node(&e.g, .Edge_Rise, pos, "Edge Rise")
    case .Edge_Fall:
        id = graph.add_edge_node(&e.g, .Edge_Fall, pos, "Edge Fall")
    case .Delay_On:
        id = graph.add_delay_node(&e.g, .Delay_On, pos, "Delay On", 200)
    case .Delay_Off:
        id = graph.add_delay_node(&e.g, .Delay_Off, pos, "Delay Off", 200)
    case .SR_Latch:
        id = graph.add_sr_latch_node(&e.g, pos)
    case .Toggle:
        id = graph.add_toggle_node(&e.g, pos)
    case .Pulse:
        id = graph.add_pulse_node(&e.g, pos)
    case .Flash:
        id = graph.add_flash_node(&e.g, pos)
    case .Changed:
        id = graph.add_changed_node(&e.g, pos)
    case .Table_1D:
        id = graph.add_table1d_node(&e.g, pos)
    case .Table_2D:
        id = graph.add_table2d_node(&e.g, pos)
    case:
        id = graph.add_binary_node(&e.g, item.kind, pos, graph.node_kind_name(item.kind))
    }
    e.selected_node = id
    e.selected_link = -1
    sim.reset(&e.s)
    e.status = fmt.tprintf("Added %s", item.label)
}
