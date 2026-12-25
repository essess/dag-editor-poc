module graph;

import std::io;
import std::core::mem;
import std::collections::list;

// Value types
enum ValueType : char {
    BOOL,
    I32,
    F32,
    U32
}

// Node kinds
enum NodeKind : ushort {
    CONST,
    INPUT,
    OUTPUT,
    ADD, SUB, MUL, DIV, MOD, NEG, ABS, MIN, MAX, CLAMP, SCALE,
    CMP_EQ, CMP_NE, CMP_LT, CMP_LE, CMP_GT, CMP_GE,
    AND, OR, XOR, NOT,
    MUX,
    HYSTERESIS, EDGE_RISE, EDGE_FALL,
    DELAY_ON, DELAY_OFF,
    SR_LATCH, TOGGLE,
    PULSE, FLASH, CHANGED,
    TABLE_1D, TABLE_2D,
}

// IDs
alias NodeId = uint;
alias PortId = uint;

// Params (tagged union via struct + enum)
struct Const_Params { float value; }
struct Input_Params { String name; float default_val; }
struct Output_Params { String name; }
struct Scale_Params { float factor; float offset; }
struct Clamp_Params { float lo; float hi; }
struct Hysteresis_Params { float upper; float lower; bool polarity; bool initial; }
struct Delay_Params { float time_ms; }
struct Latch_Params { bool default_state; }
struct Pulse_Params { int count; float time_on_ms; float time_off_ms; bool retrigger; bool rising; }
struct Flash_Params { float time_on_ms; float time_off_ms; }
struct Changed_Params { float threshold; float time_on_ms; }
struct Table1D_Params { float[] x; float[] y; }
struct Table2D_Params { float[] x; float[] y; float[] z; }

enum ParamKind : char {
    NONE, CONST, INPUT, OUTPUT, SCALE, CLAMP, HYSTERESIS,
    DELAY, LATCH, PULSE, FLASH, CHANGED, TABLE1D, TABLE2D
}

struct NodeParams {
    ParamKind kind;
    union {
        Const_Params const_p;
        Input_Params input_p;
        Output_Params output_p;
        Scale_Params scale_p;
        Clamp_Params clamp_p;
        Hysteresis_Params hyst_p;
        Delay_Params delay_p;
        Latch_Params latch_p;
        Pulse_Params pulse_p;
        Flash_Params flash_p;
        Changed_Params changed_p;
        Table1D_Params table1d_p;
        Table2D_Params table2d_p;
    }
}

struct Port {
    PortId id;
    String name;
    ValueType kind;
}

struct Node {
    NodeId id;
    NodeKind kind;
    String name;
    float[2] pos;
    List{Port} inputs;
    List{Port} outputs;
    NodeParams params;
    bool has_params;
}

struct Link {
    NodeId from_node;
    PortId from_port;
    NodeId to_node;
    PortId to_port;
}

struct IO_Binding {
    String name;
    ValueType type;
    NodeId node;
    PortId port;
}

struct Graph {
    List{Node} nodes;
    List{Link} links;
    NodeId next_node_id;
    PortId next_port_id;
}

fn Graph make_graph() {
    Graph g;
    g.nodes.init(mem, 16);
    g.links.init(mem, 16);
    g.next_node_id = 1;
    g.next_port_id = 1;
    return g;
}

fn void free_node_params(Node* n) {
    switch (n.params.kind) {
        case ParamKind.TABLE1D:
            if (n.params.table1d_p.x.ptr != null) mem::free(n.params.table1d_p.x.ptr);
            if (n.params.table1d_p.y.ptr != null) mem::free(n.params.table1d_p.y.ptr);
        case ParamKind.TABLE2D:
            if (n.params.table2d_p.x.ptr != null) mem::free(n.params.table2d_p.x.ptr);
            if (n.params.table2d_p.y.ptr != null) mem::free(n.params.table2d_p.y.ptr);
            if (n.params.table2d_p.z.ptr != null) mem::free(n.params.table2d_p.z.ptr);
        default:
            // no owned allocations
    }
}

fn void delete_graph(Graph* g) {
    for (sz i = 0; i < g.nodes.size; i++) {
        Node* n = &g.nodes[i];
        free_node_params(n);
        n.inputs.free();
        n.outputs.free();
    }
    g.nodes.free();
    g.links.free();
}

fn NodeId alloc_node_id(Graph* g) {
    NodeId id = g.next_node_id;
    g.next_node_id += 1;
    return id;
}

fn PortId alloc_port_id(Graph* g) {
    PortId id = g.next_port_id;
    g.next_port_id += 1;
    return id;
}

fn PortId add_port(Graph* g, List{Port}* ports, String name, ValueType kind) {
    PortId id = alloc_port_id(g);
    Port p;
    p.id = id;
    p.name = name; // caller must ensure ownership
    p.kind = kind;
    ports.push(p);
    return id;
}

fn Node*? find_node(Graph* g, NodeId id) {
    if (g == null) return null;
    for (sz i = 0; i < (sz)g.nodes.size; i++) {
        if (g.nodes[i].id == id) return &g.nodes[i];
    }
    return null;
}

fn bool has_link_to_input(Graph* g, NodeId to_node, PortId to_port) {
    for (sz i = 0; i < g.links.size; i++) {
        if (g.links[i].to_node == to_node && g.links[i].to_port == to_port) return true;
    }
    return false;
}

fn void remove_link_to_input(Graph* g, NodeId to_node, PortId to_port) {
    for (sz i = (sz)g.links.size; i > 0; i--) {
        Link* l = &g.links[i-1];
        if (l.to_node == to_node && l.to_port == to_port) {
            g.links.remove_at(i-1);
        }
    }
}

fn void remove_node(Graph* g, NodeId id) {
    for (sz i = (sz)g.links.size; i > 0; i--) {
        Link* l = &g.links[i-1];
        if (l.from_node == id || l.to_node == id) {
            g.links.remove_at(i-1);
        }
    }
    for (sz i = (sz)g.nodes.size; i > 0; i--) {
        if (g.nodes[i-1].id == id) {
            free_node_params(&g.nodes[i-1]);
            g.nodes[i-1].inputs.free();
            g.nodes[i-1].outputs.free();
            g.nodes.remove_at(i-1);
            return;
        }
    }
}

fn bool connect(Graph* g, NodeId from_node, PortId from_port, NodeId to_node, PortId to_port) {
    if (from_node == to_node) return false;
    Node*? src_opt = find_node(g, from_node);
    if (catch src_opt) return false;
    Node* src = src_opt;
    Node*? dst_opt = find_node(g, to_node);
    if (catch dst_opt) return false;
    Node* dst = dst_opt;

    Port* src_port = null;
    for (sz i = 0; i < src.outputs.size; i++) { if (src.outputs[i].id == from_port) { src_port = &src.outputs[i]; break; } }
    if (src_port == null) return false;

    Port* dst_port = null;
    for (sz i = 0; i < dst.inputs.size; i++) { if (dst.inputs[i].id == to_port) { dst_port = &dst.inputs[i]; break; } }
    if (dst_port == null) return false;

    // Allow F32 <-> Bool connections (any non-zero is true)
    bool type_ok = (src_port.kind == dst_port.kind) ||
                   (src_port.kind == ValueType.F32 && dst_port.kind == ValueType.BOOL) ||
                   (src_port.kind == ValueType.BOOL && dst_port.kind == ValueType.F32);
    if (!type_ok) return false;

    remove_link_to_input(g, to_node, to_port);

    Link l;
    l.from_node = from_node;
    l.from_port = from_port;
    l.to_node = to_node;
    l.to_port = to_port;
    g.links.push(l);
    return true;
}

fn Node* new_node(Graph* g, NodeKind kind, String name, float[2] pos) {
    Node n;
    n.id = alloc_node_id(g);
    n.kind = kind;
    n.name = name; // caller ensures ownership
    n.pos[0] = pos[0];
    n.pos[1] = pos[1];
    n.inputs.init(mem, 4);
    n.outputs.init(mem, 4);
    n.has_params = false;
    g.nodes.push(n);
    return &g.nodes[g.nodes.size-1];
}

// Node constructors
fn NodeId add_const_node(Graph* g, float[2] pos, float value, String name = "Const") {
    Node* n = new_node(g, NodeKind.CONST, name, pos);
    add_port(g, &n.outputs, "out", ValueType.F32);
    n.has_params = true;
    n.params.kind = ParamKind.CONST;
    n.params.const_p.value = value;
    return n.id;
}

fn NodeId add_input_node(Graph* g, float[2] pos, String name, float default_val = 0) {
    Node* n = new_node(g, NodeKind.INPUT, name, pos);
    add_port(g, &n.outputs, "out", ValueType.F32);
    n.has_params = true;
    n.params.kind = ParamKind.INPUT;
    n.params.input_p.name = name;
    n.params.input_p.default_val = default_val;
    return n.id;
}

fn NodeId add_output_node(Graph* g, float[2] pos, String name) {
    Node* n = new_node(g, NodeKind.OUTPUT, name, pos);
    add_port(g, &n.inputs, "in", ValueType.F32);
    n.has_params = true;
    n.params.kind = ParamKind.OUTPUT;
    n.params.output_p.name = name;
    return n.id;
}

fn NodeId add_binary_node(Graph* g, NodeKind kind, float[2] pos, String name) {
    Node* n = new_node(g, kind, name, pos);
    add_port(g, &n.inputs, "a", ValueType.F32);
    add_port(g, &n.inputs, "b", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.F32);
    return n.id;
}

fn NodeId add_unary_node(Graph* g, NodeKind kind, float[2] pos, String name, String input_name = "in") {
    Node* n = new_node(g, kind, name, pos);
    add_port(g, &n.inputs, input_name, ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.F32);
    return n.id;
}

fn NodeId add_clamp_node(Graph* g, float[2] pos, float lo = 0, float hi = 1) {
    Node* n = new_node(g, NodeKind.CLAMP, "Clamp", pos);
    add_port(g, &n.inputs, "in", ValueType.F32);
    add_port(g, &n.inputs, "lo", ValueType.F32);
    add_port(g, &n.inputs, "hi", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.F32);
    n.has_params = true;
    n.params.kind = ParamKind.CLAMP;
    n.params.clamp_p.lo = lo;
    n.params.clamp_p.hi = hi;
    return n.id;
}

fn NodeId add_scale_node(Graph* g, float[2] pos, float factor = 1, float offset = 0) {
    Node* n = new_node(g, NodeKind.SCALE, "Scale", pos);
    add_port(g, &n.inputs, "in", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.F32);
    n.has_params = true;
    n.params.kind = ParamKind.SCALE;
    n.params.scale_p.factor = factor;
    n.params.scale_p.offset = offset;
    return n.id;
}

fn NodeId add_mux_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.MUX, "Mux", pos);
    add_port(g, &n.inputs, "cond", ValueType.BOOL);
    add_port(g, &n.inputs, "a", ValueType.F32);
    add_port(g, &n.inputs, "b", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.F32);
    return n.id;
}

fn NodeId add_cmp_node(Graph* g, NodeKind kind, float[2] pos, String name) {
    Node* n = new_node(g, kind, name, pos);
    add_port(g, &n.inputs, "a", ValueType.F32);
    add_port(g, &n.inputs, "b", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    return n.id;
}

fn NodeId add_logic_binary_node(Graph* g, NodeKind kind, float[2] pos, String name) {
    Node* n = new_node(g, kind, name, pos);
    add_port(g, &n.inputs, "a", ValueType.BOOL);
    add_port(g, &n.inputs, "b", ValueType.BOOL);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    return n.id;
}

fn NodeId add_not_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.NOT, "Not", pos);
    add_port(g, &n.inputs, "in", ValueType.BOOL);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    return n.id;
}

fn NodeId add_hysteresis_node(Graph* g, float[2] pos, float lower, float upper) {
    Node* n = new_node(g, NodeKind.HYSTERESIS, "Hysteresis", pos);
    add_port(g, &n.inputs, "in", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    n.has_params = true;
    n.params.kind = ParamKind.HYSTERESIS;
    n.params.hyst_p.upper = upper;
    n.params.hyst_p.lower = lower;
    n.params.hyst_p.polarity = true;
    n.params.hyst_p.initial = false;
    return n.id;
}

fn String node_kind_name(NodeKind kind) {
    switch (kind) {
        case NodeKind.CONST: return "Const";
        case NodeKind.INPUT: return "Input";
        case NodeKind.OUTPUT: return "Output";
        case NodeKind.ADD: return "Add";
        case NodeKind.SUB: return "Sub";
        case NodeKind.MUL: return "Mul";
        case NodeKind.DIV: return "Div";
        case NodeKind.MOD: return "Mod";
        case NodeKind.NEG: return "Neg";
        case NodeKind.ABS: return "Abs";
        case NodeKind.MIN: return "Min";
        case NodeKind.MAX: return "Max";
        case NodeKind.CLAMP: return "Clamp";
        case NodeKind.SCALE: return "Scale";
        case NodeKind.CMP_EQ: return "==";
        case NodeKind.CMP_NE: return "!=";
        case NodeKind.CMP_LT: return "<";
        case NodeKind.CMP_LE: return "<=";
        case NodeKind.CMP_GT: return ">";
        case NodeKind.CMP_GE: return ">=";
        case NodeKind.AND: return "And";
        case NodeKind.OR: return "Or";
        case NodeKind.XOR: return "Xor";
        case NodeKind.NOT: return "Not";
        case NodeKind.MUX: return "Mux";
        case NodeKind.HYSTERESIS: return "Hysteresis";
        case NodeKind.EDGE_RISE: return "Edge Rise";
        case NodeKind.EDGE_FALL: return "Edge Fall";
        case NodeKind.DELAY_ON: return "Delay On";
        case NodeKind.DELAY_OFF: return "Delay Off";
        case NodeKind.SR_LATCH: return "SR Latch";
        case NodeKind.TOGGLE: return "Toggle";
        case NodeKind.PULSE: return "Pulse";
        case NodeKind.FLASH: return "Flash";
        case NodeKind.CHANGED: return "Changed";
        case NodeKind.TABLE_1D: return "Table1D";
        case NodeKind.TABLE_2D: return "Table2D";
    }
}

fn Port* find_port(Node* n, PortId id) {
    for (sz i = 0; i < n.inputs.size; i++) {
        if (n.inputs[i].id == id) return &n.inputs[i];
    }
    for (sz i = 0; i < n.outputs.size; i++) {
        if (n.outputs[i].id == id) return &n.outputs[i];
    }
    return null;
}

fn int port_index_by_id(Port* ports, sz len, PortId id) {
    for (sz i = 0; i < len; i++) {
        if (ports[i].id == id) return (int)i;
    }
    return -1;
}

fn Link* link_for_input(Graph* g, NodeId to_node, PortId to_port) {
    for (sz i = 0; i < g.links.size; i++) {
        if (g.links[i].to_node == to_node && g.links[i].to_port == to_port) return &g.links[i];
    }
    return null;
}


fn NodeId add_delay_node(Graph* g, NodeKind kind, float[2] pos, String name, float time_ms) {
    Node* n = new_node(g, kind, name, pos);
    add_port(g, &n.inputs, "in", ValueType.BOOL);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    n.has_params = true;
    n.params.kind = ParamKind.DELAY;
    n.params.delay_p.time_ms = time_ms;
    return n.id;
}

fn NodeId add_edge_node(Graph* g, NodeKind kind, float[2] pos, String name) {
    Node* n = new_node(g, kind, name, pos);
    add_port(g, &n.inputs, "in", ValueType.BOOL);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    return n.id;
}

fn NodeId add_sr_latch_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.SR_LATCH, "SR Latch", pos);
    add_port(g, &n.inputs, "set", ValueType.BOOL);
    add_port(g, &n.inputs, "reset", ValueType.BOOL);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    n.has_params = true;
    n.params.kind = ParamKind.LATCH;
    n.params.latch_p.default_state = false;
    return n.id;
}

fn NodeId add_toggle_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.TOGGLE, "Toggle", pos);
    add_port(g, &n.inputs, "trig", ValueType.BOOL);
    add_port(g, &n.inputs, "set", ValueType.BOOL);
    add_port(g, &n.inputs, "reset", ValueType.BOOL);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    n.has_params = true;
    n.params.kind = ParamKind.LATCH;
    n.params.latch_p.default_state = false;
    return n.id;
}

fn NodeId add_pulse_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.PULSE, "Pulse", pos);
    add_port(g, &n.inputs, "trig", ValueType.BOOL);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    n.has_params = true;
    n.params.kind = ParamKind.PULSE;
    n.params.pulse_p.count = 1;
    n.params.pulse_p.time_on_ms = 100;
    n.params.pulse_p.time_off_ms = 100;
    n.params.pulse_p.retrigger = true;
    n.params.pulse_p.rising = true;
    return n.id;
}

fn NodeId add_flash_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.FLASH, "Flash", pos);
    add_port(g, &n.inputs, "enable", ValueType.BOOL);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    n.has_params = true;
    n.params.kind = ParamKind.FLASH;
    n.params.flash_p.time_on_ms = 200;
    n.params.flash_p.time_off_ms = 200;
    return n.id;
}

fn NodeId add_changed_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.CHANGED, "Changed", pos);
    add_port(g, &n.inputs, "in", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.BOOL);
    n.has_params = true;
    n.params.kind = ParamKind.CHANGED;
    n.params.changed_p.threshold = 1;
    n.params.changed_p.time_on_ms = 100;
    return n.id;
}

fn NodeId add_table1d_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.TABLE_1D, "Table1D", pos);
    add_port(g, &n.inputs, "x", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.F32);
    n.has_params = true;
    n.params.kind = ParamKind.TABLE1D;
    n.params.table1d_p.x = alloc::new_array(mem, float, 3);
    n.params.table1d_p.y = alloc::new_array(mem, float, 3);
    n.params.table1d_p.x[0] = 0; n.params.table1d_p.x[1] = 50; n.params.table1d_p.x[2] = 100;
    n.params.table1d_p.y[0] = 0; n.params.table1d_p.y[1] = 25; n.params.table1d_p.y[2] = 100;
    return n.id;
}

fn NodeId add_table2d_node(Graph* g, float[2] pos) {
    Node* n = new_node(g, NodeKind.TABLE_2D, "Table2D", pos);
    add_port(g, &n.inputs, "x", ValueType.F32);
    add_port(g, &n.inputs, "y", ValueType.F32);
    add_port(g, &n.outputs, "out", ValueType.F32);
    n.has_params = true;
    n.params.kind = ParamKind.TABLE2D;
    n.params.table2d_p.x = alloc::new_array(mem, float, 2);
    n.params.table2d_p.y = alloc::new_array(mem, float, 2);
    n.params.table2d_p.z = alloc::new_array(mem, float, 4);
    n.params.table2d_p.x[0] = 0; n.params.table2d_p.x[1] = 100;
    n.params.table2d_p.y[0] = 0; n.params.table2d_p.y[1] = 100;
    n.params.table2d_p.z[0] = 0; n.params.table2d_p.z[1] = 10;
    n.params.table2d_p.z[2] = 20; n.params.table2d_p.z[3] = 30;
    return n.id;
}
