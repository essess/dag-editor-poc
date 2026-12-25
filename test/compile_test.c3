module test;
import graph;
import sim;
import compile;
import std::core::mem;
import std::core::test;

extern fn bool dgb_program_load(void* blob, uint size, void* out);
extern fn uint dgb_program_slot_count(void* p);
extern fn uint dgb_program_input_count(void* p);
extern fn uint dgb_program_output_count(void* p);

fn void test_compile_basic() @test {
    Graph g = graph::make_graph();
    defer graph::delete_graph(&g);

    NodeId in_a = graph::add_input_node(&g, { 0, 0 }, "in_a", 0);
    NodeId in_b = graph::add_input_node(&g, { 0, 0 }, "in_b", 0);
    NodeId c2 = graph::add_const_node(&g, { 0, 0 }, 2, "c2");
    NodeId mul = graph::add_binary_node(&g, NodeKind.MUL, { 0, 0 }, "Mul");
    NodeId add = graph::add_binary_node(&g, NodeKind.ADD, { 0, 0 }, "Add");
    NodeId clmp = graph::add_clamp_node(&g, { 0, 0 }, 0, 100);
    NodeId out = graph::add_output_node(&g, { 0, 0 }, "out");

    Node* in_a_n = graph::find_node(&g, in_a) ?? null;
    Node* in_b_n = graph::find_node(&g, in_b) ?? null;
    Node* c2_n = graph::find_node(&g, c2) ?? null;
    Node* mul_n = graph::find_node(&g, mul) ?? null;
    Node* add_n = graph::find_node(&g, add) ?? null;
    Node* clmp_n = graph::find_node(&g, clmp) ?? null;
    Node* out_n = graph::find_node(&g, out) ?? null;

    (void)graph::connect(&g, in_a, in_a_n.outputs[0].id, mul, mul_n.inputs[0].id);
    (void)graph::connect(&g, c2, c2_n.outputs[0].id, mul, mul_n.inputs[1].id);
    (void)graph::connect(&g, mul, mul_n.outputs[0].id, add, add_n.inputs[0].id);
    (void)graph::connect(&g, in_b, in_b_n.outputs[0].id, add, add_n.inputs[1].id);
    (void)graph::connect(&g, add, add_n.outputs[0].id, clmp, clmp_n.inputs[0].id);
    (void)graph::connect(&g, clmp, clmp_n.outputs[0].id, out, out_n.inputs[0].id);

    Program prog = compile::compile(&g);
    test::@check(prog.blob.len > 0, "blob should not be empty");
    test::@check(prog.slot_count == 8, "expected 8 slots");
    test::@check(prog.input_count == 2, "expected 2 inputs");
    test::@check(prog.output_count == 1, "expected 1 output");

    // Verify C VM can load the blob
    void* cprog = mem::malloc(256);
    bool loaded = dgb_program_load(prog.blob.ptr, (uint)prog.blob.len, cprog);
    test::@check(loaded, "VM should load blob");
    test::@check(dgb_program_slot_count(cprog) == 8, "VM slot count mismatch");

    mem::free(cprog);
    compile::delete_program(&prog);
}
