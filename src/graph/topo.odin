package graph

// topo_sort returns node IDs in execution order (sources first).
// Returns (order, true) on success, (nil/empty, false) if a cycle exists.
// Deterministic: ties broken by node index in graph (stable).
topo_sort :: proc(g: ^Graph, allocator := context.allocator) -> ([dynamic]Node_Id, bool) {
    order := make([dynamic]Node_Id, 0, len(g.nodes), allocator)

    if len(g.nodes) == 0 {
        return order, true
    }

    // Build indegree map and adjacency (by node index for determinism).
    indeg := make([]int, len(g.nodes), context.temp_allocator)
    // adjacency: list of dependent node indices
    adj := make([dynamic][dynamic]int, len(g.nodes), context.temp_allocator)
    for i in 0 ..< len(g.nodes) {
        adj[i] = make([dynamic]int, 0, 4, context.temp_allocator)
    }

    index_of: map[Node_Id]int
    index_of.allocator = context.temp_allocator
    defer delete(index_of)
    for &n, i in g.nodes {
        index_of[n.id] = i
    }

    for l in g.links {
        fi, fok := index_of[l.from_node]
        ti, tok := index_of[l.to_node]
        if !fok || !tok { continue }
        // Avoid duplicate edge counting for multi-port links? A node can have multiple links to different inputs;
        // topo only needs one edge per node dependency. But counting duplicates is harmless as long as we add adj once.
        // Check if already adjacent.
        seen := false
        for dep in adj[fi] {
            if dep == ti { seen = true; break }
        }
        if !seen {
            append(&adj[fi], ti)
            indeg[ti] += 1
        }
    }

    // Kahn's algorithm; use index order for determinism.
    ready := make([dynamic]int, 0, len(g.nodes), context.temp_allocator)
    for i in 0 ..< len(g.nodes) {
        if indeg[i] == 0 {
            append(&ready, i)
        }
    }

    for len(ready) > 0 {
        // Pick lowest index (stable/deterministic).
        min_pos := 0
        for k in 1 ..< len(ready) {
            if ready[k] < ready[min_pos] {
                min_pos = k
            }
        }
        i := ready[min_pos]
        ordered_remove(&ready, min_pos)

        append(&order, g.nodes[i].id)

        for dep in adj[i] {
            indeg[dep] -= 1
            if indeg[dep] == 0 {
                append(&ready, dep)
            }
        }
    }

    if len(order) != len(g.nodes) {
        delete(order)
        return make([dynamic]Node_Id, 0, allocator), false
    }

    return order, true
}
