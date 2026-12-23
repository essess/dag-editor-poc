package editor

import "core:encoding/csv"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

import "../graph"
import "../sim"

EXAMPLES := [?]string{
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
}

load_example :: proc(e: ^Editor, index: int) {
    if len(EXAMPLES) == 0 { return }
    i := index % len(EXAMPLES)
    if i < 0 { i += len(EXAMPLES) }
    e.example_index = i
    path := EXAMPLES[i]
    if err := load_scenario_csv(e, path); err != "" {
        e.status = fmt.tprintf("Example load failed: %s", err)
        fmt.eprintln(e.status)
        return
    }
    e.status = fmt.tprintf("Example %d/%d: %s", i+1, len(EXAMPLES), path)
}

load_default_scenario :: proc(e: ^Editor) {
    path := "examples/demo_scenario.csv"
    if err := load_scenario_csv(e, path); err != "" {
        e.status = fmt.tprintf("CSV load failed: %s", err)
        fmt.eprintln(e.status)
        return
    }
    if e.scenario.graph_path != "" {
        e.status = fmt.tprintf("Loaded %s + %s (%d rows)", e.scenario.graph_path, path, len(e.scenario.rows))
    } else {
        e.status = fmt.tprintf("Loaded scenario: %s (%d rows)", path, len(e.scenario.rows))
    }
}

load_scenario_csv :: proc(e: ^Editor, path: string) -> string {
    data, err := os.read_entire_file(path, context.temp_allocator)
    if err != nil {
        return fmt.tprintf("cannot read '%s': %v", path, err)
    }

    clear_scenario(&e.scenario)

    text := string(data)

    // Parse directives from raw lines (csv reader will skip # comments).
    for line_raw in strings.split_lines(text, context.temp_allocator) {
        line := strings.trim_space(line_raw)
        if !strings.has_prefix(line, "#") { continue }
        content := strings.trim_space(strings.trim_prefix(line, "#"))
        lower := strings.to_lower(content, context.temp_allocator)
        if strings.has_prefix(lower, "graph:") {
            val := strings.trim_space(content[len("graph:"):])
            e.scenario.graph_path = strings.clone(val) // leaked on purpose (POC)
        } else if strings.has_prefix(lower, "dt_ms:") {
            val := strings.trim_space(content[len("dt_ms:"):])
            if v, vok := strconv.parse_f32(val); vok {
                e.scenario.dt_default_ms = v
                e.tick_dt_ms = v
            }
        }
    }

    // Parse CSV records (comments/blanks handled by reader).
    r: csv.Reader
    csv.reader_init_with_string(&r, text, context.temp_allocator)
    r.comment = '#'
    r.trim_leading_space = true
    defer csv.reader_destroy(&r)

    records, rerr := csv.read_all(&r, context.temp_allocator)
    if rerr != nil && len(records) == 0 {
        return fmt.tprintf("csv parse error: %v", rerr)
    }
    if len(records) == 0 {
        return "no header row found"
    }

    header := records[0]
    if len(header) == 0 {
        return "no header row found"
    }

    for name0 in header {
        name := strings.trim_space(name0)
        append(&e.scenario.columns, strings.clone(name))
        append(&e.scenario.col_is_dt, strings.to_lower(name, context.temp_allocator) == "dt_ms")
    }

    // If CSV specifies a graph, load it before validation.
    if e.scenario.graph_path != "" {
        ng, ok := graph.load_json(e.scenario.graph_path)
        if ok {
            graph.delete_graph(&e.g)
            e.g = ng
            e.s.g = &e.g
            e.selected_node = 0
            e.selected_link = -1
            // sim will be reset below
        } else {
            graph.delete_graph(&ng)
            return fmt.tprintf("graph load failed: %s", e.scenario.graph_path)
        }
    }

    // Validate header against graph inputs.
    graph_inputs := make([dynamic]string, context.temp_allocator)
    for &n in e.g.nodes {
        if n.kind != .Input { continue }
        pname := ""
        if p, pok := n.params.(graph.Input_Params); pok { pname = p.name }
        if pname == "" { pname = n.name }
        append(&graph_inputs, pname)
    }

    missing := make([dynamic]string, context.temp_allocator)
    for gi in graph_inputs {
        found := false
        for h in header {
            if strings.trim_space(h) == gi { found = true; break }
        }
        if !found {
            append(&missing, gi)
        }
    }
    if len(missing) > 0 {
        msg := strings.builder_make(context.temp_allocator)
        strings.write_string(&msg, "missing graph inputs in CSV: ")
        for m, i in missing {
            if i > 0 { strings.write_string(&msg, ", ") }
            strings.write_string(&msg, m)
        }
        return strings.to_string(msg)
    }

    unknown_count := 0
    for h0 in header {
        h := strings.trim_space(h0)
        if strings.to_lower(h, context.temp_allocator) == "dt_ms" { continue }
        known := false
        for gi in graph_inputs {
            if gi == h { known = true; break }
        }
        if !known { unknown_count += 1 }
    }

    // Data rows.
    for rec in records[1:] {
        if len(rec) == 0 { continue }
        row := Scenario_Row{}
        row.values = make(map[string]f32)
        row.dt_ms = e.scenario.dt_default_ms
        row.has_dt = false

        for field, i in rec {
            if i >= len(header) { break }
            name := strings.trim_space(header[i])
            val_str := strings.trim_space(field)
            if val_str == "" { continue }
            v, vok := strconv.parse_f32(val_str)
            if !vok {
                lv := strings.to_lower(val_str, context.temp_allocator)
                if lv == "true" { v = 1; vok = true }
                else if lv == "false" { v = 0; vok = true }
            }
            if !vok { continue }

            if strings.to_lower(name, context.temp_allocator) == "dt_ms" {
                row.dt_ms = v
                row.has_dt = true
            } else {
                row.values[strings.clone(name)] = v
            }
        }
        append(&e.scenario.rows, row)
    }

    e.scenario.loaded = len(e.scenario.rows) > 0
    e.scenario.current = 0
    e.running = false
    sim.reset(&e.s)
    e.last_eval_us = 0
    e.avg_eval_us = 0
    e.max_eval_us = 0
    e.profile_samples = 0

    if unknown_count > 0 {
        e.status = fmt.tprintf("Scenario loaded (%d rows, %d unknown columns ignored)", len(e.scenario.rows), unknown_count)
    }
    return ""
}
