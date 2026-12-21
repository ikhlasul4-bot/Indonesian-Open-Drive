# Feature status

Status key:
* ✅ implemented and checked in a running build (native rendered tests and/or the web build in Chromium).
* 🟡 works, but is simplified.
* ❌ not done.

## World and streaming
| Feature | Status | Notes |
|---|---|---|
| One seamless map (about 7.4 × 6.4 km) | ✅ | City (Kota Arunika), suburbs (Griya Permai), villages (Sukamaju, Wates, Karanganyar, Tegalsari, Sidodadi), rice plains, mountain pass with hairpins and fog (Desa Kabut, Puncak Seruni), toll highway with toll plaza and rest area KM 42, coast. |
| Terrain, land use, rivers/canals | ✅ | Procedural heightfield. Rice terraces/paddies with bunds, irrigation canals, water. |
| Roads | ✅ | Graph of curved edges by road class (toll, arterial, collector, local, village). Lane markings, kerbs, sidewalks in the city, junction pads, zebra crossings, guard rails on hairpins. |
| Buildings and props | ✅ 🟡 | Kampung houses, ruko shop-houses, warungs, minimarkets, gas stations, schools, mosques, workshops, mall, city towers, power lines, street lights, signs. City towers are fairly plain boxes. |
| Chunk streaming | ✅ | 256 m chunks with LOD0/1/2 by distance. Built in a worker thread pool on native, time-sliced on the web. Instanced vegetation (MultiMesh), pooled meshes, unloads behind the player. The view radius comes from the preset. |
| Progress survives unloading | ✅ | Chunks are rebuilt from data. Progress lives in GameState and the save file. |
| Occlusion culling | 🟡 | On in native builds. The official web templates are built without it, so distance and frustum culling do the work there. |

## Vehicles
| Feature | Status | Notes |
|---|---|---|
| 11 fictional cars | ✅ | Kencana and Rajawali hatchbacks, MPVs, a van, sedans, SUVs, a double-cab pickup and a 4×4. No real names or logos. |
| Detailed exterior | ✅ 🟡 | Procedural body with glass, pillars, bumpers, grilles, lamps, mirrors, plates, wheels with 5 rim styles. Low-poly style, not photoreal. |
| Interior and cockpit view | ✅ 🟡 | Dashboard, gauges binnacle, steering wheel, seats. Simple shapes. |
| Working lights | ✅ | Headlights (real spot lights at night), tail/brake/reverse lamps, indicators and hazards. |
| Arcade physics | ✅ | Raycast-wheel RigidBody with suspension, tyre grip, weight transfer, handbrake drifts, gears/RPM, drag. Each car's mass, torque, grip, suspension and drift values change how it handles. |
| Damage model | ❌ | Crashes give camera shake and impact sounds only. Nothing deforms. |
| Hand-made model loader (.glb) | ❌ | All cars are procedural (see ADDING_CONTENT.md). |

## Garage
| Feature | Status | Notes |
|---|---|---|
| Buy / select cars, level locks | ✅ | |
| Paint, rim style and colour, spoiler, body kit, ride height | ✅ | Live 3D preview on a turntable (drag to orbit, scroll to zoom). Changes are saved and used in the world. |
| Engine / turbo / handling / brakes upgrades (3 levels each) | ✅ | Each one changes real physics values. |

## Cameras
Chase, far chase, cockpit, hood and cinematic cameras: ✅. Press C or use the
camera button to cycle. Chase distance is adjustable in settings.

## Traffic
| Feature | Status | Notes |
|---|---|---|
| Motorcycles, cars, angkot, buses, trucks, box trucks, police, ambulances | ✅ | |
| Lanes, left-hand traffic, car-following | ✅ | IDM model with a safe gap that depends on speed. |
| Junctions and traffic lights | ✅ | Signal cycles, reserved paths through junctions, yielding. |
| Overtaking with indicators | ✅ 🟡 | Lane changes on multi-lane roads. No overtaking into oncoming lanes. |
| Emergency vehicles | ✅ | Sirens and beacons. Other traffic moves aside. |
| Angkot stopping for passengers | ✅ | |
| Density per region, spawning near the player, pooling | ✅ | Scaled by the graphics preset. |
| Physical traffic collisions | 🟡 | AI cars are kinematic. The player bounces off them, and they brake and give way (also to the horn), but they are not knocked around. |

## Pedestrians
| Feature | Status | Notes |
|---|---|---|
| Walking, idling, sitting at warungs, crossing on zebras, waving, startled dodge | ✅ | Clothing fits the context: farmers in caping hats in the paddies, hijab and peci, police at checkpoints, workers in vests at road works. |
| Ragdolls or injuries | ❌ | Pedestrians step out of the way; they are never hit. |

## Road events (10)
Accident, police checkpoint, road repair, congestion, emergency vehicle, road
closure, maintenance crew, breakdown, flooding and fallen tree: ✅.
* Weights depend on the region.
* Each event has props (knockable cones and barriers, signs, tents, fallen
  logs, flood water) and NPCs.
* Each event blocks a lane, so traffic queues or squeezes past.
* The HUD shows warnings.
* Flooding really slows the car and reduces grip.

## Time and weather
| Feature | Status | Notes |
|---|---|---|
| Day/night cycle, 8 periods | ✅ | Dawn, morning, noon, afternoon, sunset, evening, night, late night. Moving sun and moon, stars, sky colours, lit windows, street lights at night. |
| Weather: clear, cloudy, light rain, heavy rain, fog, thunderstorm | ✅ | Smooth transitions. Rain curtain, wet roads, lightning and thunder. Traction and visibility really change. |

## Audio
| Feature | Status | Notes |
|---|---|---|
| Engine sound tied to RPM | ✅ 🟡 | Four engine families with layered loops. The synthesised sound is decent but not a recording. |
| Skids, road noise, horn, indicator ticks, impacts, sirens, rain, wind, thunder, region ambience | ✅ | All generated by `tools/generate_audio.py`. |
| Music player (5 original tracks, replaceable) | ✅ | Plays and pauses, skips, shows the playlist; respects browser autoplay rules. |

## Progression
| Feature | Status | Notes |
|---|---|---|
| Money, XP/levels, car unlocks | ✅ | |
| 4 time trials, 4 speed traps, 8 landmarks, first-visit rewards for each region, toll fee | ✅ | |
| Saving | ✅ | JSON save with atomic write, backup copy and version field. A corrupt save falls back to the backup, then to a fresh game. |
| Missions with story or dialogue | ❌ | |

## UI
| Feature | Status | Notes |
|---|---|---|
| Main menu, pause, settings, garage, credits, loading screen | ✅ | Every screen has a landscape and a portrait layout. Phones get a smaller UI canvas, so text and buttons are drawn larger. Checked at 390×844 and 844×390. |
| HUD | ✅ | Real FPS counter, speed/RPM/gear gauge, clock and period, weather, region, money, music controls, minimap with markers, large map (Tab or tap), challenge timer, notifications. |
| Settings | ✅ | Low/Medium/High/UHD presets with real engine changes. UHD is clamped on mobile and web. Adaptive resolution, volumes, touch controls mode and size, camera distance, units, language. All settings are saved. |
| Languages | ✅ | English and Bahasa Indonesia. |
| Keyboard, gamepad, touch | ✅ | Multitouch was tested with real touch events in Chromium with Android phone emulation (915×412), and with native touch events. The touch buttons size from the screen's short side and fit a phone held upright. |
| Portrait (phone held upright) | ✅ 🟡 | The UI, touch controls and camera fov adapt. Tested in emulation (iPhone UA, 390×844), not on a physical phone. Landscape still shows more of the road. |
| Remapping keys | ❌ | |

## Platforms
| Platform | Status | Notes |
|---|---|---|
| Web (desktop) | ✅ | Exported and played in Chromium with WebGL 2 software rendering. |
| Web (Android browsers) | ✅ 🟡 | Tested in Chromium with mobile emulation and real touch events. **Not yet tested on a physical phone.** |
| Android APK | 🟡 | The export preset is configured. The APK was **not built**: the build container could not download the Android SDK or templates (see BUILD_ANDROID.md). |
| Performance targets | 🟡 | All in-house testing ran on a CPU software renderer (2–9 FPS). That says nothing about real GPUs. The tools to reach the targets are in place: presets, adaptive resolution, LODs, culling, pooling. They still need measuring on real hardware. |
