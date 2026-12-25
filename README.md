# DAG Editor POC

Graphical node editor + simulator (C3/raylib) that compiles a node graph into a deterministic bytecode blob runnable by a small C VM (embeddable target: RP2350-class MCU).

![DAG Editor POC screenshot](doc/screenshot.png)

## Usage

```sh
# C3 app (from project root)
c3c build          # build (compiles C VM + C3 app)
c3c run            # build and run
c3c test           # run unit tests

./build/dag-editor [graph.json] [scenario.csv]
```

Default startup loads the logic example (`examples/nodes/logic.csv`).

## Build deps (Linux)

- **C3 compiler** (`c3c` in PATH) — https://c3-lang.org/getting-started/prebuilt-binaries/
- **C compiler** (`cc`/`clang`/`gcc`) for the VM C source
- **raylib runtime/dev deps** (X11/OpenGL), e.g. Debian/Ubuntu:
  ```sh
  sudo apt install build-essential libx11-dev libxcursor-dev libxrandr-dev libxinerama-dev libxi-dev libgl1-mesa-dev
  ```
- **raylib vendor library** is bundled in `lib/raylib6.c3l` (raylib 6.x + raygui 5.0 bindings).

The VM is plain C11 (`vm/`).

## Build for Windows (cross-compile from Linux)

C3 cross-compiles to Windows. The vendored raylib includes Windows libs (`lib/raylib6.c3l/windows-x64/`).

One-time: c3c may download the MSVC SDK automatically on first Windows build.

```sh
mkdir -p build
# compile the C VM as a Windows COFF object (c3c project c-sources default to host cc)
clang -target x86_64-pc-windows-msvc -c vm/vm.c -Ivm -o build/vm_win.obj

# build the Windows exe
c3c compile --target windows-x64 -O2 --libdir lib --lib raylib6 -o build/dag-editor-win \
  $(find src -name '*.c3') build/vm_win.obj
```

Output: `build/dag-editor-win.exe` (PE32+ x86-64). This is easier than the previous Odin+manual Windows packaging flow because C3 handles cross-compilation and the raylib Windows libs are already vendored.

Note: `c3c build --target windows-x64` (project build) currently compiles `c-sources` with the host C compiler, which produces an ELF object and fails to link for Windows. Use the explicit command above until the project build is adjusted for cross-target C sources.

## Hotkeys / Controls

| Input | Action |
|---|---|
| `R` | Run / pause continuous eval |
| `N` | Next (advance to next scenario line / eval; completes current row if mid-step) |
| `S` | Step one node in topo order |
| `[` / `]` | Previous / next built-in example (`examples/nodes/*.csv`) |
| `Ctrl+S` | Save graph to `examples/demo_graph.json` |
| `Ctrl+O` | Load graph from `examples/demo_graph.json` |
| `Delete` / `Backspace` | Delete selected node or link |
| `Home` | Reset camera |
| `MMB` drag or `Space`+LMB drag | Pan |
| Mouse wheel | Zoom |
| `RMB` on canvas | Add-node menu (all node types) |
| Drag output port -> input port | Connect |
| Click node / wire | Select |

Top bar: `Run/Pause`, `Next`, `Step`, `Reset`, `Examples`, `Redraw`, `Open`, `Save`, `dt` adjust.

- **Step** steps node-by-node and shows values filling as each node executes.
- **Next** advances to next scenario input line (and loops back to start at end).
- **Redraw** auto-layouts nodes.
- Bytecode is recompiled on every graph edit/load.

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
- **Examples** / scenario load wraps to start when exhausted.

Example files: `examples/nodes/` (one graph+CSV per node kind).

## VM

The C VM (`vm/`) is plain C11, no raylib/C3/heap — portable/embeddable (RP2350 target). C3 calls it directly (C ABI).

`vm/bytecode.h` defines the blob format; `vm/vm.c` executes it. The editor recompiles bytecode on edits and can export blobs via the compile path.

## Model (important)

- A graph is a DAG (combinational). Stateful nodes (delay/latch/pulse/flash/etc.) carry state across evals; no combinational cycles.
- **No blocking nodes.** Each eval runs to completion from inputs already ready (`dt_ms` supplied per eval). No waits/timers/callbacks.
- Compile resolves topo order at compile time; the VM executes a linear instruction stream (no graph traversal at runtime).
- `dt_ms` is `f32` and schedule-agnostic (manual step, periodic, or as-fast-as-possible).

## Repo Layout

- `src/` — C3 app (editor/simulator/compiler/ref-eval)
- `vm/` — portable C VM domain (`bytecode.h`, `vm.h`, `vm.c`), no raylib/C3/heap
- `lib/raylib6.c3l/` — vendored raylib6 C3 bindings/libs
- `examples/nodes/` — per-node example graphs + CSV scenarios
- `doc/` — reference PDF (Ecumaster EMU PRO Project Tree, §5.6)
- `plan.md` — design/implementation plan

## Tests

```sh
c3c test
```
