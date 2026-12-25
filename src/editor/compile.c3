module editor;

import graph;
import sim;
import compile;
import raylib6::rl;
import std::core::mem;
import std::io;
import std::io::file;

extern fn bool dgb_program_load(void* blob, uint size, void* out);
extern fn void dgb_vm_init(void* vm, void* program, void* slots, uint* state);
extern fn void dgb_vm_set_input_f(void* vm, uint input_index, float v);
extern fn float dgb_vm_get_output_f(void* vm, uint output_index);
extern fn void dgb_vm_eval(void* vm, float dt_ms);
extern fn uint dgb_program_slot_count(void* p);
extern fn uint dgb_program_state_words(void* p);
extern fn uint dgb_program_input_count(void* p);
extern fn uint dgb_program_output_count(void* p);


fn bool recompile_graph(Editor* e) {
    Program prog = compile::compile(&e.g);
    bool ok = prog.blob.len > 0;
    compile::delete_program(&prog);
    return ok;
}

fn void graph_changed(Editor* e) {
    sim::reset(&e.s);
    e.scenario_current = 0;
    e.accum_time = 0;
    e.running = false;
    recompile_graph(e);
}

fn void compile_and_run_vm(Editor* e) {
    Program prog = compile::compile(&e.g);
    if (prog.blob.len == 0) {
        e.status = "Compile failed";
        compile::delete_program(&prog);
        return;
    }
    e.status = "Compiled";

    // Export blob
    File? f = file::open("build/out.bb", "wb");
    if (catch f) {
        e.status = "Compile: file open failed";
        compile::delete_program(&prog);
        return;
    }
    (void)f.write(prog.blob);
    f.close()!!;

    // Load into C VM
    void* cprog = mem::malloc(256);
    bool loaded = dgb_program_load(prog.blob.ptr, (uint)prog.blob.len, cprog);
    if (!loaded) {
        e.status = "C VM: program_load failed";
        mem::free(cprog);
        compile::delete_program(&prog);
        return;
    }

    uint nslots = dgb_program_slot_count(cprog);
    uint nstate = dgb_program_state_words(cprog);
    uint ninputs = dgb_program_input_count(cprog);
    uint noutputs = dgb_program_output_count(cprog);

    void* slots = mem::malloc((sz)nslots * 4);
    uint* state = (uint*)mem::malloc((sz)nstate * 4 + 4);
    void* vm = mem::malloc(64);
    dgb_vm_init(vm, cprog, slots, state);

    // Fresh ref sim for parity check
    Sim ref = sim::make_sim(&e.g);
    ref.dt_ms = e.tick_dt_ms;

    // Set same inputs on both
    graph::NodeId[] input_keys = prog.input_node_to_index.keys(mem);
    defer mem::free(input_keys.ptr);
    for (sz i = 0; i < (sz)input_keys.len; i++) {
        graph::NodeId nid = input_keys[i];
        Node*? n_opt = graph::find_node(&e.g, nid);
        if (catch n_opt) continue;
        Node* n = n_opt;
        if (n == null || n.outputs.size == 0) continue;
        float v = sim::get_value(&e.s, nid, n.outputs[0].id);
        if (v == 0 && n.params.kind == ParamKind.INPUT) {
            if (n.params.kind == ParamKind.INPUT) {
                v = n.params.input_p.default_val;
            }
        }
        sim::set_input(&ref, nid, v);
        ushort idx = prog.input_node_to_index.get(nid)!!;
        dgb_vm_set_input_f(vm, (uint)idx, v);
    }

    sim::eval(&ref);

    dgb_vm_eval(vm, e.tick_dt_ms);

    // Compare outputs
    int mismatch = 0;
    int checked = 0;
    graph::NodeId[] output_keys = prog.output_node_to_index.keys(mem);
    defer mem::free(output_keys.ptr);
    for (sz i = 0; i < (sz)output_keys.len; i++) {
        graph::NodeId nid = output_keys[i];
        Node*? on_opt = graph::find_node(&e.g, nid);
        if (catch on_opt) continue;
        Node* on = on_opt;
        float ref_v = 0;
        if (on != null && on.inputs.size > 0) {
            ref_v = sim::get_value(&ref, nid, on.inputs[0].id);
        }
        ushort idx = prog.output_node_to_index.get(nid)!!;
        float vm_v = dgb_vm_get_output_f(vm, (uint)idx);
        checked += 1;
        float d = ref_v - vm_v;
        if (d < 0) d = -d;
        if (d > 0.01f) {
            mismatch += 1;
        }
    }

    if (mismatch == 0) {
        e.status = "Compiled + VM parity OK";
    } else {
        e.status = "VM parity MISMATCH";
    }

    sim::delete_sim(&ref);
    mem::free(slots);
    mem::free(state);
    mem::free(vm);
    mem::free(cprog);
    compile::delete_program(&prog);
}
