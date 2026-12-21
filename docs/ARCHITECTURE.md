# Architecture

## Scenes
* `scenes/main_menu/main_menu.tscn`: `main_menu.gd`. Showroom backdrop, menu, settings, credits.
* `scenes/garage/garage.tscn`: `garage.gd` and `ShowroomStage`.
* `scenes/world/game_world.tscn`: `GameWorld`, which builds everything else from code.

The scenes are kept minimal on purpose. Everything is built in scripts, so the
project has no binary scene files that would conflict when merging.

## Autoloads (scripts/core, scripts/audio)
| Autoload | Job |
|---|---|
| `EventBus` | Global signals, e.g. `region_changed`, `money_changed`, `notify`, `weather_changed`, `time_period_changed`, `settings_applied`, `road_event_spawned`, `challenge_started`/`challenge_finished`. |
| `Settings` | Presets and the effective values (`gfx(key)`), with device clamps. Applies them to the viewport and saves to `user://settings.cfg`. |
| `SaveSystem` | Atomic JSON save (tmp file, then rename) plus a backup copy and a version field. Recovers from corrupt saves. |
| `GameState` | Money, XP/level, owned cars and their customisation, discoveries, best times, last position. |
| `AudioManager` | Buses and volumes, music playlist, UI sounds, stream cache, looping helpers. |

## World loading (GameWorld)
The world loads in stages, and the loading screen shows progress for each one:

0. Read `world_layout.json`. Build `Terrain`, `RoadNetwork` and `WorldLots`.
1. Place lots in steps of about 12 ms, so the web build stays responsive.
2. Set up the environment and weather, then spawn the player car and camera.
3. `ChunkManager.prewarm` until the chunks around the player are ready.
4. Load the optional managers (traffic, pedestrians, road events,
   challenges) and connect chunk load/unload signals to them. Then the HUD and
   touch controls appear.

`WorldEnv` holds static references (terrain, roads, environment, camera,
traction, visibility, wetness, night factor) so leaf systems need not search
the tree.

## Streaming
`ChunkManager` keeps a ring of 256 m chunks around the camera:
* LOD0, the full detail and collision, within `detail_radius`.
* LOD1 and LOD2, simplified, out to `view_radius`.

`ChunkJob` builds the mesh arrays for a chunk away from the main thread. It
covers terrain, road strips, kerbs, markings, buildings, props, and vegetation
as MultiMesh. On native builds jobs run in a `WorkerThreadPool`. On the web
they are time-sliced on the main thread, because the build is
single-threaded. The scene-tree work (creating nodes, collision) is budgeted
per frame. Chunks fire `chunk_loaded` and `chunk_unloaded`, and managers react,
for example by registering street lights, pedestrian spots or parking spots.

## Vehicles
`VehicleData` (Resource) feeds two consumers:
* `CarFactory`, which builds a `CarVisual`: body, glass, lamps, interior,
  wheels and cockpit eye.
* `PlayerVehicle`, a RigidBody3D with 4 raycast wheels. It models spring and
  damper suspension, tyre grip with load, weight transfer and slip, engine
  torque curve, gears, drag and rolling resistance.

Traffic vehicles use the same `CarVisual` build, then `CarBaker` merges all
its parts into one cached mesh per model with the `baked_vehicle` shader.
Lamps, indicators, beacons, paint and wheel spin are per-instance shader
uniforms, so a traffic car is one draw call instead of 15–30.

Garage upgrades multiply torque, grip, spring and brake values. Weather
traction (`WorldEnv.traction`) and surface (road, grass, flood) change the
grip.

## Traffic
`TrafficManager` moves pooled kinematic cars along lane curves. Each car is
`edge`, `dir`, `lane`, `s`:
* **Speed.** IDM sets the acceleration from the leader car, the player,
  blockers (events, pedestrians on zebras), red lights and curvature.
* **Junctions.** Cars take Bézier paths through junctions and reserve
  conflicting movements.
* **Lane changes.** Cars use indicators and check gaps before changing lane.
* **Emergency vehicles.** Cars move aside for sirens.

Cars spawn out of sight near the player and despawn far away. Density comes
from `REGION_DENSITY` × `traffic_scale` (the preset).

## Pedestrians and events
* `PedestrianManager` fills spots that chunks publish (warungs, school gates,
  paddies, bus stops, sidewalks). It updates nearby NPCs every frame and
  distant ones less often. Spots on the carriageway are pushed to the kerb
  (or skipped); people at zebra crossings wait at a kerb end and only step
  onto the road while crossing. A startled pedestrian walks back to their
  spot afterwards.
* Each pedestrian is one baked mesh (`HumanFactory`, `baked_human` shader).
  The walk/idle pose is per-instance uniforms (leg, arm, hip, head angles)
  applied in the vertex shader.
* `RoadEventManager` picks weighted random events per region, every so often
  and out of sight. It builds their props and NPCs, registers lane blockers
  with traffic, warns the player, and cleans up after a timer or once the
  player is far away.

## Rendering
* Compatibility renderer only.
* Materials are shared through `Mats`, and almost everything uses vertex
  colours with a handful of custom shaders.
* Global shader uniforms carry wetness, night factor, wind and fog.
* With adaptive resolution, `GameWorld` adjusts `viewport.scaling_3d_scale`
  in steps, with hysteresis, toward the FPS target.
* Draw calls are the main CPU cost on the web, so things are merged:
  traffic cars, pedestrians and signal heads are one mesh each; per chunk,
  concrete and furniture kits merge into the building mesh and paddy dikes
  into the terrain detail mesh. Traffic light state is an instance uniform
  (`traffic_light` shader).
* Physics interpolation is on: the player car and the camera move on the
  physics tick and are drawn interpolated. Managers that move things in
  `_process` switch interpolation off for their subtree.

## Screen sizes and orientation
* `Settings._update_screen()` picks the UI canvas from the physical screen:
  a short side under 470 CSS px gets a 500 px canvas, under 650 a 580 px
  one, else 720. Phones therefore draw all UI larger. A portrait screen gets
  a portrait canvas. `Settings.screen_changed` fires on every resize.
* `Settings.apply_fov()` keeps the horizontal field of view on portrait
  screens (at 0.85× the landscape value), so the road is not a keyhole.
* The main menu and garage rebuild in a portrait layout when the phone is
  turned. The settings panel stacks labels above controls. The HUD places
  the gauge above the touch controls. The touch buttons size from the
  screen's short side and always fit side by side.
* The minimap caches road triangles per 800 m tile and merges the tiles in
  view into one mesh, clipped to the circle by the `map_clip` shader. Markers
  share one dot texture, so the whole minimap is a few draw calls.

## Adding a manager
Create a script with optional `game`, `on_chunk_loaded(coord, chunk)`,
`on_chunk_unloaded(coord)`, `markers()` and `debug_line()`. Then add its path
to the managers list in `GameWorld`. If the script fails to load, the game
still runs without it.
