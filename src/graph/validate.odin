package graph

import "core:fmt"

Validation_Severity :: enum {
    Error,
    Warning,
}

Validation_Issue :: struct {
    severity: Validation_Severity,
    node:     Node_Id,
    message:  string,
}

validate :: proc(g: ^Graph, allocator := context.allocator) -> [dynamic]Validation_Issue {
    issues: [dynamic]Validation_Issue
    issues.allocator = allocator

    // Duplicate node IDs (should not happen, but cheap check).
    for i in 0 ..< len(g.nodes) {
        for j in i + 1 ..< len(g.nodes) {
            if g.nodes[i].id == g.nodes[j].id {
                append(&issues, Validation_Issue{.Error, g.nodes[i].id, "duplicate node id"})
            }
        }
    }

    // Link validity.
    for l in g.links {
        src := find_node(g, l.from_node)
        dst := find_node(g, l.to_node)
        if src == nil {
            append(&issues, Validation_Issue{.Error, l.to_node, "link source node missing"})
            continue
        }
        if dst == nil {
            append(&issues, Validation_Issue{.Error, l.from_node, "link destination node missing"})
            continue
        }
        sp := find_port(src, l.from_port)
        dp := find_port(dst, l.to_port)
        if sp == nil {
            append(&issues, Validation_Issue{.Error, src.id, "link source port missing"})
            continue
        }
        if dp == nil {
            append(&issues, Validation_Issue{.Error, dst.id, "link destination port missing"})
            continue
        }
        if sp.kind != dp.kind {
            append(&issues, Validation_Issue{.Error, dst.id, fmt.tprintf("type mismatch: %v -> %v", sp.kind, dp.kind)})
        }
        // Ensure direction.
        from_is_out := false
        for p in src.outputs { if p.id == l.from_port { from_is_out = true; break } }
        to_is_in := false
        for p in dst.inputs { if p.id == l.to_port { to_is_in = true; break } }
        if !from_is_out {
            append(&issues, Validation_Issue{.Error, src.id, "link source is not an output port"})
        }
        if !to_is_in {
            append(&issues, Validation_Issue{.Error, dst.id, "link destination is not an input port"})
        }
    }

    // Single driver per input.
    for &n in g.nodes {
        for p in n.inputs {
            count := 0
            for l in g.links {
                if l.to_node == n.id && l.to_port == p.id {
                    count += 1
                }
            }
            if count > 1 {
                append(&issues, Validation_Issue{.Error, n.id, fmt.tprintf("input '%s' has multiple drivers", p.name)})
            }
        }
    }

    // Cycle check via topo sort.
    order, ok := topo_sort(g, context.temp_allocator)
    if !ok {
        append(&issues, Validation_Issue{.Error, 0, "graph contains a cycle"})
    }
    _ = order

    // Warnings: unconnected inputs (except Const/Input which have none or are sources).
    for &n in g.nodes {
        if n.kind == .Const || n.kind == .Input { continue }
        for p in n.inputs {
            if !has_link_to_input(g, n.id, p.id) {
                // Clamp has param defaults for lo/hi - still warn but not fatal.
                append(&issues, Validation_Issue{.Warning, n.id, fmt.tprintf("input '%s' is not connected (will use default)", p.name)})
            }
        }
    }

    return issues
}

has_errors :: proc(issues: []Validation_Issue) -> bool {
    for i in issues {
        if i.severity == .Error { return true }
    }
    return false
}
