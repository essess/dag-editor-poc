package compile

import "core:mem"
import "../graph"

align4 :: proc(n: int) -> int {
    r := n % 4
    if r == 0 { return n }
    return n + (4 - r)
}

build_blob :: proc(b: ^Builder) -> (Program, bool) {
    header_size := size_of(Header)
    instr_bytes := len(b.instrs) * size_of(Instr)
    const_bytes := len(b.consts) * size_of(f32)
    input_bytes := len(b.input_slots) * size_of(u16)
    output_bytes := len(b.output_slots) * size_of(u16)
    state_bytes := int(b.next_state) * size_of(u32)
    table_desc_bytes := len(b.tables) * size_of(Table_Desc)
    table_data_bytes := len(b.table_data) * size_of(f32)

    off := header_size
    off = align4(off)
    instr_off := off; off += instr_bytes
    off = align4(off)
    const_off := off; off += const_bytes
    // input slots
    input_off := off; off += input_bytes
    off = align4(off)
    output_off := off; off += output_bytes
    off = align4(off)
    state_off := off; off += state_bytes
    // tables
    table_off := off; off += table_desc_bytes
    // table data (f32 aligned already since off is 4-aligned)
    off = align4(off)
    tdata_off := off; off += table_data_bytes
    total := off

    blob := make([]u8, total)
    // zeroed by make

    hdr := Header{
        magic = MAGIC,
        version = VERSION,
        instr_count = u16(len(b.instrs)),
        slot_count = b.next_slot,
        state_words = b.next_state,
        const_count = u16(len(b.consts)),
        input_count = u16(len(b.input_slots)),
        output_count = u16(len(b.output_slots)),
        table_count = u16(len(b.tables)),
    }
    mem.copy(raw_data(blob[0:]), &hdr, size_of(Header))

    if len(b.instrs) > 0 {
        mem.copy(raw_data(blob[instr_off:]), raw_data(b.instrs[:]), instr_bytes)
    }
    if len(b.consts) > 0 {
        mem.copy(raw_data(blob[const_off:]), raw_data(b.consts[:]), const_bytes)
    }
    if len(b.input_slots) > 0 {
        mem.copy(raw_data(blob[input_off:]), raw_data(b.input_slots[:]), input_bytes)
    }
    if len(b.output_slots) > 0 {
        mem.copy(raw_data(blob[output_off:]), raw_data(b.output_slots[:]), output_bytes)
    }
    // state init is zero
    _ = state_off
    if len(b.tables) > 0 {
        mem.copy(raw_data(blob[table_off:]), raw_data(b.tables[:]), table_desc_bytes)
    }
    if len(b.table_data) > 0 {
        mem.copy(raw_data(blob[tdata_off:]), raw_data(b.table_data[:]), table_data_bytes)
    }

    prog := Program{
        blob = blob,
        slot_count = b.next_slot,
        state_words = b.next_state,
        input_count = u16(len(b.input_slots)),
        output_count = u16(len(b.output_slots)),
        input_node_to_index = make(map[graph.Node_Id]u16),
        output_node_to_index = make(map[graph.Node_Id]u16),
    }
    for k, v in b.input_node_to_index { prog.input_node_to_index[k] = v }
    for k, v in b.output_node_to_index { prog.output_node_to_index[k] = v }
    prog.input_slots = make([]u16, len(b.input_slots))
    copy(prog.input_slots, b.input_slots[:])
    prog.output_slots = make([]u16, len(b.output_slots))
    copy(prog.output_slots, b.output_slots[:])

    return prog, true
}
