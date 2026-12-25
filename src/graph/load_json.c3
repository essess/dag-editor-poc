module graph;

import std::core::mem;
import std::io;
import std::io::file;
import std::encoding::json;
import std::collections::object;
import std::core::string;

fn NodeKind parse_kind(String s) {
    switch (s) {
        case "Const": return NodeKind.CONST;
        case "Input": return NodeKind.INPUT;
        case "Output": return NodeKind.OUTPUT;
        case "Add": return NodeKind.ADD;
        case "Sub": return NodeKind.SUB;
        case "Mul": return NodeKind.MUL;
        case "Div": return NodeKind.DIV;
        case "Mod": return NodeKind.MOD;
        case "Neg": return NodeKind.NEG;
        case "Abs": return NodeKind.ABS;
        case "Min": return NodeKind.MIN;
        case "Max": return NodeKind.MAX;
        case "Clamp": return NodeKind.CLAMP;
        case "Scale": return NodeKind.SCALE;
        case "Cmp_Eq": return NodeKind.CMP_EQ;
        case "Cmp_Ne": return NodeKind.CMP_NE;
        case "Cmp_Lt": return NodeKind.CMP_LT;
        case "Cmp_Le": return NodeKind.CMP_LE;
        case "Cmp_Gt": return NodeKind.CMP_GT;
        case "Cmp_Ge": return NodeKind.CMP_GE;
        case "And": return NodeKind.AND;
        case "Or": return NodeKind.OR;
        case "Xor": return NodeKind.XOR;
        case "Not": return NodeKind.NOT;
        case "Mux": return NodeKind.MUX;
        case "Hysteresis": return NodeKind.HYSTERESIS;
        case "Edge_Rise": return NodeKind.EDGE_RISE;
        case "Edge_Fall": return NodeKind.EDGE_FALL;
        case "Delay_On": return NodeKind.DELAY_ON;
        case "Delay_Off": return NodeKind.DELAY_OFF;
        case "SR_Latch": return NodeKind.SR_LATCH;
        case "Toggle": return NodeKind.TOGGLE;
        case "Pulse": return NodeKind.PULSE;
        case "Flash": return NodeKind.FLASH;
        case "Changed": return NodeKind.CHANGED;
        case "Table_1D": return NodeKind.TABLE_1D;
        case "Table_2D": return NodeKind.TABLE_2D;
    }
    return NodeKind.CONST;
}

fn ValueType parse_value_type(String s) {
    switch (s) {
        case "Bool": return ValueType.BOOL;
        case "I32": return ValueType.I32;
        case "F32": return ValueType.F32;
        case "U32": return ValueType.U32;
    }
    return ValueType.F32;
}

fn Graph load_json(String path) {
    Graph g = make_graph();

    char[]? data_opt = file::load(mem, path);
    if (catch data_opt) {
        return g;
    }
    char[] data = data_opt;
    String text = (String)data;

    Object*? root_opt = text.parse_json(mem);
    if (catch root_opt) {
        return g;
    }
    Object* root = root_opt;

    // ids
    if (root.has_key("next_node_id")) {
        g.next_node_id = (NodeId)root.get_float("next_node_id")!!;
    }
    if (root.has_key("next_port_id")) {
        g.next_port_id = (PortId)root.get_float("next_port_id")!!;
    }

    // nodes
    if (root.has_key("nodes")) {
        Object* nodes_val = root.get("nodes")!!;
        if (nodes_val.is_array()) {
            for (sz i = 0; i < nodes_val.len(); i++) {
                Object* no = nodes_val.get_at(i);
                if (no == null) continue;
                Node n;
                n.id = 0;
                n.kind = NodeKind.CONST;
                n.name = "";
                n.pos[0] = 0;
                n.pos[1] = 0;
                n.params.kind = ParamKind.CONST;
                n.params.const_p.value = 0;

                if (no.has_key("id")) {
                    n.id = (NodeId)no.get_float("id")!!;
                }
                if (no.has_key("kind")) {
                    n.kind = parse_kind(no.get_string("kind")!!);
                }
                if (no.has_key("name")) {
                    n.name = no.get_string("name")!!.copy(mem);
                }
                if (no.has_key("pos")) {
                    Object* posv = no.get("pos")!!;
                    if (posv.is_array() && posv.len() >= 2) {
                        n.pos[0] = (float)posv.get_float_at(0)!!;
                        n.pos[1] = (float)posv.get_float_at(1)!!;
                    }
                }

                // inputs
                if (no.has_key("inputs")) {
                    Object* iv = no.get("inputs")!!;
                    if (iv.is_array()) {
                        for (sz j = 0; j < iv.len(); j++) {
                            Object* po = iv.get_at(j);
                            if (po == null) continue;
                            Port p;
                            p.id = 0;
                            p.name = "";
                            p.kind = ValueType.F32;
                            if (po.has_key("id")) p.id = (PortId)po.get_float("id")!!;
                            if (po.has_key("name")) p.name = po.get_string("name")!!.copy(mem);
                            if (po.has_key("type")) p.kind = parse_value_type(po.get_string("type")!!);
                            n.inputs.push(p);
                        }
                    }
                }

                // outputs
                if (no.has_key("outputs")) {
                    Object* ov = no.get("outputs")!!;
                    if (ov.is_array()) {
                        for (sz j = 0; j < ov.len(); j++) {
                            Object* po = ov.get_at(j);
                            if (po == null) continue;
                            Port p;
                            p.id = 0;
                            p.name = "";
                            p.kind = ValueType.F32;
                            if (po.has_key("id")) p.id = (PortId)po.get_float("id")!!;
                            if (po.has_key("name")) p.name = po.get_string("name")!!.copy(mem);
                            if (po.has_key("type")) p.kind = parse_value_type(po.get_string("type")!!);
                            n.outputs.push(p);
                        }
                    }
                }

                // params
                if (no.has_key("params")) {
                    Object* pv = no.get("params")!!;
                    switch (n.kind) {
                        case NodeKind.CONST:
                            n.params.kind = ParamKind.CONST;
                            if (pv.has_key("value")) n.params.const_p.value = (float)pv.get_float("value")!!;
                        case NodeKind.INPUT:
                            n.params.kind = ParamKind.INPUT;
                            if (pv.has_key("name")) n.params.input_p.name = pv.get_string("name")!!.copy(mem);
                            if (pv.has_key("default")) n.params.input_p.default_val = (float)pv.get_float("default")!!;
                        case NodeKind.OUTPUT:
                            n.params.kind = ParamKind.OUTPUT;
                            if (pv.has_key("name")) n.params.output_p.name = pv.get_string("name")!!.copy(mem);
                        case NodeKind.SCALE:
                            n.params.kind = ParamKind.SCALE;
                            if (pv.has_key("factor")) n.params.scale_p.factor = (float)pv.get_float("factor")!!;
                            if (pv.has_key("offset")) n.params.scale_p.offset = (float)pv.get_float("offset")!!;
                        case NodeKind.CLAMP:
                            n.params.kind = ParamKind.CLAMP;
                            if (pv.has_key("lo")) n.params.clamp_p.lo = (float)pv.get_float("lo")!!;
                            if (pv.has_key("hi")) n.params.clamp_p.hi = (float)pv.get_float("hi")!!;
                        case NodeKind.HYSTERESIS:
                            n.params.kind = ParamKind.HYSTERESIS;
                            if (pv.has_key("upper")) n.params.hyst_p.upper = (float)pv.get_float("upper")!!;
                            if (pv.has_key("lower")) n.params.hyst_p.lower = (float)pv.get_float("lower")!!;
                            if (pv.has_key("polarity")) n.params.hyst_p.polarity = pv.get_bool("polarity")!!;
                            if (pv.has_key("initial")) n.params.hyst_p.initial = pv.get_bool("initial")!!;
                        case NodeKind.DELAY_ON:
                            n.params.kind = ParamKind.DELAY;
                        case NodeKind.DELAY_OFF:
                            n.params.kind = ParamKind.DELAY;
                            if (pv.has_key("time_ms")) n.params.delay_p.time_ms = (float)pv.get_float("time_ms")!!;
                        case NodeKind.SR_LATCH:
                            n.params.kind = ParamKind.LATCH;
                        case NodeKind.TOGGLE:
                            n.params.kind = ParamKind.LATCH;
                            if (pv.has_key("default_state")) n.params.latch_p.default_state = pv.get_bool("default_state")!!;
                        case NodeKind.PULSE:
                            n.params.kind = ParamKind.PULSE;
                            if (pv.has_key("count")) n.params.pulse_p.count = (int)pv.get_float("count")!!;
                            if (pv.has_key("time_on_ms")) n.params.pulse_p.time_on_ms = (float)pv.get_float("time_on_ms")!!;
                            if (pv.has_key("time_off_ms")) n.params.pulse_p.time_off_ms = (float)pv.get_float("time_off_ms")!!;
                            if (pv.has_key("retrigger")) n.params.pulse_p.retrigger = pv.get_bool("retrigger")!!;
                            if (pv.has_key("rising")) n.params.pulse_p.rising = pv.get_bool("rising")!!;
                        case NodeKind.FLASH:
                            n.params.kind = ParamKind.FLASH;
                            if (pv.has_key("time_on_ms")) n.params.flash_p.time_on_ms = (float)pv.get_float("time_on_ms")!!;
                            if (pv.has_key("time_off_ms")) n.params.flash_p.time_off_ms = (float)pv.get_float("time_off_ms")!!;
                        case NodeKind.CHANGED:
                            n.params.kind = ParamKind.CHANGED;
                            if (pv.has_key("threshold")) n.params.changed_p.threshold = (float)pv.get_float("threshold")!!;
                            if (pv.has_key("time_on_ms")) n.params.changed_p.time_on_ms = (float)pv.get_float("time_on_ms")!!;
                        default:
                            n.params.kind = ParamKind.CONST;
                            n.params.const_p.value = 0;
                    }
                }

                g.nodes.push(n);
            }
        }
    }

    // links
    if (root.has_key("links")) {
        Object* links_val = root.get("links")!!;
        if (links_val.is_array()) {
            for (sz i = 0; i < links_val.len(); i++) {
                Object* lo = links_val.get_at(i);
                if (lo == null) continue;
                Link l;
                l.from_node = 0;
                l.from_port = 0;
                l.to_node = 0;
                l.to_port = 0;
                if (lo.has_key("from_node")) l.from_node = (NodeId)lo.get_float("from_node")!!;
                if (lo.has_key("from_port")) l.from_port = (PortId)lo.get_float("from_port")!!;
                if (lo.has_key("to_node")) l.to_node = (NodeId)lo.get_float("to_node")!!;
                if (lo.has_key("to_port")) l.to_port = (PortId)lo.get_float("to_port")!!;
                g.links.push(l);
            }
        }
    }

    return g;
}