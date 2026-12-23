package sim

import "core:testing"
import "../graph"

@(test)
test_eval_diamond :: proc(t: ^testing.T) {
    // out = (in + 2) * 2
    g := graph.make_graph()
    defer graph.delete_graph(&g)

    in_id := graph.add_input_node(&g, {0, 0}, "in", 0)
    c2_id := graph.add_const_node(&g, {0, 80}, 2)
    add_id := graph.add_binary_node(&g, .Add, {120, 0}, "Add")
    mul_id := graph.add_binary_node(&g, .Mul, {240, 0}, "Mul")
    out_id := graph.add_output_node(&g, {360, 0}, "out")

    in_n := graph.find_node(&g, in_id)
    c2_n := graph.find_node(&g, c2_id)
    add_n := graph.find_node(&g, add_id)
    mul_n := graph.find_node(&g, mul_id)
    out_n := graph.find_node(&g, out_id)

    testing.expect(t, graph.connect(&g, in_id, in_n.outputs[0].id, add_id, add_n.inputs[0].id))
    testing.expect(t, graph.connect(&g, c2_id, c2_n.outputs[0].id, add_id, add_n.inputs[1].id))
    testing.expect(t, graph.connect(&g, add_id, add_n.outputs[0].id, mul_id, mul_n.inputs[0].id))
    testing.expect(t, graph.connect(&g, c2_id, c2_n.outputs[0].id, mul_id, mul_n.inputs[1].id))
    testing.expect(t, graph.connect(&g, mul_id, mul_n.outputs[0].id, out_id, out_n.inputs[0].id))

    s := make_sim(&g)
    defer delete_sim(&s)

    // Dynamic input = 5 => (5+2)*2 = 14
    set_input(&s, in_id, 5)
    eval(&s)
    v, ok := get_output(&s, out_id)
    testing.expect(t, ok)
    testing.expect(t, v == 14)

    // Change input = 10 => (10+2)*2 = 24
    set_input(&s, in_id, 10)
    eval(&s)
    v2, ok2 := get_output(&s, out_id)
    testing.expect(t, ok2)
    testing.expect(t, v2 == 24)
}

@(test)
test_step_node :: proc(t: ^testing.T) {
    // in -> neg -> out
    g := graph.make_graph()
    defer graph.delete_graph(&g)

    in_id := graph.add_input_node(&g, {0, 0}, "in", 0)
    neg_id := graph.add_unary_node(&g, .Neg, {100, 0}, "Neg")
    out_id := graph.add_output_node(&g, {200, 0}, "out")

    in_n := graph.find_node(&g, in_id)
    neg_n := graph.find_node(&g, neg_id)
    out_n := graph.find_node(&g, out_id)

    testing.expect(t, graph.connect(&g, in_id, in_n.outputs[0].id, neg_id, neg_n.inputs[0].id))
    testing.expect(t, graph.connect(&g, neg_id, neg_n.outputs[0].id, out_id, out_n.inputs[0].id))

    s := make_sim(&g)
    defer delete_sim(&s)
    set_input(&s, in_id, 3)

    // Step through nodes one by one.
    steps := 0
    for !eval_done(&s) {
        _, _, ok := step_node(&s)
        testing.expect(t, ok)
        steps += 1
        if steps > 10 { break } // safety
    }
    testing.expect(t, steps == 3) // in, neg, out

    v, ok := get_output(&s, out_id)
    testing.expect(t, ok)
    testing.expect(t, v == -3)
}

@(test)
test_clamp_scale :: proc(t: ^testing.T) {
    g := graph.make_graph()
    defer graph.delete_graph(&g)

    in_id := graph.add_input_node(&g, {0, 0}, "in", 0)
    scale_id := graph.add_scale_node(&g, {100, 0}, 2.0, 1.0) // 2*x + 1
    clamp_id := graph.add_clamp_node(&g, {200, 0}, 0, 10)
    out_id := graph.add_output_node(&g, {300, 0}, "out")

    in_n := graph.find_node(&g, in_id)
    scale_n := graph.find_node(&g, scale_id)
    clamp_n := graph.find_node(&g, clamp_id)
    out_n := graph.find_node(&g, out_id)

    testing.expect(t, graph.connect(&g, in_id, in_n.outputs[0].id, scale_id, scale_n.inputs[0].id))
    testing.expect(t, graph.connect(&g, scale_id, scale_n.outputs[0].id, clamp_id, clamp_n.inputs[0].id))
    testing.expect(t, graph.connect(&g, clamp_id, clamp_n.outputs[0].id, out_id, out_n.inputs[0].id))

    s := make_sim(&g)
    defer delete_sim(&s)

    set_input(&s, in_id, 3) // 2*3+1 = 7
    eval(&s)
    v, _ := get_output(&s, out_id)
    testing.expect(t, v == 7)

    set_input(&s, in_id, 10) // 2*10+1 = 21 -> clamp to 10
    eval(&s)
    v2, _ := get_output(&s, out_id)
    testing.expect(t, v2 == 10)
}
