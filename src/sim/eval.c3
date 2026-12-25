module sim;

import graph;
import std::io;
import std::core::mem;
import std::collections::list;

// Runtime state for a stateful node
struct Node_State {
    bool b;
    float f;
    float accum;
    float prev;
    bool fired;
}

struct Sim {
    Graph* g;
    List{NodeId} order;
    // values stored in a simple array keyed by (node_id * MAX_PORTS + port_index)
    // For simplicity, use a map-like structure
    // We'll use parallel arrays
    uint[] value_nodes;
    uint[] value_ports;
    float[] value_vals;
    usz value_count;
    usz value_cap;
    // states
    NodeId[] state_nodes;
    Node_State[] state_vals;
    usz state_count;
    usz state_cap;
    sz cursor;
    ulong eval_count;
    float dt_ms;
    NodeId last_node;
    String err;
}

fn Sim make_sim(Graph* g) {
    Sim s;
    s.g = g;
    s.value_nodes = {};
    s.value_ports = {};
    s.value_vals = {};
    s.value_count = 0;
    s.value_cap = 0;
    s.state_nodes = {};
    s.state_vals = {};
    s.state_count = 0;
    s.state_cap = 0;
    s.cursor = 0;
    s.eval_count = 0;
    s.dt_ms = 16.6667f;
    s.last_node = 0;
    s.err = "";
    // refresh order
    bool ok = true;
    s.order.free();
    s.order = graph::topo_sort(g, mem, &ok);
    if (!ok) {
        s.err = "graph contains a cycle";
    }
    return s;
}

fn void delete_sim(Sim* s) {
    s.order.free();
    if (s.value_nodes.ptr != null) mem::free(s.value_nodes.ptr);
    if (s.value_ports.ptr != null) mem::free(s.value_ports.ptr);
    if (s.value_vals.ptr != null) mem::free(s.value_vals.ptr);
    if (s.state_nodes.ptr != null) mem::free(s.state_nodes.ptr);
    if (s.state_vals.ptr != null) mem::free(s.state_vals.ptr);
}

fn void reset(Sim* s) {
    s.value_count = 0;
    s.state_count = 0;
    s.cursor = 0;
    s.eval_count = 0;
    s.last_node = 0;
    s.err = "";
    s.order.free();
    bool ok = true;
    s.order = graph::topo_sort(s.g, mem, &ok);
    if (!ok) s.err = "graph contains a cycle";
}

fn void set_input(Sim* s, NodeId input_node, float value) {
    // find the input node's output port
    if (s.g == null) { return; }
    Node*? n_opt = graph::find_node(s.g, input_node);
    if (catch n_opt) return;
    Node* n = n_opt;
    if (n.kind != NodeKind.INPUT) return;
    if (n.outputs.size == 0) return;
    // store value
    // find or create slot
    for (usz i = 0; i < s.value_count; i++) {
        if (s.value_nodes[i] == input_node && s.value_ports[i] == n.outputs[0].id) {
            s.value_vals[i] = value;
            return;
        }
    }
    // add new
    if (s.value_count >= s.value_cap) {
        usz new_cap = s.value_cap == 0 ? 16 : s.value_cap * 2;
        uint[] new_nodes = alloc::new_array(mem, uint, (sz)new_cap);
        uint[] new_ports = alloc::new_array(mem, uint, (sz)new_cap);
        float[] new_vals = alloc::new_array(mem, float, (sz)new_cap);
        for (usz i = 0; i < s.value_count; i++) {
            new_nodes[i] = s.value_nodes[i];
            new_ports[i] = s.value_ports[i];
            new_vals[i] = s.value_vals[i];
        }
        if (s.value_nodes.ptr != null) mem::free(s.value_nodes.ptr);
        if (s.value_ports.ptr != null) mem::free(s.value_ports.ptr);
        if (s.value_vals.ptr != null) mem::free(s.value_vals.ptr);
        s.value_nodes = new_nodes;
        s.value_ports = new_ports;
        s.value_vals = new_vals;
        s.value_cap = new_cap;
    }
    s.value_nodes[s.value_count] = input_node;
    s.value_ports[s.value_count] = n.outputs[0].id;
    s.value_vals[s.value_count] = value;
    s.value_count += 1;
}

fn float get_value(Sim* s, NodeId node, PortId port) {
    for (usz i = 0; i < s.value_count; i++) {
        if (s.value_nodes[i] == node && s.value_ports[i] == port) return s.value_vals[i];
    }
    return 0;
}

fn void set_value(Sim* s, NodeId node, PortId port, float value) {
    for (usz i = 0; i < s.value_count; i++) {
        if (s.value_nodes[i] == node && s.value_ports[i] == port) {
            s.value_vals[i] = value;
            return;
        }
    }
    if (s.value_count >= s.value_cap) {
        usz new_cap = s.value_cap == 0 ? 16 : s.value_cap * 2;
        uint[] new_nodes = alloc::new_array(mem, uint, (sz)new_cap);
        uint[] new_ports = alloc::new_array(mem, uint, (sz)new_cap);
        float[] new_vals = alloc::new_array(mem, float, (sz)new_cap);
        for (usz i = 0; i < s.value_count; i++) {
            new_nodes[i] = s.value_nodes[i];
            new_ports[i] = s.value_ports[i];
            new_vals[i] = s.value_vals[i];
        }
        if (s.value_nodes.ptr != null) mem::free(s.value_nodes.ptr);
        if (s.value_ports.ptr != null) mem::free(s.value_ports.ptr);
        if (s.value_vals.ptr != null) mem::free(s.value_vals.ptr);
        s.value_nodes = new_nodes;
        s.value_ports = new_ports;
        s.value_vals = new_vals;
        s.value_cap = new_cap;
    }
    s.value_nodes[s.value_count] = node;
    s.value_ports[s.value_count] = port;
    s.value_vals[s.value_count] = value;
    s.value_count += 1;
}

fn bool eval_done(Sim* s) {
    return s.order.size == 0 || s.cursor >= (sz)s.order.size;
}

fn Node_State* get_or_make_state(Sim* s, NodeId node) {
    for (usz i = 0; i < s.state_count; i++) {
        if (s.state_nodes[i] == node) return &s.state_vals[i];
    }
    if (s.state_count >= s.state_cap) {
        usz new_cap = s.state_cap == 0 ? 8 : s.state_cap * 2;
        NodeId[] new_nodes = alloc::new_array(mem, NodeId, (sz)new_cap);
        Node_State[] new_vals = alloc::new_array(mem, Node_State, (sz)new_cap);
        for (usz i = 0; i < s.state_count; i++) {
            new_nodes[i] = s.state_nodes[i];
            new_vals[i] = s.state_vals[i];
        }
        if (s.state_nodes.ptr != null) mem::free(s.state_nodes.ptr);
        if (s.state_vals.ptr != null) mem::free(s.state_vals.ptr);
        s.state_nodes = new_nodes;
        s.state_vals = new_vals;
        s.state_cap = new_cap;
    }
    s.state_nodes[s.state_count] = node;
    s.state_vals[s.state_count] = { false, 0, 0, 0, false };
    s.state_count += 1;
    return &s.state_vals[s.state_count-1];
}

fn float resolve_input(Sim* s, Node* n, int input_index, float fallback) {
    if (input_index < 0 || input_index >= (int)n.inputs.size) return fallback;
    PortId pid = n.inputs[input_index].id;
    // wired?
    Link* l = graph::link_for_input(s.g, n.id, pid);
    if (l != null) {
        float v = get_value(s, l.from_node, l.from_port);
        // check if it exists
        bool found = false;
        for (usz i = 0; i < s.value_count; i++) {
            if (s.value_nodes[i] == l.from_node && s.value_ports[i] == l.from_port) { found = true; break; }
        }
        if (found) return v;
    }
    // unwired defaults for clamp
    if (n.kind == NodeKind.CLAMP) {
        if (input_index == 1) {
            // lo default
            if (n.has_params) return n.params.clamp_p.lo;
        }
        if (input_index == 2) {
            if (n.has_params) return n.params.clamp_p.hi;
        }
    }
    return fallback;
}

fn void set_out(Sim* s, Node* n, int port_index, float value) {
    if (port_index < 0 || port_index >= (int)n.outputs.size) return;
    PortId out_pid = n.outputs[port_index].id;
    set_value(s, n.id, out_pid, value);
    // Propagate to connected input ports so downstream inputs "fill" as this node executes.
    if (s.g == null) return;
    for (sz li = 0; li < (sz)s.g.links.size; li++) {
        Link* l = &s.g.links[li];
        if (l.from_node == n.id && l.from_port == out_pid) {
            set_value(s, l.to_node, l.to_port, value);
        }
    }
}

fn void set_out_bool(Sim* s, Node* n, int port_index, bool value) {
    set_out(s, n, port_index, value ? 1.0f : 0.0f);
}

fn void eval_node(Sim* s, Node* n) {
    switch (n.kind) {
        case NodeKind.CONST: {
            float v = 0;
            if (n.has_params) v = n.params.const_p.value;
            set_out(s, n, 0, v);
        }
        case NodeKind.INPUT: {
            // value driven externally; keep existing or default
            float def = 0;
            if (n.params.kind == ParamKind.INPUT) def = n.params.input_p.default_val;
            PortId pid = n.outputs[0].id;
            float v = def;
            bool found = false;
            for (usz i = 0; i < s.value_count; i++) {
                if (s.value_nodes[i] == n.id && s.value_ports[i] == pid) { v = s.value_vals[i]; found = true; break; }
            }
            if (!found) set_value(s, n.id, pid, v);
            // propagate to connected downstream inputs
            if (n.outputs.size > 0) set_out(s, n, 0, v);
        }
        case NodeKind.OUTPUT: {
            float v = resolve_input(s, n, 0, 0);
            if (n.inputs.size > 0) set_value(s, n.id, n.inputs[0].id, v);
        }
        case NodeKind.ADD: set_out(s, n, 0, resolve_input(s, n, 0, 0) + resolve_input(s, n, 1, 0));
        case NodeKind.SUB: set_out(s, n, 0, resolve_input(s, n, 0, 0) - resolve_input(s, n, 1, 0));
        case NodeKind.MUL: set_out(s, n, 0, resolve_input(s, n, 0, 0) * resolve_input(s, n, 1, 0));
        case NodeKind.DIV: {
            float b = resolve_input(s, n, 1, 0);
            set_out(s, n, 0, b != 0 ? resolve_input(s, n, 0, 0) / b : 0);
        }
        case NodeKind.MOD: {
            float b = resolve_input(s, n, 1, 0);
            set_out(s, n, 0, b != 0 ? (float)((int)resolve_input(s, n, 0, 0) % (int)b) : 0);
        }
        case NodeKind.NEG: set_out(s, n, 0, -resolve_input(s, n, 0, 0));
        case NodeKind.ABS: { float v = resolve_input(s, n, 0, 0); set_out(s, n, 0, v < 0 ? -v : v); }
        case NodeKind.MIN: set_out(s, n, 0, resolve_input(s, n, 0, 0) < resolve_input(s, n, 1, 0) ? resolve_input(s, n, 0, 0) : resolve_input(s, n, 1, 0));
        case NodeKind.MAX: set_out(s, n, 0, resolve_input(s, n, 0, 0) > resolve_input(s, n, 1, 0) ? resolve_input(s, n, 0, 0) : resolve_input(s, n, 1, 0));
        case NodeKind.CLAMP: {
            float x = resolve_input(s, n, 0, 0);
            float lo = resolve_input(s, n, 1, 0);
            float hi = resolve_input(s, n, 2, 1);
            if (x < lo) x = lo; if (x > hi) x = hi;
            set_out(s, n, 0, x);
        }
        case NodeKind.SCALE: {
            float x = resolve_input(s, n, 0, 0);
            float factor = 1; float offset = 0;
            if (n.has_params) { factor = n.params.scale_p.factor; offset = n.params.scale_p.offset; }
            set_out(s, n, 0, x * factor + offset);
        }
        case NodeKind.CMP_EQ: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) == resolve_input(s, n, 1, 0));
        case NodeKind.CMP_NE: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) != resolve_input(s, n, 1, 0));
        case NodeKind.CMP_LT: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) < resolve_input(s, n, 1, 0));
        case NodeKind.CMP_LE: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) <= resolve_input(s, n, 1, 0));
        case NodeKind.CMP_GT: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) > resolve_input(s, n, 1, 0));
        case NodeKind.CMP_GE: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) >= resolve_input(s, n, 1, 0));
        case NodeKind.AND: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) != 0 && resolve_input(s, n, 1, 0) != 0);
        case NodeKind.OR: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) != 0 || resolve_input(s, n, 1, 0) != 0);
        case NodeKind.XOR: set_out_bool(s, n, 0, (resolve_input(s, n, 0, 0) != 0) != (resolve_input(s, n, 1, 0) != 0));
        case NodeKind.NOT: set_out_bool(s, n, 0, resolve_input(s, n, 0, 0) == 0);
        case NodeKind.MUX: {
            bool cond = resolve_input(s, n, 0, 0) != 0;
            float a = resolve_input(s, n, 1, 0);
            float b = resolve_input(s, n, 2, 0);
            set_out(s, n, 0, cond ? b : a);
        }
        case NodeKind.HYSTERESIS: {
            Node_State* st = get_or_make_state(s, n.id);
            float x = resolve_input(s, n, 0, 0);
            Hysteresis_Params p = n.params.hyst_p;
            bool out = st.b;
            if (p.polarity) {
                if (x >= p.upper) { out = true; }
                else if (x <= p.lower) { out = false; }
            } else {
                if (x <= p.lower) { out = true; }
                else if (x >= p.upper) { out = false; }
            }
            st.b = out;
            set_out_bool(s, n, 0, out);
        }
        case NodeKind.EDGE_RISE: {
            Node_State* st = get_or_make_state(s, n.id);
            bool inp = resolve_input(s, n, 0, 0) != 0;
            bool prev = st.b;
            st.b = inp;
            set_out_bool(s, n, 0, inp && !prev);
        }
        case NodeKind.EDGE_FALL: {
            Node_State* st = get_or_make_state(s, n.id);
            bool inp = resolve_input(s, n, 0, 0) != 0;
            bool prev = st.b;
            st.b = inp;
            set_out_bool(s, n, 0, !inp && prev);
        }
        case NodeKind.DELAY_ON: {
            Node_State* st = get_or_make_state(s, n.id);
            bool inp = resolve_input(s, n, 0, 0) != 0;
            float time_ms = n.has_params ? n.params.delay_p.time_ms : 100;
            if (inp) {
                st.accum += s.dt_ms;
                if (st.accum >= time_ms) st.b = true;
            } else {
                st.accum = 0;
                st.b = false;
            }
            set_out_bool(s, n, 0, st.b);
        }
        case NodeKind.DELAY_OFF: {
            Node_State* st = get_or_make_state(s, n.id);
            bool inp = resolve_input(s, n, 0, 0) != 0;
            float time_ms = n.has_params ? n.params.delay_p.time_ms : 100;
            if (inp) {
                st.b = true;
                st.accum = 0;
            } else if (st.b) {
                st.accum += s.dt_ms;
                if (st.accum >= time_ms) { st.b = false; st.accum = 0; }
            }
            set_out_bool(s, n, 0, st.b);
        }
        case NodeKind.SR_LATCH: {
            Node_State* st = get_or_make_state(s, n.id);
            bool set_in = resolve_input(s, n, 0, 0) != 0;
            bool reset_in = resolve_input(s, n, 1, 0) != 0;
            if (set_in && reset_in) { st.b = false; }
            else if (set_in) { st.b = true; }
            else if (reset_in) { st.b = false; }
            set_out_bool(s, n, 0, st.b);
        }
        case NodeKind.TOGGLE: {
            Node_State* st = get_or_make_state(s, n.id);
            bool trig = resolve_input(s, n, 0, 0) != 0;
            bool set_in = resolve_input(s, n, 1, 0) != 0;
            bool reset_in = resolve_input(s, n, 2, 0) != 0;
            bool prev_trig = st.prev != 0;
            if (trig && !prev_trig) st.b = !st.b;
            if (set_in) st.b = true;
            if (reset_in) st.b = false;
            st.prev = trig ? 1 : 0;
            set_out_bool(s, n, 0, st.b);
        }
        case NodeKind.TABLE_1D: {
            float x = resolve_input(s, n, 0, 0);
            if (n.has_params) {
                Table1D_Params p = n.params.table1d_p;
                set_out(s, n, 0, table1d_lookup(p.x, p.y, x));
            } else {
                set_out(s, n, 0, 0);
            }
        }
        case NodeKind.PULSE: {
            // Simplified - just pass through for now
            set_out_bool(s, n, 0, false);
        }
        case NodeKind.FLASH: {
            // Simplified - just pass through for now
            set_out_bool(s, n, 0, false);
        }
        case NodeKind.CHANGED: {
            // Simplified - just pass through for now
            set_out_bool(s, n, 0, false);
        }
        case NodeKind.TABLE_2D: {
            float x = resolve_input(s, n, 0, 0);
            float y = resolve_input(s, n, 1, 0);
            if (n.has_params) {
                Table2D_Params p = n.params.table2d_p;
                set_out(s, n, 0, table2d_lookup(p.x, p.y, p.z, x, y));
            } else {
                set_out(s, n, 0, 0);
            }
        }
        default: {
            for (sz i = 0; i < (sz)n.outputs.size; i++) set_out(s, n, (int)i, 0);
        }
    }
}

fn void step_node(Sim* s) {
    if (s.order.size == 0) {
        bool ok = true;
        s.order = graph::topo_sort(s.g, mem, &ok);
        if (!ok) { s.err = "graph contains a cycle"; return; }
    }
    if (s.cursor >= (sz)s.order.size) {
        s.cursor = 0;
        s.eval_count += 1;
    }
    if (s.cursor == 0 && s.eval_count == 0) {
        s.eval_count = 1;
    }
    NodeId nid = s.order.entries[s.cursor];
    Node*? n_opt = graph::find_node(s.g, nid);
    if (catch n_opt) return;
    Node* n = n_opt;
    if (n != null) {
        eval_node(s, n);
        s.last_node = nid;
    }
    s.cursor += 1;
}

fn void eval(Sim* s) {
    if (s.order.size == 0) {
        bool ok = true;
        s.order = graph::topo_sort(s.g, mem, &ok);
        if (!ok) { s.err = "graph contains a cycle"; return; }
    }
    if (s.cursor >= (sz)s.order.size) {
        s.cursor = 0;
    }
    if (s.cursor == 0) {
        s.eval_count += 1;
    }
    while (s.cursor < (sz)s.order.size) {
        NodeId nid = s.order.entries[s.cursor];
        Node*? n_opt = graph::find_node(s.g, nid);
    if (catch n_opt) return;
    Node* n = n_opt;
        if (n != null) {
            eval_node(s, n);
            s.last_node = nid;
        }
        s.cursor += 1;
    }
}

fn NodeId peek_next_node(Sim* s) {
    if (s.order.size == 0) return 0;
    if (s.cursor >= (sz)s.order.size) return s.order.entries[0];
    return s.order.entries[s.cursor];
}

// eval_node implementation

fn float table1d_lookup(float[] xs, float[] ys, float x) {
    if (xs.len == 0 || xs.len != ys.len) return 0;
    if (x <= xs[0]) return ys[0];
    if (x >= xs[xs.len-1]) return ys[ys.len-1];
    for (usz i = 0; i < xs.len - 1; i++) {
        float x0 = xs[i];
    float x1 = xs[i+1];
        if (x >= x0 && x <= x1) {
            float t = (x - x0) / (x1 - x0 + 0.0000001f);
            return ys[i] + t*(ys[i+1]-ys[i]);
        }
    }
    return ys[ys.len-1];
}

fn float table2d_lookup(float[] xs, float[] ys, float[] zs, float x, float y) {
    usz nx = xs.len;
    usz ny = ys.len;
    if (nx == 0 || ny == 0 || zs.len != nx*ny) return 0;
    usz xi0 = 0;
    usz xi1 = 0;
    usz yi0 = 0;
    usz yi1 = 0;
    float tx = 0;
    float ty = 0;
    if (x <= xs[0]) { xi0=0; xi1=0; tx=0; }
    else if (x >= xs[nx-1]) { xi0=nx-1; xi1=nx-1; tx=0; }
    else {
        for (usz k = 0; k+1 < nx; k++) {
            if (x >= xs[k] && x <= xs[k+1]) { xi0=k; xi1=k+1; tx=(x-xs[k])/((xs[k+1]-xs[k])+0.0000001f); break; }
        }
    }
    if (y <= ys[0]) { yi0=0; yi1=0; ty=0; }
    else if (y >= ys[ny-1]) { yi0=ny-1; yi1=ny-1; ty=0; }
    else {
        for (usz k = 0; k+1 < ny; k++) {
            if (y >= ys[k] && y <= ys[k+1]) { yi0=k; yi1=k+1; ty=(y-ys[k])/((ys[k+1]-ys[k])+0.0000001f); break; }
        }
    }
    float z00 = zs[yi0*nx + xi0];
    float z10 = zs[yi0*nx + xi1];
    float z01 = zs[yi1*nx + xi0];
    float z11 = zs[yi1*nx + xi1];
    float z0 = z00 + tx*(z10-z00);
    float z1 = z01 + tx*(z11-z01);
    return z0 + ty*(z1-z0);
}
