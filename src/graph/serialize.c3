module graph;

import std::core::mem;
import std::io;
import std::io::file;
import std::encoding::json;
import std::core::string;

fn bool save_json(Graph* g, String path) {
    // Build JSON manually using string builder
    // For simplicity, use a basic approach
    DString buf;
    buf.init(mem, 1024);
    defer buf.free();

    buf.append_string("{\n");
    buf.appendf("  \"next_node_id\": %d,\n", g.next_node_id);
    buf.appendf("  \"next_port_id\": %d,\n", g.next_port_id);

    // nodes
    buf.append_string("  \"nodes\": [\n");
    for (sz i = 0; i < (sz)g.nodes.size; i++) {
        Node* n = &g.nodes[i];
        if (i > 0) buf.append_string(",");
        buf.append_string("\n    {");
        buf.appendf("\"id\":%d,", n.id);
        buf.appendf("\"kind\":\"%s\",", node_kind_name(n.kind));
        // name as JSON string
        buf.append_string("\"name\":\"");
        buf.append_string(n.name);
        buf.append_string("\",");
        buf.appendf("\"pos\":[%.1f,%.1f],", n.pos[0], n.pos[1]);

        // params
        buf.append_string("\"params\":");
        write_params_json(&buf, n);
        buf.append_string(",");

        // ports
        buf.append_string("\"inputs\":[");
        for (sz j = 0; j < (sz)n.inputs.size; j++) {
            if (j > 0) buf.append_string(",");
            buf.appendf("{\"id\":%d,\"name\":\"%s\",\"type\":\"%s\"}", n.inputs[j].id, n.inputs[j].name, n.inputs[j].kind);
        }
        buf.append_string("],\"outputs\":[");
        for (sz j = 0; j < (sz)n.outputs.size; j++) {
            if (j > 0) buf.append_string(",");
            buf.appendf("{\"id\":%d,\"name\":\"%s\",\"type\":\"%s\"}", n.outputs[j].id, n.outputs[j].name, n.outputs[j].kind);
        }
        buf.append_string("]}");
    }
    buf.append_string("\n  ],\n");

    // links
    buf.append_string("  \"links\": [\n");
    for (sz i = 0; i < (sz)g.links.size; i++) {
        Link* l = &g.links[i];
        if (i > 0) buf.append_string(",");
        buf.append_string("\n    ");
        buf.appendf("{\"from_node\":%d,\"from_port\":%d,\"to_node\":%d,\"to_port\":%d}",
            l.from_node, l.from_port, l.to_node, l.to_port);
    }
    buf.append_string("\n  ]\n");
    buf.append_string("}\n");

    String content = buf.str_view();
    File? f = file::open(path, "w");
    if (catch f) return false;
    (void)f.write((char[])content);
    f.close()!!;
    return true;
}


fn void write_params_json(DString* buf, Node* n) {
    buf.append_string("{");
    switch (n.params.kind) {
        case ParamKind.CONST:
            buf.appendf("\"value\":%f", n.params.const_p.value);
        case ParamKind.INPUT:
            buf.appendf("\"name\":\"%s\",\"default\":%f", n.params.input_p.name, n.params.input_p.default_val);
        case ParamKind.OUTPUT:
            buf.appendf("\"name\":\"%s\"", n.params.output_p.name);
        case ParamKind.SCALE:
            buf.appendf("\"factor\":%f,\"offset\":%f", n.params.scale_p.factor, n.params.scale_p.offset);
        case ParamKind.CLAMP:
            buf.appendf("\"lo\":%f,\"hi\":%f", n.params.clamp_p.lo, n.params.clamp_p.hi);
        case ParamKind.HYSTERESIS:
            buf.appendf("\"upper\":%f,\"lower\":%f,\"polarity\":%s,\"initial\":%s",
                n.params.hyst_p.upper, n.params.hyst_p.lower,
                n.params.hyst_p.polarity ? "true" : "false",
                n.params.hyst_p.initial ? "true" : "false");
        case ParamKind.DELAY:
            buf.appendf("\"time_ms\":%f", n.params.delay_p.time_ms);
        case ParamKind.LATCH:
            buf.appendf("\"default_state\":%s", n.params.latch_p.default_state ? "true" : "false");
        case ParamKind.PULSE:
            buf.appendf("\"count\":%d,\"time_on_ms\":%f,\"time_off_ms\":%f,\"retrigger\":%s,\"rising\":%s",
                n.params.pulse_p.count, n.params.pulse_p.time_on_ms, n.params.pulse_p.time_off_ms,
                n.params.pulse_p.retrigger ? "true" : "false",
                n.params.pulse_p.rising ? "true" : "false");
        case ParamKind.FLASH:
            buf.appendf("\"time_on_ms\":%f,\"time_off_ms\":%f", n.params.flash_p.time_on_ms, n.params.flash_p.time_off_ms);
        case ParamKind.CHANGED:
            buf.appendf("\"threshold\":%f,\"time_on_ms\":%f", n.params.changed_p.threshold, n.params.changed_p.time_on_ms);
        case ParamKind.TABLE1D:
            buf.append_string("\"x\":[");
            for (usz i = 0; i < (usz)n.params.table1d_p.x.len; i++) {
                if (i > 0) buf.append_string(",");
                buf.appendf("%.1f", n.params.table1d_p.x[i]);
            }
            buf.append_string("],\"y\":[");
            for (usz i = 0; i < (usz)n.params.table1d_p.y.len; i++) {
                if (i > 0) buf.append_string(",");
                buf.appendf("%.1f", n.params.table1d_p.y[i]);
            }
            buf.append_string("]");
        case ParamKind.TABLE2D:
            buf.append_string("\"x\":[");
            for (usz i = 0; i < (usz)n.params.table2d_p.x.len; i++) {
                if (i > 0) buf.append_string(",");
                buf.appendf("%.1f", n.params.table2d_p.x[i]);
            }
            buf.append_string("],\"y\":[");
            for (usz i = 0; i < (usz)n.params.table2d_p.y.len; i++) {
                if (i > 0) buf.append_string(",");
                buf.appendf("%.1f", n.params.table2d_p.y[i]);
            }
            buf.append_string("],\"z\":[");
            for (usz i = 0; i < (usz)n.params.table2d_p.z.len; i++) {
                if (i > 0) buf.append_string(",");
                buf.appendf("%.1f", n.params.table2d_p.z[i]);
            }
            buf.append_string("]");
        default:
            // no params
    }
    buf.append_string("}");
}
