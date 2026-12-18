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
  distant ones less often.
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

## Adding a manager
Create a script with optional `game`, `on_chunk_loaded(coord, chunk)`,
`on_chunk_unloaded(coord)`, `markers()` and `debug_line()`. Then add its path
to the managers list in `GameWorld`. If the script fails to load, the game
still runs without it.
