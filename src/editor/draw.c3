module editor;

import graph;
import sim;
import raylib6::rl;
import std::core::mem;
import std::io;
import std::math;
import std::core::string;

// Draw the world (grid + links + nodes)
fn void draw_world(Editor* e) {
    draw_grid(e);
    draw_links(e);
    draw_nodes(e);
    draw_link_drag(e);
}

fn void draw_grid(Editor* e) {
    float base = 32;
    float spacing = base;
    while (spacing * e.camera.zoom < 16) { spacing *= 2; }
    while (spacing * e.camera.zoom > 128) { spacing /= 2; }
    if (spacing < 1) spacing = 1;

    rl::RLVector2 top_left = rl::get_screen_to_world2d((rl::RLVector2){ 0, 0 }, e.camera);
    rl::RLVector2 bot_right = rl::get_screen_to_world2d((rl::RLVector2){ (float)rl::get_screen_width(), (float)rl::get_screen_height() }, e.camera);

    float start_x = math::floor(top_left.x / spacing) * spacing;
    float end_x = math::ceil(bot_right.x / spacing) * spacing;
    float start_y = math::floor(top_left.y / spacing) * spacing;
    float end_y = math::ceil(bot_right.y / spacing) * spacing;

    rl::RLColor line_color = { 55, 58, 66, 255 };
    rl::RLColor axis_color = { 85, 90, 100, 255 };

    float x = start_x;
    while (x <= end_x) {
        rl::RLColor c = line_color;
        if ((int)math::round((double)x) % (int)(spacing*4) == 0) c = axis_color;
        rl::draw_line_v((rl::RLVector2){ x, start_y }, (rl::RLVector2){ x, end_y }, c);
        x += spacing;
    }
    float y = start_y;
    while (y <= end_y) {
        rl::RLColor c = line_color;
        if ((int)math::round((double)y) % (int)(spacing*4) == 0) c = axis_color;
        rl::draw_line_v((rl::RLVector2){ start_x, y }, (rl::RLVector2){ end_x, y }, c);
        y += spacing;
    }

    // Origin
    rl::draw_line_v((rl::RLVector2){ -20, 0 }, (rl::RLVector2){ 20, 0 }, (rl::RLColor){ 180, 80, 80, 255 });
    rl::draw_line_v((rl::RLVector2){ 0, -20 }, (rl::RLVector2){ 0, 20 }, (rl::RLColor){ 120, 180, 120, 255 });
    rl::draw_circle_v((rl::RLVector2){ 0, 0 }, 3, (rl::RLColor){ 220, 220, 220, 255 });
}

fn void draw_links(Editor* e) {
    for (sz i = 0; i < (sz)e.g.links.size; i++) {
        graph::Link* l = &e.g.links[i];
        graph::Node*? src_opt = graph::find_node(&e.g, l.from_node);
        if (catch src_opt) continue;
        graph::Node*? dst_opt = graph::find_node(&e.g, l.to_node);
        if (catch dst_opt) continue;
        graph::Node* src = src_opt;
        graph::Node* dst = dst_opt;
        int si = graph::port_index_by_id(src.outputs.entries, (sz)src.outputs.size, l.from_port);
        int di = graph::port_index_by_id(dst.inputs.entries, (sz)dst.inputs.size, l.to_port);
        if (si < 0 || di < 0) continue;
        rl::RLVector2 p0 = output_port_pos(src, si);
        rl::RLVector2 p3 = input_port_pos(dst, di);
        float dx = (p3.x - p0.x) * 0.5f;
        if (dx < 40) dx = 40;
        rl::RLVector2 p1 = { p0.x + dx, p0.y };
        rl::RLVector2 p2 = { p3.x - dx, p3.y };
        // highlight selected link
        rl::RLColor wire_color = { 170, 175, 185, 220 };
        if (i == (sz)e.selected_link) {
            wire_color = (rl::RLColor){ 255, 210, 90, 255 };
        }
        // draw as polyline to match hit test
        rl::RLVector2 prev = p0;
        for (int s2 = 1; s2 <= 20; s2++) {
            float t = (float)s2 / 20.0f;
            float u = 1 - t;
            rl::RLVector2 cur = {
                u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x,
                u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y
            };
            rl::draw_line_ex(prev, cur, (i == (sz)e.selected_link) ? 3.0f : 2.0f, wire_color);
            prev = cur;
        }
    }
}

fn void draw_link_drag(Editor* e) {
    if (!e.linking) return;
    rl::RLVector2 p0 = { e.link_from_pos[0], e.link_from_pos[1] };
    rl::RLVector2 mouse = rl::get_mouse_position();
    rl::RLVector2 p1 = rl::get_screen_to_world2d(mouse, e.camera);
    rl::draw_line_bezier(p0, p1, 2, (rl::RLColor){ 255, 255, 255, 180 });
}

fn void draw_nodes(Editor* e) {
    for (sz i = 0; i < (sz)e.g.nodes.size; i++) {
        graph::Node* n = &e.g.nodes[i];
        draw_node(e, n);
    }
}

fn void draw_node(Editor* e, graph::Node* n) {
    rl::RLRectangle r = node_rect(n);
    bool selected = (n.id == e.selected_node);
    bool is_next = false;
    if (e.s.order.size > 0) {
        sz nc = (sz)e.s.cursor;
        if (nc >= (sz)e.s.order.size) nc = 0;
        is_next = (e.s.order[nc] == n.id);
    }
    rl::RLColor border = { 90, 96, 110, 255 };
    if (is_next) border = (rl::RLColor){ 120, 255, 140, 255 };
    if (selected) border = (rl::RLColor){ 255, 210, 90, 255 };
    rl::draw_rectangle_rec(r, (rl::RLColor){ 46, 50, 60, 255 });
    rl::RLRectangle header_r = { r.x, r.y, r.width, HEADER_H };
    rl::RLColor header_bg = is_next ? (rl::RLColor){ 55, 95, 70, 255 } : (rl::RLColor){ 62, 72, 92, 255 };
    rl::draw_rectangle_rec(header_r, header_bg);
    rl::draw_rectangle_lines_ex(r, (selected || is_next) ? 2.0f : 1.5f, border);
    rl::draw_text((ZString)graph::node_kind_name(n.kind).ptr, (int)r.x + 8, (int)r.y + 6, 16, (rl::RLColor){ 240, 242, 246, 255 });
    // show primary output value in header
    if (n.outputs.size > 0) {
        float v = sim::get_value(&e.s, n.id, n.outputs[0].id);
        ZString vs = string::tformat_zstr("%.3g", (double)v);
        int tw = rl::measure_text(vs, 14);
        rl::draw_text(vs, (int)(r.x + r.width - (float)tw - 8), (int)r.y + 8, 14, (rl::RLColor){ 170, 235, 180, 255 });
    } else if (n.inputs.size > 0) {
        // output node: show input value
        float v = sim::get_value(&e.s, n.id, n.inputs[0].id);
        ZString vs = string::tformat_zstr("%.3g", (double)v);
        int tw = rl::measure_text(vs, 14);
        rl::draw_text(vs, (int)(r.x + r.width - (float)tw - 8), (int)r.y + 8, 14, (rl::RLColor){ 170, 235, 180, 255 });
    }
    // inputs
    for (sz j = 0; j < n.inputs.size; j++) {
        rl::RLVector2 pos = input_port_pos(n, (int)j);
        rl::draw_circle_v(pos, PORT_R, (rl::RLColor){ 120, 200, 255, 255 });
        rl::draw_text((ZString)n.inputs[j].name.ptr, (int)pos.x + 10, (int)pos.y - 7, 14, (rl::RLColor){ 210, 214, 220, 255 });
        float iv = sim::get_value(&e.s, n.id, n.inputs[j].id);
        ZString ivs = string::tformat_zstr("%.3g", (double)iv);
        rl::draw_text(ivs, (int)pos.x + 10, (int)pos.y + 8, 11, (rl::RLColor){ 140, 170, 200, 255 });
    }
    // outputs
    for (sz j = 0; j < n.outputs.size; j++) {
        rl::RLVector2 pos = output_port_pos(n, (int)j);
        rl::draw_circle_v(pos, PORT_R, (rl::RLColor){ 120, 220, 160, 255 });
        float ov = sim::get_value(&e.s, n.id, n.outputs[j].id);
        ZString ovs = string::tformat_zstr("%.3g", (double)ov);
        int tw = rl::measure_text(ovs, 12);
        rl::draw_text(ovs, (int)pos.x - tw - 10, (int)pos.y - 6, 12, (rl::RLColor){ 160, 225, 170, 255 });
    }
}
