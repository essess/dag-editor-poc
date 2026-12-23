package editor

import "core:fmt"
import "../graph"
import "../sim"

seed_demo :: proc(e: ^Editor) {
    // Demo: out = clamp(in_a * 2 + in_b, 0, 100)
    in_a := graph.add_input_node(&e.g, {60, 120}, "in_a", 0)
    in_b := graph.add_input_node(&e.g, {60, 240}, "in_b", 0)
    c2   := graph.add_const_node(&e.g, {60, 360}, 2, "Const 2")
    mul  := graph.add_binary_node(&e.g, .Mul, {320, 140}, "Mul")
    add  := graph.add_binary_node(&e.g, .Add, {540, 180}, "Add")
    clmp := graph.add_clamp_node(&e.g, {760, 180}, 0, 100)
    out  := graph.add_output_node(&e.g, {1000, 200}, "out")

    in_a_n := graph.find_node(&e.g, in_a)
    in_b_n := graph.find_node(&e.g, in_b)
    c2_n   := graph.find_node(&e.g, c2)
    mul_n  := graph.find_node(&e.g, mul)
    add_n  := graph.find_node(&e.g, add)
    clmp_n := graph.find_node(&e.g, clmp)
    out_n  := graph.find_node(&e.g, out)

    graph.connect(&e.g, in_a, in_a_n.outputs[0].id, mul, mul_n.inputs[0].id)
    graph.connect(&e.g, c2,   c2_n.outputs[0].id,   mul, mul_n.inputs[1].id)
    graph.connect(&e.g, mul,  mul_n.outputs[0].id,  add, add_n.inputs[0].id)
    graph.connect(&e.g, in_b, in_b_n.outputs[0].id, add, add_n.inputs[1].id)
    graph.connect(&e.g, add,  add_n.outputs[0].id,  clmp, clmp_n.inputs[0].id)
    graph.connect(&e.g, clmp, clmp_n.outputs[0].id, out,  out_n.inputs[0].id)

    // Give clamp wired defaults via params for unwired lo/hi (we left them unwired; evaluator uses params).
    sim.reset(&e.s)
    // Set some initial input values so it's not all zeros.
    sim.set_input(&e.s, in_a, 10)
    sim.set_input(&e.s, in_b, 5)
    sim.eval(&e.s)
    e.status = "Demo loaded: clamp(in_a*2 + in_b, 0, 100)"
}
