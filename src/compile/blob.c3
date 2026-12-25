module compile;

import graph;
import std::core::mem;

fn int align4(int n) {
    int r = n % 4;
    if (r == 0) return n;
    return n + (4 - r);
}

fn Program build_blob(Builder* b) {
    int header_size = 24; // sizeof(Header)
    int instr_bytes = (int)b.instrs.size * 12; // sizeof(Instr)
    int const_bytes = (int)b.consts.size * 4;
    int input_bytes = (int)b.input_slots.size * 2;
    int output_bytes = (int)b.output_slots.size * 2;
    int state_bytes = (int)b.next_state * 4;
    int table_desc_bytes = (int)b.tables.size * 12; // sizeof(Table_Desc)
    int table_data_bytes = (int)b.table_data.size * 4;

    int off = header_size;
    off = align4(off);
    int instr_off = off; off += instr_bytes;
    off = align4(off);
    int const_off = off; off += const_bytes;
    int input_off = off; off += input_bytes;
    off = align4(off);
    int output_off = off; off += output_bytes;
    off = align4(off);
    int state_off = off; off += state_bytes;
    int table_off = off; off += table_desc_bytes;
    off = align4(off);
    int tdata_off = off; off += table_data_bytes;
    int total = off;

    char[] blob = mem::new_array(char, (sz)total);
    // zeroed by new_array

    Header hdr;
    hdr.magic = MAGIC;
    hdr.version = VERSION;
    hdr.instr_count = (ushort)b.instrs.size;
    hdr.slot_count = b.next_slot;
    hdr.state_words = b.next_state;
    hdr.const_count = (ushort)b.consts.size;
    hdr.input_count = (ushort)b.input_slots.size;
    hdr.output_count = (ushort)b.output_slots.size;
    hdr.table_count = (ushort)b.tables.size;
    hdr.reserved = 0;

    mem::copy(blob.ptr, &hdr, @sizeof((Header){}));

    if (b.instrs.size > 0) {
        mem::copy(blob.ptr + instr_off, b.instrs.entries, instr_bytes);
    }
    if (b.consts.size > 0) {
        mem::copy(blob.ptr + const_off, b.consts.entries, const_bytes);
    }
    if (b.input_slots.size > 0) {
        mem::copy(blob.ptr + input_off, b.input_slots.entries, input_bytes);
    }
    if (b.output_slots.size > 0) {
        mem::copy(blob.ptr + output_off, b.output_slots.entries, output_bytes);
    }
    // state init is zero
    if (b.tables.size > 0) {
        mem::copy(blob.ptr + table_off, b.tables.entries, table_desc_bytes);
    }
    if (b.table_data.size > 0) {
        mem::copy(blob.ptr + tdata_off, b.table_data.entries, table_data_bytes);
    }

    Program prog;
    prog.blob = blob;
    prog.slot_count = b.next_slot;
    prog.state_words = b.next_state;
    prog.input_count = (ushort)b.input_slots.size;
    prog.output_count = (ushort)b.output_slots.size;
    prog.input_slots = mem::new_array(ushort, (sz)b.input_slots.size);
    prog.output_slots = mem::new_array(ushort, (sz)b.output_slots.size);
    for (usz i = 0; i < (usz)b.input_slots.size; i++) prog.input_slots[i] = b.input_slots.entries[i];
    for (usz i = 0; i < (usz)b.output_slots.size; i++) prog.output_slots[i] = b.output_slots.entries[i];

    // copy maps from parallel arrays
    prog.input_node_to_index.init(mem, (sz)(b.input_node_ids.size + 1));
    prog.output_node_to_index.init(mem, (sz)(b.output_node_ids.size + 1));
    for (usz i = 0; i < (usz)b.input_node_ids.size; i++) {
        prog.input_node_to_index.set(b.input_node_ids[(sz)i], (ushort)i);
    }
    for (usz i = 0; i < (usz)b.output_node_ids.size; i++) {
        prog.output_node_to_index.set(b.output_node_ids[(sz)i], (ushort)i);
    }

    return prog;
}
