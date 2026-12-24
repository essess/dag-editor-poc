package compile

import "../graph"
import "core:mem"

// Must match vm/bytecode.h
MAGIC :: u32(0x44474231)
VERSION :: u32(2)

Op :: enum u16 {
    END = 0,
    CONST,
    LOAD_INPUT,
    STORE_OUTPUT,
    ADD,
    SUB,
    MUL,
    DIV,
    NEG,
    ABS,
    MIN,
    MAX,
    CLAMP,
    SCALE,
    CMP_EQ,
    CMP_NE,
    CMP_LT,
    CMP_LE,
    CMP_GT,
    CMP_GE,
    AND,
    OR,
    XOR,
    NOT,
    MUX,
    HYST,
    EDGE_RISE,
    EDGE_FALL,
    DELAY_ON,
    DELAY_OFF,
    SR_LATCH,
    TOGGLE,
    PULSE,
    FLASH,
    CHANGED,
    TABLE1D,
    TABLE2D,
}

Instr :: struct #packed {
    op:    u16,
    dst:   u16,
    a:     u16,
    b:     u16,
    c:     u16,
    flags: u16,
}

Header :: struct #packed {
    magic:        u32,
    version:      u32,
    instr_count:  u16,
    slot_count:   u16,
    state_words:  u16,
    const_count:  u16,
    input_count:  u16,
    output_count: u16,
    table_count:  u16,
    reserved:     u16,
}

Table_Desc :: struct #packed {
    kind:     u16, // 1=1D 2=2D
    x_count:  u16,
    y_count:  u16,
    z_offset: u16,
    x_offset: u16,
    y_offset: u16,
}

Port_Key :: struct {
    node: graph.Node_Id,
    port: graph.Port_Id,
}

Program :: struct {
    blob:         []u8,
    slot_count:   u16,
    state_words:  u16,
    input_count:  u16,
    output_count: u16,
    input_slots:  []u16,  // by input index
    output_slots: []u16,  // by output index
    // maps for editor
    input_node_to_index:  map[graph.Node_Id]u16,
    output_node_to_index: map[graph.Node_Id]u16,
}

delete_program :: proc(p: ^Program) {
    if p.blob != nil { delete(p.blob) }
    if p.input_slots != nil { delete(p.input_slots) }
    if p.output_slots != nil { delete(p.output_slots) }
    delete(p.input_node_to_index)
    delete(p.output_node_to_index)
    p^ = {}
}

Builder :: struct {
    g: ^graph.Graph,
    order: [dynamic]graph.Node_Id,
    port_slot: map[Port_Key]u16,
    node_state: map[graph.Node_Id]u16, // state base index
    node_state_size: map[graph.Node_Id]u16,
    instrs: [dynamic]Instr,
    consts: [dynamic]f32,
    input_slots: [dynamic]u16,
    output_slots: [dynamic]u16,
    input_node_to_index: map[graph.Node_Id]u16,
    output_node_to_index: map[graph.Node_Id]u16,
    next_slot: u16,
    next_state: u16,
    tables: [dynamic]Table_Desc,
    table_data: [dynamic]f32,
    err: string,
}

add_const :: proc(b: ^Builder, v: f32) -> u16 {
    // simple dedup not necessary
    idx := u16(len(b.consts))
    append(&b.consts, v)
    return idx
}

get_slot :: proc(b: ^Builder, node: graph.Node_Id, port: graph.Port_Id) -> (u16, bool) {
    s, ok := b.port_slot[Port_Key{node, port}]
    return s, ok
}

alloc_slot :: proc(b: ^Builder) -> u16 {
    s := b.next_slot
    b.next_slot += 1
    return s
}

alloc_state :: proc(b: ^Builder, node: graph.Node_Id, words: u16) -> u16 {
    base := b.next_state
    b.node_state[node] = base
    b.node_state_size[node] = words
    b.next_state += words
    return base
}

emit :: proc(b: ^Builder, ins: Instr) {
    append(&b.instrs, ins)
}

compile :: proc(g: ^graph.Graph) -> (Program, bool) {
    b := Builder{g = g}
    b.port_slot = make(map[Port_Key]u16)
    b.node_state = make(map[graph.Node_Id]u16)
    b.node_state_size = make(map[graph.Node_Id]u16)
    b.input_node_to_index = make(map[graph.Node_Id]u16)
    b.output_node_to_index = make(map[graph.Node_Id]u16)
    defer {
        delete(b.port_slot)
        delete(b.node_state)
        delete(b.node_state_size)
        delete(b.input_node_to_index)
        delete(b.output_node_to_index)
    }

    order, ok := graph.topo_sort(g, context.temp_allocator)
    if !ok {
        b.err = "cycle"
        delete_program_result(&b)
        return {}, false
    }
    b.order = make([dynamic]graph.Node_Id, len(order))
    for id, i in order { b.order[i] = id }

    // Assign slots for every output port, and gather inputs/outputs in topo order.
    for id in b.order {
        n := graph.find_node(g, id)
        if n == nil { continue }
        for &p in n.outputs {
            b.port_slot[Port_Key{n.id, p.id}] = alloc_slot(&b)
        }
        if n.kind == .Input {
            // input node's out slot is external input
            if len(n.outputs) > 0 {
                slot := b.port_slot[Port_Key{n.id, n.outputs[0].id}]
                idx := u16(len(b.input_slots))
                append(&b.input_slots, slot)
                b.input_node_to_index[n.id] = idx
            }
        }
    }

    // Allocate state for stateful nodes.
    for id in b.order {
        n := graph.find_node(g, id)
        if n == nil { continue }
        #partial switch n.kind {
        case .Hysteresis, .Edge_Rise, .Edge_Fall, .SR_Latch:
            alloc_state(&b, n.id, 1)
        case .Delay_On, .Delay_Off, .Toggle:
            alloc_state(&b, n.id, 2)
        case .Changed:
            alloc_state(&b, n.id, 4)
        case .Pulse:
            alloc_state(&b, n.id, 4) // out, accum, remaining, prev_trig (simplified)
        case .Flash:
            alloc_state(&b, n.id, 2)
        }
    }

    // Ensure every input slot exists (for unwired inputs we create a const slot).
    // We'll resolve input by: if wired use source slot; else use a const slot.

    // Emit instructions in topo order.
    for id in b.order {
        n := graph.find_node(g, id)
        if n == nil { continue }
        emit_node(&b, n)
    }
    emit(&b, Instr{op = u16(Op.END)})

    prog, bok := build_blob(&b)
    delete(b.order)
    delete(b.instrs)
    delete(b.consts)
    delete(b.tables)
    delete(b.table_data)
    delete(b.input_slots)
    delete(b.output_slots)
    if !bok {
        delete_program(&prog)
        return {}, false
    }
    return prog, true
}

delete_program_result :: proc(b: ^Builder) {
    delete(b.order)
    delete(b.instrs)
    delete(b.consts)
    delete(b.input_slots)
    delete(b.output_slots)
    delete(b.tables)
    delete(b.table_data)
}

resolve_in :: proc(b: ^Builder, n: ^graph.Node, input_index: int, fallback: f32 = 0) -> u16 {
    if input_index < 0 || input_index >= len(n.inputs) { return add_const_as_slot(b, fallback) }
    p := n.inputs[input_index]
    l, ok := graph.link_for_input(b.g, n.id, p.id)
    if ok {
        if s, sok := get_slot(b, l.from_node, l.from_port); sok {
            return s
        }
    }
    // unwired: check params for clamp defaults
    #partial switch n.kind {
    case .Clamp:
        cp, cok := n.params.(graph.Clamp_Params)
        if cok {
            if input_index == 1 { return add_const_as_slot(b, cp.lo) }
            if input_index == 2 { return add_const_as_slot(b, cp.hi) }
        }
    }
    return add_const_as_slot(b, fallback)
}

add_const_as_slot :: proc(b: ^Builder, v: f32) -> u16 {
    // create a slot preloaded by CONST instr
    slot := alloc_slot(b)
    cidx := add_const(b, v)
    emit(b, Instr{op = u16(Op.CONST), dst = slot, a = cidx})
    return slot
}

out_slot :: proc(b: ^Builder, n: ^graph.Node, idx: int) -> u16 {
    if idx < 0 || idx >= len(n.outputs) { return 0 }
    s, _ := get_slot(b, n.id, n.outputs[idx].id)
    return s
}

emit_node :: proc(b: ^Builder, n: ^graph.Node) {
    switch n.kind {
    case .Const:
        v: f32 = 0
        if p, ok := n.params.(graph.Const_Params); ok { v = p.value }
        emit(b, Instr{op=u16(Op.CONST), dst=out_slot(b,n,0), a=add_const(b,v)})
    case .Input:
        // slot is already the external input slot; nothing to do
    case .Output:
        in_s := resolve_in(b, n, 0, 0)
        out_idx, ok := b.output_node_to_index[n.id]
        if !ok {
            out_idx = u16(len(b.output_slots))
            append(&b.output_slots, in_s) // record the slot to read as output
            b.output_node_to_index[n.id] = out_idx
        } else {
            b.output_slots[out_idx] = in_s
        }
    case .Add:
        emit(b, Instr{op=u16(Op.ADD), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Sub:
        emit(b, Instr{op=u16(Op.SUB), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Mul:
        emit(b, Instr{op=u16(Op.MUL), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Div:
        emit(b, Instr{op=u16(Op.DIV), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Neg:
        emit(b, Instr{op=u16(Op.NEG), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0)})
    case .Abs:
        emit(b, Instr{op=u16(Op.ABS), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0)})
    case .Min:
        emit(b, Instr{op=u16(Op.MIN), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Max:
        emit(b, Instr{op=u16(Op.MAX), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Clamp:
        emit(b, Instr{op=u16(Op.CLAMP), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0), c=resolve_in(b,n,2,1)})
    case .Scale:
        factor: f32 = 1; offset: f32 = 0
        if p, ok := n.params.(graph.Scale_Params); ok { factor=p.factor; offset=p.offset }
        emit(b, Instr{op=u16(Op.SCALE), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=add_const(b,factor), c=add_const(b,offset)})
    case .Cmp_Eq:
        emit(b, Instr{op=u16(Op.CMP_EQ), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Cmp_Ne:
        emit(b, Instr{op=u16(Op.CMP_NE), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Cmp_Lt:
        emit(b, Instr{op=u16(Op.CMP_LT), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Cmp_Le:
        emit(b, Instr{op=u16(Op.CMP_LE), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Cmp_Gt:
        emit(b, Instr{op=u16(Op.CMP_GT), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Cmp_Ge:
        emit(b, Instr{op=u16(Op.CMP_GE), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .And:
        emit(b, Instr{op=u16(Op.AND), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Or:
        emit(b, Instr{op=u16(Op.OR), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Xor:
        emit(b, Instr{op=u16(Op.XOR), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0)})
    case .Not:
        emit(b, Instr{op=u16(Op.NOT), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0)})
    case .Mux:
        emit(b, Instr{op=u16(Op.MUX), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0), c=resolve_in(b,n,2,0)})
    case .Hysteresis:
        st := b.node_state[n.id]
        p, _ := n.params.(graph.Hysteresis_Params)
        flags := add_const(b, p.lower) // lower const idx
        if p.polarity { flags |= 0x8000 } // pack polarity into high bit; lower idx in low 15 bits
        // NOTE: simplistic packing - works for small const pools (<32768)
        emit(b, Instr{op=u16(Op.HYST), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0), c=add_const(b,p.upper), flags=flags})
    case .Edge_Rise:
        st := b.node_state[n.id]
        emit(b, Instr{op=u16(Op.EDGE_RISE), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0)})
    case .Edge_Fall:
        st := b.node_state[n.id]
        emit(b, Instr{op=u16(Op.EDGE_FALL), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0)})
    case .Delay_On:
        st := b.node_state[n.id]; p, _ := n.params.(graph.Delay_Params)
        emit(b, Instr{op=u16(Op.DELAY_ON), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0), c=add_const(b,p.time_ms)})
    case .Delay_Off:
        st := b.node_state[n.id]; p, _ := n.params.(graph.Delay_Params)
        emit(b, Instr{op=u16(Op.DELAY_OFF), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0), c=add_const(b,p.time_ms)})
    case .SR_Latch:
        st := b.node_state[n.id]
        emit(b, Instr{op=u16(Op.SR_LATCH), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0), c=resolve_in(b,n,1,0)})
    case .Toggle:
        st := b.node_state[n.id]
        emit(b, Instr{op=u16(Op.TOGGLE), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0), c=resolve_in(b,n,1,0), flags=resolve_in(b,n,2,0)})
    case .Changed:
        st := b.node_state[n.id]; p, _ := n.params.(graph.Changed_Params)
        emit(b, Instr{op=u16(Op.CHANGED), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0), c=add_const(b,p.threshold), flags=add_const(b,p.time_on_ms)})
    case .Table_1D:
        p, _ := n.params.(graph.Table1D_Params)
        tidx := u16(len(b.tables))
        xoff := u16(len(b.table_data))
        for v in p.x { append(&b.table_data, v) }
        yoff := u16(len(b.table_data))
        for v in p.y { append(&b.table_data, v) }
        append(&b.tables, Table_Desc{kind=1, x_count=u16(len(p.x)), y_count=1, z_offset=yoff, x_offset=xoff, y_offset=0})
        emit(b, Instr{op=u16(Op.TABLE1D), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=tidx})
    case .Table_2D:
        p, _ := n.params.(graph.Table2D_Params)
        tidx := u16(len(b.tables))
        xoff := u16(len(b.table_data))
        for v in p.x { append(&b.table_data, v) }
        yoff := u16(len(b.table_data))
        for v in p.y { append(&b.table_data, v) }
        zoff := u16(len(b.table_data))
        for v in p.z { append(&b.table_data, v) }
        append(&b.tables, Table_Desc{kind=2, x_count=u16(len(p.x)), y_count=u16(len(p.y)), z_offset=zoff, x_offset=xoff, y_offset=yoff})
        emit(b, Instr{op=u16(Op.TABLE2D), dst=out_slot(b,n,0), a=resolve_in(b,n,0,0), b=resolve_in(b,n,1,0), c=tidx})
    case .Pulse:
        st := b.node_state[n.id]
        p, _ := n.params.(graph.Pulse_Params)
        base := add_const(b, f32(p.count))
        add_const(b, p.time_on_ms)
        add_const(b, p.time_off_ms)
        flags_val: f32 = 0
        if p.retrigger { flags_val += 1 }
        if p.rising { flags_val += 2 }
        add_const(b, flags_val)
        emit(b, Instr{op=u16(Op.PULSE), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0), c=base})
    case .Flash:
        st := b.node_state[n.id]
        p, _ := n.params.(graph.Flash_Params)
        base := add_const(b, p.time_on_ms)
        add_const(b, p.time_off_ms)
        emit(b, Instr{op=u16(Op.FLASH), dst=out_slot(b,n,0), a=st, b=resolve_in(b,n,0,0), c=base})
    }
}
