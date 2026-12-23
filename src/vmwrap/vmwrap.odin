package vmwrap

when ODIN_OS == .Windows {
    foreign import dgb "../../build/vm.obj"
} else when ODIN_OS == .Linux {
    foreign import dgb "system:dgb_vm"
} else when ODIN_OS == .Darwin {
    foreign import dgb "system:dgb_vm"
} else {
    foreign import dgb "system:dgb_vm"
}

Dgb_Value :: struct #raw_union {
    f: f32,
    i: i32,
    u: u32,
}

// Mirror of C dgb_program_t (pointers + count). Must match vm/vm.h layout.
Dgb_Program :: struct {
    header:           rawptr,
    instrs:           rawptr,
    consts:           rawptr,
    input_slots:      rawptr,
    output_slots:     rawptr,
    state_init:       rawptr,
    tables:           rawptr,
    table_data:       rawptr,
    table_data_count: u32,
    _pad:             u32,
}

Dgb_VM :: struct {
    program: ^Dgb_Program,
    slots:   [^]Dgb_Value,
    state:   [^]u32,
}

foreign dgb {
    dgb_ping :: proc() -> u32 ---
    dgb_program_load :: proc(blob: rawptr, size: u32, out: ^Dgb_Program) -> bool ---
    dgb_program_slot_count :: proc(p: ^Dgb_Program) -> u32 ---
    dgb_program_state_words :: proc(p: ^Dgb_Program) -> u32 ---
    dgb_program_input_count :: proc(p: ^Dgb_Program) -> u32 ---
    dgb_program_output_count :: proc(p: ^Dgb_Program) -> u32 ---
    dgb_vm_init :: proc(vm: ^Dgb_VM, program: ^Dgb_Program, slots: [^]Dgb_Value, state: [^]u32) ---
    dgb_vm_set_input :: proc(vm: ^Dgb_VM, input_index: u32, v: Dgb_Value) ---
    dgb_vm_get_output :: proc(vm: ^Dgb_VM, output_index: u32) -> Dgb_Value ---
    dgb_vm_eval :: proc(vm: ^Dgb_VM, dt_ms: f32) ---
}
