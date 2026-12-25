module test;
import graph;
import std::core::mem;
import std::collections::list;
import std::core::test;

fn void test_topo_diamond() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_id = graph::add_input_node(&g, { 0, 0 }, "in", 0);
    NodeId c2_id = graph::add_const_node(&g, { 0, 0 }, 2, "Const 2");
    NodeId add_id = graph::add_binary_node(&g, NodeKind.ADD, { 0, 0 }, "Add");
    NodeId mul_id = graph::add_binary_node(&g, NodeKind.MUL, { 0, 0 }, "Mul");
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node*? in_n = graph::find_node(&g, in_id);
    Node*? c2_n = graph::find_node(&g, c2_id);
    Node*? add_n = graph::find_node(&g, add_id);
    Node*? mul_n = graph::find_node(&g, mul_id);
    Node*? out_n = graph::find_node(&g, out_id);

    if (catch in_n) { test::@check(false, "in node not found"); return; }
    if (catch c2_n) { test::@check(false, "c2 node not found"); return; }
    if (catch add_n) { test::@check(false, "add node not found"); return; }
    if (catch mul_n) { test::@check(false, "mul node not found"); return; }
    if (catch out_n) { test::@check(false, "out node not found"); return; }

    (void)graph::connect(&g, in_id, in_n.outputs[0].id, add_id, add_n.inputs[0].id);
    (void)graph::connect(&g, c2_id, c2_n.outputs[0].id, add_id, add_n.inputs[1].id);
    (void)graph::connect(&g, add_id, add_n.outputs[0].id, mul_id, mul_n.inputs[0].id);
    (void)graph::connect(&g, c2_id, c2_n.outputs[0].id, mul_id, mul_n.inputs[1].id);
    (void)graph::connect(&g, mul_id, mul_n.outputs[0].id, out_id, out_n.inputs[0].id);

    bool ok = true;
    list::List{NodeId} order = graph::topo_sort(&g, mem, &ok);
    test::@check(ok, "topo sort failed");
    test::@check(order.size == g.nodes.size, "wrong order size");
    order.free();
}

fn void test_cycle_detected() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId a = graph::add_binary_node(&g, NodeKind.ADD, { 0, 0 }, "A");
    NodeId b = graph::add_binary_node(&g, NodeKind.ADD, { 0, 0 }, "B");

    Node*? a_n = graph::find_node(&g, a);
    Node*? b_n = graph::find_node(&g, b);

    if (catch a_n) { test::@check(false, "a not found"); return; }
    if (catch b_n) { test::@check(false, "b not found"); return; }

    (void)graph::connect(&g, a, a_n.outputs[0].id, b, b_n.inputs[0].id);
    (void)graph::connect(&g, b, b_n.outputs[0].id, a, a_n.inputs[0].id);

    bool ok = true;
    list::List{NodeId} order = graph::topo_sort(&g, mem, &ok);
    test::@check(!ok, "cycle should be detected");
    order.free();
}
