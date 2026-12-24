# TurnFighter: M1 realistic flight + carrier (PC first)

Godot 4.8 (GDScript). Windows PC is the first target. Realistic flying for ages 10+,
free planes, personal use. Multiplayer and more worlds come later; the code is split
so they can be added without rewriting the flight model.

Everything is still built in code (no art files). Blender models (.glb) replace the
placeholder aircraft later; `aircraft_model.gd` lists the parts and paint channels a
model needs.

## What's in M1

- **Flight model** (`aircraft.gd`): lift with a real stall (wing drop, spins possible),
  parasite + induced drag, ground effect, gear and flap drag, propeller thrust from
  engine power (weaker at altitude), fuel burn, landing-gear springs with tyre grip,
  brakes and nose-wheel steering, crashes (ground, water, belly landing, hard landing).
  Optional auto-rudder assist (menu).
- **Aircraft "Kestrel T-1"** (see "High-detail aircraft" below for v0.3): shaped
  fuselage, airfoil wings, moving ailerons, flaps (4 notches), elevators and rudder,
  sliding bubble canopy, pilot with helmet, visor and harness, retracting tricycle gear
  with working suspension and spinning wheels, 3-blade propeller with blur disc,
  exhaust stacks, belly scoop, antenna, pitot tube, nav/strobe/beacon lights.
- **Airfield**: 1.3 km runway 36/18 with markings and approach lights, taxiway, apron,
  hangars, tower, windsock. 8 x 8 km island terrain, 12-ring course.
- **Camera**: chase, cockpit and orbit views (C). Hold the right mouse button and move
  the mouse to look around; wheel zooms.
- **Instruments**: analog airspeed (with flap/green/yellow arcs and red line), attitude
  indicator, 3-hand altimeter, heading indicator, vertical speed, turn coordinator with
  slip ball, RPM, fuel, gear lights, flaps, trim and G. Plus a green HUD (tapes,
  heading, pitch ladder and flight-path marker in cockpit view) and warnings
  (stall, pull up, gear, overspeed, flap speed, low fuel).
- Landing rating on touchdown, auto-refuel when stopped with the throttle closed.

## High-detail aircraft (v0.3)

The Kestrel T-1 is rebuilt as a high-detail model, still made entirely in code (no art files,
nothing to buy). Detail presets in the menu: Low ~17k, Normal ~39k, High ~84k (default),
Ultra ~188k triangles. Big parts get automatic LODs (they drop triangles when small on
screen) and parts that share a material are merged, so the plane draws with ~110 meshes
instead of ~380.

- **Surface** (`shaders/aircraft_paint.gdshader`): recessed panel lines, domed rivet rows,
  airflow grime streaks, oily belly, exhaust soot behind the stacks, worn paint on leading
  edges, non-slip walkways on the wing roots. Paint colours still change with `set_paint()`.
- **Cockpit** (`scripts/aircraft_cockpit.gd`): real opening in the fuselage, tub with frames
  and stringers, floor, bucket seat with cushions and headrest, **live 3D instrument panel**
  (the gauges are drawn into the panel, with bezels, screws and glass), glare shield, compass,
  switches, throttle quadrant, trim wheel, radios, circuit breakers, stick and rudder pedals.
  In cockpit view the 2D gauge strip hides automatically and the camera looks slightly down
  at the panel.
- **Pilot**: helmet with visor and housing, ear cups, oxygen mask and hose, flight suit,
  life vest, harness, gloves, boots, knee board.
- **Exterior**: wing root fillets, fishtail exhausts, cowl flaps, carb scoop, cowl fasteners,
  spinner backplate and blade cuffs, oil cooler, treaded tyres, hubs with bolts, brake discs
  and callipers, oleos with torque links, drag braces and actuators, gear doors, nose-gear
  clamshell doors, wheel wells, landing light (real spotlight), nav lights with lenses,
  strobes, two beacons, blade antennas, GPS, fuel caps, formation lights, step, static wicks,
  trim tabs, canopy with A-pillars, three bows, mirror and handles, registration letters,
  roundels (decals: Forward+/Mobile only), NO STEP and RESCUE stencils.

**Animated:** ailerons, elevators, rudder, flaps, elevator trim tabs, gear sequence (doors
open first, then legs swing), suspension, wheel spin, nose-wheel steering, sliding canopy,
tailhook, cowl flaps (open at low speed / high power), propeller and blur disc, exhaust glow
with power, landing light with gear down, beacons and strobes, live gauges, stick, pedals,
throttle and trim wheel, pilot's arms and legs following the controls (two-bone IK), head
looking into turns, breathing, G pushing the pilot down, engine vibration (rough at idle) and
stall buffet.

Not possible in code alone (needs Blender + texture baking): sculpted cloth folds, baked
ambient occlusion, painted textures and true wing flex. The Blender pipeline in the plan
covers those.

Check the model from all angles: `godot --path . -- --test-script=res://tools/model_shots.gd --shots=/tmp/shots`

## Sea, carrier and wildlife (M1.1)

- **Open sea**: the island coast now slopes into the sea; the water reaches past the
  horizon.
- **Aircraft carrier** (`carrier.gd`): 285 m ship sailing a racetrack north of the island at
  23 kt (long straight legs, slow turns). Flight deck with markings, 4 arresting wires,
  lifts, catapult tracks, island with bridge and turning radar, wake, 2 parked planes.
  The deck is a real moving surface: wheels grip it, parked planes ride with it, and
  you get the ship's speed as wind over the deck.
- **Tailhook** (K): drops from under the tail. Catch a wire and the plane stops in about
  50-70 m; the wire number is shown (wire 3 is the target). Miss and you must go around
  (bolter). Hitting the stern (ramp strike) or the island is a crash.
- **Start on the deck** (Y) or **carrier approach** (J): lined up 1.8 km behind the ship
  with gear, flaps and hook down.
- **Birds** (`wildlife.gd`): 9 flocks wandering over the hills and gulls circling the
  carrier, with flapping wings done in a shader. Flying through one gives "Bird strike!".
- **Fish**: schools swimming in the shallow water round the coast; now and then one jumps.
  Birds and fish are 2 draw calls in total.

**Carrier landing tips:** no flare. Hold about 80 kt, aim a little past the stern and
let the plane fly onto the deck at 400-700 ft/min; the hook catches a wire. If it doesn't,
full power and climb away. Raise the hook (K) after stopping to free the wire.

## Targets: ships, missile silos and bunkers (M1.2)

Hold **Space** (gamepad RB, touch FIRE) to fire the guns. Planes fire from the gun
positions in their spec (`"guns"` array); planes without one get two wing machine guns
that meet 300 m ahead. Tracers, sparks, splashes and explosions are all particles.

- **Warships** (`combat/ship.gd`): 2 destroyers (110 m, 90 hits) and 4 patrol boats
  (34 m, 30 hits) circle the sea round the island. Their AA guns fire red tracers at
  you (only a warning for now: your plane can't be damaged yet). Sunk ships burn, roll
  over and sink; a new one appears after 2.5 minutes.
- **Missile silos** (`combat/silo.gd`): 4 on the island. Armoured (bullets do 20%),
  but every minute or so, when you are within 4.5 km, the hatch opens and a missile
  launches into the sky. Shoot it while the hatch is open (double damage), or bomb it.
- **Bunkers** (`combat/bunker.gd`): 3 to capture, one beside the north end of the
  runway. Shoot the gun on the roof, then fly below 80 m inside the red ring for 12 s,
  or land and stop inside it (4 s). The flag turns blue and the ring green.
- Top-left: score, the nearest target with its distance and heading, capture progress.
  Red diamonds mark targets, yellow "CAPTURE" marks a bunker ready to take.
  **N** puts every target back.

**Damage interface** (`damage.gd`, for bombs, rockets and missiles): anything in group
`damageable` has `take_damage(amount, hit_pos, source, kind)`. Call
`Damage.explode_at(get_tree(), pos, radius, damage, source)` for a blast, or
`Damage.raycast(get_tree(), a, b)` for a hit test. New target types extend
`combat/target.gd` (hit boxes, hit points, armour, marker, respawn).

## Controls

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
| Steer: the plane turns toward the white circle | Move the mouse (X: on / off) | - |
| Pitch | W / S or Up / Down | Left stick |
| Roll | A / D or Left / Right | Left stick |
| Rudder / nose-wheel steering | Q / E | Right stick |
| Throttle | Shift / Ctrl (or + / -) | RT / LT |
| Brakes (hold) | B | B |
| Gear | G | Y |
| Flaps down / up | F / V | D-pad down / up |
| Elevator trim | [ / ] | D-pad left / right |
| Canopy | O | - |
| Tailhook | K | X |
| Fire guns | Space (hold) | RB |
| Put all targets back | N | - |
| Start on carrier / carrier approach | Y / J | - |
| Look around | Hold right mouse + move | - |
| Zoom / reset view | Wheel / middle click | - |
| Camera view | C | Right stick click |
| Restart on runway / in the air | R / T | Back / - |
| Menu / pause | Esc / P | Start |
| HUD / instruments / units / FPS / performance | H / I / U / F2 / F3 | - |

**First flight:** you start on runway 36 with the brakes on. Tap B to release them, hold
Shift for full throttle, keep straight with Q/E, pull back gently (S) at about 85 kt,
then G (gear up) and V (flaps up) once climbing. To land: about 110 kt, gear down,
full flaps (F three times), fly the approach at 85-90 kt and raise the nose just before
the wheels touch.

## Unreal Engine version

A first Unreal Engine 5.9 version for Windows is in `unreal/`; see `unreal/README.md`.

## Run it

1. Install Godot 4.8 (free): https://godotengine.org/download (standard build, not .NET).
2. Open Godot, Import, pick `project.godot` in this folder, then press Play (F5).

Command-line options (Windows build): `TurnFighter.exe -- --air --detail=2 --traffic=10 --scale=0.85`

Renderer: Forward+ on PC (better lighting and shadows); Android still uses Mobile.
If an old M0 test switched your renderer, delete `renderer_override.cfg` from the user
data folder (Godot: Project > Open User Data Folder).

## Browser demo

Project > Export > Web > Export Project (needs the free web export templates). The Web
preset is single-threaded, so it runs from any plain local web server; it uses the
Compatibility renderer (WebGL 2), so lighting is simpler than the PC build.
Serve the folder and open it, e.g. `cd builds/web && python3 -m http.server 8765`,
then http://localhost:8765. Opening index.html directly from Finder does not work.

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
project.godot              settings (Forward+ on PC, Mobile on Android, 120 Hz physics with interpolation)
scenes/main.tscn           entry scene (runs scripts/main.gd)
scripts/settings.gd        autoload: input map, units, assists, detail presets
scripts/main.gd            builds everything, spawning, crashes, refuelling, traffic
scripts/aircraft_data.gd   aircraft specs (add new free planes here)
scripts/aircraft.gd        flight model + systems; get_state()/apply_state() for multiplayer
scripts/player_input.gd    keyboard/gamepad/touch -> aircraft controls
scripts/aircraft_model.gd  high-detail aircraft exterior + animation, part merging, LODs
scripts/aircraft_cockpit.gd cockpit interior, live 3D panel, pilot with IK
shaders/aircraft_paint.gdshader panel lines, rivets, grime, soot, walkways, wear
scripts/mesh_builder.gd    loft/tube/lathe/airfoil mesh helpers
scripts/camera_rig.gd      chase / cockpit / orbit camera with right-mouse look
scripts/gauge_panel.gd     analog instrument panel
scripts/flight_hud.gd      head-up display and warnings
scripts/hud.gd             UI: menu, help, messages, crash screen, performance overlay
scripts/world.gd           terrain, sea, trees, clouds, airfield, rings; surface_height() incl. carrier deck
scripts/carrier.gd         moving aircraft carrier: deck, wires, island, wake
scripts/wildlife.gd        bird flocks, gulls, fish schools (MultiMesh + shaders)
scripts/ai_plane.gd        simple circling traffic
scripts/damage.gd          Damage: shared blast / hit interface for all weapons
scripts/fx.gd              Fx: explosions, sparks, splashes, burning wrecks, smoke trails
scripts/combat/combat.gd   places targets, score and nearest-target display, FIRE button
scripts/combat/target.gd   CombatTarget base: hit boxes, hit points, armour, respawn
scripts/combat/bullets.gd  all bullets in one pool, tracers in one MultiMesh
scripts/combat/guns.gd     player's guns (from the plane spec "guns" array)
scripts/combat/aa_gun.gd   enemy AA gun that tracks the player and fires tracers
scripts/combat/ship.gd     destroyers and patrol boats
scripts/combat/silo.gd     missile silo with opening hatch and launches
scripts/combat/bunker.gd   capturable bunker with roof gun and capture ring
```

## Scenery

`world.gd` builds the island, sea, trees and clouds; the look is in `shaders/` (`terrain`,
`water`, `sky`, `cloud`, `tree`, `surface`). There are no texture files: one 512 px noise
texture and a height map are made at start-up and shared by all of them.

## Performance (target 120+ FPS on PC)

- **VSync is off by default**, so the frame rate is not capped at the monitor's refresh
  rate. Menu: VSync on/off, FPS limit (60 / 120 / 144 / 165 / 240 / unlimited), shadow
  quality (Off / Low / High), render scale. Settings are saved to `user://settings.cfg`.
- **Graphics presets** (menu, or `-- --graphics=0`): Light, Balanced, High. The first start picks
  Light unless the PC has a separate graphics card. Light draws at 70% resolution with
  fewer trees, half the clouds, simple shadows and no multisampling.
- **FPS counter** in the top-left corner (F2), green at 115+ FPS. F3 shows draw calls,
  triangles and VRAM.
- Static parts are merged at load (`static_merge.gd`): the carrier went from 290 nodes to 32,
  the plane from 112 to 57, the airfield from about 60 to 9. Trees are split into 500 m
  chunks so off-screen and far chunks are culled. The gauges draw their dials once and
  redraw only the needles. Birds and fish write their MultiMesh buffers in one go and
  skip anything far from the camera.
- Measured with software rendering at 1600x900: draw calls fell from 850-950 to 350-415,
  and triangles per frame from 590k to 270k (air) and from 340k to 190k (carrier).
- For the Blender models: Godot builds LODs for imported `.glb` meshes on its own
  (Import tab > Meshes > Generate LODs), so a high-poly plane gets cheaper at a distance
  with no extra code. Keep the moving parts (gear, flaps, canopy, prop) as separate
  objects in Blender, and join everything else.

## Automated tests

```
godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/flight_test.gd
godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/landing_test.gd
godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/carrier_test.gd
godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/combat_test.gd
```

Screenshots of the targets (needs a renderer, not --headless):

```
godot --fixed-fps 120 --path . -- --test-script=res://tools/shots/combat_shots.gd
```

## Next steps (proposed order)

1. Fly-test M1 on the PC and tune the feel (numbers are in `aircraft_data.gd`).
2. Hangar: choose plane and paint, more free planes (data + Blender models).
3. Blender models via MCP to replace the code-built aircraft.
4. Multiplayer (LAN / direct connect first, using `get_state()` / `apply_state()`).
5. Worlds: more airfields and scenery.

## Aircraft roster (v0.3.0)

Every plane is data. Hand-tuned specs live in `scripts/aircraft_data.gd` (the Kestrel);
real planes live per era in `scripts/planes/*.gd` as *published figures* plus a *shape*
description, and `scripts/aircraft_derive.gd` turns them into flight-model coefficients
(drag solved from the real top speed, lift from the real stall speed, propeller
efficiency from the real climb rate). `scripts/parametric_model.gd` builds the 3D model
from the shape, with all moving parts animated. Pick a plane with Esc > Aircraft, or N.

WW1: Sopwith Camel, Fokker Dr.I, SPAD S.XIII, Fokker D.VII, Nieuport 17. No brakes, no
flaps, fixed gear with a tail skid; rotary engines have gyroscopic effects. Stores
(Enter): Camel 4 x 25 lb Cooper bombs, Nieuport 8 Le Prieur rockets (`scripts/stores.gd`).

Spec check (fails a plane more than 10% off its published top or stall speed):

    godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/spec_test.gd

Screenshots of every catalog plane (needs a renderer, e.g. xvfb-run):

    godot --path . -- --test-script=res://tools/tests/screenshot_planes.gd

### WW2 (v0.3.1)

Spitfire LF IX, P-51D Mustang, Bf 109 G-6, A6M2 Zero, F4U-4 Corsair. New in the framework: retractable gear (inward/outward/backward fold), flaps, sliding canopies, constant-speed propellers, supercharger critical altitude, gull wings, carrier hooks (Zero, Corsair), drop tanks and HVAR rockets. The spec test now measures climb as the rate of energy height (h + v²/2g), so phugoid oscillation in the test autopilot no longer biases it.

| Plane | Top speed sim/pub (km/h) | Climb sim/pub (m/s) |
|---|---|---|
| Spitfire LF IX | 641 / 650 | 24.3 / 24.1 |
| P-51D | 693 / 710 | 16.0 / 16.0 |
| Bf 109 G-6 | 631 / 640 | 20.6 / 22.7 |
| A6M2 Zero | 525 / 533 | 15.9 / 15.7 |
| F4U-4 Corsair | 702 / 717 | 19.8 / 22.1 |

### Cold War jets (v0.4.0)

MiG-21bis, F-4E Phantom II, F-14A Tomcat, F-16C, Su-27, Jaguar IS. Jet engines (thrust lapse with density, ram effect, slow spool, afterburner above 97% throttle, TSFC fuel burn), Mach number with transonic/supersonic wave drag, g limiter, code-built jet models (`scripts/jet_model.gd`: intakes, nozzles with afterburner flame, twin fins, swing wings, tricycle gear) and guided missiles. Jets keep cd0 = 0.021 and fit the wave-drag peak to the published top speed. Runway is now 2.8 km.

| Plane | Top speed sim/pub (km/h) |
|---|---|
| MiG-21bis | 2117 / 2175 |
| F-4E | 2251 / 2301 |
| F-14A | 2449 / 2515 |
| F-16C | 2077 / 2124 |
| Su-27 | 2456 / 2500 |
| Jaguar IS | 1650 / 1699 |

Climb rates are 50-90% of the published figures (those are light-weight maximums); the spec test reports them but does not fail on them.

### Modern jets (v0.5.0)

HAL Tejas Mk1, Dassault Rafale M, Eurofighter Typhoon, Boeing F/A-18E Super Hornet,
Lockheed Martin F-22 Raptor and F-35C (`scripts/planes/modern.gd`). New shape keys:
`canards` (all-moving foreplanes), tail `span: 0` for tailless deltas (ailerons
animate as elevons) and nozzles `tvc: true` with handling `tvc_power` (F-22 thrust
vectoring, strongest at low speed). Deltas use handling `cl_alpha` 3.4 for vortex
lift. Carrier approaches start jets at 35% fuel. Known gap: the Rafale M approaches
at about 165 kt (real: under 120 kt) because lift is linear with angle of attack.

## Windows installer

Free NSIS 3 script in `installer/turnfighter.nsi`. Per-user install (no admin prompt) to
`%LOCALAPPDATA%\Programs\TurnFighter`, Start Menu + optional desktop shortcut, uninstaller
in Settings > Apps. Saved settings in `%APPDATA%\Godot\app_userdata\TurnFighter` are kept.

```
godot --headless --export-release Windows builds/windows/TurnFighter.exe
makensis -DVERSION=0.5.0 -DEXE=../builds/windows/TurnFighter.exe \
  -DOUTFILE=../builds/TurnFighter-Setup-0.5.0.exe installer/turnfighter.nsi
```

`makensis` runs on Linux (`apt install nsis`), macOS (`brew install makensis`) or Windows.
The installer is unsigned, so Windows SmartScreen shows "Windows protected your PC":
click "More info" then "Run anyway".

### Publishing a release

GitHub Actions > "Windows release" > Run workflow. It exports the game, builds
`TurnFighter-Setup-<version>.exe` and publishes it as release `v<version>`
(version from `config/version` in `project.godot` unless typed). It stops if that
release already exists, so bump `config/version` first.
