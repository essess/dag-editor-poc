package editor

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import "../compile"
import "../graph"
import "../sim"
import "../vmwrap"

compile_and_run_vm :: proc(e: ^Editor) {
    prog, ok := compile.compile(&e.g)
    if !ok {
        e.last_compile_ok = false
        e.status = "Compile failed"
        return
    }
    defer compile.delete_program(&prog)

    e.last_compile_ok = true
    e.last_blob_size = len(prog.blob)

    // Export artifacts
    _ = os.write_entire_file("build/out.dgb", prog.blob)
    write_c_header("build/out.h", prog.blob)

    // Load into C VM
    cprog: vmwrap.Dgb_Program = {}
    if !vmwrap.dgb_program_load(raw_data(prog.blob), u32(len(prog.blob)), &cprog) {
        e.status = "C VM: program_load failed"
        e.last_parity_ok = false
        e.last_parity_msg = "load failed"
        return
    }

    slots := make([]vmwrap.Dgb_Value, prog.slot_count)
    defer delete(slots)
    state := make([]u32, prog.state_words)
    defer delete(state)
    vm := vmwrap.Dgb_VM{}
    vmwrap.dgb_vm_init(&vm, &cprog, raw_data(slots), raw_data(state))

    // Fresh ref sim for parity check
    ref := sim.make_sim(&e.g)
    defer sim.delete_sim(&ref)
    ref.dt_ms = e.tick_dt_ms

    // Set same inputs on both
    for nid, idx in prog.input_node_to_index {
        n := graph.find_node(&e.g, nid)
        if n == nil || len(n.outputs) == 0 { continue }
        v, vok := sim.get_port_value(&e.s, nid, n.outputs[0].id)
        if !vok {
            if p, pok := n.params.(graph.Input_Params); pok { v = p.default }
        }
        sim.set_input(&ref, nid, v)
        dv: vmwrap.Dgb_Value
        dv.f = v
        vmwrap.dgb_vm_set_input(&vm, u32(idx), dv)
    }

    sim.eval(&ref)

    t0 := time.now()
    vmwrap.dgb_vm_eval(&vm, e.s.dt_ms)
    e.last_vm_eval_us = time.duration_microseconds(time.since(t0))

    mismatch := 0
    checked := 0
    for nid, idx in prog.output_node_to_index {
        ref_v, _ := sim.get_output(&ref, nid)
        vm_v := vmwrap.dgb_vm_get_output(&vm, u32(idx))
        checked += 1
        d := ref_v - vm_v.f
        if d < 0 { d = -d }
        if d > 0.01 {
            mismatch += 1
            fmt.println("MISMATCH", nid, "ref=", ref_v, "vm=", vm_v.f)
        }
    }

    e.last_parity_ok = (mismatch == 0)
    if e.last_parity_ok {
        e.last_parity_msg = fmt.tprintf("PARITY OK (%d outs)", checked)
    } else {
        e.last_parity_msg = fmt.tprintf("MISMATCH %d/%d", mismatch, checked)
    }

    instr_count := 0
    if len(prog.blob) >= 24 {
        instr_count = int(u16(prog.blob[8]) | (u16(prog.blob[9]) << 8))
    }
    e.status = fmt.tprintf("Compiled %dB (%d instr,%d slots,%d state) VM %.1fus %s -> build/out.dgb+.h",
        len(prog.blob), instr_count, prog.slot_count, prog.state_words, e.last_vm_eval_us, e.last_parity_msg)
}

write_c_header :: proc(path: string, blob: []u8) {
    b := strings.builder_make(context.temp_allocator)
    strings.write_string(&b, "#ifndef DGB_BLOB_H\n#define DGB_BLOB_H\n#include <stdint.h>\n")
    fmt.sbprintf(&b, "static const uint8_t dgb_blob[] = {{\n")
    for v, i in blob {
        fmt.sbprintf(&b, " 0x%02X,", v)
        if (i % 16) == 15 { strings.write_string(&b, "\n") }
    }
    strings.write_string(&b, "\n};\n")
    fmt.sbprintf(&b, "static const unsigned int dgb_blob_len = %d;\n", len(blob))
    strings.write_string(&b, "#endif\n")
    _ = os.write_entire_file(path, transmute([]u8)strings.to_string(b))
}
