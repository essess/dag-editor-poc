# AGENTS

Compact repo notes for coding agents. Prefer executable sources (`project.json`, `src/`, `vm/`, tests) over prose.

**Target language: C3.** C3 is C-compatible (C ABI). The VM is pure C. C3 calls it directly (no FFI).

## Commands
- `c3c build` — builds C3 app (compiles `vm/vm.c` via `c-sources` + C3 app).
- `c3c run` — build and run.
- `c3c test` — run C3 unit tests.
- `./build/dag-editor [graph.json] [scenario.csv]`

## Architecture (non-obvious)
- **Two engines, must agree:** C3 reference evaluator (`src/sim/`) is the observable/step-debug path; C VM (`vm/`) executes compiled bytecode. Compile+VM parity is the correctness check.
- **VM is a portable boundary:** `vm/bytecode.h`, `vm/vm.h`, `vm/vm.c` are pure C11, no raylib/C3/heap; keep them standalone-compilable (`cc -std=c11 -Ivm -c vm/vm.c`).
- **Compile-time vs runtime:** graph is validated + topo-sorted at compile time (`src/compile/`). Runtime executes a linear instruction stream to completion (no graph traversal/dep resolution).
- **Hard rule:** no blocking nodes. Every eval runs to completion from inputs already ready; `dt_ms` is an explicit per-eval input. Time/stateful nodes are state machines (consume `dt_ms` + state), never waits/timers.

## Gotchas
- `src/` is a C3 project (`project.json`). Modules: `graph`, `sim`, `compile`, `editor` (plus `main`). Raylib via vendored `lib/raylib6.c3l`.
- Graph strings (node/port/param names) are cloned and freed by graph code; keep ownership consistent when adding loaders/constructors.
- Scenario CSV: `# graph:` auto-loads graph; load the referenced graph **before** validating CSV headers/inputs. Missing graph inputs are errors; extra CSV columns are ignored.
- UI is immediate-mode raylib. File picker is in-app (not OS dialog). `Ctrl+S`/Save writes `examples/demo_graph.json`. Bytecode is recompiled on every graph edit/load.
- Windows cross-compile (from Linux): `clang -target x86_64-pc-windows-msvc -c vm/vm.c -Ivm -o build/vm_win.obj` then `c3c compile --target windows-x64 -O2 --libdir lib --lib raylib6 -o build/dag-editor-win $(find src -name '*.c3') build/vm_win.obj`. (`c3c build --target windows-x64` currently fails because project `c-sources` compiles vm.c with host cc as ELF.)
- Built-in example browser cycles `examples/nodes/*.csv` (`[` / `]`); each CSV's `# graph:` points at its JSON.
- Keep `README.md` and `plan.md` up to date when behavior/commands change.
- **C3 docs:** https://c3-lang.org/all/ and https://c3-lang.org/standard-library/docs.html (verify APIs against latest; stdlib still evolving).
