module editor;

import graph;
import sim;
import raylib6::rl;
import std::core::mem;
import std::io;
import std::io::file;
import std::os;
import std::core::string;
import std::collections::list;

// Example paths
const int NUM_EXAMPLES = 26;
const String[26] EXAMPLES = {
    "examples/nodes/const.csv",
    "examples/nodes/input.csv",
    "examples/nodes/add.csv",
    "examples/nodes/sub.csv",
    "examples/nodes/mul.csv",
    "examples/nodes/div.csv",
    "examples/nodes/neg.csv",
    "examples/nodes/abs.csv",
    "examples/nodes/min.csv",
    "examples/nodes/max.csv",
    "examples/nodes/clamp.csv",
    "examples/nodes/scale.csv",
    "examples/nodes/cmp_gt.csv",
    "examples/nodes/logic.csv",
    "examples/nodes/mux.csv",
    "examples/nodes/hysteresis.csv",
    "examples/nodes/edge_rise.csv",
    "examples/nodes/delay_on.csv",
    "examples/nodes/delay_off.csv",
    "examples/nodes/sr_latch.csv",
    "examples/nodes/toggle.csv",
    "examples/nodes/pulse.csv",
    "examples/nodes/flash.csv",
    "examples/nodes/changed.csv",
    "examples/nodes/table1d.csv",
    "examples/nodes/table2d.csv",
};

fn void load_example(Editor* e, int index) {
    if (NUM_EXAMPLES == 0) return;
    int i = index % NUM_EXAMPLES;
    if (i < 0) i += NUM_EXAMPLES;
    e.example_index = i;
    String path = EXAMPLES[i];
    String err = load_scenario_csv(e, path);
    if (err.len > 0) {
        e.status = err;
        return;
    }
    e.status = string::tformat("Example %d/%d: %s", i + 1, NUM_EXAMPLES, path);
}

fn void load_default_scenario(Editor* e) {
    String path = "examples/demo_scenario.csv";
    String err = load_scenario_csv(e, path);
    if (err.len > 0) {
        e.status = err;
        return;
    }
    e.status = "Loaded scenario";
}

fn String load_scenario_csv(Editor* e, String path) {
    char[]? data_opt = file::load(mem, path);
    if (catch data_opt) {
        return string::tformat("cannot read '%s'", path);
    }
    char[] data = data_opt;
    String text = (String)data;

    clear_scenario(e);

    // Parse directives
    float dt_default = 16.6667f;
    foreach (String line_raw : text.split(mem, "\n")) {
        String line = line_raw.trim();
        if (line.len == 0) continue;
        if (line[0] != '#') continue;
        String content = line[1..].trim();
        String lower = content.to_lower_copy(mem);
        if (lower.starts_with("graph:")) {
            String val = content[6..].trim();
            Graph ng = graph::load_json(val);
            if (ng.nodes.size > 0) {
                graph::delete_graph(&e.g);
                e.g = ng;
                e.s.g = &e.g;
                e.selected_node = 0;
                e.selected_link = -1;
                space_out_graph(&e.g, 1.6f);
                sim::reset(&e.s);
            } else {
                graph::delete_graph(&ng);
            }
        } else if (lower.starts_with("dt_ms:")) {
            String val = content[6..].trim();
            float? dtv = val.to_float();
            if (try dtv) {
                dt_default = dtv;
            }
        }
    }

    // Parse CSV header
    String[] lines = text.split(mem, "\n");
    String[] header = {};
    usz header_count = 0;
    usz header_idx = 0;
    bool header_found = false;

    for (usz i = 0; i < lines.len; i++) {
        String line = lines[i].trim();
        if (line.len == 0) continue;
        if (line[0] == '#') continue;
        header = line.split(mem, ",");
        header_count = header.len;
        header_found = true;
        header_idx = i;
        break;
    }

    if (!header_found || header_count == 0) {
        return "no header row found";
    }

    // Build input column list (exclude dt_ms)
    List{String} input_names;
    input_names.init(mem, 8);
    bool has_dt = false;
    for (usz i = 0; i < header_count; i++) {
        String h = header[i].trim();
        String hl = h.to_lower_copy(mem);
        if (hl == "dt_ms") {
            has_dt = true;
        } else {
            input_names.push(h.copy(mem));
        }
    }

    // Validate against graph inputs
    List{String} graph_inputs;
    graph_inputs.init(mem, 8);
    for (sz i = 0; i < (sz)e.g.nodes.size; i++) {
        Node* n = &e.g.nodes[i];
        if (n.kind != NodeKind.INPUT) continue;
        String pname = "";
        if (n.params.kind == ParamKind.INPUT) pname = n.params.input_p.name;
        if (pname.len == 0) pname = n.name;
        graph_inputs.push(pname);
    }

    // missing graph inputs?
    for (sz gi = 0; gi < (sz)graph_inputs.len(); gi++) {
        String gname = graph_inputs[gi];
        bool found = false;
        for (sz hi = 0; hi < (sz)input_names.len(); hi++) {
            if (input_names[hi] == gname) { found = true; break; }
        }
        if (!found) {
            return string::tformat("missing graph input in CSV: %s", gname);
        }
    }

    // Count data rows
    usz row_count = 0;
    for (usz i = header_idx + 1; i < lines.len; i++) {
        String line = lines[i].trim();
        if (line.len == 0) continue;
        if (line[0] == '#') continue;
        row_count += 1;
    }

    // Allocate storage
    e.scenario_input_count = (int)input_names.len();
    e.scenario_input_names = mem::new_array(String, (sz)input_names.len());
    for (sz i = 0; i < (sz)input_names.len(); i++) {
        e.scenario_input_names[i] = input_names[i];
    }
    e.scenario_row_count = (int)row_count;
    e.scenario_dt_default = dt_default;
    e.tick_dt_ms = dt_default;
    if (row_count > 0) {
        e.scenario_row_dt = mem::new_array(float, (sz)row_count);
        e.scenario_row_inputs = mem::new_array(float, (sz)row_count * (sz)input_names.len());
        // fill defaults
        for (usz r = 0; r < row_count; r++) {
            e.scenario_row_dt[r] = dt_default;
            for (sz c = 0; c < (sz)input_names.len(); c++) {
                e.scenario_row_inputs[r * (usz)input_names.len() + (usz)c] = 0;
            }
        }
    }

    // Parse data rows
    usz row_idx = 0;
    for (usz i = header_idx + 1; i < lines.len; i++) {
        String line = lines[i].trim();
        if (line.len == 0) continue;
        if (line[0] == '#') continue;
        String[] parts = line.split(mem, ",");
        for (usz c = 0; c < parts.len && c < header_count; c++) {
            String name = header[c].trim();
            String val_str = parts[c].trim();
            if (val_str.len == 0) continue;
            float v = 0;
            bool ok = false;
            float? fv = val_str.to_float();
            if (try fv) { v = fv; ok = true; }
            else {
                String vl = val_str.to_lower_copy(mem);
                if (vl == "true") { v = 1; ok = true; }
                else if (vl == "false") { v = 0; ok = true; }
            }
            if (!ok) continue;

            String name_lower = name.to_lower_copy(mem);
            if (name_lower == "dt_ms") {
                e.scenario_row_dt[row_idx] = v;
            } else {
                // find input column index
                for (sz k = 0; k < (sz)input_names.len(); k++) {
                    if (name == input_names[k]) {
                        e.scenario_row_inputs[row_idx * (usz)input_names.len() + (usz)k] = v;
                        break;
                    }
                }
            }
        }
        row_idx++;
        if (row_idx >= row_count) break;
    }

    e.scenario_loaded = (row_count > 0);
    e.scenario_current = 0;
    e.running = false;
    sim::reset(&e.s);
    e.last_eval_us = 0;
    e.avg_eval_us = 0;
    e.max_eval_us = 0;
    e.profile_samples = 0;
    recompile_graph(e);

    if (row_count > 0) {
        e.status = "Scenario loaded";
    } else {
        e.status = "No data rows found";
    }
    return "";
}

fn void clear_scenario(Editor* e) {
    if (e.scenario_row_dt.ptr != null) {
        mem::free(e.scenario_row_dt.ptr);
        e.scenario_row_dt = {};
    }
    if (e.scenario_row_inputs.ptr != null) {
        mem::free(e.scenario_row_inputs.ptr);
        e.scenario_row_inputs = {};
    }
    if (e.scenario_input_names.ptr != null) {
        for (sz i = 0; i < (sz)e.scenario_input_count; i++) {
            if (e.scenario_input_names[i].len > 0) mem::free(e.scenario_input_names[i].ptr);
        }
        mem::free(e.scenario_input_names.ptr);
        e.scenario_input_names = {};
    }
    e.scenario_loaded = false;
    e.scenario_current = 0;
    e.scenario_row_count = 0;
    e.scenario_dt_default = 16.6667f;
    e.scenario_input_count = 0;
}

fn void apply_scenario_row(Editor* e) {
    if (!e.scenario_loaded) return;
    if (e.scenario_current >= e.scenario_row_count) {
        e.scenario_current = 0;
        sim::reset(&e.s);
        e.status = "Scenario wrapped to start";
    }
    int row = e.scenario_current;
    // dt
    e.tick_dt_ms = e.scenario_row_dt[row];
    e.s.dt_ms = e.tick_dt_ms;

    // Clear previous row's computed values so stepping shows fresh propagation.
    // (Keep stateful node states; only clear port values.)
    e.s.value_count = 0;

    // apply inputs by name
    for (sz c = 0; c < (sz)e.scenario_input_count; c++) {
        String name = e.scenario_input_names[c];
        float v = e.scenario_row_inputs[(usz)row * (usz)e.scenario_input_count + (usz)c];
        // find input node by name
        for (sz ni = 0; ni < (sz)e.g.nodes.size; ni++) {
            Node* n = &e.g.nodes[ni];
            if (n.kind != NodeKind.INPUT) continue;
            String pname = "";
            if (n.params.kind == ParamKind.INPUT) pname = n.params.input_p.name;
            if (pname.len == 0) pname = n.name;
            if (pname == name) {
                sim::set_input(&e.s, n.id, v);
                break;
            }
        }

    }
    e.scenario_current += 1;
}

fn void scenario_begin_tick(Editor* e) {
    if (!e.scenario_loaded) return;
    if (e.scenario_current >= e.scenario_row_count) {
        sim::reset(&e.s);
        e.scenario_current = 0;
        e.status = "Scenario wrapped to start";
    }
    apply_scenario_row(e);
}
