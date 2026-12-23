package sim

import "../graph"

Port_Key :: struct {
    node: graph.Node_Id,
    port: graph.Port_Id,
}

Node_State :: struct {
    // M3: latch/bool state, accumulators, last values, pulse counts etc.
    b:      bool,
    f:      f32,
    accum:  f32,
    prev:   f32,
    fired:  bool,
}

Sim :: struct {
    g:        ^graph.Graph,
    order:    [dynamic]graph.Node_Id,
    values:   map[Port_Key]f32,
    states:   map[graph.Node_Id]Node_State,
    cursor:   int,  // index into order; next node to evaluate within current eval
    eval_count: u64,
    dt_ms:    f32,
    last_node: graph.Node_Id,
    err:      string,
}

make_sim :: proc(g: ^graph.Graph) -> Sim {
    s := Sim{
        g = g,
        dt_ms = 16.6667,
    }
    s.values = make(map[Port_Key]f32)
    s.states = make(map[graph.Node_Id]Node_State)
    refresh_order(&s)
    return s
}

delete_sim :: proc(s: ^Sim) {
    delete(s.order)
    delete(s.values)
    delete(s.states)
}

refresh_order :: proc(s: ^Sim) {
    if s.order != nil {
        delete(s.order)
    }
    order, ok := graph.topo_sort(s.g, context.allocator)
    if ok {
        s.order = order
        s.err = ""
    } else {
        // keep empty order; report error
        delete(order)
        s.order = make([dynamic]graph.Node_Id)
        s.err = "graph contains a cycle"
    }
}

reset :: proc(s: ^Sim) {
    clear(&s.values)
    clear(&s.states)
    s.cursor = 0
    s.eval_count = 0
    s.last_node = 0
    s.err = ""
    refresh_order(s)
}

set_input :: proc(s: ^Sim, input_node: graph.Node_Id, value: f32) {
    n := graph.find_node(s.g, input_node)
    if n == nil || n.kind != .Input { return }
    if len(n.outputs) == 0 { return }
    s.values[Port_Key{n.id, n.outputs[0].id}] = value
}

get_output :: proc(s: ^Sim, output_node: graph.Node_Id) -> (f32, bool) {
    n := graph.find_node(s.g, output_node)
    if n == nil || n.kind != .Output { return 0, false }
    if len(n.inputs) == 0 { return 0, false }
    v, ok := s.values[Port_Key{n.id, n.inputs[0].id}]
    return v, ok
}

get_port_value :: proc(s: ^Sim, node: graph.Node_Id, port: graph.Port_Id) -> (f32, bool) {
    v, ok := s.values[Port_Key{node, port}]
    return v, ok
}

get_node_state :: proc(s: ^Sim, node: graph.Node_Id) -> (Node_State, bool) {
    st, ok := s.states[node]
    return st, ok
}

// resolve_input reads a node's input port value.
// If wired, returns the upstream output value. If unwired, returns a default.
resolve_input :: proc(s: ^Sim, n: ^graph.Node, port_index: int, fallback: f32 = 0) -> f32 {
    if port_index < 0 || port_index >= len(n.inputs) { return fallback }
    p := n.inputs[port_index]
    // Wired?
    l, ok := graph.link_for_input(s.g, n.id, p.id)
    if ok {
        v, vok := s.values[Port_Key{l.from_node, l.from_port}]
        if vok { return v }
    }
    // Unwired: node-specific defaults.
    #partial switch n.kind {
    case .Clamp:
        params, _ := n.params.(graph.Clamp_Params)
        if port_index == 1 { return params.lo }
        if port_index == 2 { return params.hi }
    }
    return fallback
}

set_out :: proc(s: ^Sim, n: ^graph.Node, port_index: int, value: f32) {
    if port_index < 0 || port_index >= len(n.outputs) { return }
    s.values[Port_Key{n.id, n.outputs[port_index].id}] = value
}

set_out_bool :: proc(s: ^Sim, n: ^graph.Node, port_index: int, value: bool) {
    set_out(s, n, port_index, value ? 1.0 : 0.0)
}

get_or_make_state :: proc(s: ^Sim, node: graph.Node_Id) -> ^Node_State {
    if node not_in s.states {
        s.states[node] = Node_State{}
    }
    return &s.states[node]
}

// step_node evaluates the next node in topo order.
// Returns (node_id, done_eval, ok). done_eval is true when this step completed the eval.
step_node :: proc(s: ^Sim) -> (graph.Node_Id, bool, bool) {
    if len(s.order) == 0 {
        refresh_order(s)
    }
    if len(s.order) == 0 {
        return 0, false, false
    }

    if s.cursor >= len(s.order) {
        s.cursor = 0
    }
    // Starting a fresh eval.
    if s.cursor == 0 {
        s.eval_count += 1
    }

    nid := s.order[s.cursor]
    n := graph.find_node(s.g, nid)
    if n != nil {
        eval_node(s, n)
        s.last_node = nid
    }
    s.cursor += 1

    done_eval := s.cursor >= len(s.order)
    return nid, done_eval, n != nil
}

// eval evaluates all remaining nodes in the current eval (or a full eval).
eval :: proc(s: ^Sim) {
    if len(s.order) == 0 {
        refresh_order(s)
    }
    if len(s.order) == 0 { return }

    // If we're mid-eval, finish it; if at boundary, run a full eval.
    if s.cursor >= len(s.order) {
        s.cursor = 0
    }
    // Starting a fresh eval.
    if s.cursor == 0 {
        s.eval_count += 1
    }
    for s.cursor < len(s.order) {
        nid := s.order[s.cursor]
        n := graph.find_node(s.g, nid)
        if n != nil {
            eval_node(s, n)
            s.last_node = nid
        }
        s.cursor += 1
    }
    // cursor now at end; next eval/step_node will start a new eval.
}

eval_done :: proc(s: ^Sim) -> bool {
    return len(s.order) == 0 || s.cursor >= len(s.order)
}

// peek_next_node returns the node that will be evaluated on the next step_node call.
// If the current eval is complete, it returns the first node of the next eval.
peek_next_node :: proc(s: ^Sim) -> (graph.Node_Id, bool) {
    if len(s.order) == 0 { return 0, false }
    if s.cursor >= len(s.order) {
        return s.order[0], true
    }
    return s.order[s.cursor], true
}

eval_node :: proc(s: ^Sim, n: ^graph.Node) {
    switch n.kind {
    case .Const:
        v: f32 = 0
        if p, ok := n.params.(graph.Const_Params); ok {
            v = p.value
        }
        set_out(s, n, 0, v)

    case .Input:
        // Value is driven externally via set_input; keep existing or use default.
        key := Port_Key{n.id, n.outputs[0].id}
        if key not_in s.values {
            def: f32 = 0
            if p, ok := n.params.(graph.Input_Params); ok { def = p.default }
            s.values[key] = def
        }

    case .Output:
        v := resolve_input(s, n, 0, 0)
        // Mirror to input port for inspection.
        if len(n.inputs) > 0 {
            s.values[Port_Key{n.id, n.inputs[0].id}] = v
        }

    case .Add:
        set_out(s, n, 0, resolve_input(s, n, 0) + resolve_input(s, n, 1))
    case .Sub:
        set_out(s, n, 0, resolve_input(s, n, 0) - resolve_input(s, n, 1))
    case .Mul:
        set_out(s, n, 0, resolve_input(s, n, 0) * resolve_input(s, n, 1))
    case .Div:
        b := resolve_input(s, n, 1)
        v: f32 = 0
        if b != 0 { v = resolve_input(s, n, 0) / b }
        set_out(s, n, 0, v)
    case .Neg:
        set_out(s, n, 0, -resolve_input(s, n, 0))
    case .Abs:
        set_out(s, n, 0, abs(resolve_input(s, n, 0)))
    case .Min:
        set_out(s, n, 0, min(resolve_input(s, n, 0), resolve_input(s, n, 1)))
    case .Max:
        set_out(s, n, 0, max(resolve_input(s, n, 0), resolve_input(s, n, 1)))
    case .Clamp:
        x := resolve_input(s, n, 0, 0)
        lo := resolve_input(s, n, 1, 0)
        hi := resolve_input(s, n, 2, 1)
        set_out(s, n, 0, clamp(x, lo, hi))

    case .Scale:
        x := resolve_input(s, n, 0, 0)
        factor: f32 = 1
        offset: f32 = 0
        if p, ok := n.params.(graph.Scale_Params); ok {
            factor = p.factor
            offset = p.offset
        }
        set_out(s, n, 0, x*factor + offset)

    case .Cmp_Eq:
        set_out_bool(s, n, 0, resolve_input(s, n, 0) == resolve_input(s, n, 1))
    case .Cmp_Ne:
        set_out_bool(s, n, 0, resolve_input(s, n, 0) != resolve_input(s, n, 1))
    case .Cmp_Lt:
        set_out_bool(s, n, 0, resolve_input(s, n, 0) < resolve_input(s, n, 1))
    case .Cmp_Le:
        set_out_bool(s, n, 0, resolve_input(s, n, 0) <= resolve_input(s, n, 1))
    case .Cmp_Gt:
        set_out_bool(s, n, 0, resolve_input(s, n, 0) > resolve_input(s, n, 1))
    case .Cmp_Ge:
        set_out_bool(s, n, 0, resolve_input(s, n, 0) >= resolve_input(s, n, 1))

    case .And:
        a := resolve_input(s, n, 0) != 0
        b := resolve_input(s, n, 1) != 0
        set_out_bool(s, n, 0, a && b)
    case .Or:
        a := resolve_input(s, n, 0) != 0
        b := resolve_input(s, n, 1) != 0
        set_out_bool(s, n, 0, a || b)
    case .Xor:
        a := resolve_input(s, n, 0) != 0
        b := resolve_input(s, n, 1) != 0
        set_out_bool(s, n, 0, a != b)
    case .Not:
        a := resolve_input(s, n, 0) != 0
        set_out_bool(s, n, 0, !a)

    case .Mux:
        cond := resolve_input(s, n, 0) != 0
        a := resolve_input(s, n, 1)
        b := resolve_input(s, n, 2)
        set_out(s, n, 0, cond ? b : a)

    case .Hysteresis:
        st := get_or_make_state(s, n.id)
        x := resolve_input(s, n, 0, 0)
        p, _ := n.params.(graph.Hysteresis_Params)
        out := st.b
        if p.polarity {
            // Above: true when >= upper, false when <= lower, hold in middle
            if x >= p.upper { out = true }
            else if x <= p.lower { out = false }
        } else {
            // Below: true when <= lower, false when >= upper
            if x <= p.lower { out = true }
            else if x >= p.upper { out = false }
        }
        st.b = out
        set_out_bool(s, n, 0, out)

    case .Edge_Rise:
        st := get_or_make_state(s, n.id)
        inp := resolve_input(s, n, 0, 0) != 0
        prev := st.b
        st.b = inp
        set_out_bool(s, n, 0, inp && !prev)

    case .Edge_Fall:
        st := get_or_make_state(s, n.id)
        inp := resolve_input(s, n, 0, 0) != 0
        prev := st.b
        st.b = inp
        set_out_bool(s, n, 0, !inp && prev)

    case .Delay_On:
        st := get_or_make_state(s, n.id)
        inp := resolve_input(s, n, 0, 0) != 0
        p, _ := n.params.(graph.Delay_Params)
        if inp {
            st.accum += s.dt_ms
            if st.accum >= p.time_ms { st.b = true }
        } else {
            st.accum = 0
            st.b = false
        }
        set_out_bool(s, n, 0, st.b)

    case .Delay_Off:
        st := get_or_make_state(s, n.id)
        inp := resolve_input(s, n, 0, 0) != 0
        p, _ := n.params.(graph.Delay_Params)
        if inp {
            st.b = true
            st.accum = 0
        } else {
            if st.b {
                st.accum += s.dt_ms
                if st.accum >= p.time_ms {
                    st.b = false
                    st.accum = 0
                }
            }
        }
        set_out_bool(s, n, 0, st.b)

    case .SR_Latch:
        st := get_or_make_state(s, n.id)
        set_in := resolve_input(s, n, 0, 0) != 0
        reset_in := resolve_input(s, n, 1, 0) != 0
        if set_in { st.b = true }
        if reset_in { st.b = false } // reset dominates if both (common) - simple
        // but EMU says both true -> 0 per table; adjust:
        if set_in && reset_in { st.b = false }
        set_out_bool(s, n, 0, st.b)

    case .Toggle:
        st := get_or_make_state(s, n.id)
        trig := resolve_input(s, n, 0, 0) != 0
        set_in := resolve_input(s, n, 1, 0) != 0
        reset_in := resolve_input(s, n, 2, 0) != 0
        prev_trig := st.prev != 0
        // rising edge toggle
        if trig && !prev_trig {
            st.b = !st.b
        }
        if set_in { st.b = true }
        if reset_in { st.b = false }
        st.prev = trig ? 1 : 0
        set_out_bool(s, n, 0, st.b)

    case .Pulse:
        st := get_or_make_state(s, n.id)
        trig := resolve_input(s, n, 0, 0) != 0
        p, _ := n.params.(graph.Pulse_Params)
        prev_trig := st.prev != 0
        st.prev = trig ? 1 : 0
        rising := trig && !prev_trig
        falling := !trig && prev_trig
        edge := p.rising ? rising : falling

        // st.f = remaining pulses, st.accum = phase timer, st.b = output on
        if edge {
            if p.retrigger || st.f <= 0 {
                st.f = f32(p.count)
                st.accum = 0
                st.b = true
            }
        }
        if st.f > 0 {
            st.accum += s.dt_ms
            if st.b {
                if st.accum >= p.time_on_ms {
                    st.b = false
                    st.accum = 0
                    st.f -= 1
                    if st.f <= 0 {
                        st.f = 0
                        st.accum = 0
                    }
                }
            } else {
                if st.accum >= p.time_off_ms {
                    st.b = true
                    st.accum = 0
                }
            }
        } else {
            st.b = false
            st.accum = 0
        }
        set_out_bool(s, n, 0, st.b)

    case .Flash:
        st := get_or_make_state(s, n.id)
        enable := resolve_input(s, n, 0, 0) != 0
        p, _ := n.params.(graph.Flash_Params)
        if !enable {
            st.b = false
            st.accum = 0
        } else {
            // if just starting, turn on
            if !st.b && st.accum == 0 {
                st.b = true
            }
            st.accum += s.dt_ms
            if st.b {
                if st.accum >= p.time_on_ms {
                    st.b = false
                    st.accum = 0
                }
            } else {
                if st.accum >= p.time_off_ms {
                    st.b = true
                    st.accum = 0
                }
            }
        }
        set_out_bool(s, n, 0, st.b)

    case .Changed:
        st := get_or_make_state(s, n.id)
        x := resolve_input(s, n, 0, 0)
        p, _ := n.params.(graph.Changed_Params)
        // detect change
        if st.fired {
            // not first sample
            delta := x - st.prev
            if delta < 0 { delta = -delta }
            if delta >= p.threshold {
                st.accum = p.time_on_ms // remaining on-time
                st.b = true
            }
        } else {
            st.fired = true
        }
        st.prev = x
        if st.b {
            st.accum -= s.dt_ms
            if st.accum <= 0 {
                st.accum = 0
                st.b = false
            }
        }
        set_out_bool(s, n, 0, st.b)

    case .Table_1D:
        x := resolve_input(s, n, 0, 0)
        p, ok := n.params.(graph.Table1D_Params)
        if !ok || len(p.x) == 0 || len(p.x) != len(p.y) {
            set_out(s, n, 0, 0)
        } else {
            set_out(s, n, 0, table1d_lookup(p.x[:], p.y[:], x))
        }

    case .Table_2D:
        x := resolve_input(s, n, 0, 0)
        y := resolve_input(s, n, 1, 0)
        p, ok := n.params.(graph.Table2D_Params)
        if !ok || len(p.x) == 0 || len(p.y) == 0 || len(p.z) != len(p.x)*len(p.y) {
            set_out(s, n, 0, 0)
        } else {
            set_out(s, n, 0, table2d_lookup(p.x[:], p.y[:], p.z[:], x, y))
        }

    case:
        // Unimplemented kind: pass through zero.
        for i in 0 ..< len(n.outputs) {
            set_out(s, n, i, 0)
        }
    }
}

table1d_lookup :: proc(xs, ys: []f32, x: f32) -> f32 {
    n := len(xs)
    if n == 0 { return 0 }
    if x <= xs[0] { return ys[0] }
    if x >= xs[n-1] { return ys[n-1] }
    // find segment
    for i in 0 ..< n-1 {
        x0 := xs[i]
        x1 := xs[i+1]
        if x >= x0 && x <= x1 {
            t := (x - x0) / (x1 - x0 + 0.0000001)
            return ys[i] + t*(ys[i+1]-ys[i])
        }
    }
    return ys[n-1]
}

table2d_lookup :: proc(xs, ys, zs: []f32, x, y: f32) -> f32 {
    nx := len(xs)
    ny := len(ys)
    if nx == 0 || ny == 0 { return 0 }
    // clamp/find x indices
    xi0, xi1, tx := axis_segment(xs, x)
    yi0, yi1, ty := axis_segment(ys, y)
    // z is row-major by y then x: z[y*nx + x]
    z00 := zs[yi0*nx + xi0]
    z10 := zs[yi0*nx + xi1]
    z01 := zs[yi1*nx + xi0]
    z11 := zs[yi1*nx + xi1]
    z0 := z00 + tx*(z10-z00)
    z1 := z01 + tx*(z11-z01)
    return z0 + ty*(z1-z0)
}

axis_segment :: proc(arr: []f32, v: f32) -> (i0, i1: int, t: f32) {
    n := len(arr)
    if n <= 1 { return 0, 0, 0 }
    if v <= arr[0] { return 0, 0, 0 }
    if v >= arr[n-1] { return n-1, n-1, 0 }
    for i in 0 ..< n-1 {
        a := arr[i]
        b := arr[i+1]
        if v >= a && v <= b {
            return i, i+1, (v-a)/(b-a+0.0000001)
        }
    }
    return n-1, n-1, 0
}

