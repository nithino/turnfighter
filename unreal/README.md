# TurnFighter in Unreal Engine

A first flyable Unreal version, next to the Godot game (which stays as it is). It needs
Unreal Engine 5.9 on Windows.

**Not yet compiled or run in Unreal.** It was written on a machine that cannot install
Unreal, so expect to fix some errors on the first build. What has been tested is listed below.

## What is in it

- All 23 planes with their moving parts, flown by the same flight model as the Godot game
- Mouse steering: the plane turns toward the white circle. Keys and gamepad still work
- Wind and gusts (new; the Godot game has still air)
- Real-time sun, sky, volumetric clouds, fog and Lumen lighting
- Sea with moving waves, and land with grass, rock, sand and snow, drawn by shaders
- Aircraft paint with panel lines, rivets and grime
- The island, airfield and 5,000 trees from the Godot game
- Chase, cockpit and orbit cameras, a simple HUD, five graphics quality levels (F4)

Not ported yet: guns, bombs, ships, silos, bunkers, the carrier, birds, sound, the live
cockpit gauges, painted markings with textures or lettering, menus, touch controls.

## Set up a Windows PC (all free)

1. Install the Epic Games Launcher, then Unreal Engine **5.9** from Unreal Engine > Library.
2. Get this repository onto the PC.
3. Install Visual Studio **2026** Community. In the Visual Studio Installer choose
   More > Import configuration and pick `unreal/TurnFighterUE/.vsconfig`: it ticks the right
   workloads and the 14.50 compiler (Unreal 5.9 does not support 14.51).
4. Double-click `unreal/Unreal-TurnFighter.bat`. It
   compiles the game and opens the editor.
5. Wait until the materials are made (Output Log: "TurnFighter: 6 materials made"), then press Play.

`Unreal-TurnFighter.bat play` runs the game in its own window.
`Unreal-TurnFighter.bat package` makes a stand-alone build in `unreal/Packaged`.

`Unreal-TurnFighter.bat light` runs it on a PC without a graphics card.

Epic recommends 32 GB of RAM and a graphics card with 8 GB of memory. That is advice, not a
hard limit. Lumen needs an RTX 2000, RX 6000 or Arc card or newer. With graphics built into
the processor the game starts in Light: no Lumen, no volumetric clouds, simpler shadows, 60%
resolution. Its speed on such a PC has not been measured.

## Controls

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
| Steer | Move the mouse (X: on / off) | Left stick |
| Fly by hand | W A S D or arrows, Q / E rudder | Sticks |
| Throttle | Shift / Ctrl | RT / LT |
| Gear, flaps, brakes | G, F / V, B | Y, D-pad, B |
| Look around, zoom | Hold right mouse, wheel | - |
| Camera, next plane | C, M (Alt+M: previous) | Right stick click, - |
| Runway / in the air | R / T | - |
| Canopy, hook, graphics, help | O, K, F4, H | - |

`MouseSteerSpeed` in `Config/DefaultGame.ini` sets the mouse sensitivity.

## How it is built

- `Source/TurnFighterUE/Core/`: flight model, mouse steering, model and terrain loaders.
  Plain C++ with no Unreal headers, in the Godot game's axes and metres.
- `Source/TurnFighterUE/TF*.cpp`: the Unreal side (world, plane, camera, HUD). There is no
  map or Blueprint; everything is created in C++.
- `Content/Python/tf_materials.py`: makes the materials when the editor opens.
- `Content/Data/`: planes, specs and terrain exported from the Godot game. After changing a
  plane in Godot, refresh them from the repository root:

  `godot --headless --path . --fixed-fps 120 -- --test-script=res://tools/unreal/export_unreal.gd`

## Tests

`unreal/tests/run.sh` needs only a C++ compiler. It replays five flights recorded in the
Godot game, compares moving parts, and flies every plane with the mouse steering in wind.
