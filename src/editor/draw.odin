package editor

import "core:fmt"
import "core:math"
import rl "vendor:raylib"

import "../graph"
import "../sim"

draw_world :: proc(e: ^Editor) {
    draw_grid(e)
    draw_links(e)
    draw_nodes(e)
    draw_link_drag(e)
}

draw_grid :: proc(e: ^Editor) {
    base: f32 = 32
    spacing := base
    for spacing * e.camera.zoom < 16 { spacing *= 2 }
    for spacing * e.camera.zoom > 128 { spacing /= 2 }
    if spacing < 1 { spacing = 1 }

    top_left := rl.GetScreenToWorld2D({0, 0}, e.camera)
    bot_right := rl.GetScreenToWorld2D({f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())}, e.camera)

    start_x := math.floor(top_left.x/spacing) * spacing
    end_x := math.ceil(bot_right.x/spacing) * spacing
    start_y := math.floor(top_left.y/spacing) * spacing
    end_y := math.ceil(bot_right.y/spacing) * spacing

    line_color := rl.Color{55, 58, 66, 255}
    axis_color := rl.Color{85, 90, 100, 255}

    x := start_x
    for x <= end_x {
        c := line_color
        if int(math.round(f64(x))) % int(spacing*4) == 0 { c = axis_color }
        rl.DrawLineV({x, start_y}, {x, end_y}, c)
        x += spacing
    }
    y := start_y
    for y <= end_y {
        c := line_color
        if int(math.round(f64(y))) % int(spacing*4) == 0 { c = axis_color }
        rl.DrawLineV({start_x, y}, {end_x, y}, c)
        y += spacing
    }

    rl.DrawLineV({-20, 0}, {20, 0}, rl.Color{180, 80, 80, 255})
    rl.DrawLineV({0, -20}, {0, 20}, rl.Color{120, 180, 120, 255})
    rl.DrawCircleV({0, 0}, 3, rl.Color{220, 220, 220, 255})
}

port_color :: proc(kind: graph.Value_Type) -> rl.Color {
    switch kind {
    case .Bool: return rl.Color{220, 170, 80, 255}
    case .I32:  return rl.Color{120, 200, 255, 255}
    case .F32:  return rl.Color{120, 220, 160, 255}
    }
    return rl.WHITE
}

draw_links :: proc(e: ^Editor) {
    for l, i in e.g.links {
        src := graph.find_node(&e.g, l.from_node)
        dst := graph.find_node(&e.g, l.to_node)
        if src == nil || dst == nil { continue }
        si := port_index_by_id(src.outputs[:], l.from_port)
        di := port_index_by_id(dst.inputs[:], l.to_port)
        if si < 0 || di < 0 { continue }
        p0 := output_port_pos(src, si)
        p1 := input_port_pos(dst, di)

        c := rl.Color{170, 175, 185, 220}
        if i == e.selected_link { c = rl.Color{255, 210, 90, 255} }

        // Color by value if available.
        if v, ok := sim.get_port_value(&e.s, l.from_node, l.from_port); ok {
            if src.outputs[si].kind == .Bool {
                c = v != 0 ? rl.Color{255, 200, 90, 255} : rl.Color{120, 120, 130, 220}
            } else {
                // keep neutral; value shown on ports
            }
        }

        draw_bezier_link(p0, p1, c)
    }
}

draw_bezier_link :: proc(p0, p1: [2]f32, c: rl.Color) {
    dx := abs(p1.x - p0.x) * 0.5
    if dx < 40 { dx = 40 }
    cp0 := rl.Vector2{p0.x + dx, p0.y}
    cp1 := rl.Vector2{p1.x - dx, p1.y}
    rl.DrawSplineSegmentBezierCubic(rl.Vector2(p0), cp0, cp1, rl.Vector2(p1), 2.5, c)
}

draw_link_drag :: proc(e: ^Editor) {
    if !e.linking { return }
    p0 := e.link_from_pos
    p1 := screen_to_world(e, rl.GetMousePosition())
    draw_bezier_link(p0, p1, rl.Color{255, 255, 255, 180})
}

draw_nodes :: proc(e: ^Editor) {
    for &n in e.g.nodes {
        draw_node(e, &n)
    }
}

draw_node :: proc(e: ^Editor, n: ^graph.Node) {
    r := node_rect(n)
    selected := n.id == e.selected_node
    active := e.s.last_node == n.id
    next_id, has_next := sim.peek_next_node(&e.s)
    is_next := has_next && next_id == n.id

    body := rl.Color{46, 50, 60, 255}
    header := rl.Color{62, 72, 92, 255}
    border := rl.Color{90, 96, 110, 255}
    border_thick: f32 = 1.5
    if selected {
        border = rl.Color{255, 210, 90, 255}
        border_thick = 2.0
    } else if is_next {
        border = rl.Color{255, 170, 70, 255}
        border_thick = 3.0
    } else if active {
        border = rl.Color{120, 210, 255, 255}
        border_thick = 2.0
    }

    if is_next {
        // highlight background for next-to-evaluate node
        glow := rl.Rectangle{r.x - 3, r.y - 3, r.width + 6, r.height + 6}
        rl.DrawRectangleRounded(glow, 0.14, 6, rl.Color{255, 160, 60, 45})
    }

    rl.DrawRectangleRounded(r, 0.12, 6, body)
    header_r := rl.Rectangle{r.x, r.y, r.width, HEADER_H}
    rl.DrawRectangleRounded(header_r, 0.2, 6, header)
    // flatten bottom of header
    rl.DrawRectangleRec(rl.Rectangle{r.x, r.y + HEADER_H - 6, r.width, 6}, header)
    rl.DrawRectangleRoundedLinesEx(r, 0.12, 6, border_thick, border)

    if is_next {
        rl.DrawText("NEXT", i32(r.x + r.width - 52), i32(r.y + 7), 20, rl.Color{255, 180, 80, 255})
    }

    title := fmt.ctprintf("%s", n.name if n.name != "" else graph.node_kind_name(n.kind))
    rl.DrawText(title, i32(r.x + 10), i32(r.y + 7), 20, rl.Color{240, 242, 246, 255})

    // Inputs
    for p, i in n.inputs {
        pos := input_port_pos(n, i)
        col := port_color(p.kind)
        rl.DrawCircleV(pos, PORT_R, col)
        rl.DrawCircleLinesV(pos, PORT_R, rl.Color{20, 20, 24, 255})
        rl.DrawText(fmt.ctprintf("%s", p.name), i32(pos.x + 14), i32(pos.y - 10), 20, rl.Color{210, 214, 220, 255})

        // show value
        if v, ok := sim.get_port_value(&e.s, n.id, p.id); ok {
            vt := fmt.ctprintf("%.1f", v)
            rl.DrawText(vt, i32(r.x + 72), i32(pos.y - 10), 20, rl.Color{160, 210, 170, 255})
        }
    }

    // Outputs
    for p, i in n.outputs {
        pos := output_port_pos(n, i)
        col := port_color(p.kind)
        rl.DrawCircleV(pos, PORT_R, col)
        rl.DrawCircleLinesV(pos, PORT_R, rl.Color{20, 20, 24, 255})
        label := fmt.ctprintf("%s", p.name)
        tw := rl.MeasureText(label, 14)
        rl.DrawText(label, i32(pos.x) - tw - 10, i32(pos.y - 7), 20, rl.Color{210, 214, 220, 255})

        if v, ok := sim.get_port_value(&e.s, n.id, p.id); ok {
            vt := fmt.ctprintf("%.2f", v)
            vw := rl.MeasureText(vt, 14)
            rl.DrawText(vt, i32(r.x + r.width - 52) - vw, i32(pos.y - 7), 20, rl.Color{160, 200, 170, 255})
        }
    }

    // Param summary for some nodes
    summary := node_summary(n)
    if summary != "" {
        rl.DrawText(fmt.ctprintf("%s", summary), i32(r.x + 10), i32(r.y + r.height - 24), 20, rl.Color{175, 180, 190, 255})
    }
}

node_summary :: proc(n: ^graph.Node) -> string {
    switch p in n.params {
    case graph.Const_Params:
        return fmt.tprintf("= %.3f", p.value)
    case graph.Scale_Params:
        return fmt.tprintf("x*%.2f + %.2f", p.factor, p.offset)
    case graph.Clamp_Params:
        return fmt.tprintf("[%.2f .. %.2f]", p.lo, p.hi)
    case graph.Input_Params:
        return fmt.tprintf("default %.2f", p.default)
    case graph.Output_Params:
        return ""
    case graph.Hysteresis_Params:
        return fmt.tprintf("%.2f..%.2f %s", p.lower, p.upper, p.polarity ? "up" : "dn")
    case graph.Delay_Params:
        return fmt.tprintf("%.0f ms", p.time_ms)
    case graph.Latch_Params:
        return fmt.tprintf("def=%v", p.default_state)
    case graph.Pulse_Params:
        return fmt.tprintf("n=%d on=%.0f off=%.0f", p.count, p.time_on_ms, p.time_off_ms)
    case graph.Flash_Params:
        return fmt.tprintf("on=%.0f off=%.0f", p.time_on_ms, p.time_off_ms)
    case graph.Changed_Params:
        return fmt.tprintf("th=%.2f t=%.0fms", p.threshold, p.time_on_ms)
    case graph.Table1D_Params:
        return fmt.tprintf("%d pts", len(p.x))
    case graph.Table2D_Params:
        return fmt.tprintf("%dx%d", len(p.x), len(p.y))
    }
    return ""
}

port_index_by_id :: proc(ports: []graph.Port, id: graph.Port_Id) -> int {
    for p, i in ports {
        if p.id == id { return i }
    }
    return -1
}
