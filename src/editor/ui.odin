package editor

import "core:fmt"
import "core:math"
import "core:strings"
import rl "vendor:raylib"

import "../graph"
import "../sim"

draw_ui :: proc(e: ^Editor) {
    if e.picker.mode != .None {
        draw_status_bar(e)
        picker_draw(e)
        return
    }
    draw_top_bar(e)
    draw_inspector(e)
    draw_add_menu(e)
    draw_status_bar(e)
    picker_draw(e)
}

draw_top_bar :: proc(e: ^Editor) {
    w := rl.GetScreenWidth()
    rl.DrawRectangle(0, 0, w, TOP_H, rl.Color{24, 26, 32, 245})
    rl.DrawLine(0, TOP_H, w, TOP_H, rl.Color{70, 74, 84, 255})

    x: i32 = 10
    y: i32 = 9
    if button(x, y, 80, 30, e.running ? "Pause" : "Run") {
        e.running = !e.running
    }
    x += 88
    if button(x, y, 80, 30, "Next") {
        e.running = false
        next_eval(e)
    }
    x += 88
    if button(x, y, 80, 30, "Step") {
        e.running = false
        step_node(e)
    }
    x += 118
    if button(x, y, 70, 30, "Reset") {
        e.running = false
        sim.reset(&e.s)
        e.scenario.current = 0
        e.last_eval_us = 0
        e.avg_eval_us = 0
        e.max_eval_us = 0
        e.profile_samples = 0
        e.status = "Reset"
    }
    x += 78
    if button(x, y, 90, 30, "Examples") {
        picker_open(e, .Open_Scenario, "examples/nodes")
    }
    x += 98
    if button(x, y, 90, 30, "Open CSV") {
        picker_open(e, .Open_Scenario, "examples")
    }
    x += 98
    if button(x, y, 100, 30, "Open Graph") {
        picker_open(e, .Open_Graph, "examples")
    }
    x += 108
    if button(x, y, 70, 30, "Save") {
        if graph.save_json(&e.g, "examples/demo_graph.json") { e.status = "Saved examples/demo_graph.json" } else { e.status = "Save failed" }
    }
    x += 78
    if button(x, y, 90, 30, "Compile+VM") {
        compile_and_run_vm(e)
    }
    x += 98

    // dt control
    rl.DrawText(fmt.ctprintf("dt:"), x, y+4, 20, rl.Color{200, 200, 205, 255})
    x += 34
    if button(x, y, 30, 30, "-") { e.tick_dt_ms = max(1, e.tick_dt_ms - 1) }
    x += 36
    rl.DrawText(fmt.ctprintf("%.1f", e.tick_dt_ms), x, y+4, 20, rl.Color{240, 240, 245, 255})
    x += 60
    if button(x, y, 30, 30, "+") { e.tick_dt_ms += 1 }
    x += 40

    next_name := "?"
    if nid, ok := sim.peek_next_node(&e.s); ok {
        if n := graph.find_node(&e.g, nid); n != nil { next_name = n.name }
    }
    node_count := len(e.s.order)
    step_num := 1
    if node_count > 0 {
        if e.s.eval_count == 0 {
            step_num = e.s.cursor + 1
        } else if sim.eval_done(&e.s) {
            step_num = int(e.s.eval_count) * node_count + 1
        } else {
            step_num = (int(e.s.eval_count) - 1) * node_count + e.s.cursor + 1
        }
    }
    info := fmt.ctprintf("step:%d  next:%s  (%d/%d)",
        step_num, next_name, e.s.cursor, node_count)
    rl.DrawText(info, x, y+4, 20, rl.Color{170, 200, 220, 255})
}

draw_inspector :: proc(e: ^Editor) {
    sw := rl.GetScreenWidth()
    sh := rl.GetScreenHeight()
    x0 := sw - PANEL_W
    rl.DrawRectangle(x0, TOP_H, PANEL_W, sh - TOP_H, rl.Color{28, 30, 36, 245})
    rl.DrawLine(x0, TOP_H, x0, sh, rl.Color{70, 74, 84, 255})

    x := x0 + 10
    y: i32 = TOP_H + 10
    rl.DrawText("Inspector", x, y, 20, rl.Color{240, 240, 245, 255})
    y += 30

    if e.selected_node == 0 {
        rl.DrawText("No node selected.", x, y, 20, rl.Color{160, 165, 175, 255})
        y += 24
        rl.DrawText("RMB: add node", x, y, 20, rl.Color{130, 135, 145, 255}); y += 20
        rl.DrawText("Drag output->input: connect", x, y, 20, rl.Color{130, 135, 145, 255}); y += 20
        rl.DrawText("Del: delete selected", x, y, 20, rl.Color{130, 135, 145, 255}); y += 20
        rl.DrawText("R: run/pause  N: next  S: step  [/]: examples  Ctrl+S/O: save/load", x, y, 20, rl.Color{130, 135, 145, 255})
        return
    }

    n := graph.find_node(&e.g, e.selected_node)
    if n == nil {
        rl.DrawText("Node not found.", x, y, 20, rl.Color{255, 120, 120, 255})
        return
    }

    rl.DrawText(fmt.ctprintf("Name: %s", n.name), x, y, 20, rl.Color{225, 230, 235, 255}); y += 24
    rl.DrawText(fmt.ctprintf("Kind: %s  (id %d)", graph.node_kind_name(n.kind), n.id), x, y, 20, rl.Color{170, 175, 185, 255}); y += 28

    // Params
    switch &p in n.params {
    case graph.Const_Params:
        rl.DrawText(fmt.ctprintf("Value: %.4f", p.value), x, y, 20, rl.Color{140, 220, 160, 255}); y += 28
        if button(x, y, 52, 30, "-1") { p.value -= 1; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "-.1") { p.value -= 0.1; sim.reset(&e.s) }
        if button(x+116, y, 52, 30, "+.1") { p.value += 0.1; sim.reset(&e.s) }
        if button(x+174, y, 52, 30, "+1") { p.value += 1; sim.reset(&e.s) }
        y += 34
        if button(x, y, 52, 30, "0") { p.value = 0; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "1") { p.value = 1; sim.reset(&e.s) }
        if button(x+116, y, 52, 30, "10") { p.value = 10; sim.reset(&e.s) }
        y += 34

    case graph.Input_Params:
        rl.DrawText(fmt.ctprintf("Channel: %s", p.name), x, y, 20, rl.Color{200, 205, 215, 255}); y += 24
        rl.DrawText(fmt.ctprintf("Default: %.4f", p.default), x, y, 20, rl.Color{200, 205, 215, 255}); y += 28
        // Drive value slider (live)
        cur := f32(0)
        if len(n.outputs) > 0 {
            if v, ok := sim.get_port_value(&e.s, n.id, n.outputs[0].id); ok { cur = v }
        }
        rl.DrawText(fmt.ctprintf("Drive value: %.3f", cur), x, y, 20, rl.Color{140, 220, 255, 255}); y += 22
        new_val := slider(x, y, PANEL_W-30, 20, cur, -100, 100)
        if new_val != cur {
            sim.set_input(&e.s, n.id, new_val)
        }
        y += 30
        if button(x, y, 50, 30, "0") { sim.set_input(&e.s, n.id, 0) }
        if button(x+56, y, 50, 30, "1") { sim.set_input(&e.s, n.id, 1) }
        if button(x+112, y, 50, 30, "10") { sim.set_input(&e.s, n.id, 10) }
        if button(x+168, y, 50, 30, "100") { sim.set_input(&e.s, n.id, 100) }
        y += 34

    case graph.Output_Params:
        rl.DrawText(fmt.ctprintf("Channel: %s", p.name), x, y, 20, rl.Color{200, 205, 215, 255}); y += 24
        // show current value
        v, ok := sim.get_output(&e.s, n.id)
        if ok {
            rl.DrawText(fmt.ctprintf("Value: %.4f", v), x, y, 20, rl.Color{140, 220, 160, 255}); y += 30
        }

    case graph.Scale_Params:
        rl.DrawText(fmt.ctprintf("Factor: %.4f", p.factor), x, y, 20, rl.Color{200, 205, 215, 255}); y += 24
        if button(x, y, 52, 30, "-1") { p.factor -= 1; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "-.1") { p.factor -= 0.1; sim.reset(&e.s) }
        if button(x+116, y, 52, 30, "+.1") { p.factor += 0.1; sim.reset(&e.s) }
        if button(x+174, y, 52, 30, "+1") { p.factor += 1; sim.reset(&e.s) }
        y += 34
        rl.DrawText(fmt.ctprintf("Offset: %.4f", p.offset), x, y, 20, rl.Color{200, 205, 215, 255}); y += 24
        if button(x, y, 52, 30, "-1") { p.offset -= 1; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "-.1") { p.offset -= 0.1; sim.reset(&e.s) }
        if button(x+116, y, 52, 30, "+.1") { p.offset += 0.1; sim.reset(&e.s) }
        if button(x+174, y, 52, 30, "+1") { p.offset += 1; sim.reset(&e.s) }
        y += 34

    case graph.Clamp_Params:
        rl.DrawText(fmt.ctprintf("Lo: %.4f", p.lo), x, y, 20, rl.Color{200, 205, 215, 255}); y += 24
        if button(x, y, 52, 30, "-1") { p.lo -= 1; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+1") { p.lo += 1; sim.reset(&e.s) }
        y += 30
        rl.DrawText(fmt.ctprintf("Hi: %.4f", p.hi), x, y, 20, rl.Color{200, 205, 215, 255}); y += 24
        if button(x, y, 52, 30, "-1") { p.hi -= 1; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+1") { p.hi += 1; sim.reset(&e.s) }
        y += 34

    case graph.Hysteresis_Params:
        rl.DrawText(fmt.ctprintf("Upper: %.3f", p.upper), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-1") { p.upper -= 1; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+1") { p.upper += 1; sim.reset(&e.s) }
        y += 32
        rl.DrawText(fmt.ctprintf("Lower: %.3f", p.lower), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-1") { p.lower -= 1; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+1") { p.lower += 1; sim.reset(&e.s) }
        y += 32
        rl.DrawText(fmt.ctprintf("Polarity: %s", p.polarity ? "above" : "below"), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 120, 30, "Toggle Pol") { p.polarity = !p.polarity; sim.reset(&e.s) }
        y += 34

    case graph.Delay_Params:
        rl.DrawText(fmt.ctprintf("Time ms: %.1f", p.time_ms), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-50") { p.time_ms = max(0, p.time_ms - 50); sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+50") { p.time_ms += 50; sim.reset(&e.s) }
        if button(x+116, y, 52, 30, "+500") { p.time_ms += 500; sim.reset(&e.s) }
        y += 34

    case graph.Latch_Params:
        rl.DrawText(fmt.ctprintf("Default: %v", p.default_state), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 100, 30, "Toggle Def") { p.default_state = !p.default_state; sim.reset(&e.s) }
        y += 34

    case graph.Pulse_Params:
        rl.DrawText(fmt.ctprintf("Count: %d", p.count), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 40, 30, "-") { if p.count > 1 { p.count -= 1 }; sim.reset(&e.s) }
        if button(x+46, y, 40, 30, "+") { p.count += 1; sim.reset(&e.s) }
        y += 30
        rl.DrawText(fmt.ctprintf("On ms: %.0f", p.time_on_ms), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-50") { p.time_on_ms = max(0, p.time_on_ms-50); sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+50") { p.time_on_ms += 50; sim.reset(&e.s) }
        y += 30
        rl.DrawText(fmt.ctprintf("Off ms: %.0f", p.time_off_ms), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-50") { p.time_off_ms = max(0, p.time_off_ms-50); sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+50") { p.time_off_ms += 50; sim.reset(&e.s) }
        y += 30
        rl.DrawText(fmt.ctprintf("Retrigger: %v  Edge: %s", p.retrigger, p.rising ? "rise" : "fall"), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 100, 30, "Retrigger") { p.retrigger = !p.retrigger; sim.reset(&e.s) }
        if button(x+106, y, 80, 30, "Edge") { p.rising = !p.rising; sim.reset(&e.s) }
        y += 34

    case graph.Flash_Params:
        rl.DrawText(fmt.ctprintf("On ms: %.0f", p.time_on_ms), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-50") { p.time_on_ms = max(0, p.time_on_ms-50); sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+50") { p.time_on_ms += 50; sim.reset(&e.s) }
        y += 30
        rl.DrawText(fmt.ctprintf("Off ms: %.0f", p.time_off_ms), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-50") { p.time_off_ms = max(0, p.time_off_ms-50); sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+50") { p.time_off_ms += 50; sim.reset(&e.s) }
        y += 34

    case graph.Changed_Params:
        rl.DrawText(fmt.ctprintf("Threshold: %.3f", p.threshold), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-1") { p.threshold -= 1; sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+1") { p.threshold += 1; sim.reset(&e.s) }
        y += 30
        rl.DrawText(fmt.ctprintf("Time ms: %.0f", p.time_on_ms), x, y, 20, rl.Color{200,205,215,255}); y += 24
        if button(x, y, 52, 30, "-50") { p.time_on_ms = max(0, p.time_on_ms-50); sim.reset(&e.s) }
        if button(x+58, y, 52, 30, "+50") { p.time_on_ms += 50; sim.reset(&e.s) }
        y += 34

    case graph.Table1D_Params:
        rl.DrawText(fmt.ctprintf("Table1D points: %d", len(p.x)), x, y, 20, rl.Color{200,205,215,255}); y += 24
        // show/edit a few points simply
        max_show := min(len(p.x), 6)
        for i in 0..<max_show {
            rl.DrawText(fmt.ctprintf("[%d] x=%.1f y=%.1f", i, p.x[i], p.y[i]), x, y, 18, rl.Color{180,190,200,255}); y += 20
        }
        if len(p.x) > max_show {
            rl.DrawText(fmt.ctprintf("... (%d more)", len(p.x)-max_show), x, y, 18, rl.Color{150,155,165,255}); y += 20
        }
        y += 4
        if button(x, y, 90, 30, "Add Pt") {
            last_x: f32 = 0
            last_y: f32 = 0
            if len(p.x) > 0 { last_x = p.x[len(p.x)-1]; last_y = p.y[len(p.y)-1] }
            append(&p.x, last_x + 10)
            append(&p.y, last_y)
            sim.reset(&e.s)
        }
        y += 34

    case graph.Table2D_Params:
        rl.DrawText(fmt.ctprintf("Table2D %dx%d", len(p.x), len(p.y)), x, y, 20, rl.Color{200,205,215,255}); y += 24
        // clamp selection
        if e.table_row < 0 { e.table_row = 0 }
        if e.table_col < 0 { e.table_col = 0 }
        if len(p.y) > 0 && e.table_row >= len(p.y) { e.table_row = len(p.y)-1 }
        if len(p.x) > 0 && e.table_col >= len(p.x) { e.table_col = len(p.x)-1 }
        rl.DrawText(fmt.ctprintf("cell r=%d c=%d", e.table_row, e.table_col), x, y, 20, rl.Color{180,190,200,255}); y += 24
        if button(x, y, 40, 30, "r-") && e.table_row > 0 { e.table_row -= 1 }
        if button(x+46, y, 40, 30, "r+") && e.table_row < len(p.y)-1 { e.table_row += 1 }
        if button(x+92, y, 40, 30, "c-") && e.table_col > 0 { e.table_col -= 1 }
        if button(x+138, y, 40, 30, "c+") && e.table_col < len(p.x)-1 { e.table_col += 1 }
        y += 34
        if len(p.x) > 0 && len(p.y) > 0 {
            idx := e.table_row*len(p.x) + e.table_col
            if idx >= 0 && idx < len(p.z) {
                rl.DrawText(fmt.ctprintf("x=%.1f y=%.1f z=%.3f", p.x[e.table_col], p.y[e.table_row], p.z[idx]), x, y, 20, rl.Color{140,220,160,255}); y += 24
                if button(x, y, 52, 30, "-1") { p.z[idx] -= 1; sim.reset(&e.s) }
                if button(x+58, y, 52, 30, "+1") { p.z[idx] += 1; sim.reset(&e.s) }
                if button(x+116, y, 52, 30, "-.1") { p.z[idx] -= 0.1; sim.reset(&e.s) }
                if button(x+174, y, 52, 30, "+.1") { p.z[idx] += 0.1; sim.reset(&e.s) }
                y += 34
            }
        }
    }

    y += 10
    rl.DrawText("Ports:", x, y, 20, rl.Color{200, 205, 215, 255}); y += 22
    for p in n.inputs {
        vstr := "---"
        if v, ok := sim.get_port_value(&e.s, n.id, p.id); ok { vstr = fmt.tprintf("%.4f", v) }
        rl.DrawText(fmt.ctprintf("in  %-8s = %s", p.name, vstr), x, y, 20, rl.Color{160, 200, 170, 255}); y += 18
    }
    for p in n.outputs {
        vstr := "---"
        if v, ok := sim.get_port_value(&e.s, n.id, p.id); ok { vstr = fmt.tprintf("%.4f", v) }
        rl.DrawText(fmt.ctprintf("out %-8s = %s", p.name, vstr), x, y, 20, rl.Color{160, 200, 170, 255}); y += 18
    }

    // Node state (for M3+ stateful nodes; show if present)
    if st, ok := sim.get_node_state(&e.s, n.id); ok {
        y += 8
        rl.DrawText("State:", x, y, 20, rl.Color{200, 205, 215, 255}); y += 22
        rl.DrawText(fmt.ctprintf("b=%v f=%.3f accum=%.3f prev=%.3f", st.b, st.f, st.accum, st.prev), x, y, 20, rl.Color{180, 180, 190, 255})
    }
}

draw_status_bar :: proc(e: ^Editor) {
    h := rl.GetScreenHeight()
    w := rl.GetScreenWidth()
    y := h - 28
    rl.DrawRectangle(0, y, w, 28, rl.Color{20, 22, 28, 245})
    rl.DrawLine(0, y, w, y, rl.Color{70, 74, 84, 255})
    status := e.status
    if status == "" { status = "Ready" }
    msg := fmt.ctprintf("%s | nodes:%d links:%d | eval: %.1fus avg: %.1fus max: %.1fus | blob: n/a | %s",
        status, len(e.g.nodes), len(e.g.links), e.last_eval_us, e.avg_eval_us, e.max_eval_us, e.s.err)
    rl.DrawText(msg, 10, y+6, 20, rl.Color{200, 205, 210, 255})
}

button :: proc(x, y, w, h: i32, label: string) -> bool {
    r := rl.Rectangle{f32(x), f32(y), f32(w), f32(h)}
    mouse := rl.GetMousePosition()
    hover := rl.CheckCollisionPointRec(mouse, r)
    down := hover && rl.IsMouseButtonDown(.LEFT)
    bg := rl.Color{55, 60, 72, 255}
    if hover { bg = rl.Color{75, 82, 98, 255} }
    if down { bg = rl.Color{90, 100, 120, 255} }
    rl.DrawRectangleRounded(r, 0.2, 4, bg)
    rl.DrawRectangleRoundedLinesEx(r, 0.2, 4, 1, rl.Color{100, 106, 120, 255})
    text := fmt.ctprintf("%s", label)
    tw := rl.MeasureText(text, 16)
    rl.DrawText(text, x + (w-tw)/2, y + (h-16)/2, 20, rl.Color{235, 238, 242, 255})
    return hover && rl.IsMouseButtonReleased(.LEFT)
}

slider :: proc(x, y, w, h: i32, value, lo, hi: f32) -> f32 {
    r := rl.Rectangle{f32(x), f32(y), f32(w), f32(h)}
    rl.DrawRectangleRounded(r, 0.3, 4, rl.Color{50, 54, 62, 255})
    t := clamp((value - lo) / (hi - lo + 0.0001), 0, 1)
    knob_x := f32(x) + t * f32(w)
    rl.DrawRectangleRounded(rl.Rectangle{f32(x), f32(y), t*f32(w), f32(h)}, 0.3, 4, rl.Color{70, 120, 160, 255})
    rl.DrawCircleV({knob_x, f32(y) + f32(h)/2}, f32(h)/2 + 2, rl.Color{220, 225, 235, 255})

    mouse := rl.GetMousePosition()
    if rl.IsMouseButtonDown(.LEFT) && rl.CheckCollisionPointRec(mouse, rl.Rectangle{f32(x)-4, f32(y)-4, f32(w)+8, f32(h)+8}) {
        nt := clamp((mouse.x - f32(x)) / f32(w), 0, 1)
        return lo + nt*(hi-lo)
    }
    return value
}
