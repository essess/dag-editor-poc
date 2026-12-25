module main;
import graph;
import sim;
import compile;
import editor;
import raylib6::rl;
import std::io;
import std::math;

extern fn bool dgb_program_load(void* blob, uint size, void* out);
extern fn void dgb_vm_init(void* vm, void* program, void* slots, uint* state);
extern fn void dgb_vm_set_input_f(void* vm, uint input_index, float v);
extern fn float dgb_vm_get_output_f(void* vm, uint output_index);
extern fn void dgb_vm_eval(void* vm, float dt_ms);
extern fn uint dgb_program_slot_count(void* p);
extern fn uint dgb_program_state_words(void* p);
extern fn uint dgb_program_input_count(void* p);
extern fn uint dgb_program_output_count(void* p);

fn int main(String[] args) {
    rl::set_config_flags(rl::RLConfigFlag.WINDOW_RESIZABLE | rl::RLConfigFlag.MSAA_4X_HINT | rl::RLConfigFlag.VSYNC_HINT);
    rl::init_window(1280, 720, "DAG Editor POC (C3)");
    rl::set_window_min_size(960, 600);
    rl::set_exit_key((RLKeyboardKey)0); // disable ESC-to-close (ESC is used by picker/UI)
    rl::set_target_fps(60);

    Editor e = editor::make_editor();
    // Load logic example at startup
    editor::load_example(&e, 13); // logic.csv

    // CLI: <graph.json> [scenario.csv]
    if (args.len > 1) {
        Graph ng = graph::load_json(args[1]);
        if (ng.nodes.size > 0) {
            graph::delete_graph(&e.g);
            e.g = ng;
            e.s.g = &e.g;
            editor::space_out_graph(&e.g, 1.6f);
            editor::clear_scenario(&e);
            editor::graph_changed(&e);
            e.status = "Loaded graph";
        } else {
            graph::delete_graph(&ng);
            e.status = "Failed to load graph";
        }
    }
    if (args.len > 2) {
        String err = editor::load_scenario_csv(&e, args[2]);
        if (err.len > 0) {
            e.status = err;
        } else {
            e.status = "Loaded scenario";
        }
    }

    while (!rl::window_should_close()) {
        editor::update(&e);

        rl::begin_drawing();
        rl::clear_background((rl::RLColor){ 30, 32, 38, 255 });

        rl::begin_mode2d(e.camera);

        editor::draw_world(&e);

        rl::end_mode2d();

        editor::draw_ui(&e);
        rl::end_drawing();
    }

    rl::close_window();
    sim::delete_sim(&e.s);
    graph::delete_graph(&e.g);
    return 0;
}
