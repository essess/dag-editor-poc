# Node Examples

One example graph + CSV scenario per node/kind.

## How to run an example
1. Copy the pair you want to the default scenario path:
   ```sh
   cp examples/nodes/hysteresis.csv examples/demo_scenario.csv
   ```
2. In the app click **Load CSV** (or restart and click Load CSV). The CSV's `# graph:` directive will load the matching graph.
3. Use **Next** / **Step** / **Run** to watch values/state.

You can also load a graph directly with `Ctrl+O` (loads `examples/demo_graph.json` by default path).

Covers: const, input, add, sub, mul, div, neg, abs, min, max, clamp, scale, cmp_gt, mux, hysteresis, edge_rise, delay_on, delay_off, sr_latch, toggle, pulse, flash, changed, table1d, table2d, logic (and/or/not).
