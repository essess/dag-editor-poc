module graph;

import std::collections::list;
import std::core::mem;
import std::core::mem::alloc;

fn List{NodeId} topo_sort(Graph* g, Allocator allocator, bool* ok) {
    List{NodeId} order;
    order.init(allocator, g.nodes.size);

    *ok = true;
    if (g.nodes.size == 0) return order;

    // indegree and adjacency
    int[] indeg = alloc::new_array(allocator, int, (sz)g.nodes.size);
    defer mem::free(indeg);

    List{int}[] adj = alloc::new_array(allocator, List{int}, (sz)g.nodes.size);
    defer {
        for (usz i = 0; i < (usz)g.nodes.size; i++) { adj[i].free(); }
        mem::free(adj);
    }
    for (sz i = 0; i < (sz)g.nodes.size; i++) {
        adj[i].init(allocator, 4);
    }

    for (usz li = 0; li < (usz)g.links.size; li++) {
        Link* l = &g.links[(sz)li];
        sz fi = -1;
        sz ti = -1;
        for (sz i = 0; i < (sz)g.nodes.size; i++) {
            if (g.nodes[i].id == l.from_node) fi = (sz)i;
            if (g.nodes[i].id == l.to_node) ti = (sz)i;
        }
        if (fi < 0 || ti < 0) continue;
        // check if already adjacent
        bool seen = false;
        for (usz k = 0; k < (usz)adj[fi].size; k++) {
            if (adj[fi].entries[k] == ti) { seen = true; break; }
        }
        if (!seen) {
            adj[fi].push((int)ti);
            indeg[ti] += 1;
        }
    }

    // Kahn's
    List{int} ready;
    ready.init(allocator, g.nodes.size);
    defer ready.free();

    for (sz i = 0; i < (sz)g.nodes.size; i++) {
        if (indeg[i] == 0) ready.push((int)i);
    }

    while (ready.size > 0) {
        // pick lowest
        sz min_pos = 0;
        for (sz k = 1; k < (sz)ready.size; k++) {
            if (ready.entries[k] < ready.entries[min_pos]) min_pos = k;
        }
        int i = ready.entries[min_pos];
        ready.remove_at(min_pos);

        order.push(g.nodes[i].id);

        for (sz k = 0; k < (sz)adj[i].size; k++) {
            int dep = adj[i].entries[k];
            indeg[dep] -= 1;
            if (indeg[dep] == 0) ready.push(dep);
        }
    }

    if (order.size != g.nodes.size) {
        order.free();
        *ok = false;
        return order;
    }
    *ok = true;
    return order;
}
