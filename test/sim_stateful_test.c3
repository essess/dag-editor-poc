module test;
import graph;
import sim;
import std::core::mem;
import std::core::test;

fn void test_sr_latch() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId set_id = graph::add_input_node(&g, { 0, 0 }, "set", 0);
    NodeId reset_id = graph::add_input_node(&g, { 0, 0 }, "reset", 0);
    NodeId latch_id = graph::add_sr_latch_node(&g, { 0, 0 });
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* set_n = graph::find_node(&g, set_id) ?? null;
    Node* reset_n = graph::find_node(&g, reset_id) ?? null;
    Node* latch_n = graph::find_node(&g, latch_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, set_id, set_n.outputs[0].id, latch_id, latch_n.inputs[0].id);
    (void)graph::connect(&g, reset_id, reset_n.outputs[0].id, latch_id, latch_n.inputs[1].id);
    (void)graph::connect(&g, latch_id, latch_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);
    s.dt_ms = 16;

    // Initial: 0
    sim::set_input(&s, set_id, 0);
    sim::set_input(&s, reset_id, 0);
    sim::eval(&s);
    float v0 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v0 == 0, "initial should be 0");

    // Set: 1
    sim::set_input(&s, set_id, 1);
    sim::set_input(&s, reset_id, 0);
    sim::eval(&s);
    float v1 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v1 == 1, "set should be 1");

    // Hold: 1
    sim::set_input(&s, set_id, 0);
    sim::set_input(&s, reset_id, 0);
    sim::eval(&s);
    float v2 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v2 == 1, "hold should be 1");

    // Reset: 0
    sim::set_input(&s, set_id, 0);
    sim::set_input(&s, reset_id, 1);
    sim::eval(&s);
    float v3 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v3 == 0, "reset should be 0");
}

fn void test_toggle() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId trig_id = graph::add_input_node(&g, { 0, 0 }, "trig", 0);
    NodeId toggle_id = graph::add_toggle_node(&g, { 0, 0 });
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* trig_n = graph::find_node(&g, trig_id) ?? null;
    Node* toggle_n = graph::find_node(&g, toggle_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, trig_id, trig_n.outputs[0].id, toggle_id, toggle_n.inputs[0].id);
    (void)graph::connect(&g, toggle_id, toggle_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);
    s.dt_ms = 16;

    // Initial: 0
    sim::set_input(&s, trig_id, 0);
    sim::eval(&s);
    float v0 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v0 == 0, "initial should be 0");

    // Rising edge: 1
    sim::set_input(&s, trig_id, 1);
    sim::eval(&s);
    float v1 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v1 == 1, "after rise should be 1");

    // Hold: 1
    sim::set_input(&s, trig_id, 1);
    sim::eval(&s);
    float v2 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v2 == 1, "hold should be 1");

    // Rising edge again: 0
    sim::set_input(&s, trig_id, 0);
    sim::eval(&s);
    sim::set_input(&s, trig_id, 1);
    sim::eval(&s);
    float v3 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v3 == 0, "second rise should toggle to 0");
}

fn void test_table1d() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_id = graph::add_input_node(&g, { 0, 0 }, "x", 0);
    NodeId t_id = graph::add_table1d_node(&g, { 0, 0 });
    NodeId out_id = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* in_n = graph::find_node(&g, in_id) ?? null;
    Node* t_n = graph::find_node(&g, t_id) ?? null;
    Node* out_n = graph::find_node(&g, out_id) ?? null;

    (void)graph::connect(&g, in_id, in_n.outputs[0].id, t_id, t_n.inputs[0].id);
    (void)graph::connect(&g, t_id, t_n.outputs[0].id, out_id, out_n.inputs[0].id);

    Sim s = sim::make_sim(&g);
    defer sim::delete_sim(&s);

    sim::set_input(&s, in_id, 0);
    sim::eval(&s);
    float v0 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v0 == 0, "at 0 should be 0");

    sim::set_input(&s, in_id, 50);
    sim::eval(&s);
    float v1 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v1 == 25, "at 50 should be 25");

    sim::set_input(&s, in_id, 100);
    sim::eval(&s);
    float v2 = sim::get_value(&s, out_id, out_n.inputs[0].id);
    test::@check(v2 == 100, "at 100 should be 100");
}
