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
- **Aircraft "Kestrel T-1"** (~22k triangles at Normal detail, ~90k at High): shaped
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

## Controls

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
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
| Start on carrier / carrier approach | Y / J | - |
| Look around | Hold right mouse + move | - |
| Zoom / reset view | Wheel / middle click | - |
| Camera view | C | Right stick click |
| Restart on runway / in the air | R / T | Back / - |
| Menu / pause | Esc / P | Start |
| HUD / instruments / units / performance | H / I / U / F3 | - |

**First flight:** you start on runway 36 with the brakes on. Tap B to release them, hold
Shift for full throttle, keep straight with Q/E, pull back gently (S) at about 85 kt,
then G (gear up) and V (flaps up) once climbing. To land: about 110 kt, gear down,
full flaps (F three times), fly the approach at 85-90 kt and raise the nose just before
the wheels touch.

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
scripts/aircraft_model.gd  detailed placeholder aircraft + animation
scripts/mesh_builder.gd    loft/tube/airfoil mesh helpers
scripts/camera_rig.gd      chase / cockpit / orbit camera with right-mouse look
scripts/gauge_panel.gd     analog instrument panel
scripts/flight_hud.gd      head-up display and warnings
scripts/hud.gd             UI: menu, help, messages, crash screen, performance overlay
scripts/world.gd           terrain, sea, trees, clouds, airfield, rings; surface_height() incl. carrier deck
scripts/carrier.gd         moving aircraft carrier: deck, wires, island, wake
scripts/wildlife.gd        bird flocks, gulls, fish schools (MultiMesh + shaders)
scripts/ai_plane.gd        simple circling traffic
```

## Automated tests

```
godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/flight_test.gd
godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/landing_test.gd
godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/carrier_test.gd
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
