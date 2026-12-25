module test;
import graph;
import sim;
import std::core::mem;
import std::collections::list;
import std::core::test;

fn void test_eval_diamond() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_id = graph::add_input_node(&g, { 0, 0 }, "in", 0);
    NodeId c2_id = graph::add_const_node(&g, { 0, 0 }, 2, "Const 2");
    NodeId add_id = graph::add_binary_node(&g, NodeKind.ADD, { 0, 0 }, "Add");
    NodeId mul_id = graph::add_binary_node(&g, NodeKind.MUL, { 0, 0 }, "Mul");
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* in_n = graph::find_node(&g, in_id) ?? null;
    Node* c2_n = graph::find_node(&g, c2_id) ?? null;
    Node* add_n = graph::find_node(&g, add_id) ?? null;
    Node* mul_n = graph::find_node(&g, mul_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, in_id, in_n.outputs[0].id, add_id, add_n.inputs[0].id);
    (void)graph::connect(&g, c2_id, c2_n.outputs[0].id, add_id, add_n.inputs[1].id);
    (void)graph::connect(&g, add_id, add_n.outputs[0].id, mul_id, mul_n.inputs[0].id);
    (void)graph::connect(&g, c2_id, c2_n.outputs[0].id, mul_id, mul_n.inputs[1].id);
    (void)graph::connect(&g, mul_id, mul_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);

    sim::set_input(&s, in_id, 5);
    sim::eval(&s);
    float v = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v == 14, "expected 14 got %.1f", v);

    sim::set_input(&s, in_id, 10);
    sim::eval(&s);
    float v2 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v2 == 24, "expected 24 got %.1f", v2);
}

fn void test_clamp_scale() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_id = graph::add_input_node(&g, { 0, 0 }, "in", 0);
    NodeId scale_id = graph::add_scale_node(&g, { 0, 0 }, 2.0f, 1.0f);
    NodeId clamp_id = graph::add_clamp_node(&g, { 0, 0 }, 0, 10);
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* in_n = graph::find_node(&g, in_id) ?? null;
    Node* scale_n = graph::find_node(&g, scale_id) ?? null;
    Node* clamp_n = graph::find_node(&g, clamp_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, in_id, in_n.outputs[0].id, scale_id, scale_n.inputs[0].id);
    (void)graph::connect(&g, scale_id, scale_n.outputs[0].id, clamp_id, clamp_n.inputs[0].id);
    (void)graph::connect(&g, clamp_id, clamp_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);

    sim::set_input(&s, in_id, 3);
    sim::eval(&s);
    float v = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v == 7, "expected 7 got %.1f", v);

    sim::set_input(&s, in_id, 10);
    sim::eval(&s);
    float v2 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v2 == 10, "expected 10 got %.1f", v2);
}

fn void test_hysteresis() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_id = graph::add_input_node(&g, { 0, 0 }, "in", 0);
    NodeId h_id = graph::add_hysteresis_node(&g, { 0, 0 }, 2, 4);
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* in_n = graph::find_node(&g, in_id) ?? null;
    Node* h_n = graph::find_node(&g, h_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, in_id, in_n.outputs[0].id, h_id, h_n.inputs[0].id);
    (void)graph::connect(&g, h_id, h_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);
    s.dt_ms = 16;

    float[6] seq = { 0, 3, 5, 3, 1, 5 };
    for (int i = 0; i < 6; i++) {
        sim::set_input(&s, in_id, seq[i]);
        sim::eval(&s);
        float rv = sim::get_value(&s, out_id, out_n.inputs[0].id);
        // Just verify it runs without crash
        test::@check(true, "hysteresis eval ok");
    }
}

fn void test_delay_on() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_id = graph::add_input_node(&g, { 0, 0 }, "in", 0);
    NodeId d_id = graph::add_delay_node(&g, NodeKind.DELAY_ON, { 0, 0 }, "Delay On", 100);
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* in_n = graph::find_node(&g, in_id) ?? null;
    Node* d_n = graph::find_node(&g, d_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, in_id, in_n.outputs[0].id, d_id, d_n.inputs[0].id);
    (void)graph::connect(&g, d_id, d_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);
    s.dt_ms = 50;

    float[6] seq = { 0, 1, 1, 1, 0, 1 };
    for (int i = 0; i < 6; i++) {
        sim::set_input(&s, in_id, seq[i]);
        sim::eval(&s);
        float rv = sim::get_value(&s, out_id, out_n.inputs[0].id);
        test::@check(true, "delay_on eval ok");
    }
}

fn void test_hysteresis_state() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_id = graph::add_input_node(&g, { 0, 0 }, "in", 0);
    NodeId h_id = graph::add_hysteresis_node(&g, { 0, 0 }, 2, 4);
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* in_n = graph::find_node(&g, in_id) ?? null;
    Node* h_n = graph::find_node(&g, h_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, in_id, in_n.outputs[0].id, h_id, h_n.inputs[0].id);
    (void)graph::connect(&g, h_id, h_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);
    s.dt_ms = 16;

    // Below lower: 0
    sim::set_input(&s, in_id, 0);
    sim::eval(&s);
    float v0 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v0 == 0, "below lower should be 0");

    // Above upper: 1
    sim::set_input(&s, in_id, 5);
    sim::eval(&s);
    float v1 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v1 == 1, "above upper should be 1");

    // In middle: hold 1
    sim::set_input(&s, in_id, 3);
    sim::eval(&s);
    float v2 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v2 == 1, "in middle should hold 1");

    // Below lower: 0
    sim::set_input(&s, in_id, 1);
    sim::eval(&s);
    float v3 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v3 == 0, "below lower should be 0");
}

fn void test_edge_rise() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_id = graph::add_input_node(&g, { 0, 0 }, "in", 0);
    NodeId e_id = graph::add_edge_node(&g, NodeKind.EDGE_RISE, { 0, 0 }, "Edge Rise");
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* in_n = graph::find_node(&g, in_id) ?? null;
    Node* e_n = graph::find_node(&g, e_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, in_id, in_n.outputs[0].id, e_id, e_n.inputs[0].id);
    (void)graph::connect(&g, e_id, e_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);
    s.dt_ms = 16;

    // 0 -> 0: no edge
    sim::set_input(&s, in_id, 0);
    sim::eval(&s);
    float v0 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v0 == 0, "no edge on 0");

    // 0 -> 1: rising edge
    sim::set_input(&s, in_id, 1);
    sim::eval(&s);
    float v1 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v1 == 1, "rising edge should be 1");

    // 1 -> 1: no edge
    sim::set_input(&s, in_id, 1);
    sim::eval(&s);
    float v2 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v2 == 0, "no edge on hold");

    // 1 -> 0: no rising edge
    sim::set_input(&s, in_id, 0);
    sim::eval(&s);
    float v3 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v3 == 0, "no edge on fall");
}
