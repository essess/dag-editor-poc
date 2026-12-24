package compile

import "core:testing"
import "../graph"
import "../sim"
import "../vmwrap"

run_parity :: proc(t: ^testing.T, g: ^graph.Graph, inputs: map[graph.Node_Id]f32, dt: f32) {
    prog, ok := compile(g)
    testing.expect(t, ok)
    defer delete_program(&prog)
    cprog: vmwrap.Dgb_Program = {}
    testing.expect(t, vmwrap.dgb_program_load(raw_data(prog.blob), u32(len(prog.blob)), &cprog))
    slots := make([]vmwrap.Dgb_Value, prog.slot_count); defer delete(slots)
    state := make([]u32, prog.state_words); defer delete(state)
    vm := vmwrap.Dgb_VM{}; vmwrap.dgb_vm_init(&vm, &cprog, raw_data(slots), raw_data(state))

    ref := sim.make_sim(g); defer sim.delete_sim(&ref)
    ref.dt_ms = dt
    for nid, v in inputs {
        sim.set_input(&ref, nid, v)
        if idx, ok2 := prog.input_node_to_index[nid]; ok2 {
            dv: vmwrap.Dgb_Value; dv.f = v
            vmwrap.dgb_vm_set_input(&vm, u32(idx), dv)
        }
    }
    sim.eval(&ref)
    vmwrap.dgb_vm_eval(&vm, dt)
    for nid, idx in prog.output_node_to_index {
        rv, _ := sim.get_output(&ref, nid)
        mv := vmwrap.dgb_vm_get_output(&vm, u32(idx)).f
        d := rv - mv; if d < 0 { d = -d }
        testing.expect(t, d < 0.01)
    }
}

@(test)
test_compile_and_vm_parity :: proc(t: ^testing.T) {
    g := graph.make_graph(); defer graph.delete_graph(&g)
    in_a := graph.add_input_node(&g, {0,0}, "in_a", 0)
    in_b := graph.add_input_node(&g, {0,0}, "in_b", 0)
    c2   := graph.add_const_node(&g, {0,0}, 2, "c2")
    mul  := graph.add_binary_node(&g, .Mul, {0,0}, "Mul")
    add  := graph.add_binary_node(&g, .Add, {0,0}, "Add")
    clmp := graph.add_clamp_node(&g, {0,0}, 0, 100)
    out  := graph.add_output_node(&g, {0,0}, "out")
    in_a_n := graph.find_node(&g, in_a); in_b_n := graph.find_node(&g, in_b); c2_n := graph.find_node(&g, c2)
    mul_n := graph.find_node(&g, mul); add_n := graph.find_node(&g, add); clmp_n := graph.find_node(&g, clmp); out_n := graph.find_node(&g, out)
    graph.connect(&g, in_a, in_a_n.outputs[0].id, mul, mul_n.inputs[0].id)
    graph.connect(&g, c2, c2_n.outputs[0].id, mul, mul_n.inputs[1].id)
    graph.connect(&g, mul, mul_n.outputs[0].id, add, add_n.inputs[0].id)
    graph.connect(&g, in_b, in_b_n.outputs[0].id, add, add_n.inputs[1].id)
    graph.connect(&g, add, add_n.outputs[0].id, clmp, clmp_n.inputs[0].id)
    graph.connect(&g, clmp, clmp_n.outputs[0].id, out, out_n.inputs[0].id)

    inputs := make(map[graph.Node_Id]f32); defer delete(inputs)
    inputs[in_a] = 10; inputs[in_b] = 5
    run_parity(t, &g, inputs, 16)
}

@(test)
test_vm_parity_stateful_sequence :: proc(t: ^testing.T) {
    // Hysteresis: up at 4, down at 2
    g := graph.make_graph(); defer graph.delete_graph(&g)
    in_id := graph.add_input_node(&g, {0,0}, "in", 0)
    h_id := graph.add_hysteresis_node(&g, {0,0}, 2, 4)
    out_id := graph.add_output_node(&g, {0,0}, "out")
    in_n := graph.find_node(&g, in_id); h_n := graph.find_node(&g, h_id); out_n := graph.find_node(&g, out_id)
    graph.connect(&g, in_id, in_n.outputs[0].id, h_id, h_n.inputs[0].id)
    graph.connect(&g, h_id, h_n.outputs[0].id, out_id, out_n.inputs[0].id)

    prog, ok := compile(&g); testing.expect(t, ok); defer delete_program(&prog)
    cprog: vmwrap.Dgb_Program = {}; testing.expect(t, vmwrap.dgb_program_load(raw_data(prog.blob), u32(len(prog.blob)), &cprog))
    slots := make([]vmwrap.Dgb_Value, prog.slot_count); defer delete(slots)
    state_arr := make([]u32, prog.state_words); defer delete(state_arr)
    vm := vmwrap.Dgb_VM{}; vmwrap.dgb_vm_init(&vm, &cprog, raw_data(slots), raw_data(state_arr))
    ref := sim.make_sim(&g); defer sim.delete_sim(&ref); ref.dt_ms = 16

    seq := [?]f32{0,3,5,3,1,5}
    for v in seq {
        sim.set_input(&ref, in_id, v)
        dv: vmwrap.Dgb_Value; dv.f = v
        vmwrap.dgb_vm_set_input(&vm, u32(prog.input_node_to_index[in_id]), dv)
        sim.eval(&ref); vmwrap.dgb_vm_eval(&vm, 16)
        rv, _ := sim.get_output(&ref, out_id)
        mv := vmwrap.dgb_vm_get_output(&vm, u32(prog.output_node_to_index[out_id])).f
        d := rv-mv; if d < 0 { d = -d }
        testing.expect(t, d < 0.01)
    }
}

@(test)
test_vm_parity_delay_on :: proc(t: ^testing.T) {
    g := graph.make_graph(); defer graph.delete_graph(&g)
    in_id := graph.add_input_node(&g, {0,0}, "in", 0)
    d_id := graph.add_delay_node(&g, .Delay_On, {0,0}, "Delay On", 100)
    out_id := graph.add_output_node(&g, {0,0}, "out")
    in_n := graph.find_node(&g, in_id); d_n := graph.find_node(&g, d_id); out_n := graph.find_node(&g, out_id)
    graph.connect(&g, in_id, in_n.outputs[0].id, d_id, d_n.inputs[0].id)
    graph.connect(&g, d_id, d_n.outputs[0].id, out_id, out_n.inputs[0].id)

    prog, ok := compile(&g); testing.expect(t, ok); defer delete_program(&prog)
    cprog: vmwrap.Dgb_Program = {}; testing.expect(t, vmwrap.dgb_program_load(raw_data(prog.blob), u32(len(prog.blob)), &cprog))
    slots := make([]vmwrap.Dgb_Value, prog.slot_count); defer delete(slots)
    state_arr := make([]u32, prog.state_words); defer delete(state_arr)
    vm := vmwrap.Dgb_VM{}; vmwrap.dgb_vm_init(&vm, &cprog, raw_data(slots), raw_data(state_arr))
    ref := sim.make_sim(&g); defer sim.delete_sim(&ref); ref.dt_ms = 50

    seq := [?]f32{0,1,1,1,0,1}
    for v in seq {
        sim.set_input(&ref, in_id, v)
        dv: vmwrap.Dgb_Value; dv.f = v
        vmwrap.dgb_vm_set_input(&vm, u32(prog.input_node_to_index[in_id]), dv)
        sim.eval(&ref); vmwrap.dgb_vm_eval(&vm, 50)
        rv, _ := sim.get_output(&ref, out_id)
        mv := vmwrap.dgb_vm_get_output(&vm, u32(prog.output_node_to_index[out_id])).f
        d := rv-mv; if d < 0 { d = -d }
        testing.expect(t, d < 0.01)
    }
}

@(test)
test_vm_parity_flash :: proc(t: ^testing.T) {
    g := graph.make_graph(); defer graph.delete_graph(&g)
    in_id := graph.add_input_node(&g, {0,0}, "enable", 0)
    f_id := graph.add_flash_node(&g, {0,0})
    out_id := graph.add_output_node(&g, {0,0}, "out")
    in_n := graph.find_node(&g, in_id); f_n := graph.find_node(&g, f_id); out_n := graph.find_node(&g, out_id)
    graph.connect(&g, in_id, in_n.outputs[0].id, f_id, f_n.inputs[0].id)
    graph.connect(&g, f_id, f_n.outputs[0].id, out_id, out_n.inputs[0].id)

    prog, ok := compile(&g); testing.expect(t, ok); defer delete_program(&prog)
    cprog: vmwrap.Dgb_Program = {}; testing.expect(t, vmwrap.dgb_program_load(raw_data(prog.blob), u32(len(prog.blob)), &cprog))
    slots := make([]vmwrap.Dgb_Value, prog.slot_count); defer delete(slots)
    state_arr := make([]u32, prog.state_words); defer delete(state_arr)
    vm := vmwrap.Dgb_VM{}; vmwrap.dgb_vm_init(&vm, &cprog, raw_data(slots), raw_data(state_arr))
    ref := sim.make_sim(&g); defer sim.delete_sim(&ref); ref.dt_ms = 100

    seq := [?]f32{0,1,1,1,1,0}
    for v in seq {
        sim.set_input(&ref, in_id, v)
        dv: vmwrap.Dgb_Value; dv.f = v
        vmwrap.dgb_vm_set_input(&vm, u32(prog.input_node_to_index[in_id]), dv)
        sim.eval(&ref); vmwrap.dgb_vm_eval(&vm, 100)
        rv, _ := sim.get_output(&ref, out_id)
        mv := vmwrap.dgb_vm_get_output(&vm, u32(prog.output_node_to_index[out_id])).f
        d := rv-mv; if d < 0 { d = -d }
        testing.expect(t, d < 0.01)
    }
}

@(test)
test_vm_parity_pulse :: proc(t: ^testing.T) {
    g := graph.make_graph(); defer graph.delete_graph(&g)
    in_id := graph.add_input_node(&g, {0,0}, "trig", 0)
    p_id := graph.add_pulse_node(&g, {0,0})
    out_id := graph.add_output_node(&g, {0,0}, "out")
    in_n := graph.find_node(&g, in_id); p_n := graph.find_node(&g, p_id); out_n := graph.find_node(&g, out_id)
    graph.connect(&g, in_id, in_n.outputs[0].id, p_id, p_n.inputs[0].id)
    graph.connect(&g, p_id, p_n.outputs[0].id, out_id, out_n.inputs[0].id)

    prog, ok := compile(&g); testing.expect(t, ok); defer delete_program(&prog)
    cprog: vmwrap.Dgb_Program = {}; testing.expect(t, vmwrap.dgb_program_load(raw_data(prog.blob), u32(len(prog.blob)), &cprog))
    slots := make([]vmwrap.Dgb_Value, prog.slot_count); defer delete(slots)
    state_arr := make([]u32, prog.state_words); defer delete(state_arr)
    vm := vmwrap.Dgb_VM{}; vmwrap.dgb_vm_init(&vm, &cprog, raw_data(slots), raw_data(state_arr))
    ref := sim.make_sim(&g); defer sim.delete_sim(&ref); ref.dt_ms = 50

    seq := [?]f32{0,1,0,0,0,0,0,0}
    for v in seq {
        sim.set_input(&ref, in_id, v)
        dv: vmwrap.Dgb_Value; dv.f = v
        vmwrap.dgb_vm_set_input(&vm, u32(prog.input_node_to_index[in_id]), dv)
        sim.eval(&ref); vmwrap.dgb_vm_eval(&vm, 50)
        rv, _ := sim.get_output(&ref, out_id)
        mv := vmwrap.dgb_vm_get_output(&vm, u32(prog.output_node_to_index[out_id])).f
        d := rv-mv; if d < 0 { d = -d }
        testing.expect(t, d < 0.01)
    }
}




