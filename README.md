# TurnFighter: M0 tech test

Godot 4.8 (GDScript). Goal of M0: prove that a low-poly world plus a detailed
aircraft runs well on Windows and on an Android tablet before any content work.

Everything is built in code from primitive meshes, so there are no art assets yet.
Blender models (.glb) replace the placeholders later.

## What's in it

- Low-poly island world: flat-shaded terrain (~18k tris), water, 1,500 trees and
  clouds drawn with MultiMesh (1 draw call each), 12 rings to fly through.
- Placeholder aircraft from separate parts with 3 paint channels (primary,
  secondary, trim), the same idea the hangar will use.
- Arcade flight, tuned for kids: always moves forward, banking turns, self-levels
  when you let go, bounces off the ground instead of crashing, soft map edge.
- Performance HUD: FPS, frame time, draw calls, triangles, objects, VRAM,
  resolution and render scale, renderer, GPU name.
- Test buttons: aircraft detail (Low ~1k / Flight ~10k / Hangar ~54k tris),
  +5 AI planes, render scale (100/85/70/50%), paint, reset, 30 s benchmark,
  switch renderer (Mobile <-> Compatibility, restarts the game).

## Controls

| Action | Keyboard | Gamepad | Tablet |
|---|---|---|---|
| Pitch | W/S or Up/Down | Left stick | Left joystick |
| Roll (turn) | A/D or Left/Right | Left stick | Left joystick |
| Rudder | Q/E | Right stick | - |
| Faster / slower | Shift or Space / Ctrl or C | RT / LT | FASTER / SLOWER |
| Reset | R | Back | Reset button |
| Hide HUD | F1 or H | Start | - |

## Run it

1. Install Godot 4.8 (free): https://godotengine.org/download (standard build, not .NET).
2. Open Godot, Import, pick `project.godot` in this folder, then press Play (F5).

## M0 test plan (fill in the table)

Run each line on the real device. Press "Benchmark 30 s" and wait; the plane flies a
fixed route so runs are comparable. Results are added to `benchmark_log.txt` in the
app's user folder (Godot: Project > Open User Data Folder).

| Device | Renderer | Detail | AI planes | Scale | Avg FPS | 1% low |
|---|---|---|---|---|---|---|
| Tablet | Mobile | Flight | 0 | 100% | | |
| Tablet | Mobile | Flight | 10 | 100% | | |
| Tablet | Mobile | Hangar | 0 | 100% | | |
| Tablet | Compatibility | Flight | 10 | 100% | | |
| Tablet | best of above | Flight | 10 | 70% | | |
| Windows PC | Mobile | Hangar | 20 | 100% | | |

Pass rule from the plan: tablet 1% low >= 30 FPS with Flight detail and 10 AI
planes; Windows >= 60 FPS. If the tablet fails, try 70% scale before cutting detail.

Command-line shortcut (Windows build):
`TurnFighter.exe -- --detail=1 --ai=10 --scale=1.0 --autobench` runs the benchmark
and quits.

## Export

- **Windows:** Project > Export > Windows > Export Project. Needs the free export
  templates (Godot offers to download them).
- **Android:** needs Android Studio's SDK (free) and a JDK 17+. In Godot:
  Editor Settings > Export > Android, set the SDK path. Then Project > Export > Android.
  With the tablet plugged in (USB debugging on), the Android icon in the top-right
  of the editor installs and runs it in one click ("Remote Debug").

Package name is `com.brosyl.turnfighter` (change in the Android preset if needed).
Never commit `.keystore` files; `.gitignore` blocks them.

## Layout

```
project.godot          settings (Mobile renderer, Compatibility fallback, landscape)
export_presets.cfg     Windows x86_64 + Android arm64
scenes/main.tscn       entry scene (just runs scripts/main.gd)
scripts/settings.gd    autoload: input map, renderer switch, test options, log
scripts/main.gd        builds the game, camera, stress-test options, autopilot
scripts/world.gd       terrain, water, trees, clouds, rings
scripts/aircraft_model.gd   placeholder plane + paint API + triangle count
scripts/plane_controller.gd arcade flight model (all feel values exported)
scripts/ai_plane.gd    circling stand-in enemies for load testing
scripts/hud.gd         performance HUD, buttons, benchmark, touch controls
scripts/touch_stick.gd / touch_button.gd   multi-touch controls
```
