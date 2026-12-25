module editor;

import graph;
import sim;
import raylib6::rl;
import std::core::mem;
import std::io;
import std::collections::list;

const NODE_W = 220;
const NODE_H_MIN = 72;
const PORT_R = 7;
const PORT_PAD_Y = 32;
const PORT_ROW_H = 32;
const HEADER_H = 36;
const PANEL_W = 400;
const TOP_H = 48;

enum Picker_Mode {
    NONE,
    OPEN_GRAPH,
    OPEN_SCENARIO,
    SAVE_GRAPH,
}

struct Picker_Entry {
    String name;
    String full;
    bool is_dir;
}

struct File_Picker {
    Picker_Mode mode;
    String dir;
    List{Picker_Entry} entries;
    int selected;
    int scroll;
    String status;
    char[128] save_name_buf;
    int save_name_len;
}

struct Editor {
    graph::Graph g;
    sim::Sim s;
    rl::RLCamera2D camera;
    graph::NodeId selected_node;
    int selected_link;
    bool dragging_node;
    float[2] drag_offset;
    bool linking;
    graph::NodeId link_from_node;
    graph::PortId link_from_port;
    float[2] link_from_pos;
    bool show_add_menu;
    float[2] add_menu_pos;
    float[2] add_menu_world;
    bool running;
    float tick_dt_ms;
    float accum_time;
    // scenario
    bool scenario_loaded;
    int scenario_current;
    int scenario_row_count;
    float scenario_dt_default;
    int scenario_input_count;
    // row storage: flat arrays
    float[] scenario_row_dt;
    int scenario_row_cap;
    float[] scenario_row_inputs; // row_count * input_count
    int scenario_input_names_count;
    String[] scenario_input_names;
    String status;

    // picker (simplified)
    int picker_mode; // 0=none, 1=open_graph, 2=open_scenario, 3=save_graph
    String picker_dir;
    String picker_status;

    // File_Picker (simplified - just mode tracking)
    File_Picker picker;
    // profiling
    double last_eval_us;
    double avg_eval_us;
    double max_eval_us;
    ulong profile_samples;
    // table editor state
    int table_row;
    int table_col;
    // example index
    int example_index;
}

fn Editor make_editor() {
    Editor e;
    e.g = graph::make_graph();
    e.s = sim::make_sim(&e.g);
    e.camera.zoom = 1.0f;
    e.selected_node = 0;
    e.selected_link = -1;
    e.dragging_node = false;
    e.linking = false;
    e.show_add_menu = false;
    e.running = false;
    e.tick_dt_ms = 16.6667f;
    e.accum_time = 0;
    e.status = "Ready";
    e.last_eval_us = 0;
    e.avg_eval_us = 0;
    e.max_eval_us = 0;
    e.profile_samples = 0;
    e.table_row = 0;
    e.table_col = 0;
    e.example_index = -1;
    // seed demo
    return e;
}

fn void destroy_editor(Editor* e) {
    sim::delete_sim(&e.s);
    graph::delete_graph(&e.g);
}

fn rl::RLRectangle node_rect(graph::Node* n) {
    int rows = n.inputs.size > n.outputs.size ? (int)n.inputs.size : (int)n.outputs.size;
    if (rows < 1) rows = 1;
    float h = (float)(HEADER_H + PORT_PAD_Y + rows * PORT_ROW_H);
    return (rl::RLRectangle){ n.pos[0], n.pos[1], NODE_W, h };
}

fn float node_height(graph::Node* n) {
    int rows = n.inputs.size > n.outputs.size ? (int)n.inputs.size : (int)n.outputs.size;
    if (rows < 1) rows = 1;
    return (float)(HEADER_H + PORT_PAD_Y + rows * PORT_ROW_H);
}

fn void space_out_graph(graph::Graph* g, float factor) {
    if (g.nodes.size == 0) return;
    float min_x = g.nodes[0].pos[0];
    float min_y = g.nodes[0].pos[1];
    for (sz i = 1; i < (sz)g.nodes.size; i++) {
        if (g.nodes[i].pos[0] < min_x) min_x = g.nodes[i].pos[0];
        if (g.nodes[i].pos[1] < min_y) min_y = g.nodes[i].pos[1];
    }
    for (sz i = 0; i < (sz)g.nodes.size; i++) {
        g.nodes[i].pos[0] = min_x + (g.nodes[i].pos[0] - min_x) * factor;
        g.nodes[i].pos[1] = min_y + (g.nodes[i].pos[1] - min_y) * factor;
    }
}

fn void relayout_graph(Editor* e) {
    Graph* g = &e.g;
    if (g.nodes.size == 0) return;
    bool ok = true;
    List{graph::NodeId} order = graph::topo_sort(g, mem, &ok);
    if (!ok || order.size == 0) {
        // fallback: simple grid
        order.clear();
        for (sz i = 0; i < (sz)g.nodes.size; i++) order.push(g.nodes[i].id);
    }

    // compute depth per node
    int[] depth = mem::new_array(int, (sz)g.nodes.size);
    for (sz i = 0; i < (sz)g.nodes.size; i++) depth[i] = 0;

    // helper: index by node id
    // build depth using topo order
    for (sz oi = 0; oi < (sz)order.len(); oi++) {
        NodeId nid = order[oi];
        // find index
        int ni = -1;
        for (sz k = 0; k < (sz)g.nodes.size; k++) { if (g.nodes[k].id == nid) { ni = (int)k; break; } }
        if (ni < 0) continue;
        int d = depth[ni];
        // for each outgoing link, bump target depth
        for (sz li = 0; li < (sz)g.links.size; li++) {
            if (g.links[li].from_node != nid) continue;
            NodeId tid = g.links[li].to_node;
            for (sz k = 0; k < (sz)g.nodes.size; k++) {
                if (g.nodes[k].id == tid) {
                    int nd = d + 1;
                    if (nd > depth[k]) depth[k] = nd;
                    break;
                }
            }
        }
    }

    // group by depth
    int max_depth = 0;
    for (sz i = 0; i < (sz)g.nodes.size; i++) if (depth[i] > max_depth) max_depth = depth[i];

    // count per depth
    int[] col_count = mem::new_array(int, (sz)(max_depth + 1));
    for (sz i = 0; i <= (sz)max_depth; i++) col_count[i] = 0;
    for (sz i = 0; i < (sz)g.nodes.size; i++) col_count[depth[i]]++;

    // place
    int[] col_row = mem::new_array(int, (sz)(max_depth + 1));
    for (sz i = 0; i <= (sz)max_depth; i++) col_row[i] = 0;

    float x0 = 80.0f;
    float y0 = 80.0f;
    float x_gap = 340.0f;
    float y_gap = 180.0f;

    for (sz i = 0; i < (sz)g.nodes.size; i++) {
        int d = depth[i];
        int row = col_row[d];
        g.nodes[i].pos[0] = x0 + (float)d * x_gap;
        g.nodes[i].pos[1] = y0 + (float)row * y_gap;
        col_row[d] = row + 1;
    }

    mem::free(depth.ptr);
    mem::free(col_count.ptr);
    mem::free(col_row.ptr);
    order.free();

    e.camera.target.x = 0;
    e.camera.target.y = 0;
    e.camera.offset.x = 0;
    e.camera.offset.y = 0;
    e.camera.zoom = 1.0f;
    e.status = "Layout reset";
}

fn float[2] input_port_pos(graph::Node* n, int idx) {
    rl::RLRectangle r = node_rect(n);
    float y = r.y + (float)(HEADER_H + PORT_PAD_Y/2 + idx*PORT_ROW_H) + (float)PORT_ROW_H/2 - 2;
    float[2] pos = { r.x, y };
    return pos;
}

fn float[2] output_port_pos(graph::Node* n, int idx) {
    rl::RLRectangle r = node_rect(n);
    float y = r.y + (float)(HEADER_H + PORT_PAD_Y/2 + idx*PORT_ROW_H) + (float)PORT_ROW_H/2 - 2;
    float[2] pos = { r.x + r.width, y };
    return pos;
}

fn float[2] screen_to_world(Editor* e, rl::RLVector2 p) {
    return rl::get_screen_to_world2d(p, e.camera);
}

fn float[2] world_to_screen(Editor* e, float[2] p) {
    return rl::get_world_to_screen2d((rl::RLVector2){ p[0], p[1] }, e.camera);
}
