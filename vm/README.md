# dgb_vm (C VM)

Portable, no-alloc, run-to-completion bytecode VM for compiled DAG graphs.

## Files
- `bytecode.h` — blob format + opcodes (contract)
- `vm.h` — public API
- `vm.c` — interpreter

No raylib, no host-app dependencies, no heap. Depends only on `stdint.h`/`stdbool.h`.

## Build (standalone)
```sh
cc -std=c11 -Wall -Wextra -O2 -Ivm -c vm/vm.c -o vm.o
```

## Integration
```c
#include "vm.h"
#include "out.h" // generated blob: dgb_blob / dgb_blob_len

static dgb_program_t prog;
static dgb_vm_t vm;
static dgb_value_t slots[/* prog.slot_count */];
static uint32_t state[/* prog.state_words */];

void init(void) {
    dgb_program_load(dgb_blob, dgb_blob_len, &prog);
    // allocate slots/state using dgb_program_slot_count/state_words
    dgb_vm_init(&vm, &prog, slots, state);
}

void step(float dt_ms, float in0) {
    dgb_value_t v; v.f = in0;
    dgb_vm_set_input(&vm, 0, v);     // by input index
    dgb_vm_eval(&vm, dt_ms);          // runs to completion
    float out0 = dgb_vm_get_output(&vm, 0).f;
}
```

## Rules
- One eval = run whole program to completion. No blocking, no waits.
- Inputs must be set before eval. `dt_ms` is explicit per eval.
- State persists across evals (caller owns `state[]`).
