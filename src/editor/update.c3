module editor;

import graph;
import sim;
import raylib6::rl;
import std::core::mem;
import std::io;
import std::math;
import std::core::string;

// Constants
// Editor struct (defined in editor.c3)
// ... (imported from editor module)

fn void update(Editor* e) {
    if (e.picker.mode == Picker_Mode.NONE) {
        handle_camera(e);
        handle_shortcuts(e);
        handle_mouse(e);
    }
    update_sim(e);
}

fn void handle_camera(Editor* e) {
    bool panning = rl::is_mouse_button_down((RLMouseButton)2) || (rl::is_key_down((RLKeyboardKey)32) && rl::is_mouse_button_down((RLMouseButton)0));
    if (panning) {
        rl::RLVector2 delta = rl::get_mouse_delta();
        e.camera.target.x -= delta.x / e.camera.zoom;
        e.camera.target.y -= delta.y / e.camera.zoom;
    }
    float wheel = rl::get_mouse_wheel_move();
    if (wheel != 0) {
        rl::RLVector2 mouse = rl::get_mouse_position();
        rl::RLVector2 mw_before = rl::get_screen_to_world2d(mouse, e.camera);
        float zoom_factor = 1.0f + 0.1f * wheel;
        e.camera.zoom = math::clamp(e.camera.zoom * zoom_factor, 0.1f, 8.0f);
        rl::RLVector2 mw_after = rl::get_screen_to_world2d(mouse, e.camera);
        e.camera.target.x += mw_before.x - mw_after.x;
        e.camera.target.y += mw_before.y - mw_after.y;
    }
    if (rl::is_key_pressed((RLKeyboardKey)268)) {
        e.camera.target.x = 0; e.camera.target.y = 0;
        e.camera.offset.x = 0; e.camera.offset.y = 0;
        e.camera.zoom = 1.0f;
    }
}

fn void handle_shortcuts(Editor* e) {
    if (rl::is_key_down((RLKeyboardKey)341) && rl::is_key_pressed((RLKeyboardKey)83)) {
        if (graph::save_json(&e.g, "examples/demo_graph.json")) {
            e.status = "Saved examples/demo_graph.json";
        } else {
            e.status = "Save failed";
        }
        return;
    }
    if (rl::is_key_down((RLKeyboardKey)341) && rl::is_key_pressed((RLKeyboardKey)79)) {
        Graph ng = graph::load_json("examples/demo_graph.json");
        if (ng.nodes.size > 0) {
            graph::delete_graph(&e.g);
            e.g = ng;
            e.s.g = &e.g;
            e.selected_node = 0;
            e.selected_link = -1;
            space_out_graph(&e.g, 1.6f);
            clear_scenario(e);
            graph_changed(e);
            e.status = "Loaded examples/demo_graph.json";
        } else {
            graph::delete_graph(&ng);
            e.status = "Load failed";
        }
        return;
    }
    if (rl::is_key_pressed((RLKeyboardKey)261) || rl::is_key_pressed((RLKeyboardKey)259)) {
        if (e.selected_node != 0) {
            graph::remove_node(&e.g, e.selected_node);
            e.selected_node = 0;
            graph_changed(e);
            e.status = "Node deleted";
        } else if (e.selected_link >= 0 && e.selected_link < (int)e.g.links.size) {
            // remove link
            for (sz i = e.g.links.size; i > 0; i--) {
                if ((int)(i-1) == e.selected_link) {
                    e.g.links.remove_at(i-1);
                    break;
                }
            }
            e.selected_link = -1;
            graph_changed(e);
            e.status = "Link deleted";
        }
    }
    if (rl::is_key_pressed((RLKeyboardKey)82)) {
        e.running = !e.running;
    }
    if (rl::is_key_pressed((RLKeyboardKey)78)) {
        next_eval(e);
    }
    if (rl::is_key_pressed((RLKeyboardKey)83)) {
        step_node(e);
    }
    if (rl::is_key_pressed((RLKeyboardKey)93)) {
        load_example(e, e.example_index + 1);
    }
    if (rl::is_key_pressed((RLKeyboardKey)91)) {
        load_example(e, e.example_index - 1);
    }
}

fn void next_eval(Editor* e) {
    if (e.scenario_loaded) {
        // Advance to next line of input. If mid-step, finish current row first? No:
        // "advance to the next line of input" - so load next row and eval it.
        // If we're mid-row, discard partial progress and move to next row.
        e.s.cursor = 0;
        apply_scenario_row(e); // applies current row and advances index
        sim::eval(&e.s);
        e.status = string::tformat("Next line %d/%d", e.scenario_current, e.scenario_row_count);
    } else {
        e.s.dt_ms = e.tick_dt_ms;
        sim::eval(&e.s);
        e.status = "Next eval done";
    }
}

fn void step_node(Editor* e) {
    e.s.dt_ms = e.tick_dt_ms;
    // At start of a new eval, apply next scenario row (if any).
    if (e.scenario_loaded && (e.s.cursor == 0 || e.s.cursor >= (sz)e.s.order.size)) {
        // If cursor is past end, sim::step_node will wrap; apply row now.
        if (e.s.cursor >= (sz)e.s.order.size) e.s.cursor = 0;
        apply_scenario_row(e);
    }
    sim::step_node(&e.s);
    if (e.s.last_node != 0) {
        Node*? n_opt = graph::find_node(&e.g, e.s.last_node);
        if (catch n_opt) {
            e.status = "Stepped node";
        } else {
            Node* n = n_opt;
            e.status = string::tformat("Stepped: %s", graph::node_kind_name(n.kind));

        }
    } else {
        e.status = "Step wrapped / no nodes";
    }
    // If we completed the row, next step will load next line.
    if (e.scenario_loaded && e.s.cursor >= (sz)e.s.order.size) {
        e.status = string::tformat("%s (row complete, next step loads next line)", e.status);
    }
}

fn void update_sim(Editor* e) {
    if (!e.running) return;
    e.accum_time += rl::get_frame_time() * 1000.0f;
    if (e.accum_time < e.tick_dt_ms) return;
    e.accum_time = 0;
    if (e.scenario_loaded) {
        // Run mode: step through nodes in realtime; auto-advance rows when row completes.
        if (e.s.cursor == 0 || e.s.cursor >= (sz)e.s.order.size) {
            if (e.s.cursor >= (sz)e.s.order.size) e.s.cursor = 0;
            apply_scenario_row(e);
        }
        sim::step_node(&e.s);
    } else {
        e.s.dt_ms = e.tick_dt_ms;
        sim::eval(&e.s);
    }
}

fn void handle_mouse(Editor* e) {
    rl::RLVector2 mouse = rl::get_mouse_position();
    int sw = rl::get_screen_width();
    bool over_ui = (mouse.y < (float)TOP_H) || (mouse.x >= (float)(sw - PANEL_W));
    // Right click opens add menu
    if (!over_ui && rl::is_mouse_button_pressed((RLMouseButton)1)) {
        e.show_add_menu = true;
        e.add_menu_pos[0] = mouse.x;
        e.add_menu_pos[1] = mouse.y;
        rl::RLVector2 w = rl::get_screen_to_world2d(mouse, e.camera);
        e.add_menu_world[0] = w.x;
        e.add_menu_world[1] = w.y;
        e.selected_node = 0;
        e.selected_link = -1;
        return;
    }
    // Left click pressed
    if (!over_ui && rl::is_mouse_button_pressed((RLMouseButton)0)) {
        rl::RLVector2 world = rl::get_screen_to_world2d(mouse, e.camera);
        // Port hit first (for connecting)
        // Check output ports for link start
        bool started_link = false;
        for (sz i = 0; i < (sz)e.g.nodes.size; i++) {
            graph::Node* n = &e.g.nodes[i];
            for (sz j = 0; j < (sz)n.outputs.size; j++) {
                rl::RLVector2 pos = output_port_pos(n, (int)j);
                float dx = world.x - pos.x;
                float dy = world.y - pos.y;
                if (math::sqrt(dx*dx + dy*dy) < (PORT_R + 4)) {
                    e.linking = true;
                    e.link_from_node = n.id;
                    e.link_from_port = n.outputs[j].id;
                    e.link_from_pos[0] = pos.x;
                    e.link_from_pos[1] = pos.y;
                    e.selected_node = 0;
                    e.selected_link = -1;
                    started_link = true;
                    break;
                }
            }
            if (started_link) break;
        }
        if (started_link) return;

        // Node hit
        for (sz i = (sz)e.g.nodes.size; i > 0; i--) {
            graph::Node* n = &e.g.nodes[i-1];
            rl::RLRectangle r = { n.pos[0], n.pos[1], NODE_W, node_height(n) };
            if (rl::check_collision_point_rec(world, r)) {
                e.selected_node = n.id;
                e.selected_link = -1;
                e.dragging_node = true;
                e.drag_offset[0] = world.x - n.pos[0];
                e.drag_offset[1] = world.y - n.pos[1];
                return;
            }
        }

        // Link hit
        int li = hit_link(e, world);
        if (li >= 0) {
            e.selected_link = li;
            e.selected_node = 0;
            return;
        }

        // Empty space
        e.selected_node = 0;
        e.selected_link = -1;
    }

    // Dragging node
    if (e.dragging_node && rl::is_mouse_button_down((RLMouseButton)0)) {
        rl::RLVector2 world = rl::get_screen_to_world2d(mouse, e.camera);
        graph::Node*? n_opt = graph::find_node(&e.g, e.selected_node);
        if (catch n_opt) { return; }
        graph::Node* n = n_opt;
        if (n != null) {
            n.pos[0] = world.x - e.drag_offset[0];
            n.pos[1] = world.y - e.drag_offset[1];
        }
    }
    if (e.dragging_node && rl::is_mouse_button_released((RLMouseButton)0)) {
        e.dragging_node = false;
    }

    // Linking (drag from output to input)
    if (e.linking) {
        rl::RLVector2 world = rl::get_screen_to_world2d(mouse, e.camera);
        if (rl::is_mouse_button_released((RLMouseButton)0)) {
            // Check if released over an input port
            for (sz i = 0; i < (sz)e.g.nodes.size; i++) {
                graph::Node* n = &e.g.nodes[i];
                for (sz j = 0; j < (sz)n.inputs.size; j++) {
                    rl::RLVector2 pos = input_port_pos(n, (int)j);
                    float dx = world.x - pos.x;
                    float dy = world.y - pos.y;
                    if (math::sqrt(dx*dx + dy*dy) < (PORT_R + 4)) {
                        if (graph::connect(&e.g, e.link_from_node, e.link_from_port, n.id, n.inputs[j].id)) {
                            graph_changed(e);
                            e.status = "Connected";
                        } else {
                            e.status = "Invalid connection";
                        }
                        break;
                    }
                }
            }
            e.linking = false;
        }
    }
}

fn int hit_link(Editor* e, rl::RLVector2 world) {
    for (sz i = 0; i < (sz)e.g.links.size; i++) {
        graph::Link* l = &e.g.links[i];
        graph::Node*? src_opt = graph::find_node(&e.g, l.from_node);
        if (catch src_opt) continue;
        graph::Node*? dst_opt = graph::find_node(&e.g, l.to_node);
        if (catch dst_opt) continue;
        graph::Node* src = src_opt;
        graph::Node* dst = dst_opt;

        // find port indices
        int si = -1;
        for (sz j = 0; j < (sz)src.outputs.size; j++) {
            if (src.outputs[j].id == l.from_port) { si = (int)j; break; }
        }
        int di = -1;
        for (sz j = 0; j < (sz)dst.inputs.size; j++) {
            if (dst.inputs[j].id == l.to_port) { di = (int)j; break; }
        }
        if (si < 0 || di < 0) continue;

        rl::RLVector2 p0 = output_port_pos(src, si);
        rl::RLVector2 p3 = input_port_pos(dst, di);
        float dx = (p3.x - p0.x) * 0.5f;
        if (dx < 40) dx = 40;
        rl::RLVector2 p1 = { p0.x + dx, p0.y };
        rl::RLVector2 p2 = { p3.x - dx, p3.y };
        rl::RLVector2 prev = p0;
        for (int s = 1; s <= 20; s++) {
            float t = (float)s / 20.0f;
            float u = 1 - t;
            rl::RLVector2 cur = {
                u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x,
                u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y
            };
            // distance from point to segment prev-cur
            float vx = cur.x - prev.x;
            float vy = cur.y - prev.y;
            float wx = world.x - prev.x;
            float wy = world.y - prev.y;
            float c1 = wx*vx + wy*vy;
            float c2 = vx*vx + vy*vy;
            float tt = c2 > 0 ? c1 / c2 : 0;
            if (tt < 0) tt = 0;
            if (tt > 1) tt = 1;
            float px = prev.x + tt * vx;
            float py = prev.y + tt * vy;
            float ddx = world.x - px;
            float ddy = world.y - py;
            if (math::sqrt(ddx*ddx + ddy*ddy) < 6) {
                return (int)i;
            }
            prev = cur;
        }
    }
    return -1;
}

fn NodeId hit_node(Editor* e, float[2] world) {
    for (sz i = (sz)e.g.nodes.size; i > 0; i--) {
        graph::Node* n = &e.g.nodes[i-1];
        rl::RLRectangle r = { n.pos[0], n.pos[1], NODE_W, node_height(n) };
        if (rl::check_collision_point_rec((rl::RLVector2){ world[0], world[1] }, r)) {
            return n.id;
        }
    }
    return 0;
}

