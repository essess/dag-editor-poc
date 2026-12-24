# DAG Editor POC

Graphical node editor + simulator (Odin/raylib) that compiles a node graph into a deterministic bytecode blob runnable by a small C VM (embeddable target: RP2350-class MCU).

![DAG Editor POC screenshot](doc/screenshot.png)

## Usage

```sh
make            # build C VM + editor
make run        # build and run
./build/dag-editor [graph.json] [scenario.csv]
```

## Build deps (Linux)

- **Odin** compiler (`odin` in PATH)
- **C compiler** (`cc`/`clang`/`gcc`) + `make` (for the C VM static lib)
- **raylib runtime/dev deps** (X11/OpenGL): on Debian/Ubuntu typically:
  ```sh
  sudo apt install build-essential libx11-dev libxcursor-dev libxrandr-dev libxinerama-dev libxi-dev libgl1-mesa-dev
  ```

The editor uses `vendor:raylib` from the Odin install; the VM is plain C11 (`vm/`).

**Windows:** prebuilt package available (`DAGEditor-POC-win64.zip`) — run `install.cmd` as admin (installs VC++ runtime if needed) or run `dag-editor.exe` directly if VC++ 2015–2022 x64 is already installed.

Default startup loads a demo graph (`clamp(in_a*2 + in_b, 0, 100)`). Use **Examples** to browse node examples.

## Hotkeys / Controls

| Input | Action |
|---|---|
| `R` | Run / pause continuous eval |
| `N` | Next (one full eval; advances scenario row when a scenario is loaded) |
| `S` | Step one node in topo order |
| `[` / `]` | Previous / next built-in example (`examples/nodes/*.csv`) |
| `Ctrl+S` | Save graph to `examples/demo_graph.json` |
| `Ctrl+O` | Load graph from `examples/demo_graph.json` |
| `Delete` / `Backspace` | Delete selected node or link |
| `Home` | Reset camera |
| `MMB` drag or `Space`+LMB drag | Pan |
| Mouse wheel | Zoom |
| `RMB` on canvas | Add-node menu |
| Drag output port -> input port | Connect |
| Click node / wire | Select |

Top bar buttons: `Run/Pause`, `Next`, `Step`, `Reset`, `Examples`, `Open CSV`, `Open Graph`, `Save`, `Compile+VM`, `dt` adjust.

## Scenarios (CSV)

Scenarios drive input values per eval (one row = one eval). Simple, hand-editable:

```csv
# graph: examples/nodes/hysteresis.json
# dt_ms: 16
dt_ms,in
16,0
16,3
16,5
```

- `#` lines are directives/comments. `# graph:` auto-loads the referenced graph (path relative to CWD). `# dt_ms:` sets default dt when the column is omitted.
- Header maps to graph input names; `dt_ms` is reserved. Missing graph inputs = load error. Extra columns are ignored.
- **Load CSV** / **Examples** picker loads a scenario; when exhausted, playback wraps to the start (reset state) and continues.

Example files: `examples/nodes/` (one graph+CSV per node kind). Quick start: open **Examples** and pick a CSV, or `cp examples/nodes/hysteresis.csv examples/demo_scenario.csv` then Load CSV.

## Compile + VM

`Compile+VM` compiles the graph to a bytecode blob, runs the C VM for one eval with current inputs, compares outputs against the Odin reference evaluator, and exports:
- `build/out.dgb` (blob)
- `build/out.h` (`dgb_blob[]` C header for firmware)

Status bar shows blob size, instr/slot/state counts, VM eval time, and parity result.

## VM Execution (animated)

![VM executes a 128-byte blob: clamp(in_a*2 + in_b, 0, 100)](doc/vm_exec.gif)

Each frame shows one instruction executing: inputs set, then CONST/MUL/ADD/CLAMP/STORE_OUTPUT in topo order, slot values updating, and the final output `25`.

## Model (important)

- A graph is a DAG (combinational). Stateful nodes (delay/latch/pulse/flash/etc.) carry state across evals; no combinational cycles.
- **No blocking nodes.** Each eval runs to completion from inputs already ready (`dt_ms` supplied per eval). No waits/timers/callbacks.
- Compile resolves topo order at compile time; the VM executes a linear instruction stream (no graph traversal at runtime).
- `dt_ms` is `f32` and schedule-agnostic (manual step, periodic, or as-fast-as-possible).

## Repo Layout

- `src/` — Odin app (editor/simulator/compiler/ref-eval/FFI wrapper)
- `vm/` — portable C VM domain (`bytecode.h`, `vm.h`, `vm.c`), no raylib/Odin/heap
- `examples/nodes/` — per-node example graphs + CSV scenarios
- `doc/` — reference PDF (Ecumaster EMU PRO Project Tree, §5.6)
- `plan.md` — design/implementation plan

## Tests

```sh
odin test src/graph
odin test src/sim
odin test src/compile -extra-linker-flags:"-Lbuild -ldgb_vm"
```

`src/compile` tests require the C VM lib to be built first (`make vm` or `make`).
