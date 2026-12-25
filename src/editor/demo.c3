module editor;

import graph;
import sim;
import std::io;

fn void seed_demo(Editor* e) {
    NodeId in_a = graph::add_input_node(&e.g, { 100, 100 }, "in_a", 0);
    NodeId in_b = graph::add_input_node(&e.g, { 100, 220 }, "in_b", 0);
    NodeId c2 = graph::add_const_node(&e.g, { 100, 340 }, 2, "Const 2");
    NodeId mul = graph::add_binary_node(&e.g, NodeKind.MUL, { 350, 120 }, "Mul");
    NodeId add = graph::add_binary_node(&e.g, NodeKind.ADD, { 550, 160 }, "Add");
    NodeId clmp = graph::add_clamp_node(&e.g, { 750, 160 }, 0, 100);
    NodeId out = graph::add_output_node(&e.g, { 950, 180 }, "out");

    Node*? in_a_opt = graph::find_node(&e.g, in_a); if (catch in_a_opt) return;
    Node*? in_b_opt = graph::find_node(&e.g, in_b); if (catch in_b_opt) return;
    Node*? c2_opt = graph::find_node(&e.g, c2); if (catch c2_opt) return;
    Node*? mul_opt = graph::find_node(&e.g, mul); if (catch mul_opt) return;
    Node*? add_opt = graph::find_node(&e.g, add); if (catch add_opt) return;
    Node*? clmp_opt = graph::find_node(&e.g, clmp); if (catch clmp_opt) return;
    Node*? out_opt = graph::find_node(&e.g, out); if (catch out_opt) return;

    graph::connect(&e.g, in_a, in_a_opt.outputs[0].id, mul, mul_opt.inputs[0].id);
    graph::connect(&e.g, c2, c2_opt.outputs[0].id, mul, mul_opt.inputs[1].id);
    graph::connect(&e.g, mul, mul_opt.outputs[0].id, add, add_opt.inputs[0].id);
    graph::connect(&e.g, in_b, in_b_opt.outputs[0].id, add, add_opt.inputs[1].id);
    graph::connect(&e.g, add, add_opt.outputs[0].id, clmp, clmp_opt.inputs[0].id);
    graph::connect(&e.g, clmp, clmp_opt.outputs[0].id, out, out_opt.inputs[0].id);

    e.s = sim::make_sim(&e.g);
    sim::set_input(&e.s, in_a, 10);
    sim::set_input(&e.s, in_b, 5);
    sim::eval(&e.s);
    e.status = "Demo loaded";
}
