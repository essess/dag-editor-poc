package editor

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import rl "vendor:raylib"

import "../graph"
import "../sim"

Picker_Mode :: enum {
    None,
    Open_Graph,
    Open_Scenario,
    Save_Graph,
}

Picker_Entry :: struct {
    name:    string,
    full:    string,
    is_dir:  bool,
}

File_Picker :: struct {
    mode: Picker_Mode,
    dir:  string,
    entries: [dynamic]Picker_Entry,
    selected: int,
    scroll: int,
    status: string,
}

picker_open :: proc(e: ^Editor, mode: Picker_Mode, dir: string) {
    picker_close(&e.picker)
    e.picker.mode = mode
    e.picker.dir = strings.clone(dir)
    e.picker.selected = -1
    e.picker.scroll = 0
    picker_refresh(&e.picker)
}

picker_close :: proc(p: ^File_Picker) {
    for &en in p.entries {
        delete(en.name)
        delete(en.full)
    }
    clear(&p.entries)
    if p.dir != "" { delete(p.dir); p.dir = "" }
    p.mode = .None
    p.selected = -1
    p.scroll = 0
    p.status = ""
}

picker_refresh :: proc(p: ^File_Picker) {
    for &en in p.entries {
        delete(en.name)
        delete(en.full)
    }
    clear(&p.entries)
    p.selected = -1
    p.scroll = 0

    if p.dir == "" { p.dir = strings.clone(".") }

    fis, err := os.read_all_directory_by_path(p.dir, context.temp_allocator)
    if err != nil {
        p.status = fmt.tprintf("Cannot read dir: %v", err)
        return
    }

    // dirs first, then files
    dirs := make([dynamic]Picker_Entry, context.temp_allocator)
    files := make([dynamic]Picker_Entry, context.temp_allocator)

    for fi in fis {
        name := fi.name
        full := fi.fullpath
        if name == "" { continue }
        if strings.has_prefix(name, ".") { continue }

        if fi.type == .Directory {
            append(&dirs, Picker_Entry{name=strings.clone(name), full=strings.clone(full), is_dir=true})
        } else {
            // filter by mode
            lower := strings.to_lower(name, context.temp_allocator)
            keep := false
            switch p.mode {
            case .Open_Graph, .Save_Graph:
                keep = strings.has_suffix(lower, ".json")
            case .Open_Scenario:
                keep = strings.has_suffix(lower, ".csv")
            case .None:
                keep = true
            }
            if keep {
                append(&files, Picker_Entry{name=strings.clone(name), full=strings.clone(full), is_dir=false})
            }
        }
    }

    // sort by name
    slice.sort_by(dirs[:], proc(a,b: Picker_Entry) -> bool { return a.name < b.name })
    slice.sort_by(files[:], proc(a,b: Picker_Entry) -> bool { return a.name < b.name })

    // add parent
    parent := filepath.dir(p.dir)
    if parent != "" && parent != p.dir {
        append(&p.entries, Picker_Entry{name=strings.clone(".."), full=strings.clone(parent), is_dir=true})
    }

    for d in dirs { append(&p.entries, d) }
    for f in files { append(&p.entries, f) }
}

picker_up :: proc(p: ^File_Picker) {
    parent := filepath.dir(p.dir)
    if parent == "" || parent == p.dir { return }
    delete(p.dir)
    p.dir = strings.clone(parent)
    picker_refresh(p)
}

picker_activate :: proc(e: ^Editor, idx: int) {
    if idx < 0 || idx >= len(e.picker.entries) { return }
    en := e.picker.entries[idx]
    if en.is_dir {
        new_dir := strings.clone(en.full)
        delete(e.picker.dir)
        e.picker.dir = new_dir
        picker_refresh(&e.picker)
        return
    }
    // file selected
    switch e.picker.mode {
    case .Open_Graph:
        ng, ok := graph.load_json(en.full)
        if ok {
            graph.delete_graph(&e.g)
            e.g = ng
            e.s.g = &e.g
            e.selected_node = 0
            e.selected_link = -1
            sim.reset(&e.s)
            e.status = fmt.tprintf("Loaded graph: %s", en.full)
        } else {
            graph.delete_graph(&ng)
            e.status = fmt.tprintf("Load graph failed: %s", en.full)
        }
        picker_close(&e.picker)
    case .Open_Scenario:
        if err := load_scenario_csv(e, en.full); err != "" {
            e.status = fmt.tprintf("CSV load failed: %s", err)
        } else {
            e.status = fmt.tprintf("Loaded scenario: %s (%d rows)", en.full, len(e.scenario.rows))
        }
        picker_close(&e.picker)
    case .Save_Graph:
        if graph.save_json(&e.g, en.full) {
            e.status = fmt.tprintf("Saved: %s", en.full)
        } else {
            e.status = "Save failed"
        }
        picker_close(&e.picker)
    case .None:
    }
}

picker_draw :: proc(e: ^Editor) {
    p := &e.picker
    if p.mode == .None { return }

    sw := rl.GetScreenWidth()
    sh := rl.GetScreenHeight()
    w: i32 = 760
    h: i32 = 520
    x: i32 = (sw - w) / 2
    y: i32 = (sh - h) / 2
    if x < 10 { x = 10 }
    if y < 60 { y = 60 }

    // modal background
    rl.DrawRectangle(0, 0, sw, sh, rl.Color{0, 0, 0, 120})
    rl.DrawRectangleRounded(rl.Rectangle{f32(x), f32(y), f32(w), f32(h)}, 0.02, 6, rl.Color{34, 37, 45, 252})
    rl.DrawRectangleRoundedLinesEx(rl.Rectangle{f32(x), f32(y), f32(w), f32(h)}, 0.02, 6, 2, rl.Color{100, 110, 130, 255})

    title := "File Picker"
    switch p.mode {
    case .Open_Graph: title = "Open Graph (.json)"
    case .Open_Scenario: title = "Open Scenario (.csv)"
    case .Save_Graph: title = "Save Graph (.json)"
    case .None:
    }
    rl.DrawText(fmt.ctprintf("%s", title), x+16, y+14, 24, rl.Color{240,240,245,255})
    rl.DrawText(fmt.ctprintf("Dir: %s", p.dir), x+16, y+46, 18, rl.Color{170,180,195,255})

    // buttons
    bx := x + w - 320
    by := y + 10
    if button(bx, by, 90, 30, "Up") { picker_up(p) }
    bx += 98
    if button(bx, by, 100, 30, "Refresh") { picker_refresh(p) }
    bx += 108
    if button(bx, by, 90, 30, "Cancel") { picker_close(p); return }

    // list area
    list_y := y + 80
    list_h := h - 140
    item_h: i32 = 28
    visible := int(list_h / item_h)
    if visible < 1 { visible = 1 }

    // scroll
    wheel := rl.GetMouseWheelMove()
    mouse := rl.GetMousePosition()
    list_rect := rl.Rectangle{f32(x+10), f32(list_y), f32(w-20), f32(list_h)}
    if rl.CheckCollisionPointRec(mouse, list_rect) {
        if wheel > 0 { p.scroll -= 2 }
        if wheel < 0 { p.scroll += 2 }
    }
    max_scroll := max(0, len(p.entries) - visible)
    p.scroll = clamp(p.scroll, 0, max_scroll)

    // draw entries
    for i in 0..<visible {
        idx := p.scroll + i
        if idx >= len(p.entries) { break }
        en := p.entries[idx]
        iy := list_y + i32(i)*item_h
        r := rl.Rectangle{f32(x+12), f32(iy), f32(w-24), f32(item_h-2)}
        hover := rl.CheckCollisionPointRec(mouse, r)
        selected := idx == p.selected
        if selected {
            rl.DrawRectangleRounded(r, 0.2, 4, rl.Color{70, 95, 140, 255})
        } else if hover {
            rl.DrawRectangleRounded(r, 0.2, 4, rl.Color{55, 60, 75, 255})
        }
        prefix := en.is_dir ? "[DIR] " : "      "
        color := en.is_dir ? rl.Color{255, 220, 140, 255} : rl.Color{225, 228, 235, 255}
        rl.DrawText(fmt.ctprintf("%s%s", prefix, en.name), i32(r.x+8), i32(r.y+4), 20, color)

        if hover && rl.IsMouseButtonPressed(.LEFT) {
            p.selected = idx
        }
        if hover && rl.IsMouseButtonReleased(.LEFT) && p.selected == idx {
            // single click selects; double-click not tracked - use Open button
        }
        // double click to open
        if hover && rl.IsMouseButtonPressed(.LEFT) && rl.IsMouseButtonPressed(.LEFT) {
            // handled below by open button / double click approximation
        }
    }

    // detect double click manually
    if rl.IsMouseButtonPressed(.LEFT) && rl.CheckCollisionPointRec(mouse, list_rect) {
        // if clicked same selected entry, activate (simple double-click-ish: use click count via timing not avail; use selected+click)
        // easier: select on click, open on Open button or Enter. also activate on second click when already selected.
    }

    // handle click selection/activation
    if rl.IsMouseButtonPressed(.LEFT) && rl.CheckCollisionPointRec(mouse, list_rect) {
        rel_y := int((mouse.y - f32(list_y)) / f32(item_h))
        idx := p.scroll + rel_y
        if idx >= 0 && idx < len(p.entries) {
            if p.selected == idx {
                picker_activate(e, idx)
                return
            }
            p.selected = idx
        }
    }

    // bottom buttons
    if button(x+16, y+h-44, 100, 30, "Open") {
        if p.selected >= 0 { picker_activate(e, p.selected); return }
    }
    rl.DrawText(fmt.ctprintf("%s", p.status), x+130, y+h-38, 18, rl.Color{255, 160, 120, 255})

    // close on ESC
    if rl.IsKeyPressed(.ESCAPE) {
        picker_close(p)
    }
}
