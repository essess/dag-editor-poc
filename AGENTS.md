# AGENTS

Compact repo notes for coding agents. Prefer executable sources (`Makefile`, `src/`, `vm/`, tests) over prose.

## Commands
- `make` — builds `build/libdgb_vm.a` (C) then `build/dag-editor` (Odin, links VM).
- `make run` / `./build/dag-editor [graph.json] [scenario.csv]`
- Tests:
  - `odin test src/graph`
  - `odin test src/sim`
  - `odin test src/compile -extra-linker-flags:"-Lbuild -ldgb_vm"` (needs VM lib; run `make vm`/`make` first)

## Architecture (non-obvious)
- **Two engines, must agree:** Odin reference evaluator (`src/sim/`) is the observable/step-debug path; C VM (`vm/`) executes compiled bytecode. Compile+VM parity is the correctness check.
- **VM is a portable boundary:** `vm/bytecode.h`, `vm/vm.h`, `vm/vm.c` are pure C11, no raylib/Odin/heap; keep them standalone-compilable (`cc -std=c11 -Ivm -c vm/vm.c`).
- **Compile-time vs runtime:** graph is validated + topo-sorted at compile time (`src/compile/`). Runtime executes a linear instruction stream to completion (no graph traversal/dep resolution).
- **Hard rule:** no blocking nodes. Every eval runs to completion from inputs already ready; `dt_ms` is an explicit per-eval input. Time/stateful nodes are state machines (consume `dt_ms` + state), never waits/timers.

## Gotchas
- `src/` is an Odin package with subpackages (`graph`, `sim`, `compile`, `editor`, `vmwrap`). Raylib is `vendor:raylib`.
- Graph strings (node/port/param names) are cloned and freed by graph code; keep ownership consistent when adding loaders/constructors.
- Scenario CSV: `# graph:` auto-loads graph; load the referenced graph **before** validating CSV headers/inputs. Missing graph inputs are errors; extra CSV columns are ignored.
- UI is immediate-mode raylib. File picker is in-app (not OS dialog). `Ctrl+S`/Save writes `examples/demo_graph.json`; Compile+VM exports `build/out.dgb` + `build/out.h`.
- Built-in example browser cycles `examples/nodes/*.csv` (`[` / `]`); each CSV’s `# graph:` points at its JSON.
- Keep `README.md` and `plan.md` up to date when behavior/commands change.
