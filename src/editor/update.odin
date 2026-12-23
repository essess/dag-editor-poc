package editor

import "core:fmt"
import "core:math"
import "core:strings"
import "core:strconv"
import "core:time"
import rl "vendor:raylib"

import "../graph"
import "../sim"

PANEL_W :: 400
TOP_H :: 48

update :: proc(e: ^Editor) {
    if e.picker.mode != .None {
        // picker handles its own input in draw; just skip world interaction
        update_sim(e)
        return
    }
    handle_camera(e)
    handle_shortcuts(e)
    handle_mouse(e)
    update_sim(e)
}

handle_camera :: proc(e: ^Editor) {
    panning := rl.IsMouseButtonDown(.MIDDLE) || (rl.IsKeyDown(.SPACE) && rl.IsMouseButtonDown(.LEFT))
    if panning {
        delta := rl.GetMouseDelta()
        e.camera.target -= delta / e.camera.zoom
    }
    wheel := rl.GetMouseWheelMove()
    mouse := rl.GetMousePosition()
    // Don't zoom when over right panel.
    if wheel != 0 && mouse.x < f32(rl.GetScreenWidth() - PANEL_W) {
        mouse_world_before := rl.GetScreenToWorld2D(mouse, e.camera)
        zoom_factor: f32 = 1.0 + 0.1 * wheel
        e.camera.zoom = clamp(e.camera.zoom * zoom_factor, 0.1, 8.0)
        mouse_world_after := rl.GetScreenToWorld2D(mouse, e.camera)
        e.camera.target += mouse_world_before - mouse_world_after
    }
    if rl.IsKeyPressed(.HOME) {
        e.camera.target = {0, 0}
        e.camera.offset = {0, 0}
        e.camera.zoom = 1.0
    }
}

handle_shortcuts :: proc(e: ^Editor) {
    // Save/Load
    if rl.IsKeyDown(.LEFT_CONTROL) && rl.IsKeyPressed(.S) {
        if graph.save_json(&e.g, "examples/demo_graph.json") {
            e.status = "Saved examples/demo_graph.json"
        } else {
            e.status = "Save failed"
        }
        return
    }
    if rl.IsKeyDown(.LEFT_CONTROL) && rl.IsKeyPressed(.O) {
        ng, ok := graph.load_json("examples/demo_graph.json")
        if ok {
            graph.delete_graph(&e.g)
            e.g = ng
            e.s.g = &e.g
            e.selected_node = 0
            e.selected_link = -1
            sim.reset(&e.s)
            e.status = "Loaded examples/demo_graph.json"
        } else {
            graph.delete_graph(&ng)
            e.status = "Load failed"
        }
        return
    }

    if rl.IsKeyPressed(.DELETE) || rl.IsKeyPressed(.BACKSPACE) {
        // Avoid deleting while typing (we have no text input yet; safe).
        if e.selected_node != 0 {
            graph.remove_node(&e.g, e.selected_node)
            e.selected_node = 0
            sim.reset(&e.s)
            e.status = "Node deleted"
        } else if e.selected_link >= 0 && e.selected_link < len(e.g.links) {
            ordered_remove(&e.g.links, e.selected_link)
            e.selected_link = -1
            sim.reset(&e.s)
            e.status = "Link deleted"
        }
    }

    if rl.IsKeyPressed(.SPACE) && !rl.IsMouseButtonDown(.LEFT) {
        // Space alone toggles run/pause (only when not panning gesture started this frame is ambiguous;
        // we use key pressed and ignore if mouse down left handled above as pan. Accept small quirk.)
        // Better: use R for run toggle.
    }
    if rl.IsKeyPressed(.R) {
        e.running = !e.running
    }
    if rl.IsKeyPressed(.N) {
        next_eval(e)
    }
    if rl.IsKeyPressed(.S) {
        step_node(e)
    }
    if rl.IsKeyPressed(.RIGHT_BRACKET) {
        load_example(e, e.example_index + 1)
    }
    if rl.IsKeyPressed(.LEFT_BRACKET) {
        load_example(e, e.example_index - 1)
    }
}

scenario_begin_tick :: proc(e: ^Editor) {
    if !e.scenario.loaded { return }
    if e.scenario.current >= len(e.scenario.rows) {
        // Exhausted: wrap to top like reload.
        sim.reset(&e.s)
        e.scenario.current = 0
        e.status = "Scenario wrapped to start"
    }
    apply_scenario_row(e)
}

update_sim :: proc(e: ^Editor) {
    if !e.running { return }

    if e.scenario.loaded {
        e.accum_time += rl.GetFrameTime() * 1000.0
        for e.accum_time >= e.tick_dt_ms {
            e.accum_time -= e.tick_dt_ms
            // Each iteration = one full step (one row/eval).
            scenario_begin_tick(e)
            t0 := time.now()
            sim.eval(&e.s)
            record_eval_time(e, time.since(t0))
            // Allow wrapping to continue naturally.
            if !e.running { break }
        }
        return
    }

    // Free-run: one eval per frame using tick_dt_ms.
    e.accum_time += rl.GetFrameTime() * 1000.0
    if e.accum_time < e.tick_dt_ms { return }
    e.accum_time = 0
    e.s.dt_ms = e.tick_dt_ms
    t0 := time.now()
    sim.eval(&e.s)
    record_eval_time(e, time.since(t0))
}

record_eval_time :: proc(e: ^Editor, dur: time.Duration) {
    us := time.duration_microseconds(dur)
    e.last_eval_us = us
    if us > e.max_eval_us { e.max_eval_us = us }
    // simple running average
    e.profile_samples += 1
    n := f64(e.profile_samples)
    e.avg_eval_us = e.avg_eval_us + (us - e.avg_eval_us) / n
}

// next_eval advances one full evaluation (one scenario row if loaded, then a full eval).
next_eval :: proc(e: ^Editor) {
    if e.scenario.loaded {
        scenario_begin_tick(e)
    }
    e.s.dt_ms = e.tick_dt_ms
    t0 := time.now()
    sim.eval(&e.s)
    record_eval_time(e, time.since(t0))
    e.status = "Next"
}

// step_node advances a single node in the current evaluation.
step_node :: proc(e: ^Editor) {
    if sim.eval_done(&e.s) && e.scenario.loaded {
        scenario_begin_tick(e)
    }
    e.s.dt_ms = e.tick_dt_ms
    t0 := time.now()
    nid, _, ok := sim.step_node(&e.s)
    record_eval_time(e, time.since(t0))
    if ok {
        n := graph.find_node(&e.g, nid)
        name := n != nil ? n.name : "?"
        e.status = fmt.tprintf("Node: %s", name)
    }
}

apply_scenario_row :: proc(e: ^Editor) {
    if e.scenario.current >= len(e.scenario.rows) { return }
    row := &e.scenario.rows[e.scenario.current]
    dt := e.scenario.dt_default_ms
    if row.has_dt { dt = row.dt_ms }
    e.tick_dt_ms = dt
    e.s.dt_ms = dt

    // Apply all mapped inputs.
    for &n in e.g.nodes {
        if n.kind != .Input { continue }
        pname := ""
        if p, ok := n.params.(graph.Input_Params); ok { pname = p.name }
        if pname == "" { pname = n.name }
        if v, exists := row.values[pname]; exists {
            sim.set_input(&e.s, n.id, v)
        }
    }
    e.scenario.current += 1
}

handle_mouse :: proc(e: ^Editor) {
    mouse := rl.GetMousePosition()
    in_panel := mouse.x >= f32(rl.GetScreenWidth() - PANEL_W)
    in_top := mouse.y < f32(TOP_H)
    if in_panel || in_top {
        // Panel/top handle their own clicks; don't do canvas interactions.
        if rl.IsMouseButtonReleased(.LEFT) {
            e.dragging_node = false
            e.linking = false
        }
        return
    }

    world := screen_to_world(e, mouse)

    // Right click opens add menu.
    if rl.IsMouseButtonPressed(.RIGHT) {
        e.show_add_menu = true
        e.add_menu_pos = mouse
        e.add_menu_world = world
        e.selected_node = 0
        e.selected_link = -1
        return
    }

    if e.show_add_menu {
        if rl.IsMouseButtonPressed(.LEFT) {
            // click outside menu closes it (menu handling is in draw_ui via button rects; simple approach here)
            // handled in draw/ui pass
        }
        return
    }

    if rl.IsMouseButtonPressed(.LEFT) {
        // Port hit first.
        if nid, pid, is_out, ok := hit_port(e, world); ok {
            if is_out {
                e.linking = true
                e.link_from_node = nid
                e.link_from_port = pid
                e.link_from_pos = port_world_pos(e, nid, pid, true)
                e.selected_node = 0
                e.selected_link = -1
                return
            } else {
                // Clicking input port: select existing link if any (for deletion)
                if l, found := graph.link_for_input(&e.g, nid, pid); found {
                    e.selected_link = find_link_index(e, l)
                    e.selected_node = 0
                    return
                }
            }
        }

        // Node hit.
        if nid := hit_node(e, world); nid != 0 {
            e.selected_node = nid
            e.selected_link = -1
            n := graph.find_node(&e.g, nid)
            if n != nil {
                e.dragging_node = true
                e.drag_offset = world - n.pos
            }
            return
        }

        // Link hit.
        if li := hit_link(e, world); li >= 0 {
            e.selected_link = li
            e.selected_node = 0
            return
        }

        // Empty space.
        e.selected_node = 0
        e.selected_link = -1
    }

    if e.dragging_node && rl.IsMouseButtonDown(.LEFT) {
        n := graph.find_node(&e.g, e.selected_node)
        if n != nil {
            n.pos = world - e.drag_offset
        }
    }
    if e.dragging_node && rl.IsMouseButtonReleased(.LEFT) {
        e.dragging_node = false
    }

    if e.linking {
        e.link_from_pos = port_world_pos(e, e.link_from_node, e.link_from_port, true)
        if rl.IsMouseButtonReleased(.LEFT) {
            // complete link?
            if nid, pid, is_out, ok := hit_port(e, world); ok && !is_out {
                if graph.connect(&e.g, e.link_from_node, e.link_from_port, nid, pid) {
                    sim.reset(&e.s)
                    e.status = "Connected"
                } else {
                    e.status = "Invalid connection"
                }
            }
            e.linking = false
        }
    }
}

hit_node :: proc(e: ^Editor, world: [2]f32) -> graph.Node_Id {
    // reverse so topmost (last drawn) wins
    #reverse for &n in e.g.nodes {
        r := node_rect(&n)
        if rl.CheckCollisionPointRec(world, r) {
            return n.id
        }
    }
    return 0
}

hit_port :: proc(e: ^Editor, world: [2]f32) -> (graph.Node_Id, graph.Port_Id, bool, bool) {
    for &n in e.g.nodes {
        for p, i in n.inputs {
            pos := input_port_pos(&n, i)
            if rl.CheckCollisionPointCircle(world, pos, PORT_R + 3) {
                return n.id, p.id, false, true
            }
        }
        for p, i in n.outputs {
            pos := output_port_pos(&n, i)
            if rl.CheckCollisionPointCircle(world, pos, PORT_R + 3) {
                return n.id, p.id, true, true
            }
        }
    }
    return 0, 0, false, false
}

hit_link :: proc(e: ^Editor, world: [2]f32) -> int {
    // simple distance check to bezier midpoint segments
    for l, i in e.g.links {
        src := graph.find_node(&e.g, l.from_node)
        dst := graph.find_node(&e.g, l.to_node)
        if src == nil || dst == nil { continue }
        si := port_index_by_id(src.outputs[:], l.from_port)
        di := port_index_by_id(dst.inputs[:], l.to_port)
        if si < 0 || di < 0 { continue }
        p0 := output_port_pos(src, si)
        p3 := input_port_pos(dst, di)
        dx := abs(p3.x - p0.x) * 0.5
        if dx < 40 { dx = 40 }
        p1 := [2]f32{p0.x + dx, p0.y}
        p2 := [2]f32{p3.x - dx, p3.y}
        // sample points
        prev := p0
        steps := 20
        for s in 1 ..= steps {
            t := f32(s) / f32(steps)
            cur := bezier3(p0, p1, p2, p3, t)
            if dist_point_seg(world, prev, cur) < 6 {
                return i
            }
            prev = cur
        }
    }
    return -1
}

bezier3 :: proc(p0, p1, p2, p3: [2]f32, t: f32) -> [2]f32 {
    u := 1 - t
    return u*u*u*p0 + 3*u*u*t*p1 + 3*u*t*t*p2 + t*t*t*p3
}

dist_point_seg :: proc(p, a, b: [2]f32) -> f32 {
    ab := b - a
    denom := ab.x*ab.x + ab.y*ab.y
    t: f32 = 0
    if denom > 0 {
        t = clamp(((p.x-a.x)*ab.x + (p.y-a.y)*ab.y) / denom, 0, 1)
    }
    proj := a + ab*t
    d := p - proj
    return math.sqrt(d.x*d.x + d.y*d.y)
}

port_world_pos :: proc(e: ^Editor, node_id: graph.Node_Id, port_id: graph.Port_Id, is_out: bool) -> [2]f32 {
    n := graph.find_node(&e.g, node_id)
    if n == nil { return {0, 0} }
    if is_out {
        idx := port_index_by_id(n.outputs[:], port_id)
        if idx >= 0 { return output_port_pos(n, idx) }
    } else {
        idx := port_index_by_id(n.inputs[:], port_id)
        if idx >= 0 { return input_port_pos(n, idx) }
    }
    return n.pos
}

find_link_index :: proc(e: ^Editor, l: graph.Link) -> int {
    for x, i in e.g.links {
        if x.from_node == l.from_node && x.from_port == l.from_port && x.to_node == l.to_node && x.to_port == l.to_port {
            return i
        }
    }
    return -1
}
