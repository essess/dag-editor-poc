module editor;

import graph;
import sim;
import compile;
import raylib6::rl;
import std::core::mem;
import std::io;
import std::math;
import std::core::string;

fn void draw_ui(Editor* e) {
    draw_top_bar(e);
    draw_inspector(e);
    draw_add_menu(e);
    picker_draw(e);
    draw_status_bar(e);
}

fn void draw_top_bar(Editor* e) {
    int w = rl::get_screen_width();
    rl::draw_rectangle(0, 0, w, TOP_H, (rl::RLColor){ 24, 26, 32, 245 });
    rl::draw_line(0, TOP_H, w, TOP_H, (rl::RLColor){ 70, 74, 84, 255 });

    if (e.picker.mode != Picker_Mode.NONE) {
        rl::draw_text("Picker open...", 10, 14, 20, (rl::RLColor){ 180, 180, 190, 255 });
        return;
    }

    int x = 10;
    int y = 9;
    if (button(x, y, 80, 30, e.running ? "Pause" : "Run")) { e.running = !e.running; e.status = e.running ? "Running" : "Paused"; }
    x += 88;
    if (button(x, y, 80, 30, "Next")) { e.running = false; next_eval(e); }
    x += 88;
    if (button(x, y, 80, 30, "Step")) { e.running = false; step_node(e); }
    x += 118;
    if (button(x, y, 70, 30, "Reset")) {
        e.running = false;
        graph_changed(e);
        e.scenario_current = 0;
        e.accum_time = 0;
        e.status = "Reset";
    }
    x += 78;
    if (button(x, y, 90, 30, "Examples")) {
        // cycle example
        load_example(e, e.example_index + 1);
    }
    x += 98;
    if (button(x, y, 80, 30, "Redraw")) {
        relayout_graph(e);
    }
    x += 88;
    if (button(x, y, 80, 30, "Open")) {
        picker_open(e, 1, ".");
    }
    x += 88;
    if (button(x, y, 80, 30, "Save")) {
        picker_open(e, 3, ".");
    }
    x += 88;

    // dt control
    rl::draw_text((ZString)"dt:", x, y+4, 20, (rl::RLColor){ 200, 200, 205, 255 });
    x += 34;
    if (button(x, y, 30, 30, "-")) { e.tick_dt_ms = math::max(1.0f, e.tick_dt_ms - 1); }
    x += 36;
    rl::draw_text(string::tformat_zstr("%.1f", e.tick_dt_ms), x, y+4, 20, (rl::RLColor){ 240, 240, 245, 255 });
    x += 60;
    if (button(x, y, 30, 30, "+")) { e.tick_dt_ms += 1; }
    x += 40;

    // step info
    String info;
    if (e.scenario_loaded) {
        info = string::tformat("row %d/%d  step %d/%d", e.scenario_current, e.scenario_row_count, (int)e.s.cursor, (int)e.s.order.len());
    } else {
        info = string::tformat("step %d/%d", (int)e.s.cursor, (int)e.s.order.len());
    }
    rl::draw_text((ZString)info.zstr_copy(mem), x, y+4, 20, (rl::RLColor){ 170, 200, 220, 255 });
}

fn void draw_inspector(Editor* e) {
    int sw = rl::get_screen_width();
    int sh = rl::get_screen_height();
    int x0 = sw - PANEL_W;
    rl::draw_rectangle(x0, TOP_H, PANEL_W, sh - TOP_H, (rl::RLColor){ 28, 30, 36, 245 });
    rl::draw_line(x0, TOP_H, x0, sh, (rl::RLColor){ 70, 74, 84, 255 });

    int x = x0 + 10;
    int y = TOP_H + 10;
    rl::draw_text("Inspector", x, y, 20, (rl::RLColor){ 240, 240, 245, 255 });
    y += 30;

    if (e.picker.mode != Picker_Mode.NONE) {
        rl::draw_text("Picker open...", x, y, 18, (rl::RLColor){ 160, 165, 175, 255 });
        return;
    }

    if (e.selected_node == 0) {
        rl::draw_text("No node selected.", x, y, 20, (rl::RLColor){ 160, 165, 175, 255 });
        y += 24;
        rl::draw_text("RMB: add node", x, y, 20, (rl::RLColor){ 130, 135, 145, 255 }); y += 20;
        rl::draw_text("Drag output->input: connect", x, y, 20, (rl::RLColor){ 130, 135, 145, 255 }); y += 20;
        rl::draw_text("Del: delete selected", x, y, 20, (rl::RLColor){ 130, 135, 145, 255 }); y += 20;
        rl::draw_text("R: run/pause  N: next  S: step", x, y, 20, (rl::RLColor){ 130, 135, 145, 255 });
        return;
    }

    graph::Node*? n_opt = graph::find_node(&e.g, e.selected_node);
    if (catch n_opt) return;
    graph::Node* n = n_opt;

    rl::draw_text((ZString)n.name.ptr, x, y, 20, (rl::RLColor){ 225, 230, 235, 255 }); y += 24;
    rl::draw_text((ZString)graph::node_kind_name(n.kind).ptr, x, y, 18, (rl::RLColor){ 170, 175, 185, 255 }); y += 28;

    // Param editing
    switch (n.params.kind) {
        case ParamKind.CONST:
            rl::draw_text("Value:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.const_p.value -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.const_p.value += 1; graph_changed(e); }
            if (button(x+92, y, 40, 24, "-.1")) { n.params.const_p.value -= 0.1f; graph_changed(e); }
            if (button(x+138, y, 40, 24, "+.1")) { n.params.const_p.value += 0.1f; graph_changed(e); }
            y += 30;
        case ParamKind.SCALE:
            rl::draw_text("Factor:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.scale_p.factor -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.scale_p.factor += 1; graph_changed(e); }
            y += 30;
            rl::draw_text("Offset:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.scale_p.offset -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.scale_p.offset += 1; graph_changed(e); }
            y += 30;
        case ParamKind.CLAMP:
            rl::draw_text("Lo:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.clamp_p.lo -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.clamp_p.lo += 1; graph_changed(e); }
            y += 30;
            rl::draw_text("Hi:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.clamp_p.hi -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.clamp_p.hi += 1; graph_changed(e); }
            y += 30;
        case ParamKind.INPUT:
            rl::draw_text("Name:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            rl::draw_text((ZString)n.params.input_p.name.ptr, x, y, 18, (rl::RLColor){ 235, 235, 240, 255 }); y += 24;
            rl::draw_text("Default:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.input_p.default_val -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.input_p.default_val += 1; graph_changed(e); }
            y += 30;
        case ParamKind.OUTPUT:
            rl::draw_text("Name:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            rl::draw_text((ZString)n.params.output_p.name.ptr, x, y, 18, (rl::RLColor){ 235, 235, 240, 255 }); y += 24;
        case ParamKind.TABLE1D:
            rl::draw_text(string::tformat_zstr("Table1D (%d pts)", (int)n.params.table1d_p.x.len), x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 24;
            rl::draw_text("(table editing not yet in UI)", x, y, 16, (rl::RLColor){ 160, 160, 170, 255 }); y += 20;
        case ParamKind.TABLE2D:
            rl::draw_text(string::tformat_zstr("Table2D (%dx%d)", (int)n.params.table2d_p.x.len, (int)n.params.table2d_p.y.len), x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 24;
            rl::draw_text("(table editing not yet in UI)", x, y, 16, (rl::RLColor){ 160, 160, 170, 255 }); y += 20;
        default:
            // no params to edit
    }

    // Stateful node param editing
    switch (n.params.kind) {
        case ParamKind.HYSTERESIS:
            rl::draw_text("Upper:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.hyst_p.upper -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.hyst_p.upper += 1; graph_changed(e); }
            y += 30;
            rl::draw_text("Lower:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.hyst_p.lower -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.hyst_p.lower += 1; graph_changed(e); }
            y += 30;
            if (button(x, y, 120, 24, n.params.hyst_p.polarity ? "Polarity: High" : "Polarity: Low")) { n.params.hyst_p.polarity = !n.params.hyst_p.polarity; graph_changed(e); }
            y += 30;
            if (button(x, y, 120, 24, n.params.hyst_p.initial ? "Initial: On" : "Initial: Off")) { n.params.hyst_p.initial = !n.params.hyst_p.initial; graph_changed(e); }
            y += 30;
        case ParamKind.DELAY:
            rl::draw_text("Time ms:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 52, 24, "-50")) { n.params.delay_p.time_ms = math::max(0.0f, n.params.delay_p.time_ms - 50); graph_changed(e); }
            if (button(x+58, y, 52, 24, "+50")) { n.params.delay_p.time_ms += 50; graph_changed(e); }
            y += 30;
        case ParamKind.LATCH:
            rl::draw_text("Default:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 80, 24, "Toggle")) { n.params.latch_p.default_state = !n.params.latch_p.default_state; graph_changed(e); }
            y += 30;
        case ParamKind.PULSE:
            rl::draw_text("Count:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-")) { if (n.params.pulse_p.count > 1) n.params.pulse_p.count -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+")) { n.params.pulse_p.count += 1; graph_changed(e); }
            y += 30;
            rl::draw_text("On ms:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 52, 24, "-50")) { n.params.pulse_p.time_on_ms = math::max(0.0f, n.params.pulse_p.time_on_ms - 50); graph_changed(e); }
            if (button(x+58, y, 52, 24, "+50")) { n.params.pulse_p.time_on_ms += 50; graph_changed(e); }
            y += 30;
            rl::draw_text("Off ms:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 52, 24, "-50")) { n.params.pulse_p.time_off_ms = math::max(0.0f, n.params.pulse_p.time_off_ms - 50); graph_changed(e); }
            if (button(x+58, y, 52, 24, "+50")) { n.params.pulse_p.time_off_ms += 50; graph_changed(e); }
            y += 30;
            if (button(x, y, 110, 24, n.params.pulse_p.retrigger ? "Retrigger: On" : "Retrigger: Off")) { n.params.pulse_p.retrigger = !n.params.pulse_p.retrigger; graph_changed(e); }
            y += 30;
            if (button(x, y, 110, 24, n.params.pulse_p.rising ? "Edge: Rising" : "Edge: Falling")) { n.params.pulse_p.rising = !n.params.pulse_p.rising; graph_changed(e); }
            y += 30;
        case ParamKind.FLASH:
            rl::draw_text("On ms:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 52, 24, "-50")) { n.params.flash_p.time_on_ms = math::max(0.0f, n.params.flash_p.time_on_ms - 50); graph_changed(e); }
            if (button(x+58, y, 52, 24, "+50")) { n.params.flash_p.time_on_ms += 50; graph_changed(e); }
            y += 30;
            rl::draw_text("Off ms:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 52, 24, "-50")) { n.params.flash_p.time_off_ms = math::max(0.0f, n.params.flash_p.time_off_ms - 50); graph_changed(e); }
            if (button(x+58, y, 52, 24, "+50")) { n.params.flash_p.time_off_ms += 50; graph_changed(e); }
            y += 30;
        case ParamKind.CHANGED:
            rl::draw_text("Threshold:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 40, 24, "-1")) { n.params.changed_p.threshold -= 1; graph_changed(e); }
            if (button(x+46, y, 40, 24, "+1")) { n.params.changed_p.threshold += 1; graph_changed(e); }
            y += 30;
            rl::draw_text("Time on ms:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
            if (button(x, y, 52, 24, "-50")) { n.params.changed_p.time_on_ms = math::max(0.0f, n.params.changed_p.time_on_ms - 50); graph_changed(e); }
            if (button(x+58, y, 52, 24, "+50")) { n.params.changed_p.time_on_ms += 50; graph_changed(e); }
            y += 30;
        default:
            // no params
    }

    // State display for stateful nodes
    if (n.kind == NodeKind.HYSTERESIS || n.kind == NodeKind.DELAY_ON || n.kind == NodeKind.DELAY_OFF ||
        n.kind == NodeKind.SR_LATCH || n.kind == NodeKind.TOGGLE || n.kind == NodeKind.PULSE ||
        n.kind == NodeKind.FLASH || n.kind == NodeKind.CHANGED || n.kind == NodeKind.EDGE_RISE ||
        n.kind == NodeKind.EDGE_FALL) {
        rl::draw_text("Stateful node (state in sim)", x, y, 16, (rl::RLColor){ 180, 180, 190, 255 }); y += 20;
    }

    // Show port values
    rl::draw_text("Ports:", x, y, 18, (rl::RLColor){ 200, 205, 215, 255 }); y += 22;
    for (sz i = 0; i < (sz)n.inputs.size; i++) {
        rl::draw_text((ZString)n.inputs[i].name.ptr, x, y, 16, (rl::RLColor){ 160, 200, 170, 255 }); y += 18;
    }
    for (sz i = 0; i < (sz)n.outputs.size; i++) {
        rl::draw_text((ZString)n.outputs[i].name.ptr, x, y, 16, (rl::RLColor){ 160, 200, 170, 255 }); y += 18;
    }

    // State (if present)
    // Node state is tracked in sim; display basic info
    rl::draw_text("State: tracked", x, y, 16, (rl::RLColor){ 180, 180, 190, 255 }); y += 20;
}

fn void draw_status_bar(Editor* e) {
    int h = rl::get_screen_height();
    int w = rl::get_screen_width();
    int y = h - 28;
    rl::draw_rectangle(0, y, w, 28, (rl::RLColor){ 20, 22, 28, 245 });
    rl::draw_line(0, y, w, y, (rl::RLColor){ 70, 74, 84, 255 });
    if (e.status.len > 0) {
        rl::draw_text((ZString)e.status.ptr, 10, y+6, 16, (rl::RLColor){ 200, 205, 210, 255 });
    } else {
        rl::draw_text((ZString)"Ready", 10, y+6, 16, (rl::RLColor){ 200, 205, 210, 255 });
    }
}

fn bool button(int x, int y, int w, int h, ZString label) {
    rl::RLRectangle r = { (float)x, (float)y, (float)w, (float)h };
    rl::RLVector2 mouse = rl::get_mouse_position();
    bool hover = rl::check_collision_point_rec(mouse, r);
    bool down = hover && rl::is_mouse_button_down((RLMouseButton)0);
    rl::RLColor bg = { 55, 60, 72, 255 };
    if (hover) bg = (rl::RLColor){ 75, 82, 98, 255 };
    if (down) bg = (rl::RLColor){ 90, 100, 120, 255 };
    rl::draw_rectangle_rounded(r, 0.2f, 4, bg);
    rl::draw_rectangle_rounded_lines_ex(r, 0.2f, 4, 1, (rl::RLColor){ 100, 106, 120, 255 });
    int tw = rl::measure_text(label, 16);
    rl::draw_text(label, x + (w - tw) / 2, y + (h - 16) / 2, 16, (rl::RLColor){ 235, 238, 242, 255 });
    return hover && rl::is_mouse_button_released((RLMouseButton)0);
}

fn float slider(int x, int y, int w, int h, float value, float lo, float hi) {
    rl::RLRectangle r = { (float)x, (float)y, (float)w, (float)h };
    rl::draw_rectangle_rounded(r, 0.3f, 4, (rl::RLColor){ 50, 54, 62, 255 });
    float t = (value - lo) / (hi - lo + 0.0001f);
    if (t < 0) t = 0; if (t > 1) t = 1;
    rl::draw_rectangle_rounded((rl::RLRectangle){ (float)x, (float)y, t * (float)w, (float)h }, 0.3f, 4, (rl::RLColor){ 70, 120, 160, 255 });
    rl::draw_circle_v((rl::RLVector2){ (float)x + t * (float)w, (float)y + (float)h / 2 }, (float)h / 2 + 2, (rl::RLColor){ 220, 225, 235, 255 });
    rl::RLVector2 mouse = rl::get_mouse_position();
    if (rl::is_mouse_button_down((RLMouseButton)0) && rl::check_collision_point_rec(mouse, (rl::RLRectangle){ (float)x - 4, (float)y - 4, (float)w + 8, (float)h + 8 })) {
        float nt = (mouse.x - (float)x) / (float)w;
        if (nt < 0) nt = 0; if (nt > 1) nt = 1;
        return lo + nt * (hi - lo);
    }
    return value;
}
