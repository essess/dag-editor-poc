package editor

import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"

import "../graph"
import "../sim"

NODE_W :: 220
NODE_H_MIN :: 72
PORT_R :: 7
PORT_PAD_Y :: 32
PORT_ROW_H :: 32
HEADER_H :: 36

Editor :: struct {
    g:    graph.Graph,
    s:    sim.Sim,

    camera: rl.Camera2D,

    selected_node: graph.Node_Id,
    selected_link: int, // index, -1 none

    dragging_node: bool,
    drag_offset:   [2]f32,

    linking:       bool,
    link_from_node: graph.Node_Id,
    link_from_port: graph.Port_Id,
    link_from_pos:  [2]f32,

    // UI
    show_add_menu: bool,
    add_menu_pos:  [2]f32, // screen
    add_menu_world:[2]f32,

    // sim
    running: bool,
    step_node_mode: bool, // when true, run ticks but step-node? (we'll use explicit buttons)
    tick_dt_ms: f32,
    accum_time: f32,

    // scenario
    scenario: Scenario,
    scenario_name: string,
    status: string,

    // profiling
    last_eval_us: f64,
    avg_eval_us:  f64,
    max_eval_us:  f64,
    profile_samples: u64,

    // compile/vm
    last_blob_size: int,
    last_vm_eval_us: f64,
    last_parity_ok: bool,
    last_parity_msg: string,
    last_compile_ok: bool,

    example_index: int,
    table_row: int,
    table_col: int,

    picker: File_Picker,
}

Scenario :: struct {
    rows: [dynamic]Scenario_Row,
    columns: [dynamic]string, // input names (excluding dt_ms)
    col_is_dt: [dynamic]bool,
    dt_default_ms: f32,
    graph_path: string,
    current: int, // next row index
    loaded: bool,
}

Scenario_Row :: struct {
    values: map[string]f32,
    dt_ms: f32,
    has_dt: bool,
}

make_editor :: proc() -> ^Editor {
    e := new(Editor)
    e.camera = rl.Camera2D{zoom = 1.0}
    e.selected_link = -1
    e.tick_dt_ms = 16.6667
    e.g = graph.make_graph()
    e.s = sim.make_sim(&e.g)
    e.scenario.rows = make([dynamic]Scenario_Row)
    e.scenario.columns = make([dynamic]string)
    e.scenario.col_is_dt = make([dynamic]bool)
    e.scenario.dt_default_ms = 16.6667
    e.example_index = -1
    seed_demo(e)
    return e
}

destroy_editor :: proc(e: ^Editor) {
    if e == nil { return }
    clear_scenario(&e.scenario)
    delete(e.scenario.rows)
    delete(e.scenario.columns)
    delete(e.scenario.col_is_dt)
    sim.delete_sim(&e.s)
    graph.delete_graph(&e.g)
    free(e)
}

clear_scenario :: proc(sc: ^Scenario) {
    for &r in sc.rows {
        delete(r.values)
    }
    clear(&sc.rows)
    clear(&sc.columns)
    clear(&sc.col_is_dt)
    sc.current = 0
    sc.loaded = false
    sc.graph_path = ""
}

node_rect :: proc(n: ^graph.Node) -> rl.Rectangle {
    h := node_height(n)
    return rl.Rectangle{n.pos.x, n.pos.y, NODE_W, h}
}

node_height :: proc(n: ^graph.Node) -> f32 {
    rows := max(len(n.inputs), len(n.outputs))
    if rows < 1 { rows = 1 }
    return f32(HEADER_H + PORT_PAD_Y + rows*PORT_ROW_H)
}

input_port_pos :: proc(n: ^graph.Node, idx: int) -> [2]f32 {
    r := node_rect(n)
    y := r.y + f32(HEADER_H + PORT_PAD_Y/2 + idx*PORT_ROW_H) + PORT_ROW_H/2 - 2
    return {r.x, y}
}

output_port_pos :: proc(n: ^graph.Node, idx: int) -> [2]f32 {
    r := node_rect(n)
    y := r.y + f32(HEADER_H + PORT_PAD_Y/2 + idx*PORT_ROW_H) + PORT_ROW_H/2 - 2
    return {r.x + r.width, y}
}

screen_to_world :: proc(e: ^Editor, p: [2]f32) -> [2]f32 {
    return rl.GetScreenToWorld2D(p, e.camera)
}

world_to_screen :: proc(e: ^Editor, p: [2]f32) -> [2]f32 {
    return rl.GetWorldToScreen2D(p, e.camera)
}