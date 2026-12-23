package graph

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"

load_json :: proc(path: string) -> (Graph, bool) {
    g := make_graph()

    data, err := os.read_entire_file(path, context.temp_allocator)
    if err != nil {
        fmt.eprintln("load_json: read error:", err)
        return g, false
    }

    val, perr := json.parse(data, .JSON5, true, context.temp_allocator)
    if perr != .None {
        fmt.eprintln("load_json: parse error:", perr)
        return g, false
    }

    root, rok := val.(json.Object)
    if !rok {
        return g, false
    }

    // ids
    if v, ok := root["next_node_id"]; ok { g.next_node_id = Node_Id(get_i64(v)) }
    if v, ok := root["next_port_id"]; ok { g.next_port_id = Port_Id(get_i64(v)) }

    // nodes
    if nodes_val, ok := root["nodes"]; ok {
        if nodes_arr, aok := nodes_val.(json.Array); aok {
            for nv in nodes_arr {
                no, nok := nv.(json.Object)
                if !nok { continue }
                n := Node{}
                n.id = Node_Id(get_i64(no["id"]))
                n.kind = parse_kind(get_string(no["kind"]))
                n.name = strings.clone(get_string(no["name"]))
                if posv, pok := no["pos"]; pok {
                    if posarr, paok := posv.(json.Array); paok && len(posarr) >= 2 {
                        n.pos = {f32(get_f64(posarr[0])), f32(get_f64(posarr[1]))}
                    }
                }
                // ports
                if iv, iok := no["inputs"]; iok {
                    if iarr, iaok := iv.(json.Array); iaok {
                        for pv in iarr {
                            po, pok := pv.(json.Object)
                            if !pok { continue }
                            append(&n.inputs, Port{
                                id = Port_Id(get_i64(po["id"])),
                                name = strings.clone(get_string(po["name"])),
                                kind = parse_value_type(get_string(po["type"])),
                            })
                        }
                    }
                }
                if ov, ook := no["outputs"]; ook {
                    if oarr, oaok := ov.(json.Array); oaok {
                        for pv in oarr {
                            po, pok := pv.(json.Object)
                            if !pok { continue }
                            append(&n.outputs, Port{
                                id = Port_Id(get_i64(po["id"])),
                                name = strings.clone(get_string(po["name"])),
                                kind = parse_value_type(get_string(po["type"])),
                            })
                        }
                    }
                }
                // params
                if pv, pok := no["params"]; pok {
                    if pobj, po2 := pv.(json.Object); po2 {
                        n.params = parse_params(n.kind, pobj)
                    }
                }
                append(&g.nodes, n)
            }
        }
    }

    // links
    if links_val, ok := root["links"]; ok {
        if links_arr, aok := links_val.(json.Array); aok {
            for lv in links_arr {
                lo, lok := lv.(json.Object)
                if !lok { continue }
                append(&g.links, Link{
                    from_node = Node_Id(get_i64(lo["from_node"])),
                    from_port = Port_Id(get_i64(lo["from_port"])),
                    to_node   = Node_Id(get_i64(lo["to_node"])),
                    to_port   = Port_Id(get_i64(lo["to_port"])),
                })
            }
        }
    }

    return g, true
}

get_f64 :: proc(v: json.Value) -> f64 {
    switch x in v {
    case json.Float:   return x
    case json.Integer: return f64(x)
    case json.Boolean: return x ? 1.0 : 0.0
    case json.String, json.Array, json.Object, json.Null:
        return 0
    }
    return 0
}

get_i64 :: proc(v: json.Value) -> i64 {
    switch x in v {
    case json.Integer: return x
    case json.Float:   return i64(x)
    case json.Boolean: return x ? 1 : 0
    case json.String, json.Array, json.Object, json.Null:
        return 0
    }
    return 0
}

get_bool :: proc(v: json.Value) -> bool {
    switch x in v {
    case json.Boolean: return x
    case json.Integer: return x != 0
    case json.Float:   return x != 0
    case json.String:  return x == "true"
    case json.Array, json.Object, json.Null:
        return false
    }
    return false
}

get_string :: proc(v: json.Value) -> string {
    s, ok := v.(json.String)
    if ok { return s }
    return ""
}

parse_value_type :: proc(s: string) -> Value_Type {
    switch s {
    case "Bool": return .Bool
    case "I32":  return .I32
    case "F32":  return .F32
    }
    return .F32
}

parse_kind :: proc(s: string) -> Node_Kind {
    switch s {
    case "Const": return .Const
    case "Input": return .Input
    case "Output": return .Output
    case "Add": return .Add
    case "Sub": return .Sub
    case "Mul": return .Mul
    case "Div": return .Div
    case "Neg": return .Neg
    case "Abs": return .Abs
    case "Min": return .Min
    case "Max": return .Max
    case "Clamp": return .Clamp
    case "Scale": return .Scale
    case "Cmp_Eq": return .Cmp_Eq
    case "Cmp_Ne": return .Cmp_Ne
    case "Cmp_Lt": return .Cmp_Lt
    case "Cmp_Le": return .Cmp_Le
    case "Cmp_Gt": return .Cmp_Gt
    case "Cmp_Ge": return .Cmp_Ge
    case "And": return .And
    case "Or": return .Or
    case "Xor": return .Xor
    case "Not": return .Not
    case "Mux": return .Mux
    case "Hysteresis": return .Hysteresis
    case "Edge_Rise": return .Edge_Rise
    case "Edge_Fall": return .Edge_Fall
    case "Delay_On": return .Delay_On
    case "Delay_Off": return .Delay_Off
    case "SR_Latch": return .SR_Latch
    case "Toggle": return .Toggle
    case "Pulse": return .Pulse
    case "Flash": return .Flash
    case "Changed": return .Changed
    case "Table_1D": return .Table_1D
    case "Table_2D": return .Table_2D
    }
    return .Const
}

parse_params :: proc(kind: Node_Kind, o: json.Object) -> Node_Params {
    switch kind {
    case .Const:
        return Const_Params{value = f32(get_f64(o["value"]))}
    case .Input:
        return Input_Params{name = strings.clone(get_string(o["name"])), default = f32(get_f64(o["default"]))}
    case .Output:
        return Output_Params{name = strings.clone(get_string(o["name"]))}
    case .Scale:
        return Scale_Params{factor = f32(get_f64(o["factor"])), offset = f32(get_f64(o["offset"]))}
    case .Clamp:
        return Clamp_Params{lo = f32(get_f64(o["lo"])), hi = f32(get_f64(o["hi"]))}
    case .Hysteresis:
        return Hysteresis_Params{upper=f32(get_f64(o["upper"])), lower=f32(get_f64(o["lower"])), polarity=get_bool(o["polarity"]), initial=get_bool(o["initial"])}
    case .Delay_On, .Delay_Off:
        return Delay_Params{time_ms=f32(get_f64(o["time_ms"]))}
    case .SR_Latch, .Toggle:
        return Latch_Params{default_state=get_bool(o["default_state"])}
    case .Pulse:
        return Pulse_Params{count=i32(get_i64(o["count"])), time_on_ms=f32(get_f64(o["time_on_ms"])), time_off_ms=f32(get_f64(o["time_off_ms"])), retrigger=get_bool(o["retrigger"]), rising=get_bool(o["rising"])}
    case .Flash:
        return Flash_Params{time_on_ms=f32(get_f64(o["time_on_ms"])), time_off_ms=f32(get_f64(o["time_off_ms"]))}
    case .Changed:
        return Changed_Params{threshold=f32(get_f64(o["threshold"])), time_on_ms=f32(get_f64(o["time_on_ms"]))}
    case .Table_1D:
        p := Table1D_Params{}
        p.x = make([dynamic]f32); p.y = make([dynamic]f32)
        if ax, ok := o["x"].(json.Array); ok { for v in ax { append(&p.x, f32(get_f64(v))) } }
        if ay, ok := o["y"].(json.Array); ok { for v in ay { append(&p.y, f32(get_f64(v))) } }
        return p
    case .Table_2D:
        p := Table2D_Params{}
        p.x = make([dynamic]f32); p.y = make([dynamic]f32); p.z = make([dynamic]f32)
        if ax, ok := o["x"].(json.Array); ok { for v in ax { append(&p.x, f32(get_f64(v))) } }
        if ay, ok := o["y"].(json.Array); ok { for v in ay { append(&p.y, f32(get_f64(v))) } }
        if az, ok := o["z"].(json.Array); ok { for v in az { append(&p.z, f32(get_f64(v))) } }
        return p
    case .Add,.Sub,.Mul,.Div,.Neg,.Abs,.Min,.Max,.Cmp_Eq,.Cmp_Ne,.Cmp_Lt,.Cmp_Le,.Cmp_Gt,.Cmp_Ge,.And,.Or,.Xor,.Not,.Mux,.Edge_Rise,.Edge_Fall:
        return nil
    }
    return nil
}
