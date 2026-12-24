# DAG Editor POC — Plan

## 1. Goal

Build a proof-of-concept **graphical node/flow editor + simulator** in **Odin + raylib** that lets a user compose data-processing logic as a connected graph of nodes, **step through execution and observe per-node state**, then **compile** that graph down into a compact, deterministic bytecode blob** that can be executed by a small VM.

The editor is inspired by the **"Project Tree"** concept in Ecumaster EMU PRO (see `doc/EMU_PRO_Software_Guide.pdf`, §5.6, pp. 41–69), but expressed as an explicit visual DAG instead of an ordered list.

**Architecture split (intentional):**
- **Odin + raylib app** = editor, simulator, graph IR, compiler, reference evaluator. Batteries-included, fast to iterate.
- **C VM library** = its own isolated domain (`vm.h`/`vm.c`/`bytecode.h`). Pure C, no raylib, no allocator required — reusable on embedded (RP2350/Pico SDK). Odin wraps/calls it via FFI. This is the base for future embedded development; keep it clean and independent.

This document is the implementation plan for the POC.

---

## 2. Reference: what we are mimicking (EMU PRO Project Tree)

The EMU PRO Project Tree (§5.6) is a user-defined set of processing elements evaluated in order to produce output channels from input channels. The POC mirrors these capabilities.

### 2.1 Source / I/O elements (conceptual)
- **CANbus Receive Frame (rx)** (§5.6.2): decodes a frame into named channels. Per-channel: data type (signed/unsigned/float), bit width/offset, endianness, bitfield extract, factor+offset scaling, physical unit, default value, timeout behavior ("use previous" / "set value"). Supports normal and multiplexed (compound/index) frames.
- **CANbus Transmit Frame (tx)** (§5.6.3): packs selected channels/constants into a frame. Per-slot: channel or constant, multiplier/raw, data type (u8/s8/u16/s16/u32/s32/custom bits), endianness. Trigger: cyclic (rate) or edge-triggered.
- **CANbus Keyboard** (§5.6.5): a structured input source producing button/state channels (not a POC priority, but representative of "structured input" nodes).
- **Constants / channel references**: any configured value may be a constant or a reference to another channel (dynamic). **Dynamic channel references are first-class, not limited to constants.**

### 2.2 Processing elements (the core to mimic)

All processing elements are evaluated in project-tree order at a fixed rate in the EMU (500 Hz / 2 ms). **For our system this is not a fixed 500 Hz requirement**: the compiled blob runs to completion when scheduled by the host/VM; it may be scheduled periodically, on-demand, or as fast as possible in a continuous loop. The important property is: *one scheduled run executes the full pre-linearized program once, producing a consistent output set*. Dependency order is resolved at compile time (topo-sort) and baked into the blob's instruction sequence — the VM does not do graph/dependency resolution at runtime, it just runs the instruction stream in order.

#### A. Tables / Lookup tables (§5.6.7)
- 1D (2D table: value over one axis) and 2D (3D table: value over X/Y axes).
- Configurable axis source channel, min/max, step/bin count (2–32 per axis).
- Cell values editable; interpolation (horizontal/vertical/diagonal/bilinear) for authoring; runtime lookup interpolates over the configured axes.
- Represents: maps/curves/calibrations (e.g. sensor voltage -> temperature).

#### B. Numbers — math expression channels (§5.6.8)
A `Number` produces one output channel from an expression over inputs. Inputs to any term may be **a constant or any other channel** (dynamic).
- **Arithmetic/composition:** sum of products (`C1*C2*... + C4*C5*...`), add, subtract, multiply, divide (integer), modulo.
- **Comparisons/selection:** min, max, clamp, conditional (`if cond != 0 then A else B`), switch/select-style selection.
- **Functions/transforms:** scale/factor+offset (factor, multiplier 1/10/100/1000), negate/abs (representable), raw-value access.
- **Lookup reference:** use a Table result as an input.
- **Precision modes (reference behavior):** floating (real, IEEE 754 intermediate) or integer/raw (fractional discarded per step). Configurable decimal places / output format (8/16/32-bit).
- **Chaining:** complex math is built by chaining Number nodes (`n_1 = ...; n_3 = n_1*n_2`).

#### C. Logical Functions — boolean/state channels (§5.6.9)
Produce a `0` (false) or `1` (true) channel. Inputs are channels/constants; delays are time-based in EMU terms but map to tick/time units in our scheduled model.

- **Testing:** `is_true`, `is_false` (NOT).
- **Comparison:** `== != < <= > >=` (channel vs channel/constant).
- **Logic:** `AND`, `OR`, `XOR`.
- **Edge/condition helpers:** `Hysteresis` (upper/lower threshold, polarity above/below, holds previous in window), `Changed` (fires for a duration when delta > threshold).
- **Stateful / time-based:** `Flash` (oscillator while input true; on/off times), `Pulse` (N pulses on edge, retrigger option, on/off times), `Set-Reset Latch` (SR), `Toggle` (edge toggle + set/reset inputs, default state).
- **Output delay:** simple ops support `Delay true` / `Delay false` (debounce/on-off delay).
- **Constants of the domain:** false = 0, true = non-zero. Default-state semantics for latches.

### 2.3 Structural / project features
- **Groups** (§5.6): hierarchy/organization only (no runtime semantics).
- **Evaluation order**: explicit in EMU (tree order). In our graph this becomes **topological order derived from edges** (a feature, not a limitation).
- **Resource limits** (reference, §5.6.10): bounded channels/memory/IDs — motivates a fixed-size, compile-time-known VM layout.

### 2.4 Capabilities noted but de-scoped for POC runtime
- CAN frame encode/decode, keypad protocols, .CANX/.DBC import, ECU strategy wizards (DBW/VVT/WBO/TC etc.). These inform node *types* and the channel model, but the POC VM targets generic numeric/bool channels; CAN packing is a future I/O adapter layer.

---

## 3. Scope & non-goals (POC)

### In scope
- **Single app (POC):** the editor and simulator are the same Odin+raylib binary — edit the graph, run/step it, and inspect state in one place.
- Visual node editor (raylib): create/move/delete/connect nodes, pan/zoom, inspect/edit params.
- **Simulator:** step through graph execution node-by-node (in topo order), observe current values on every wire/port and internal state of every stateful node; run/pause/step/reset controls.
- Graph IR with typed ports, validation, topo-sort.
- Node set covering the core Project Tree behaviors (math, logic, compare, clamp/min/max, mux/select, hysteresis/edge, latch/toggle, delay/flash/pulse, table lookup, const/input/output).
- Compile step: IR -> fixed-size bytecode blob + constant/state/metadata tables.
- **C VM library** (`vm.h`/`vm.c`/`bytecode.h`) that executes the blob — pure C, no heap, no raylib; embeddable on RP2350.
- **Odin FFI wrapper** around the C VM so the editor can run compiled blobs through the real VM.
- Parity: reference evaluator (Odin, per-node observable) and C VM (blob execution) produce the same results.
- Save/load graph to disk (JSON).
- A demo graph that exercises dynamic channels, stateful nodes, and a table lookup.
- **Profiling display:** blob size, eval timing (avg/min/max), node/link/instr counts shown in UI.
- **A single `Makefile`** that builds the C VM lib and the Odin app.

### Non-goals (POC)
- Full EMU-pro feature parity, CAN DBC parsing, or real ECU strategies.
- Production-grade UI/UX, undo/redo, multi-select polish (nice-to-have if cheap).
- Generating C code (bytecode VM is the target). 
- Hard real-time scheduling on hardware (we define the blob/VM contract; the host schedules).

---

## 4. Architecture overview

```
+-----------------------------------------------+        +---------------------------+
|   Odin + raylib app                           |        |   C VM library (own domain)|
|                                               |        |                           |
|  +-----------+    +------------------------+  |  blob  |  bytecode.h  (format)     |
|  |  Editor   | -> |      Graph IR          |--+------->|  vm.h        (API)        |
|  | (UI only) |    | (nodes/links/params)   |  | compile  |  vm.c        (interp)     |
|  +-----------+    +-----------+------------+  |        |                           |
|       |                       |               |        |  - no raylib, no heap     |
|       | inspect/step          | topo order    |  FFI   |  - caller-supplied buffers|
|       v                       v               |<------>|  - runs to completion     |
|  +----------------+  +---------------------+  |  call  |  - embeddable (RP2350)    |
|  |   Simulator    |  |  Ref Evaluator      |  |        +---------------------------+
|  | step/run/reset |  | (Odin, per-node     |  |
|  | breakpoints/   |  |  values + state,    |  |
|  | watch values   |  |  observable)        |  |
|  +----------------+  +---------------------+  |
|                           |                   |
|                      +----+----+              |
|                      | Compile | -> blob      |
|                      +---------+              |
+-----------------------------------------------+
```

Key separation:
- **Editor** owns positions/selection only.
- **IR** is the source of truth.
- **Reference evaluator (Odin)** evaluates the IR directly and exposes per-node/per-port values and state — this powers the simulator/stepper.
- **Compiler (Odin)** produces a self-contained bytecode blob.
- **C VM** executes the blob; it knows nothing about raylib, the editor, or Odin. It is the portable/embeddable execution domain.
- **Odin FFI wrapper** is a thin binding over the C VM API.

---

## 5. Execution model (important)

- A program is evaluated as a **discrete eval**: read current input values -> execute the program -> write output values.
- **Hard rule: no blocking nodes.** Nodes never wait on time, never wait on events, never block. Every eval runs to completion. Each eval depends only on inputs that are already "at the ready" when the eval is kicked off (including `dt_ms` as an explicit input). Time-based nodes (delay/flash/pulse) are pure state machines: they consume `dt_ms` + current inputs + stored state and emit outputs — no sleeping, no timers, no callbacks.
- **Compile-time vs runtime:** the graph is validated and topo-sorted at compile time; the emitted blob is a linear instruction stream in that order. The VM/runtime does **no** graph traversal or dependency resolution — it just executes instructions sequentially to completion.
- **Runs to completion**. No unbounded loops. Runtime is O(instruction count), deterministic.
- **Scheduling is external**: the caller may run once, periodically at any rate, or continuously as fast as possible. `dt_ms` is supplied per eval so time-based nodes (delay/flash/pulse) are correct regardless of schedule. ("Tick" is avoided — there is no fixed clock; each eval is a scheduled run with an explicit dt.)
- **Dynamic channels:** any node input may come from any other node's output or from a live input channel; nothing is "constant-only" unless the user wires a Constant node.
- **State:** stateful nodes (latch, toggle, delay, pulse, flash, edge memory, previous-value) carry state **across runs** in a fixed state block. Feedback across runs is allowed; combinational cycles within a run are rejected.

### 5.1 Simulator / stepping model (Odin-side)
- **Run:** continuous ticks (each frame or fixed dt).
- **Pause / Next eval:** advance one full eval (all nodes in topo order).
- **Step node:** advance one node in topo order within the current tick (highlights active node, shows inputs arriving, output produced). This is why the reference evaluator is Odin-side and observable.
- **Inspect:** for any node show current input values, output values, and internal state (e.g. latch state, delay accumulator, pulse count, last edge).
- **Reset:** clear all runtime/state back to defaults.
- **Break/watch (stretch):** pause when a selected node/output changes or crosses a condition.

The C VM runs whole ticks (run-to-completion) — matching embedded use. The Odin reference evaluator supports per-node stepping — matching simulator use. Parity tests ensure they agree.

---

## 6. Data model / IR (Odin)

> Names indicative; final names decided during implementation.

```odin
Value_Type :: enum u8 { Bool, I32, F32, U32 }

Value :: union { b: bool, i: i32, f: f32, u: u32 }

Port_Id :: distinct u32
Node_Id :: distinct u32

Port :: struct {
    id:   Port_Id,
    name: string,
    type: Value_Type,
}

Node_Kind :: enum u16 {
    // sources / sinks
    Const, Input, Output,
    // math
    Add, Sub, Mul, Div, Mod, Neg, Abs,
    Min, Max, Clamp, Scale,
    // compare / logic
    Cmp_Eq, Cmp_Ne, Cmp_Lt, Cmp_Le, Cmp_Gt, Cmp_Ge,
    And, Or, Xor, Not,
    // select / routing
    Mux,
    // stateful
    Hysteresis, Edge_Rise, Edge_Fall,
    Delay_On, Delay_Off,
    SR_Latch, Toggle,
    Pulse, Flash, Changed,
    // lookup
    Table_1D, Table_2D,
}

Node :: struct {
    id:      Node_Id,
    kind:    Node_Kind,
    name:    string,
    pos:     [2]f32,          // editor-only
    inputs:  [dynamic]Port,
    outputs: [dynamic]Port,
    params:  Node_Params,     // tagged union per kind
}

Link :: struct {
    from_node: Node_Id,
    from_port: Port_Id,
    to_node:   Node_Id,
    to_port:   Port_Id,
}

Graph :: struct {
    nodes:   [dynamic]Node,
    links:   [dynamic]Link,
    inputs:  [dynamic]IO_Binding,  // external named inputs
    outputs: [dynamic]IO_Binding,  // external named outputs
}
```

### Node params (per kind, examples)
- `Const`: value.
- `Input/Output`: external channel name/id, type, default.
- `Scale`: factor, offset, clamp_min/max (optional).
- `Clamp/Min/Max`: limits (may also be wired inputs; prefer wired for dynamism).
- `Hysteresis`: upper, lower, polarity (above/below), initial.
- `Delay_On/Off`: time_ms (param or input), initial.
- `Pulse`: count, time_on_ms, time_off_ms, retrigger, edge.
- `Flash`: time_on_ms, time_off_ms.
- `Changed`: threshold, time_on_ms.
- `Toggle/SR_Latch`: default_state.
- `Table_1D`: x_bins[], y_values[], interp mode.
- `Table_2D`: x_bins[], y_bins[], z_values[row][col].
- `Cmp_*`: compare against a wired value (preferred) or a param constant.

**Design rule:** prefer inputs as wires (dynamic) over baked params wherever practical; keep params for true configuration (axis bins, default state, table data).

---

## 7. Graph rules & validation

1. **Typed links:** port types must match (or go through an explicit Cast node; POC may start with f32-dominant to reduce friction, but types are explicit in IR).
2. **Single driver:** an input port has exactly 0 or 1 incoming link; an output may fan out.
3. **No combinational cycles:** topo-sort must succeed over data edges. Stateful nodes break feedback by reading previous-run state (their state is an implicit run-boundary, not a same-run back-edge).
4. **No orphan required inputs** (warning/error): unresolved inputs use an explicit default.
5. **Deterministic order:** topo-sort with stable tie-break (node id) so identical graphs compile to identical blobs.
6. **Bounded resources:** node/slot/state counts known at compile time; reject graphs exceeding configured limits (mirrors §5.6.10 spirit).

---

## 8. Compile pipeline

1. **Validate** graph (rules above). Report errors with node/port identity.
2. **Normalize/lower** (optional POC step): expand convenience nodes into primitives.
3. **Topo-sort** -> linear node order.
4. **Slot allocation:**
   - assign each output port a `slot_index` in a contiguous value array;
   - assign each stateful node a `state_index` (and size) in a contiguous state array;
   - map external Inputs/Outputs to slot indices (the VM I/O table).
5. **Constant folding** (optional): collapse pure-const subgraphs.
6. **Emit blob** (see §9): header + instruction stream + const pool + state init + I/O map + table data.
7. **Verify**: run ref-evaluator and C VM on the same test vectors in the editor (parity check).

Output of compile: `Program_Blob` (in-memory) + serializable form to file (`.dgb` binary / C header for embedding).

---

## 9. Bytecode & C VM spec (embedded-portable, own domain)

> This is the stable boundary. Keep it small, C99/C11, dependency-free.

### 9.1 Design constraints
- No dynamic allocation, no pointers in blob, no OS calls in VM core.
- Fixed-width instructions, little-endian, position-independent within the blob.
- All indices bounds-checked in debug; release can be unchecked for speed on MCU.
- `f32` primary path; `i32/u32/bool` carried as typed slots (or via bitcast) — finalize in M1.

### 9.2 Blob layout (conceptual)
```
Header {
    magic, version,
    instr_count, slot_count, state_words, const_count,
    input_count, output_count, table_count,
    flags
}
InputMap[input_count]   { id_hash, slot, type, default_bits }
OutputMap[output_count] { id_hash, slot, type }
ConstPool[const_count]  { u32 bits }
StateInit[state_words]  { u32 }
TableData[...]          { bins + values for Table1D/2D }
Instr[instr_count]      (fixed width)
```

### 9.3 Instruction format (candidate)
64-bit fixed (simple, room for u16 indices; can pack to 32-bit later):
```c
typedef struct {
    uint16_t op;
    uint16_t dst;
    uint16_t a;
    uint16_t b;
} dgb_instr_t; /* 8 bytes */
```

Representative opcodes (map 1:1 to node kinds):
- `DGB_OP_CONST dst, const_idx`
- `DGB_OP_LOAD_INPUT dst, input_idx` / `DGB_OP_STORE_OUTPUT output_idx, src`
- `DGB_OP_ADD SUB MUL DIV MOD NEG ABS MIN MAX` (dst, a, b)
- `DGB_OP_SCALE dst, src, factor_const, offset_const`
- `DGB_OP_CLAMP dst, val, lo, hi`
- `DGB_OP_CMP_EQ/NE/LT/LE/GT/GE dst, a, b`
- `DGB_OP_AND OR XOR NOT`
- `DGB_OP_MUX dst, cond, a, b`
- `DGB_OP_HYST dst, state_idx, src, params_idx`
- `DGB_OP_EDGE_RISE/FALL dst, state_idx, src`
- `DGB_OP_DELAY_ON/OFF dst, state_idx, src, time_const` (uses dt)
- `DGB_OP_SR_LATCH dst, state_idx, set, reset`
- `DGB_OP_TOGGLE dst, state_idx, trig, set, reset`
- `DGB_OP_PULSE dst, state_idx, trig, params_idx`
- `DGB_OP_FLASH dst, state_idx, enable, params_idx`
- `DGB_OP_CHANGED dst, state_idx, src, params_idx`
- `DGB_OP_TABLE1D dst, x_src, table_idx`
- `DGB_OP_TABLE2D dst, x_src, y_src, table_idx`
- `DGB_OP_END`

(Exact encoding finalized during M3; table/state-heavy ops may use an operand pool.)

### 9.4 C VM API (the stable/embeddable surface)
```c
/* vm.h */
#include <stdint.h>
#include <stdbool.h>

typedef union { float f; int32_t i; uint32_t u; } dgb_value_t;

typedef struct dgb_program dgb_program_t; /* opaque / blob-backed */

typedef struct {
    const dgb_program_t *program;
    dgb_value_t *slots;    /* caller-provided, length = slot_count */
    uint32_t    *state;    /* caller-provided, length = state_words, persistent */
} dgb_vm_t;

bool dgb_program_load(const void *blob, uint32_t size, const dgb_program_t **out);
uint32_t dgb_program_slot_count(const dgb_program_t *p);
uint32_t dgb_program_state_words(const dgb_program_t *p);

void dgb_vm_init(dgb_vm_t *vm, const dgb_program_t *program,
                 dgb_value_t *slots, uint32_t *state);
void dgb_vm_set_input(dgb_vm_t *vm, uint32_t input_index, dgb_value_t v);
dgb_value_t dgb_vm_get_output(const dgb_vm_t *vm, uint32_t output_index);
void dgb_vm_eval(dgb_vm_t *vm, float dt_ms); /* one eval, runs to completion */
```

- **No heap.** Caller supplies slot/state buffers sized from header.
- **RP2350 port:** compile `vm.c` with Pico SDK; store blob in flash (`const`). Call `dgb_vm_eval` from main loop or scheduler.
- **This API is the contract** Odin binds to and firmware uses. (`eval`, not `tick`: no fixed clock implied.)

### 9.5 Odin FFI wrapper
Thin Odin package wrapping the C API, e.g.:
```odin
foreign import dgb "libdgb_vm.a"  // or system lib

dgb_value_t :: struct #raw_union { f: f32, i: i32, u: u32 }
dgb_vm_t :: struct { /* mirrors C layout or handled opaquely */ }

foreign dgb {
    dgb_vm_init       :: proc(vm: ^dgb_vm_t, program: rawptr, slots: [^]dgb_value_t, state: [^]u32) ---
    dgb_vm_set_input  :: proc(vm: ^dgb_vm_t, index: u32, v: dgb_value_t) ---
    dgb_vm_get_output :: proc(vm: ^dgb_vm_t, index: u32) -> dgb_value_t ---
    dgb_vm_eval       :: proc(vm: ^dgb_vm_t, dt_ms: f32) ---
}
```
(Exact binding shaped to actual C header during implementation.)

### 9.6 Timing semantics
- `dt_ms` provided per eval. Time params stored in ms as constants.
- Delay/Flash/Pulse accumulate elapsed time in state; they work correctly whether scheduled at 2 ms, 10 ms, or "as fast as possible" (dt reflects real elapsed time).

---

## 10. Editor + simulator design (raylib / Odin)

### 10.1 UI layout
- **Canvas (main):** world-space grid, pan (MMB/space-drag), zoom (wheel), render nodes + bezier wires.
- **Node:** rounded rect, title bar (kind/name), left column input ports, right column output ports, param summary. **Live value badges** on ports when sim is active.
- **Palette / add menu:** right-click or sidebar to add node types by category (Source, Math, Logic, State/Time, Lookup, Output).
- **Inspector (side panel):** edit selected node params; when selected node is stateful show live internal state.
- **Simulator bar:** Run / Pause / Next / Step, dt control, step counter, "run C VM parity check" action.
- **Status bar:** validation errors, node/slot counts, active node (when stepping).

### 10.2 Interactions
- Add node, drag nodes, delete.
- Drag from output port to input port to create link; drag to empty to cancel.
- Click link to select/delete; invalid link rejected with reason.
- Inline quick-edit for constants; table editor as simple grid popup/panel.
- Hotkeys: delete, fit view, save/load, compile, run/pause, step.

### 10.3 Simulation / stepping (key feature)
- **Reference evaluator (Odin)** is the stepping engine: it can evaluate one node at a time in topo order, exposing intermediate port values and node state.
- **Step-node mode:** highlight current node, show its resolved inputs, compute, show output, advance cursor. Wraps to next tick at end.
- **Next-eval mode:** run all nodes in topo order for one eval.
- **Run mode:** tick continuously (real dt or fixed dt).
- **Inspect state:** per node state visible (e.g. latch=1, delay_accum=120ms, last_value=..., pulse_remaining=2).
- **Input driving:** Input nodes controlled by sliders/toggles in inspector.
- **C VM check:** "Run in C VM" compiles + evals the C VM and compares outputs to reference evaluator (parity indicator).

### 10.4 Scenario ingest (CSV) — testability
A simple, hand-editable CSV format for driving simulated sensor/input values and watching execution per row.

**Format (brain-dead simple):**
```csv
# graph: examples/demo_graph.json
# dt_ms: 10
dt_ms,rpm,coolant_temp,throttle
10,800,20.0,0.0
10,1200,35.0,5.0
10,2400,60.0,25.0
50,2400,75.0,25.0
```

Rules:
- Lines starting with `#` are comments/directives; blank lines ignored.
- `# graph: <path>` (optional) associates the scenario with a graph file (resolved relative to CSV). If absent, user loads graph manually in UI.
- `# dt_ms: <n>` (optional) default dt when the `dt_ms` column is omitted.
- First non-comment line is the **header**: column names map to graph external input names. `dt_ms` is a reserved column (per-row tick duration); optional if default is set.
- Each following row = **one scheduled run/tick**. Values are parsed as f32/bool/int by input type.
- **Ingestion validation:** on load, verify the CSV header covers **all** graph external inputs (error if any graph input is missing — no silent defaults for scenario runs). Extra CSV columns that don't map to graph inputs are allowed and are dropped/ignored (warn/info), so supersets are fine. Also validate that mapped columns correspond to actual graph inputs (no typos silently accepted as "extra" without notice).

**Simulator behavior:**
- Load CSV -> show rows as a timeline/list.
- **Step row / Play rows / Pause / Reset**: applying a row sets inputs, then runs one tick (or allows step-node through that tick) so the user can watch node values/state update per ingested line.
- Current row highlighted; outputs/state visible after each row.
- Same CSV can be replayed after reset for repeatable tests.

### 10.5 Rendering notes
- raylib immediate-mode drawing (`DrawRectangleRec`, `DrawLineBezier`, `DrawText`).
- `Camera2D` for pan/zoom.
- Active/stepped node highlighted; wires colored by value/bool state (simple).

### 10.6 Profiling / instrumentation (POC visibility)
Show lightweight runtime stats in the UI (status/inspector) so the VM approach can be sanity-checked early (not a true embedded benchmark):
- **Blob/program size:** bytes (header + instructions + const/state/table/io maps), plus counts (instrs, slots, state words, consts).
- **Eval timing:** last eval duration (µs/ms), avg/min/max over recent window; optionally per-node eval time in simulator.
- **Graph size:** node/link counts, topo order length.
- **Determinism check:** C VM vs reference evaluator parity + same-input same-output.
Notes: desktop timing is indicative only; RP2350 will differ. Keep profiling cheap and optional (no blocking, no I/O in eval path).

---

## 11. File / module layout

```
dag-editor-poc/
  plan.md
  Makefile                 # builds C VM lib + Odin app
  doc/EMU_PRO_Software_Guide.pdf
  vm/                      # === C VM (OWN DOMAIN, embeddable) ===
    bytecode.h             # blob format + opcodes (shared contract)
    vm.h                   # public C API
    vm.c                   # interpreter implementation
    README.md              # (later) VM notes/build for embedded
  src/                     # === Odin app ===
    main.odin              # entry, window loop
    graph/graph.odin       # IR types
    graph/validate.odin    # validation
    graph/topo.odin        # topological sort
    graph/serialize.odin   # save/load JSON
    nodes/kinds.odin       # node kinds, params, port signatures
    sim/eval.odin          # reference evaluator (per-node stepping/inspect)
    sim/state.odin         # runtime state containers
    compile/compile.odin         # IR -> bytecode blob
    compile/emit.odin         # blob encoding (matches bytecode.h)
    vmwrap/vmwrap.odin     # Odin FFI bindings to C VM
    editor/ui.odin         # canvas, panels, input handling
    editor/draw.odin       # node/wire rendering
    editor/sim_panel.odin  # step/run/inspect controls
  examples/
    demo_graph.json
    demo_scenario.csv      # sample input scenario (CSV ingest)
  build/                   # generated (lib + binary)
```

Notes:
- `vm/` is the **portable C domain**. It can be copied into an RP2350 project and built standalone. No Odin, no raylib.
- `src/vmwrap/` is the only place Odin touches the C VM.
- `src/sim/` is the Odin-side observable evaluator for stepping/inspection.
- Keep boundaries strict so `vm/` evolves independently.

---

## 12. Build (single Makefile)

A single `Makefile` builds the C VM static lib then the Odin editor/sim.

```make
CC      ?= cc
CFLAGS  := -std=c11 -Wall -Wextra -O2 -Ivm
ODIN    ?= odin

VM_SRC  := vm/vm.c
VM_OBJ  := build/vm.o
VM_LIB  := build/libdgb_vm.a

.PHONY: all run clean vm

all: build/dag-editor

vm: $(VM_LIB)

$(VM_OBJ): $(VM_SRC) vm/vm.h vm/bytecode.h | build
    $(CC) $(CFLAGS) -c $(VM_SRC) -o $(VM_OBJ)

$(VM_LIB): $(VM_OBJ)
    ar rcs $(VM_LIB) $(VM_OBJ)

build/dag-editor: $(VM_LIB) $(shell find src -name '*.odin')
    $(ODIN) build src -out:build/dag-editor -extra-linker-flags:"-Lbuild -ldgb_vm"

run: all
    ./build/dag-editor

clean:
    rm -rf build

build:
    mkdir -p build
```

Notes:
- `vm/` compiles as plain C with no external deps.
- Odin app links `libdgb_vm.a` (FFI). Adjust `-extra-linker-flags`/collection flags to match actual binding setup during implementation.
- `make` builds everything, `make run` builds+runs, `make clean` cleans.
- The C VM can also be built alone: `cc -std=c11 -Ivm -c vm/vm.c` (the embedded path).

---

## 13. Milestone plan

### M0 — Skeleton
- `Makefile` builds C VM stub + Odin/raylib window.
- Pan/zoom empty canvas. Confirm: `make run`.

### M1 — Graph IR + reference evaluator (sim foundation)
- IR types, node catalog (Const, Input, Output, Add/Sub/Mul/Div, Clamp, Cmp*, And/Or/Not, Mux, Scale).
- Validation + topo-sort.
- Reference evaluator with per-node stepping (step node / eval / reset) and observable port values + state.
- Basic tests for topo + eval (diamond graph, dynamic input).

### M2 — Editor + simulator usable (done)
- Draw nodes/ports/wires, add/delete/move, connect/disconnect.
- Inspector for params; live values on ports.
- Input nodes driven by sliders/toggles.
- Next/Step/Run/Reset controls working in UI.
- CSV scenario ingest (load rows, next/play) for repeatable test runs.
- Basic profiling (ref eval last/avg/max).

### M3 — Stateful nodes + tables + persistence
- Hysteresis, Edge, DelayOn/Off, SRLatch, Toggle, Pulse, Flash, Changed.
- **All stateful nodes are non-blocking state machines** (consume `dt_ms` + inputs + stored state; no waits/timers/callbacks). Run-to-completion per eval.
- Table1D (+ Table2D stretch) with linear/bilinear interp.
- Verify state persists across evals and respects `dt_ms`; state visible in inspector.
- Graph save/load JSON (acceptance item; needed before compile demos get complex).

### M4 — Compile + C VM integration + profiling
- Define `bytecode.h` contract; emit blob from Odin compiler.
- Implement C VM interpreter (`vm.c`) against the contract (same non-blocking, run-to-completion rule).
- Odin FFI wrapper; "run in C VM" parity check vs reference evaluator.
- Export blob to file / C header (`const uint8_t blob[]`).
- Profiling: blob size (bytes/sections), instr/slot/state counts, C VM eval time vs ref eval time.

### M5 — Embedded-ready packaging (POC exit)
- `vm/` isolated and documented (no Odin/raylib deps).
- Sample compiled blob header usable from a Pico/RP2350 project.
- Document integration: `dgb_vm_init + dgb_vm_set_input + dgb_vm_eval + dgb_vm_get_output`.
- (Optional) actual RP2350 build if toolchain present.

---

## 14. Node catalog to mimic (POC target)

| Category | Nodes | EMU reference |
|---|---|---|
| Source/Sink | `Const`, `Input` (dynamic channel), `Output` | channel/constant usage throughout §5.6 |
| Math | `Add, Sub, Mul, Div, Mod, Neg, Abs, Min, Max, Clamp, Scale(factor+offset)` | §5.6.8 Numbers |
| Compare | `Eq, Ne, Lt, Le, Gt, Ge` | §5.6.9 comparisons |
| Logic | `And, Or, Xor, Not` (+ is_true/is_false as Not/identity) | §5.6.9 logic/testing |
| Routing | `Mux/Select (cond, A, B)` | §5.6.8 select/condition |
| Edge/Schmitt | `Hysteresis`, `EdgeRise`, `EdgeFall`, `Changed` | §5.6.9 hysteresis/changed |
| Time/State | `DelayOn`, `DelayOff`, `SRLatch`, `Toggle`, `Pulse`, `Flash` | §5.6.9 special ops |
| Lookup | `Table1D`, `Table2D` (interp) | §5.6.7 tables |
| Structure | `Group` (editor-only, no runtime) | §5.6 group |

All math/logic nodes accept **dynamic channel inputs** (wired outputs of other nodes) or constants.

---

## 15. Risks / decisions to lock during implementation

1. **Numeric model:** start with `f32` everywhere for the POC (matches "float calc" mode and keeps VM simple); keep type tags in IR so `i32/bool/u32` and fixed-point (Q16.16) can be added.
2. **Instruction width:** 64-bit instr (`u16 op,dst,a,b`) for simplicity; pack to 32-bit once stable.
3. **Time base:** `dt_ms` float passed per tick; state stores accumulated ms as f32/u32. Deterministic given same dt sequence.
4. **Table storage:** embed in blob as flat arrays; linear interp (1D) / bilinear (2D). Bins sorted ascending.
5. **Cycle semantics:** combinational cycles = error. Feedback only via explicit stateful nodes (which read previous state). Safe for "run to completion".
6. **No 500 Hz assumption baked in:** none. The VM is schedule-agnostic.
7. **Channel identity:** external I/O bound by stable numeric id or name-hash in the blob; editor shows friendly names.
8. **Two execution engines:** Odin reference evaluator (observable, per-node stepping) and C VM (blob, run-to-completion). They must agree — parity tests are required.
9. **VM domain boundary:** `vm/` has no dependency on Odin/editor. Changes to `bytecode.h` are coordinated contract changes.

---

## 16. Acceptance criteria for the POC

- [ ] `make` builds the C VM lib and the Odin app; `make run` opens the editor.
- [ ] Can create nodes, wire them, and see live evaluated outputs.
- [ ] Can **step node-by-node** and observe per-node inputs/outputs/state.
- [ ] Can express: `(dynamic_input_A * const + dynamic_input_B) -> clamp -> hysteresis -> output` and a 1D table lookup.
- [ ] Graph with a stateful node (toggle or delay) behaves correctly across ticks and state is inspectable.
- [ ] Compile produces a bytecode blob; C VM executes it to the same result as the reference evaluator.
- [ ] Blob runs in a loop-safe, no-alloc, run-to-completion manner with externally supplied `dt`.
- [ ] Graph saves/loads as JSON.
- [ ] Can load a CSV scenario and step/run through rows, watching per-node execution/state update per ingested line.
- [ ] `vm/` (`bytecode.h`, `vm.h`, `vm.c`) compiles standalone without Odin/raylib (embedded-reuse boundary).

---

## 17. Tools & dependencies

- **Language:** Odin (editor/sim/compiler) + C11 (VM library).
- **UI/runtime:** raylib via Odin `vendor:raylib`.
- **Build:** single `Makefile` (`make`, `make run`, `make clean`).
- **FFI:** Odin `foreign import` to link `libdgb_vm.a`.
- **Serialization:** JSON (`core:encoding/json`) for graph save/load; binary blob is a plain byte dump; optional C header export.
- **Target (later):** RP2350 via Pico SDK; compile `vm/vm.c` + blob as part of firmware.
- **Reference doc:** `doc/EMU_PRO_Software_Guide.pdf` §5.6.
