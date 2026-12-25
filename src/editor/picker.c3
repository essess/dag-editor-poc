module editor;

import graph;
import sim;
import raylib6::rl;
import std::core::mem;
import std::io;
import std::io::path;
import std::collections::list;
import std::core::string;

fn void picker_open(Editor* e, int mode, String dir) {
    picker_close(&e.picker);
    e.picker.mode = (Picker_Mode)mode;
    e.picker.dir = dir.copy(mem);
    e.picker.selected = -1;
    e.picker.scroll = 0;
    e.picker.save_name_len = 0;
    e.picker.save_name_buf[0] = 0;
    // default save name
    if ((Picker_Mode)mode == Picker_Mode.SAVE_GRAPH) {
        String def = "graph.json";
        for (sz i = 0; i < def.len && i < 127; i++) { e.picker.save_name_buf[i] = def[i]; }
        e.picker.save_name_len = (int)def.len;
        e.picker.save_name_buf[e.picker.save_name_len] = 0;
    }
    e.picker.entries.init(mem, 16);
    picker_refresh(&e.picker);
    e.status = "Picker opened";
}

fn void picker_close(File_Picker* p) {
    for (sz i = 0; i < (sz)p.entries.len(); i++) {
        Picker_Entry* en = &p.entries[i];
        if (en.name.len > 0) mem::free(en.name.ptr);
        if (en.full.len > 0) mem::free(en.full.ptr);
    }
    p.entries.clear();
    if (p.dir.len > 0) {
        mem::free(p.dir.ptr);
        p.dir = "";
    }
    p.mode = Picker_Mode.NONE;
    p.selected = -1;
    p.scroll = 0;
    p.status = "";
}

fn void picker_refresh(File_Picker* p) {
    // free old entries
    for (sz i = 0; i < (sz)p.entries.len(); i++) {
        Picker_Entry* en = &p.entries[i];
        if (en.name.len > 0) mem::free(en.name.ptr);
        if (en.full.len > 0) mem::free(en.full.ptr);
    }
    p.entries.clear();
    p.selected = -1;
    p.scroll = 0;

    if (p.dir.len == 0) {
        p.dir = ".".copy(mem);
    }

    PathList? list = path::ls(mem, (Path)p.dir);
    if (catch list) {
        p.status = "Cannot read dir";
        return;
    }

    // Collect dirs and files
    List{Picker_Entry} dirs;
    List{Picker_Entry} files;
    dirs.init(mem, 16);
    files.init(mem, 16);

    for (sz i = 0; i < (sz)list.len(); i++) {
        Path entry_path = list[i];
        String raw = ((String)entry_path).copy(mem);
        // basename (ls may return name or full path)
        String base = raw;
        for (sz j = 0; j < raw.len; j++) {
            if (raw[j] == '/') base = raw[j + 1..];
        }
        String name = base.copy(mem);
        mem::free(raw.ptr);
        if (name.len == 0) continue;
        if (name[0] == '.') { mem::free(name.ptr); continue; }

        String full = string::tformat("%s/%s", p.dir, name).copy(mem);
        bool isdir = path::is_dir((Path)full);

        if (isdir) {
            Picker_Entry pe;
            pe.name = name;
            pe.full = full;
            pe.is_dir = true;
            dirs.push(pe);
        } else {
            // filter by mode
            String lower = name.to_lower_copy(mem);
            bool keep = false;
            switch (p.mode) {
                case Picker_Mode.OPEN_GRAPH:
                case Picker_Mode.SAVE_GRAPH:
                    keep = lower.ends_with(".json");
                case Picker_Mode.OPEN_SCENARIO:
                    keep = lower.ends_with(".csv");
                default:
                    keep = true;
            }
            mem::free(lower.ptr);
            if (keep) {
                Picker_Entry pe;
                pe.name = name;
                pe.full = full;
                pe.is_dir = false;
                files.push(pe);
            } else {
                mem::free(name.ptr);
                mem::free(full.ptr);
            }
        }
    }
    list.free();

    // sort by name (simple insertion sort)
    // dirs
    for (sz i = 1; i < (sz)dirs.len(); i++) {
        Picker_Entry key = dirs[i];
        sz j = i;
        while (j > 0 && dirs[j-1].name.compare_to(key.name) > 0) {
            dirs[j] = dirs[j-1];
            j--;
        }
        dirs[j] = key;
    }
    for (sz i = 1; i < (sz)files.len(); i++) {
        Picker_Entry key = files[i];
        sz j = i;
        while (j > 0 && files[j-1].name.compare_to(key.name) > 0) {
            files[j] = files[j-1];
            j--;
        }
        files[j] = key;
    }

    // parent entry
    String parent = ((Path)p.dir).dirname();
    if (parent.len > 0 && parent != p.dir) {
        Picker_Entry pe;
        pe.name = "..".copy(mem);
        pe.full = parent.copy(mem);
        pe.is_dir = true;
        p.entries.push(pe);
    } else {
        // parent is a slice, not owned; do not free
    }

    // push dirs then files
    for (sz i = 0; i < (sz)dirs.len(); i++) {
        p.entries.push(dirs[i]);
    }
    for (sz i = 0; i < (sz)files.len(); i++) {
        p.entries.push(files[i]);
    }
    dirs.clear();
    files.clear();
}

fn void picker_up(File_Picker* p) {
    String parent = ((Path)p.dir).dirname();
    if (parent.len == 0 || parent == p.dir) {
        return;
    }
    mem::free(p.dir.ptr);
    p.dir = parent.copy(mem);
    picker_refresh(p);
}

fn void picker_activate(Editor* e, int idx) {
    if (idx < 0 || idx >= (int)e.picker.entries.len()) return;
    Picker_Entry* en = &e.picker.entries[idx];
    if (en.is_dir) {
        String new_dir = en.full.copy(mem);
        mem::free(e.picker.dir.ptr);
        e.picker.dir = new_dir;
        picker_refresh(&e.picker);
        return;
    }
    // file selected
    switch (e.picker.mode) {
        case Picker_Mode.OPEN_GRAPH:
            Graph ng = graph::load_json(en.full);
            if (ng.nodes.size > 0) {
                graph::delete_graph(&e.g);
                e.g = ng;
                e.s.g = &e.g;
                e.selected_node = 0;
                e.selected_link = -1;
                space_out_graph(&e.g, 1.6f);
                clear_scenario(e);
                graph_changed(e);
                e.status = "Loaded graph";
            } else {
                graph::delete_graph(&ng);
                e.status = "Load graph failed";
            }
            picker_close(&e.picker);
        case Picker_Mode.OPEN_SCENARIO:
            String err = load_scenario_csv(e, en.full);
            if (err.len > 0) {
                e.status = err;
            } else {
                e.status = "Loaded scenario";
            }
            picker_close(&e.picker);
        case Picker_Mode.SAVE_GRAPH:
            if (graph::save_json(&e.g, en.full)) {
                e.status = "Saved";
            } else {
                e.status = "Save failed";
            }
            picker_close(&e.picker);
        default:
    }
}

fn void picker_draw(Editor* e) {
    File_Picker* p = &e.picker;
    if (p.mode == Picker_Mode.NONE) return;

    int sw = rl::get_screen_width();
    int sh = rl::get_screen_height();
    int w = 760;
    int h = 520;
    int x = (sw - w) / 2;
    int y = (sh - h) / 2;
    if (x < 10) x = 10;
    if (y < 60) y = 60;

    rl::draw_rectangle(0, 0, sw, sh, (rl::RLColor){ 0, 0, 0, 120 });
    rl::draw_rectangle_rounded((rl::RLRectangle){ (float)x, (float)y, (float)w, (float)h }, 0.02f, 6, (rl::RLColor){ 34, 37, 45, 252 });
    rl::draw_rectangle_rounded_lines_ex((rl::RLRectangle){ (float)x, (float)y, (float)w, (float)h }, 0.02f, 6, 2, (rl::RLColor){ 100, 110, 130, 255 });

    String title = "File Picker";
    switch (p.mode) {
        case Picker_Mode.OPEN_GRAPH: title = "Open Graph (.json)";
        case Picker_Mode.SAVE_GRAPH: title = "Save Graph (.json)";
        case Picker_Mode.OPEN_SCENARIO: title = "Open Scenario (.csv)";
        default:
    }
    rl::draw_text((ZString)title.ptr, x+16, y+14, 24, (rl::RLColor){ 240, 240, 245, 255 });
    rl::draw_text((ZString)p.dir.ptr, x+16, y+46, 18, (rl::RLColor){ 170, 180, 195, 255 });

    // buttons
    int bx = x + w - 320;
    int by = y + 10;
    if (button(bx, by, 90, 30, "Up")) { picker_up(p); }
    bx += 98;
    if (button(bx, by, 100, 30, "Refresh")) { picker_refresh(p); }
    bx += 108;
    if (button(bx, by, 90, 30, "Cancel")) { picker_close(p); return; }

    // list area
    int list_y = y + 80;
    int list_h = h - 140;
    int item_h = 28;
    int visible = list_h / item_h;
    if (visible < 1) visible = 1;

    // scroll
    float wheel = rl::get_mouse_wheel_move();
    rl::RLVector2 mouse = rl::get_mouse_position();
    rl::RLRectangle list_rect = { (float)(x+10), (float)list_y, (float)(w-20), (float)list_h };
    if (rl::check_collision_point_rec(mouse, list_rect)) {
        if (wheel > 0) p.scroll -= 2;
        if (wheel < 0) p.scroll += 2;
    }
    int max_scroll = (int)p.entries.len() - visible;
    if (max_scroll < 0) max_scroll = 0;
    if (p.scroll < 0) p.scroll = 0;
    if (p.scroll > max_scroll) p.scroll = max_scroll;

    // draw entries
    for (int i = 0; i < visible; i++) {
        int idx = p.scroll + i;
        if (idx >= (int)p.entries.len()) break;
        Picker_Entry* en = &p.entries[idx];
        int iy = list_y + i * item_h;
        rl::RLRectangle r = { (float)(x+12), (float)iy, (float)(w-24), (float)(item_h-2) };
        bool hover = rl::check_collision_point_rec(mouse, r);
        bool selected = (idx == p.selected);
        if (selected) {
            rl::draw_rectangle_rounded(r, 0.2f, 4, (rl::RLColor){ 70, 95, 140, 255 });
        } else if (hover) {
            rl::draw_rectangle_rounded(r, 0.2f, 4, (rl::RLColor){ 55, 60, 75, 255 });
        }
        String prefix = en.is_dir ? "[DIR] " : "      ";
        rl::RLColor color = en.is_dir ? (rl::RLColor){ 255, 220, 140, 255 } : (rl::RLColor){ 225, 228, 235, 255 };
        rl::draw_text((ZString)en.name.ptr, x+20, iy+4, 20, color);

        // click handling
        if (rl::is_mouse_button_pressed((RLMouseButton)0) && hover) {
            if (p.selected == idx) {
                picker_activate(e, idx);
                return;
            }
            p.selected = idx;
            // In save mode, populate filename from selected file
            if (p.mode == Picker_Mode.SAVE_GRAPH && !en.is_dir) {
                p.save_name_len = 0;
                for (sz k = 0; k < en.name.len && k < 120; k++) {
                    p.save_name_buf[k] = en.name[k];
                    p.save_name_len++;
                }
                p.save_name_buf[p.save_name_len] = 0;
            }
        }
    }

    // save-name input (Save mode)
    if (p.mode == Picker_Mode.SAVE_GRAPH) {
        rl::draw_text("Name:", x+16, y+h-74, 18, (rl::RLColor){ 200, 205, 215, 255 });
        rl::RLRectangle name_box = { (float)(x+76), (float)(y+h-78), (float)(w-220), 28.0f };
        rl::draw_rectangle_rec(name_box, (rl::RLColor){ 45, 48, 58, 255 });
        rl::draw_rectangle_lines_ex(name_box, 1, (rl::RLColor){ 110, 120, 140, 255 });
        rl::draw_text((ZString)&p.save_name_buf[0], x+82, y+h-73, 18, (rl::RLColor){ 235, 235, 240, 255 });

        // text input
        int ch = rl::get_char_pressed();
        while (ch > 0) {
            if (ch >= 32 && ch < 127 && p.save_name_len < 120) {
                p.save_name_buf[p.save_name_len] = (char)ch;
                p.save_name_len += 1;
                p.save_name_buf[p.save_name_len] = 0;
            }
            ch = rl::get_char_pressed();
        }
        if (rl::is_key_pressed((RLKeyboardKey)259) && p.save_name_len > 0) { // backspace
            p.save_name_len -= 1;
            p.save_name_buf[p.save_name_len] = 0;
        }

        if (button(x+16, y+h-44, 100, 30, "Save")) {
            if (p.save_name_len > 0) {
                // build full path
                String name = ((ZString)&p.save_name_buf[0]).str_view();
                String full = string::tformat("%s/%s", p.dir, name);
                // if name already contains path sep, just use it
                if (name.contains("/")) full = name;
                if (graph::save_json(&e.g, full)) {
                    e.status = "Saved";
                } else {
                    e.status = "Save failed";
                }
                picker_close(p);
                return;
            }
        }
    } else {
        if (button(x+16, y+h-44, 100, 30, "Open")) {
            if (p.selected >= 0) { picker_activate(e, p.selected); return; }
        }
    }
    rl::draw_text((ZString)p.status.ptr, x+130, y+h-38, 18, (rl::RLColor){ 255, 160, 120, 255 });

    if (rl::is_key_pressed((RLKeyboardKey)27)) {
        picker_close(p);
    }
}