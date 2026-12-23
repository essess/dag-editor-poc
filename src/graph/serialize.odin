package graph

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"

save_json :: proc(g: ^Graph, path: string) -> bool {
    b := strings.builder_make(context.temp_allocator)
    w := &b

    strings.write_string(w, "{\n")
    fmt.sbprintf(w, "  \"next_node_id\": {},\n", u32(g.next_node_id))
    fmt.sbprintf(w, "  \"next_port_id\": {},\n", u32(g.next_port_id))

    // nodes
    strings.write_string(w, "  \"nodes\": [\n")
    for &n, i in g.nodes {
        strings.write_string(w, "    {")
        fmt.sbprintf(w, "\"id\":{},", u32(n.id))
        fmt.sbprintf(w, "\"kind\":\"{}\",", n.kind)
        name_bytes, _ := json.marshal(n.name, allocator=context.temp_allocator)
        fmt.sbprintf(w, "\"name\":{},", string(name_bytes))
        fmt.sbprintf(w, "\"pos\":[{},{}],", n.pos.x, n.pos.y)

        // params
        strings.write_string(w, "\"params\":")
        write_params(w, &n)
        strings.write_string(w, ",")

        // ports
        strings.write_string(w, "\"inputs\":[")
        for p, pi in n.inputs {
            if pi > 0 { strings.write_string(w, ",") }
            write_port(w, p)
        }
        strings.write_string(w, "],\"outputs\":[")
        for p, pi in n.outputs {
            if pi > 0 { strings.write_string(w, ",") }
            write_port(w, p)
        }
        strings.write_string(w, "]}")

        if i < len(g.nodes)-1 { strings.write_string(w, ",") }
        strings.write_string(w, "\n")
    }
    strings.write_string(w, "  ],\n")

    // links
    strings.write_string(w, "  \"links\": [\n")
    for l, i in g.links {
        lb, _ := json.marshal(l, allocator=context.temp_allocator)
        strings.write_string(w, "    ")
        strings.write_bytes(w, lb)
        if i < len(g.links)-1 { strings.write_string(w, ",") }
        strings.write_string(w, "\n")
    }
    strings.write_string(w, "  ]\n")
    strings.write_string(w, "}\n")

    return os.write_entire_file(path, transmute([]u8)strings.to_string(b)) == nil
}

write_port :: proc(w: ^strings.Builder, p: Port) {
    name_bytes, _ := json.marshal(p.name, allocator=context.temp_allocator)
    fmt.sbprintf(w, "{{\"id\":{},\"name\":{},\"type\":\"{}\"}}", u32(p.id), string(name_bytes), p.kind)
}

marshal_param :: proc(w: ^strings.Builder, v: $T) {
    b, err := json.marshal(v, allocator=context.temp_allocator)
    if err != nil {
        strings.write_string(w, "{}")
        return
    }
    strings.write_bytes(w, b)
}

write_params :: proc(w: ^strings.Builder, n: ^Node) {
    switch p in n.params {
    case Const_Params:      marshal_param(w, p)
    case Input_Params:      marshal_param(w, p)
    case Output_Params:     marshal_param(w, p)
    case Scale_Params:      marshal_param(w, p)
    case Clamp_Params:      marshal_param(w, p)
    case Hysteresis_Params: marshal_param(w, p)
    case Delay_Params:      marshal_param(w, p)
    case Latch_Params:      marshal_param(w, p)
    case Pulse_Params:      marshal_param(w, p)
    case Flash_Params:      marshal_param(w, p)
    case Changed_Params:    marshal_param(w, p)
    case Table1D_Params:    marshal_param(w, p)
    case Table2D_Params:    marshal_param(w, p)
    case:
        strings.write_string(w, "{}")
    }
}
