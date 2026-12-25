module graph;

import std::core::mem;
import std::collections::list;

struct Validation_Issue {
    int severity; // 0=error, 1=warning
    NodeId node;
    String message;
}

fn List{Validation_Issue} validate(Graph* g, Allocator allocator) {
    List{Validation_Issue} issues;
    issues.init(allocator, 16);

    // Cycle check via topo sort
    bool ok = true;
    List{NodeId} order = topo_sort(g, allocator, &ok);
    if (!ok) {
        Validation_Issue vi;
        vi.severity = 0;
        vi.node = 0;
        vi.message = "graph contains a cycle";
        issues.push(vi);
    }
    order.free();

    // Single driver per input
    for (sz ni = 0; ni < (sz)g.nodes.size; ni++) {
        Node* n = &g.nodes[ni];
        for (sz pi = 0; pi < (sz)n.inputs.size; pi++) {
            PortId pid = n.inputs[pi].id;
            int count = 0;
            for (sz li = 0; li < (sz)g.links.size; li++) {
                if (g.links[li].to_node == n.id && g.links[li].to_port == pid) count++;
            }
            if (count > 1) {
                Validation_Issue vi;
                vi.severity = 0;
                vi.node = n.id;
                vi.message = "input has multiple drivers";
                issues.push(vi);
            }
        }
    }

    return issues;
}

fn bool has_errors(List{Validation_Issue}* issues) {
    for (sz i = 0; i < (sz)issues.size; i++) {
        if (issues.entries[i].severity == 0) return true;
    }
    return false;
}
