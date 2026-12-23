package graph

import "core:fmt"
import "core:strings"

Value_Type :: enum u8 {
    Bool,
    I32,
    F32,
}

Value :: union {
    bool,
    i32,
    f32,
}

Port_Id :: distinct u32
Node_Id :: distinct u32

MAX_PORTS :: 8

Port :: struct {
    id:   Port_Id,
    name: string,
    kind: Value_Type,
}

Node_Kind :: enum u16 {
    Const,
    Input,
    Output,
    // math
    Add,
    Sub,
    Mul,
    Div,
    Neg,
    Abs,
    Min,
    Max,
    Clamp,
    Scale,
    // compare
    Cmp_Eq,
    Cmp_Ne,
    Cmp_Lt,
    Cmp_Le,
    Cmp_Gt,
    Cmp_Ge,
    // logic
    And,
    Or,
    Xor,
    Not,
    // routing
    Mux,
    // stateful
    Hysteresis,
    Edge_Rise,
    Edge_Fall,
    Delay_On,
    Delay_Off,
    SR_Latch,
    Toggle,
    Pulse,
    Flash,
    Changed,
    // lookup
    Table_1D,
    Table_2D,
}

Const_Params :: struct {
    value: f32,
}

Input_Params :: struct {
    name:    string,
    default: f32,
}

Output_Params :: struct {
    name: string,
}

Scale_Params :: struct {
    factor: f32,
    offset: f32,
}

Clamp_Params :: struct {
    lo: f32,
    hi: f32,
}

Hysteresis_Params :: struct {
    upper:    f32,
    lower:    f32,
    polarity: bool, // true = above (output true when above upper), false = below
    initial:  bool,
}

Delay_Params :: struct {
    time_ms: f32,
}

Latch_Params :: struct {
    default_state: bool,
}

Pulse_Params :: struct {
    count:      i32,
    time_on_ms: f32,
    time_off_ms:f32,
    retrigger:  bool,
    rising:     bool, // trigger edge
}

Flash_Params :: struct {
    time_on_ms:  f32,
    time_off_ms: f32,
}

Changed_Params :: struct {
    threshold: f32,
    time_on_ms: f32,
}

Table1D_Params :: struct {
    x: [dynamic]f32,
    y: [dynamic]f32,
}

Table2D_Params :: struct {
    x: [dynamic]f32,
    y: [dynamic]f32,
    z: [dynamic]f32, // row-major: y rows x x cols
}

Node_Params :: union {
    Const_Params,
    Input_Params,
    Output_Params,
    Scale_Params,
    Clamp_Params,
    Hysteresis_Params,
    Delay_Params,
    Latch_Params,
    Pulse_Params,
    Flash_Params,
    Changed_Params,
    Table1D_Params,
    Table2D_Params,
}

Node :: struct {
    id:      Node_Id,
    kind:    Node_Kind,
    name:    string,
    pos:     [2]f32, // editor-only
    inputs:  [dynamic]Port,
    outputs: [dynamic]Port,
    params:  Node_Params,
}

Link :: struct {
    from_node: Node_Id,
    from_port: Port_Id,
    to_node:   Node_Id,
    to_port:   Port_Id,
}

IO_Binding :: struct {
    name: string,
    type: Value_Type,
    node: Node_Id, // associated Input/Output node
    port: Port_Id,
}

Graph :: struct {
    nodes:    [dynamic]Node,
    links:    [dynamic]Link,
    next_node_id: Node_Id,
    next_port_id: Port_Id,
}

make_graph :: proc() -> Graph {
    return Graph{
        next_node_id = 1,
        next_port_id = 1,
    }
}

free_node_params :: proc(n: ^Node) {
    switch &p in n.params {
    case Table1D_Params:
        delete(p.x); delete(p.y)
    case Table2D_Params:
        delete(p.x); delete(p.y); delete(p.z)
    case Input_Params:
        delete(p.name)
    case Output_Params:
        delete(p.name)
    case Const_Params, Scale_Params, Clamp_Params, Hysteresis_Params, Delay_Params, Latch_Params, Pulse_Params, Flash_Params, Changed_Params:
        // no owned allocations
    }
    delete(n.name)
    for &port in n.inputs { delete(port.name) }
    for &port in n.outputs { delete(port.name) }
}

delete_graph :: proc(g: ^Graph) {
    for &n in g.nodes {
        free_node_params(&n)
        delete(n.inputs)
        delete(n.outputs)
    }
    delete(g.nodes)
    delete(g.links)
}

alloc_node_id :: proc(g: ^Graph) -> Node_Id {
    id := g.next_node_id
    g.next_node_id += 1
    return id
}

alloc_port_id :: proc(g: ^Graph) -> Port_Id {
    id := g.next_port_id
    g.next_port_id += 1
    return id
}

add_port :: proc(g: ^Graph, ports: ^[dynamic]Port, name: string, kind: Value_Type) -> Port_Id {
    id := alloc_port_id(g)
    append(ports, Port{id = id, name = strings.clone(name), kind = kind})
    return id
}

find_node :: proc(g: ^Graph, id: Node_Id) -> ^Node {
    for &n in g.nodes {
        if n.id == id {
            return &n
        }
    }
    return nil
}

find_node_const :: proc(g: Graph, id: Node_Id) -> (Node, bool) {
    for n in g.nodes {
        if n.id == id {
            return n, true
        }
    }
    return {}, false
}

find_port :: proc(n: ^Node, id: Port_Id) -> ^Port {
    for &p in n.inputs {
        if p.id == id {
            return &p
        }
    }
    for &p in n.outputs {
        if p.id == id {
            return &p
        }
    }
    return nil
}

node_output :: proc(n: ^Node, index: int) -> ^Port {
    if index < 0 || index >= len(n.outputs) { return nil }
    return &n.outputs[index]
}

node_input :: proc(n: ^Node, index: int) -> ^Port {
    if index < 0 || index >= len(n.inputs) { return nil }
    return &n.inputs[index]
}

link_for_input :: proc(g: ^Graph, to_node: Node_Id, to_port: Port_Id) -> (Link, bool) {
    for l in g.links {
        if l.to_node == to_node && l.to_port == to_port {
            return l, true
        }
    }
    return {}, false
}

has_link_to_input :: proc(g: ^Graph, to_node: Node_Id, to_port: Port_Id) -> bool {
    _, ok := link_for_input(g, to_node, to_port)
    return ok
}

remove_link_to_input :: proc(g: ^Graph, to_node: Node_Id, to_port: Port_Id) {
    #reverse for l, i in g.links {
        if l.to_node == to_node && l.to_port == to_port {
            ordered_remove(&g.links, i)
        }
    }
}

remove_node :: proc(g: ^Graph, id: Node_Id) {
    #reverse for l, i in g.links {
        if l.from_node == id || l.to_node == id {
            ordered_remove(&g.links, i)
        }
    }
    #reverse for &n, i in g.nodes {
        if n.id == id {
            free_node_params(&n)
            delete(n.inputs)
            delete(n.outputs)
            ordered_remove(&g.nodes, i)
            return
        }
    }
}

connect :: proc(g: ^Graph, from_node: Node_Id, from_port: Port_Id, to_node: Node_Id, to_port: Port_Id) -> bool {
    if from_node == to_node { return false }
    src := find_node(g, from_node)
    dst := find_node(g, to_node)
    if src == nil || dst == nil { return false }

    src_port := find_port(src, from_port)
    dst_port := find_port(dst, to_port)
    if src_port == nil || dst_port == nil { return false }

    // Ensure from is output and to is input.
    from_is_out := false
    for p in src.outputs {
        if p.id == from_port { from_is_out = true; break }
    }
    to_is_in := false
    for p in dst.inputs {
        if p.id == to_port { to_is_in = true; break }
    }
    if !from_is_out || !to_is_in { return false }

    // Type check (f32-dominant POC; strict for now).
    if src_port.kind != dst_port.kind { return false }

    // Single driver.
    remove_link_to_input(g, to_node, to_port)

    append(&g.links, Link{
        from_node = from_node,
        from_port = from_port,
        to_node = to_node,
        to_port = to_port,
    })
    return true
}

new_node :: proc(g: ^Graph, kind: Node_Kind, name: string, pos: [2]f32) -> ^Node {
    n := Node{
        id = alloc_node_id(g),
        kind = kind,
        name = strings.clone(name),
        pos = pos,
    }
    append(&g.nodes, n)
    return &g.nodes[len(g.nodes)-1]
}

// --- Node constructors (M1 set) ---

add_const_node :: proc(g: ^Graph, pos: [2]f32, value: f32, name: string = "Const") -> Node_Id {
    n := new_node(g, .Const, name, pos)
    add_port(g, &n.outputs, "out", .F32)
    n.params = Const_Params{value = value}
    return n.id
}

add_input_node :: proc(g: ^Graph, pos: [2]f32, name: string, default: f32 = 0) -> Node_Id {
    n := new_node(g, .Input, name, pos)
    add_port(g, &n.outputs, "out", .F32)
    n.params = Input_Params{name = strings.clone(name), default = default}
    return n.id
}

add_output_node :: proc(g: ^Graph, pos: [2]f32, name: string) -> Node_Id {
    n := new_node(g, .Output, name, pos)
    add_port(g, &n.inputs, "in", .F32)
    n.params = Output_Params{name = strings.clone(name)}
    return n.id
}

add_binary_node :: proc(g: ^Graph, kind: Node_Kind, pos: [2]f32, name: string) -> Node_Id {
    n := new_node(g, kind, name, pos)
    add_port(g, &n.inputs, "a", .F32)
    add_port(g, &n.inputs, "b", .F32)
    add_port(g, &n.outputs, "out", .F32)
    return n.id
}

add_unary_node :: proc(g: ^Graph, kind: Node_Kind, pos: [2]f32, name: string, input_name := "in") -> Node_Id {
    n := new_node(g, kind, name, pos)
    add_port(g, &n.inputs, input_name, .F32)
    add_port(g, &n.outputs, "out", .F32)
    return n.id
}

add_clamp_node :: proc(g: ^Graph, pos: [2]f32, lo: f32 = 0, hi: f32 = 1) -> Node_Id {
    n := new_node(g, .Clamp, "Clamp", pos)
    add_port(g, &n.inputs, "in", .F32)
    add_port(g, &n.inputs, "lo", .F32)
    add_port(g, &n.inputs, "hi", .F32)
    add_port(g, &n.outputs, "out", .F32)
    n.params = Clamp_Params{lo = lo, hi = hi}
    return n.id
}

add_scale_node :: proc(g: ^Graph, pos: [2]f32, factor: f32 = 1, offset: f32 = 0) -> Node_Id {
    n := new_node(g, .Scale, "Scale", pos)
    add_port(g, &n.inputs, "in", .F32)
    add_port(g, &n.outputs, "out", .F32)
    n.params = Scale_Params{factor = factor, offset = offset}
    return n.id
}

add_mux_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .Mux, "Mux", pos)
    add_port(g, &n.inputs, "cond", .Bool)
    add_port(g, &n.inputs, "a", .F32) // when false
    add_port(g, &n.inputs, "b", .F32) // when true
    add_port(g, &n.outputs, "out", .F32)
    return n.id
}

add_cmp_node :: proc(g: ^Graph, kind: Node_Kind, pos: [2]f32, name: string) -> Node_Id {
    n := new_node(g, kind, name, pos)
    add_port(g, &n.inputs, "a", .F32)
    add_port(g, &n.inputs, "b", .F32)
    add_port(g, &n.outputs, "out", .Bool)
    return n.id
}

add_logic_binary_node :: proc(g: ^Graph, kind: Node_Kind, pos: [2]f32, name: string) -> Node_Id {
    n := new_node(g, kind, name, pos)
    add_port(g, &n.inputs, "a", .Bool)
    add_port(g, &n.inputs, "b", .Bool)
    add_port(g, &n.outputs, "out", .Bool)
    return n.id
}

add_not_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .Not, "Not", pos)
    add_port(g, &n.inputs, "in", .Bool)
    add_port(g, &n.outputs, "out", .Bool)
    return n.id
}

add_hysteresis_node :: proc(g: ^Graph, pos: [2]f32, lower: f32 = 0, upper: f32 = 1) -> Node_Id {
    n := new_node(g, .Hysteresis, "Hysteresis", pos)
    add_port(g, &n.inputs, "in", .F32)
    add_port(g, &n.outputs, "out", .Bool)
    n.params = Hysteresis_Params{lower = lower, upper = upper, polarity = true, initial = false}
    return n.id
}

add_edge_node :: proc(g: ^Graph, kind: Node_Kind, pos: [2]f32, name: string) -> Node_Id {
    n := new_node(g, kind, name, pos)
    add_port(g, &n.inputs, "in", .Bool)
    add_port(g, &n.outputs, "out", .Bool)
    return n.id
}

add_delay_node :: proc(g: ^Graph, kind: Node_Kind, pos: [2]f32, name: string, time_ms: f32 = 100) -> Node_Id {
    n := new_node(g, kind, name, pos)
    add_port(g, &n.inputs, "in", .Bool)
    add_port(g, &n.outputs, "out", .Bool)
    n.params = Delay_Params{time_ms = time_ms}
    return n.id
}

add_sr_latch_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .SR_Latch, "SR Latch", pos)
    add_port(g, &n.inputs, "set", .Bool)
    add_port(g, &n.inputs, "reset", .Bool)
    add_port(g, &n.outputs, "out", .Bool)
    n.params = Latch_Params{default_state = false}
    return n.id
}

add_toggle_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .Toggle, "Toggle", pos)
    add_port(g, &n.inputs, "trig", .Bool)
    add_port(g, &n.inputs, "set", .Bool)
    add_port(g, &n.inputs, "reset", .Bool)
    add_port(g, &n.outputs, "out", .Bool)
    n.params = Latch_Params{default_state = false}
    return n.id
}

add_pulse_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .Pulse, "Pulse", pos)
    add_port(g, &n.inputs, "trig", .Bool)
    add_port(g, &n.outputs, "out", .Bool)
    n.params = Pulse_Params{count = 1, time_on_ms = 100, time_off_ms = 100, retrigger = true, rising = true}
    return n.id
}

add_flash_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .Flash, "Flash", pos)
    add_port(g, &n.inputs, "enable", .Bool)
    add_port(g, &n.outputs, "out", .Bool)
    n.params = Flash_Params{time_on_ms = 200, time_off_ms = 200}
    return n.id
}

add_changed_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .Changed, "Changed", pos)
    add_port(g, &n.inputs, "in", .F32)
    add_port(g, &n.outputs, "out", .Bool)
    n.params = Changed_Params{threshold = 1.0, time_on_ms = 100}
    return n.id
}

add_table1d_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .Table_1D, "Table1D", pos)
    add_port(g, &n.inputs, "x", .F32)
    add_port(g, &n.outputs, "out", .F32)
    p := Table1D_Params{}
    p.x = make([dynamic]f32, 0, 4)
    p.y = make([dynamic]f32, 0, 4)
    append(&p.x, f32(0), f32(50), f32(100))
    append(&p.y, f32(0), f32(50), f32(100))
    n.params = p
    return n.id
}

add_table2d_node :: proc(g: ^Graph, pos: [2]f32) -> Node_Id {
    n := new_node(g, .Table_2D, "Table2D", pos)
    add_port(g, &n.inputs, "x", .F32)
    add_port(g, &n.inputs, "y", .F32)
    add_port(g, &n.outputs, "out", .F32)
    p := Table2D_Params{}
    p.x = make([dynamic]f32, 0, 2)
    p.y = make([dynamic]f32, 0, 2)
    p.z = make([dynamic]f32, 0, 4)
    append(&p.x, f32(0), f32(100))
    append(&p.y, f32(0), f32(100))
    append(&p.z, f32(0), f32(0), f32(0), f32(0))
    n.params = p
    return n.id
}

node_kind_name :: proc(kind: Node_Kind) -> string {
    switch kind {
    case .Const:    return "Const"
    case .Input:    return "Input"
    case .Output:   return "Output"
    case .Add:      return "Add"
    case .Sub:      return "Sub"
    case .Mul:      return "Mul"
    case .Div:      return "Div"
    case .Neg:      return "Neg"
    case .Abs:      return "Abs"
    case .Min:      return "Min"
    case .Max:      return "Max"
    case .Clamp:    return "Clamp"
    case .Scale:    return "Scale"
    case .Cmp_Eq:   return "=="
    case .Cmp_Ne:   return "!="
    case .Cmp_Lt:   return "<"
    case .Cmp_Le:   return "<="
    case .Cmp_Gt:   return ">"
    case .Cmp_Ge:   return ">="
    case .And:      return "And"
    case .Or:       return "Or"
    case .Xor:      return "Xor"
    case .Not:      return "Not"
    case .Mux:      return "Mux"
    case .Hysteresis: return "Hysteresis"
    case .Edge_Rise:  return "Edge Rise"
    case .Edge_Fall:  return "Edge Fall"
    case .Delay_On:   return "Delay On"
    case .Delay_Off:  return "Delay Off"
    case .SR_Latch:   return "SR Latch"
    case .Toggle:     return "Toggle"
    case .Pulse:      return "Pulse"
    case .Flash:      return "Flash"
    case .Changed:    return "Changed"
    case .Table_1D:   return "Table1D"
    case .Table_2D:   return "Table2D"
    }
    return "?"
}
