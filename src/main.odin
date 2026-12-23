package main

import "core:fmt"
import "core:os"
import rl "vendor:raylib"

import "editor"
import "graph"
import "sim"
import "vmwrap"

main :: proc() {
    fmt.println("DAG editor POC - M5")
    fmt.println("C VM ping:", vmwrap.dgb_ping())

    rl.SetConfigFlags({.WINDOW_RESIZABLE, .MSAA_4X_HINT})
    rl.InitWindow(1600, 900, "DAG Editor POC")
    rl.SetTargetFPS(60)

    e := editor.make_editor()
    defer editor.destroy_editor(e)

    // CLI: <graph.json> [scenario.csv]
    args := os.args
    if len(args) > 1 {
        ng, ok := graph.load_json(args[1])
        if ok {
            graph.delete_graph(&e.g)
            e.g = ng
            e.s.g = &e.g
            sim.reset(&e.s)
            e.status = fmt.tprintf("Loaded graph: %s", args[1])
        } else {
            graph.delete_graph(&ng)
            e.status = fmt.tprintf("Failed to load graph: %s", args[1])
        }
    }
    if len(args) > 2 {
        if err := editor.load_scenario_csv(e, args[2]); err != "" {
            e.status = fmt.tprintf("Scenario load failed: %s", err)
        } else {
            e.status = fmt.tprintf("Loaded scenario: %s", args[2])
        }
    }

    for !rl.WindowShouldClose() {
        editor.update(e)

        rl.BeginDrawing()
        rl.ClearBackground(rl.Color{30, 32, 38, 255})

        rl.BeginMode2D(e.camera)
        editor.draw_world(e)
        rl.EndMode2D()

        editor.draw_ui(e)
        rl.EndDrawing()
    }

    rl.CloseWindow()
}
