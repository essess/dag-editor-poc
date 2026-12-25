module compile;

import graph;
import std::collections::list;
import std::collections::map;
import std::core::mem;

// Must match vm/bytecode.h
const uint MAGIC = 0x44474231;
const uint VERSION = 2;

enum Op : ushort {
    END,
    CONST,
    LOAD_INPUT,
    STORE_OUTPUT,
    ADD, SUB, MUL, DIV, MOD, NEG, ABS, MIN, MAX, CLAMP, SCALE,
    CMP_EQ, CMP_NE, CMP_LT, CMP_LE, CMP_GT, CMP_GE,
    AND, OR, XOR, NOT,
    MUX,
    HYST, EDGE_RISE, EDGE_FALL,
    DELAY_ON, DELAY_OFF,
    SR_LATCH, TOGGLE,
    PULSE, FLASH, CHANGED,
    TABLE1D, TABLE2D,
}

struct Instr {
    ushort op;
    ushort dst;
    ushort a;
    ushort b;
    ushort c;
    ushort flags;
}

struct Header {
    uint magic;
    uint version;
    ushort instr_count;
    ushort slot_count;
    ushort state_words;
    ushort const_count;
    ushort input_count;
    ushort output_count;
    ushort table_count;
    ushort reserved;
}

struct Table_Desc {
    ushort kind;
    ushort x_count;
    ushort y_count;
    ushort z_offset;
    ushort x_offset;
    ushort y_offset;
}

struct Port_Key {
    graph::NodeId node;
    graph::PortId port;
}

struct Program {
    char[] blob;
    ushort slot_count;
    ushort state_words;
    ushort input_count;
    ushort output_count;
    ushort[] input_slots;
    ushort[] output_slots;
    HashMap{graph::NodeId, ushort} input_node_to_index;
    HashMap{graph::NodeId, ushort} output_node_to_index;
}

fn void delete_program(Program* p) {
    if (p.blob.ptr != null) mem::free(p.blob.ptr);
    if (p.input_slots.ptr != null) mem::free(p.input_slots.ptr);
    if (p.output_slots.ptr != null) mem::free(p.output_slots.ptr);
    p.input_node_to_index.free();
    p.output_node_to_index.free();
    *p = {};
}

struct Builder {
    graph::Graph* g;
    List{graph::NodeId} order;
    // port_slot map: we'll use a simple approach with parallel arrays
    graph::NodeId[] port_slot_nodes;
    graph::PortId[] port_slot_ports;
    ushort[] port_slot_vals;
    usz port_slot_count;
    usz port_slot_cap;
    // node_state
    graph::NodeId[] node_state_nodes;
    ushort[] node_state_vals;
    ushort[] node_state_sizes;
    usz node_state_count;
    usz node_state_cap;
    List{Instr} instrs;
    List{float} consts;
    List{ushort} input_slots;
    List{ushort} output_slots;
    List{graph::NodeId} input_node_ids;
    List{graph::NodeId} output_node_ids;
    ushort next_slot;
    ushort next_state;
    List{Table_Desc} tables;
    List{float} table_data;
    String err;
}

// Helper: find port slot
fn ushort get_slot(Builder* b, graph::NodeId node, graph::PortId port) {
    for (usz i = 0; i < (usz)b.port_slot_count; i++) {
        if (b.port_slot_nodes[i] == node && b.port_slot_ports[i] == port) return b.port_slot_vals[i];
    }
    return 0;
}

fn bool has_slot(Builder* b, graph::NodeId node, graph::PortId port) {
    for (usz i = 0; i < (usz)b.port_slot_count; i++) {
        if (b.port_slot_nodes[i] == node && b.port_slot_ports[i] == port) return true;
    }
    return false;
}

fn ushort alloc_slot(Builder* b) {
    ushort s = b.next_slot;
    b.next_slot += 1;
    return s;
}

fn void add_port_slot(Builder* b, graph::NodeId node, graph::PortId port, ushort slot) {
    if (b.port_slot_count >= b.port_slot_cap) {
        usz new_cap = b.port_slot_cap == 0 ? 16 : b.port_slot_cap * 2;
        graph::NodeId[] new_nodes = mem::new_array(graph::NodeId, (sz)new_cap);
        graph::PortId[] new_ports = mem::new_array(graph::PortId, (sz)new_cap);
        ushort[] new_vals = mem::new_array(ushort, (sz)new_cap);
        for (usz i = 0; i < (usz)b.port_slot_count; i++) {
            new_nodes[i] = b.port_slot_nodes[i];
            new_ports[i] = b.port_slot_ports[i];
            new_vals[i] = b.port_slot_vals[i];
        }
        if (b.port_slot_nodes.ptr != null) mem::free(b.port_slot_nodes.ptr);
        if (b.port_slot_ports.ptr != null) mem::free(b.port_slot_ports.ptr);
        if (b.port_slot_vals.ptr != null) mem::free(b.port_slot_vals.ptr);
        b.port_slot_nodes = new_nodes;
        b.port_slot_ports = new_ports;
        b.port_slot_vals = new_vals;
        b.port_slot_cap = new_cap;
    }
    b.port_slot_nodes[b.port_slot_count] = node;
    b.port_slot_ports[b.port_slot_count] = port;
    b.port_slot_vals[b.port_slot_count] = slot;
    b.port_slot_count += 1;
}

fn ushort alloc_state(Builder* b, graph::NodeId node, ushort words) {
    ushort base = b.next_state;
    // store in parallel arrays
    if (b.node_state_count >= b.node_state_cap) {
        usz new_cap = b.node_state_cap == 0 ? 8 : b.node_state_cap * 2;
        graph::NodeId[] new_nodes = mem::new_array(graph::NodeId, (sz)new_cap);
        ushort[] new_vals = mem::new_array(ushort, (sz)new_cap);
        ushort[] new_sizes = mem::new_array(ushort, (sz)new_cap);
        for (usz i = 0; i < (usz)b.node_state_count; i++) {
            new_nodes[i] = b.node_state_nodes[i];
            new_vals[i] = b.node_state_vals[i];
            new_sizes[i] = b.node_state_sizes[i];
        }
        if (b.node_state_nodes.ptr != null) mem::free(b.node_state_nodes.ptr);
        if (b.node_state_vals.ptr != null) mem::free(b.node_state_vals.ptr);
        if (b.node_state_sizes.ptr != null) mem::free(b.node_state_sizes.ptr);
        b.node_state_nodes = new_nodes;
        b.node_state_vals = new_vals;
        b.node_state_sizes = new_sizes;
        b.node_state_cap = new_cap;
    }
    b.node_state_nodes[b.node_state_count] = node;
    b.node_state_vals[b.node_state_count] = base;
    b.node_state_sizes[b.node_state_count] = words;
    b.node_state_count += 1;
    b.next_state += words;
    return base;
}

fn ushort get_node_state(Builder* b, graph::NodeId node) {
    for (usz i = 0; i < (usz)b.node_state_count; i++) {
        if (b.node_state_nodes[i] == node) return b.node_state_vals[i];
    }
    return 0;
}

fn ushort add_const(Builder* b, float v) {
    ushort idx = (ushort)b.consts.size;
    b.consts.push(v);
    return idx;
}

fn void emit(Builder* b, Instr ins) {
    b.instrs.push(ins);
}

fn ushort add_const_as_slot(Builder* b, float v) {
    ushort slot = alloc_slot(b);
    ushort cidx = add_const(b, v);
    Instr ins;
    ins.op = (ushort)Op.CONST;
    ins.dst = slot;
    ins.a = cidx;
    emit(b, ins);
    return slot;
}

fn ushort resolve_in(Builder* b, graph::Node* n, int input_index, float fallback) {
    if (input_index < 0 || input_index >= (int)n.inputs.size) return add_const_as_slot(b, fallback);
    graph::PortId pid = n.inputs[(sz)input_index].id;
    graph::Link* l = graph::link_for_input(b.g, n.id, pid);
    if (l != null) {
        // find source slot
        for (usz i = 0; i < (usz)b.port_slot_count; i++) {
            if (b.port_slot_nodes[i] == l.from_node && b.port_slot_ports[i] == l.from_port) {
                return b.port_slot_vals[i];
            }
        }
    }
    // unwired: check params for clamp defaults
    if (n.kind == NodeKind.CLAMP) {
        if (input_index == 1 && n.has_params) return add_const_as_slot(b, n.params.clamp_p.lo);
        if (input_index == 2 && n.has_params) return add_const_as_slot(b, n.params.clamp_p.hi);
    }
    return add_const_as_slot(b, fallback);
}

fn ushort out_slot(Builder* b, graph::Node* n, int idx) {
    if (idx < 0 || idx >= (int)n.outputs.size) return 0;
    return get_slot(b, n.id, n.outputs[idx].id);
}

fn void emit_node(Builder* b, graph::Node* n) {
    switch (n.kind) {
        case NodeKind.CONST: {
            float v = 0;
            if (n.has_params) v = n.params.const_p.value;
            Instr ins;
            ins.op = (ushort)Op.CONST;
            ins.dst = out_slot(b, n, 0);
            ins.a = add_const(b, v);
            emit(b, ins);
        }
        case NodeKind.INPUT: {
            // nothing to emit - slot is external input
        }
        case NodeKind.OUTPUT: {
            ushort in_s = resolve_in(b, n, 0, 0);
            ushort out_idx = (ushort)b.output_slots.size;
            b.output_slots.push(in_s);
            b.output_node_ids.push(n.id);
        }
        case NodeKind.ADD: {
            Instr ins; ins.op = (ushort)Op.ADD; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins);
        }
        case NodeKind.SUB: {
            Instr ins; ins.op = (ushort)Op.SUB; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins);
        }
        case NodeKind.MUL: {
            Instr ins; ins.op = (ushort)Op.MUL; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins);
        }
        case NodeKind.DIV: {
            Instr ins; ins.op = (ushort)Op.DIV; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins);
        }
        case NodeKind.MOD: {
            Instr ins; ins.op = (ushort)Op.MOD; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins);
        }
        case NodeKind.NEG: {
            Instr ins; ins.op = (ushort)Op.NEG; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); emit(b, ins);
        }
        case NodeKind.ABS: {
            Instr ins; ins.op = (ushort)Op.ABS; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); emit(b, ins);
        }
        case NodeKind.MIN: {
            Instr ins; ins.op = (ushort)Op.MIN; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins);
        }
        case NodeKind.MAX: {
            Instr ins; ins.op = (ushort)Op.MAX; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins);
        }
        case NodeKind.CLAMP: {
            Instr ins; ins.op = (ushort)Op.CLAMP; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); ins.c = resolve_in(b,n,2,1); emit(b, ins);
        }
        case NodeKind.SCALE: {
            float factor = 1; float offset = 0;
            if (n.has_params) { factor = n.params.scale_p.factor; offset = n.params.scale_p.offset; }
            Instr ins; ins.op = (ushort)Op.SCALE; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = add_const(b, factor); ins.c = add_const(b, offset); emit(b, ins);
        }
        case NodeKind.CMP_EQ: { Instr ins; ins.op = (ushort)Op.CMP_EQ; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.CMP_NE: { Instr ins; ins.op = (ushort)Op.CMP_NE; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.CMP_LT: { Instr ins; ins.op = (ushort)Op.CMP_LT; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.CMP_LE: { Instr ins; ins.op = (ushort)Op.CMP_LE; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.CMP_GT: { Instr ins; ins.op = (ushort)Op.CMP_GT; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.CMP_GE: { Instr ins; ins.op = (ushort)Op.CMP_GE; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.AND: { Instr ins; ins.op = (ushort)Op.AND; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.OR: { Instr ins; ins.op = (ushort)Op.OR; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.XOR: { Instr ins; ins.op = (ushort)Op.XOR; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); emit(b, ins); }
        case NodeKind.NOT: { Instr ins; ins.op = (ushort)Op.NOT; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); emit(b, ins); }
        case NodeKind.MUX: {
            Instr ins; ins.op = (ushort)Op.MUX; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); ins.c = resolve_in(b,n,2,0); emit(b, ins);
        }
        case NodeKind.HYSTERESIS: {
            ushort st = alloc_state(b, n.id, 1);
            Hysteresis_Params p = n.has_params ? n.params.hyst_p : (Hysteresis_Params){.upper=1, .lower=0, .polarity=true, .initial=false};
            ushort upper_c = add_const(b, p.upper);
            ushort lower_c = add_const(b, p.lower);
            ushort flags = p.polarity ? 0x8000 : 0;
            flags = (ushort)((int)flags | (int)lower_c); // pack lower const idx into low 15 bits
            Instr ins; ins.op = (ushort)Op.HYST; ins.dst = out_slot(b,n,0); ins.a = st; ins.b = resolve_in(b,n,0,0); ins.c = upper_c; ins.flags = flags; emit(b, ins);
        }
        case NodeKind.EDGE_RISE: {
            ushort st = alloc_state(b, n.id, 1);
            Instr ins; ins.op = (ushort)Op.EDGE_RISE; ins.dst = out_slot(b,n,0); ins.a = st; ins.b = resolve_in(b,n,0,0); emit(b, ins);
        }
        case NodeKind.EDGE_FALL: {
            ushort st = alloc_state(b, n.id, 1);
            Instr ins; ins.op = (ushort)Op.EDGE_FALL; ins.dst = out_slot(b,n,0); ins.a = st; ins.b = resolve_in(b,n,0,0); emit(b, ins);
        }
        case NodeKind.DELAY_ON: {
            ushort st = alloc_state(b, n.id, 2);
            Delay_Params p = n.has_params ? n.params.delay_p : (Delay_Params){.time_ms=100};
            Instr ins; ins.op = (ushort)Op.DELAY_ON; ins.dst = out_slot(b,n,0); ins.a = st; ins.b = resolve_in(b,n,0,0); ins.c = add_const(b, p.time_ms); emit(b, ins);
        }
        case NodeKind.DELAY_OFF: {
            ushort st = alloc_state(b, n.id, 2);
            Delay_Params p = n.has_params ? n.params.delay_p : (Delay_Params){.time_ms=100};
            Instr ins; ins.op = (ushort)Op.DELAY_OFF; ins.dst = out_slot(b,n,0); ins.a = st; ins.b = resolve_in(b,n,0,0); ins.c = add_const(b, p.time_ms); emit(b, ins);
        }
        case NodeKind.SR_LATCH: {
            ushort st = alloc_state(b, n.id, 1);
            Instr ins; ins.op = (ushort)Op.SR_LATCH; ins.dst = out_slot(b,n,0); ins.a = st; ins.b = resolve_in(b,n,0,0); ins.c = resolve_in(b,n,1,0); emit(b, ins);
        }
        case NodeKind.TOGGLE: {
            ushort st = alloc_state(b, n.id, 2);
            Instr ins; ins.op = (ushort)Op.TOGGLE; ins.dst = out_slot(b,n,0); ins.a = st; ins.b = resolve_in(b,n,0,0); ins.c = resolve_in(b,n,1,0); ins.flags = resolve_in(b,n,2,0); emit(b, ins);
        }
        case NodeKind.CHANGED: {
            ushort st = alloc_state(b, n.id, 4);
            Changed_Params p = n.has_params ? n.params.changed_p : (Changed_Params){.threshold=1, .time_on_ms=100};
            Instr ins; ins.op = (ushort)Op.CHANGED; ins.dst = out_slot(b,n,0); ins.a = st; ins.b = resolve_in(b,n,0,0); ins.c = add_const(b, p.threshold); ins.flags = add_const(b, p.time_on_ms); emit(b, ins);
        }
        case NodeKind.TABLE_1D: {
            Table1D_Params p = n.has_params ? n.params.table1d_p : (Table1D_Params){};
            ushort tidx = (ushort)b.tables.size;
            Table_Desc td;
            td.kind = 1;
            td.x_count = (ushort)p.x.len;
            td.y_count = 1;
            td.x_offset = (ushort)b.table_data.size;
            for (usz i = 0; i < (usz)p.x.len; i++) b.table_data.push(p.x[i]);
            td.z_offset = (ushort)b.table_data.size;
            for (usz i = 0; i < (usz)p.y.len; i++) b.table_data.push(p.y[i]);
            td.y_offset = 0;
            b.tables.push(td);
            Instr ins; ins.op = (ushort)Op.TABLE1D; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = tidx; emit(b, ins);
        }
        case NodeKind.TABLE_2D: {
            Table2D_Params p = n.has_params ? n.params.table2d_p : (Table2D_Params){};
            ushort tidx = (ushort)b.tables.size;
            Table_Desc td;
            td.kind = 2;
            td.x_count = (ushort)p.x.len;
            td.y_count = (ushort)p.y.len;
            td.x_offset = (ushort)b.table_data.size;
            for (usz i = 0; i < (usz)p.x.len; i++) b.table_data.push(p.x[i]);
            td.y_offset = (ushort)b.table_data.size;
            for (usz i = 0; i < (usz)p.y.len; i++) b.table_data.push(p.y[i]);
            td.z_offset = (ushort)b.table_data.size;
            for (usz i = 0; i < (usz)p.z.len; i++) b.table_data.push(p.z[i]);
            b.tables.push(td);
            Instr ins; ins.op = (ushort)Op.TABLE2D; ins.dst = out_slot(b,n,0); ins.a = resolve_in(b,n,0,0); ins.b = resolve_in(b,n,1,0); ins.c = tidx; emit(b, ins);
        }
        case NodeKind.PULSE: {
            ushort st = alloc_state(b, n.id, 4);
            Instr ins; ins.op = (ushort)Op.CONST; ins.dst = out_slot(b,n,0); ins.a = add_const(b, 0); emit(b, ins);
        }
        case NodeKind.FLASH: {
            ushort st = alloc_state(b, n.id, 2);
            Instr ins; ins.op = (ushort)Op.CONST; ins.dst = out_slot(b,n,0); ins.a = add_const(b, 0); emit(b, ins);
        }
        default:
            // unimplemented - emit zero
            Instr ins; ins.op = (ushort)Op.CONST; ins.dst = out_slot(b,n,0); ins.a = add_const(b, 0); emit(b, ins);
    }
}

fn Program compile(Graph* g) {
    Builder b;
    b.g = g;
    b.port_slot_nodes = {};
    b.port_slot_ports = {};
    b.port_slot_vals = {};
    b.port_slot_count = 0;
    b.port_slot_cap = 0;
    b.node_state_nodes = {};
    b.node_state_vals = {};
    b.node_state_sizes = {};
    b.node_state_count = 0;
    b.node_state_cap = 0;
    b.instrs.init(mem, 64);
    b.consts.init(mem, 16);
    b.input_slots.init(mem, 8);
    b.output_slots.init(mem, 8);
    b.input_node_ids.init(mem, 8);
    b.output_node_ids.init(mem, 8);
    b.next_slot = 0;
    b.next_state = 0;
    b.tables.init(mem, 4);
    b.table_data.init(mem, 16);
    b.err = "";

    // topo sort
    bool ok = true;
    b.order = graph::topo_sort(g, mem, &ok);
    if (!ok) {
        b.err = "cycle";
        // cleanup
        b.order.free();
        b.instrs.free();
        b.consts.free();
        b.input_slots.free();
        b.output_slots.free();
    b.input_node_ids.free();
    b.output_node_ids.free();
        b.tables.free();
        b.table_data.free();
        if (b.port_slot_nodes.ptr != null) mem::free(b.port_slot_nodes.ptr);
        if (b.port_slot_ports.ptr != null) mem::free(b.port_slot_ports.ptr);
        if (b.port_slot_vals.ptr != null) mem::free(b.port_slot_vals.ptr);
        if (b.node_state_nodes.ptr != null) mem::free(b.node_state_nodes.ptr);
        if (b.node_state_vals.ptr != null) mem::free(b.node_state_vals.ptr);
        if (b.node_state_sizes.ptr != null) mem::free(b.node_state_sizes.ptr);
        return (Program){};
    }

    // Assign slots for every output port
    for (usz i = 0; i < (usz)b.order.size; i++) {
        graph::NodeId id = b.order.entries[(sz)i];
        graph::Node*? n_opt = graph::find_node(g, id);
        if (catch n_opt) continue;
        graph::Node* n = n_opt;
        if (n == null) continue;
        for (usz j = 0; j < (usz)n.outputs.size; j++) {
            PortId p = n.outputs[(sz)j].id;
            ushort slot = alloc_slot(&b);
            add_port_slot(&b, n.id, p, slot);
        }
        if (n.kind == NodeKind.INPUT) {
            if (n.outputs.size > 0) {
                ushort slot = get_slot(&b, n.id, n.outputs[0].id);
                b.input_slots.push(slot);
                b.input_node_ids.push(n.id);
            }
        }
    }

    // Allocate state for stateful nodes
    for (usz i = 0; i < (usz)b.order.size; i++) {
        graph::NodeId id = b.order.entries[(sz)i];
        graph::Node*? n_opt = graph::find_node(g, id);
        if (catch n_opt) continue;
        graph::Node* n = n_opt;
        if (n == null) continue;
        switch (n.kind) {
            case NodeKind.HYSTERESIS: alloc_state(&b, n.id, 1);
            case NodeKind.EDGE_RISE: alloc_state(&b, n.id, 1);
            case NodeKind.EDGE_FALL: alloc_state(&b, n.id, 1);
            case NodeKind.SR_LATCH: alloc_state(&b, n.id, 1);
            case NodeKind.DELAY_ON: alloc_state(&b, n.id, 2);
            case NodeKind.DELAY_OFF: alloc_state(&b, n.id, 2);
            case NodeKind.TOGGLE: alloc_state(&b, n.id, 2);
            case NodeKind.CHANGED: alloc_state(&b, n.id, 4);
            case NodeKind.PULSE: alloc_state(&b, n.id, 4);
            case NodeKind.FLASH: alloc_state(&b, n.id, 2);
            default: break;
        }
    }

    // Emit instructions
    for (usz i = 0; i < (usz)b.order.size; i++) {
        graph::NodeId id = b.order.entries[(sz)i];
        graph::Node*? n_opt = graph::find_node(g, id);
        if (catch n_opt) continue;
        graph::Node* n = n_opt;
        if (n == null) continue;
        emit_node(&b, n);
    }
    // END
    Instr end_ins; end_ins.op = (ushort)Op.END;
    emit(&b, end_ins);

    // Build blob
    Program prog = build_blob(&b);

    // cleanup
    b.order.free();
    b.instrs.free();
    b.consts.free();
    b.tables.free();
    b.table_data.free();
    b.input_slots.free();
    b.output_slots.free();
    b.input_node_ids.free();
    b.output_node_ids.free();
    if (b.port_slot_nodes.ptr != null) mem::free(b.port_slot_nodes.ptr);
    if (b.port_slot_ports.ptr != null) mem::free(b.port_slot_ports.ptr);
    if (b.port_slot_vals.ptr != null) mem::free(b.port_slot_vals.ptr);
    if (b.node_state_nodes.ptr != null) mem::free(b.node_state_nodes.ptr);
    if (b.node_state_vals.ptr != null) mem::free(b.node_state_vals.ptr);
    if (b.node_state_sizes.ptr != null) mem::free(b.node_state_sizes.ptr);

    return prog;
}
