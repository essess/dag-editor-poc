package graph

import "core:testing"

@(test)
test_topo_diamond :: proc(t: ^testing.T) {
    // A diamond: in -> (add, mul) -> out
    //          \-> const2 -/
    g := make_graph()
    defer delete_graph(&g)

    in_id := add_input_node(&g, {0, 0}, "in", 0)
    c2_id := add_const_node(&g, {0, 50}, 2)
    add_id := add_binary_node(&g, .Add, {100, 0}, "Add")
    mul_id := add_binary_node(&g, .Mul, {100, 60}, "Mul")
    out_id := add_output_node(&g, {200, 30}, "out")

    // in -> add.a, c2 -> add.b
    testing.expect(t, connect(&g, in_id, g.nodes[0].outputs[0].id, add_id, find_node(&g, add_id).inputs[0].id))
    testing.expect(t, connect(&g, c2_id, find_node(&g, c2_id).outputs[0].id, add_id, find_node(&g, add_id).inputs[1].id))
    // add -> mul.a, c2 -> mul.b
    testing.expect(t, connect(&g, add_id, find_node(&g, add_id).outputs[0].id, mul_id, find_node(&g, mul_id).inputs[0].id))
    testing.expect(t, connect(&g, c2_id, find_node(&g, c2_id).outputs[0].id, mul_id, find_node(&g, mul_id).inputs[1].id))
    // mul -> out
    testing.expect(t, connect(&g, mul_id, find_node(&g, mul_id).outputs[0].id, out_id, find_node(&g, out_id).inputs[0].id))

    order, ok := topo_sort(&g, context.temp_allocator)
    testing.expect(t, ok)
    testing.expect(t, len(order) == len(g.nodes))

    // in and c2 must come before add; add before mul; mul before out.
    pos := make(map[Node_Id]int, context.temp_allocator)
    for id, i in order {
        pos[id] = i
    }
    testing.expect(t, pos[in_id] < pos[add_id])
    testing.expect(t, pos[c2_id] < pos[add_id])
    testing.expect(t, pos[add_id] < pos[mul_id])
    testing.expect(t, pos[c2_id] < pos[mul_id])
    testing.expect(t, pos[mul_id] < pos[out_id])
}

@(test)
test_cycle_detected :: proc(t: ^testing.T) {
    g := make_graph()
    defer delete_graph(&g)

    a := add_binary_node(&g, .Add, {0, 0}, "A")
    b := add_binary_node(&g, .Add, {100, 0}, "B")

    na := find_node(&g, a)
    nb := find_node(&g, b)
    testing.expect(t, connect(&g, a, na.outputs[0].id, b, nb.inputs[0].id))
    testing.expect(t, connect(&g, b, nb.outputs[0].id, a, na.inputs[0].id))

    _, ok := topo_sort(&g, context.temp_allocator)
    testing.expect(t, !ok)
}

@(test)
test_json_roundtrip :: proc(t: ^testing.T) {
    g := make_graph()
    defer delete_graph(&g)

    in_id := add_input_node(&g, {10, 20}, "in_a", 0)
    c_id := add_const_node(&g, {10, 80}, 2)
    add_id := add_binary_node(&g, .Add, {200, 40}, "Add")
    out_id := add_output_node(&g, {400, 40}, "out")

    in_n := find_node(&g, in_id)
    c_n := find_node(&g, c_id)
    add_n := find_node(&g, add_id)
    out_n := find_node(&g, out_id)
    connect(&g, in_id, in_n.outputs[0].id, add_id, add_n.inputs[0].id)
    connect(&g, c_id, c_n.outputs[0].id, add_id, add_n.inputs[1].id)
    connect(&g, add_id, add_n.outputs[0].id, out_id, out_n.inputs[0].id)

    path := "/tmp/opencode/dag_test_graph.json"
    ok := save_json(&g, path)
    testing.expect(t, ok)

    g2, lok := load_json(path)
    defer delete_graph(&g2)
    testing.expect(t, lok)
    testing.expect(t, len(g2.nodes) == len(g.nodes))
    testing.expect(t, len(g2.links) == len(g.links))

    order, tok := topo_sort(&g2, context.temp_allocator)
    testing.expect(t, tok)
    testing.expect(t, len(order) == 4)
}
