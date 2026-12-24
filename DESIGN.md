# Design and progress

This is the living plan for the Godot version. It is kept up to date after every step.
The full design document is the Claude Doc "Military country-building game: design and progress" (https://claude.ai/artifact/C9zPxRtWNRzwD9douaKRFj).
The browser prototype v6 is in `reference/air-defense-prototype-v6.html`. It is the reference for all rules and algorithms: port them, don't reinvent them.

## The game in one paragraph

A single-player, real-time-with-pause military grand strategy game on an original continent. You build a country and fight wars that you can watch on the map: units moving, tracers, artillery arcs, and missiles tracked from launch to impact. It is in the spirit of Supreme Ruler, with no Supreme Ruler art, data or tech tree.

## Decisions

| Topic | Decision |
|---|---|
| Engine | Godot 4.8, standard edition, GDScript. A hot spot could later move to C# or C++ if it is too slow. |
| View | 2D top-down map |
| Time | Real time with pause, 1×, 2×, 5×, 10×. 1 sim second at 1× = 5 game minutes. Fixed 0.02 s simulation steps. |
| Scale | 1 map unit = 1 km. Map 4,000 × 2,600 km. |
| Terrain | The coastline is the prototype's (so countries keep their places), and the land inside is our own design: mostly plains, hand-placed named mountain ranges (`data/mountain_ranges.json`), patches of hill country, large forests, and rivers that follow the land to the sea. Each terrain has a clearly different colour. |
| Grids | 10 km pointy-top hexes with odd rows shifted, for territory and building (5 km later if performance allows). A 20 km square grid for pathfinding. |
| Countries | 8 fictional: Valdoria, Kharzan, Ostrevia, Marenta, Draskov, Solvane, Kaishima (islands), Lumaran Islands |
| Start | 1 January 1900, for now. Start screen to pick any country. Everyone starts at peace. |
| Sound | None. The game has no audio, so no time goes into sound. |
| Surrender | Below 35% of starting land, or capital lost while below 70% |
| Research | Prerequisites and money only, not the calendar. Parallel research centers. Tech far ahead of the world average costs moderately more. 7 eras, 1900 to today. |
| Art | All original. Drawn in code for now, sprite assets later. |
| Equipment | Real names with approximate real specs. Game ranges are scaled up for readability. |
| Win condition | Endless play for now |

## Roadmap

Each step ends with a playtest by the owner before the next one starts.

| # | Step | Status |
|---|---|---|
| 1 | Godot project, folders, git, README, game clock with pause and speed | Done |
| 2 | Map generator, hex grid, pan and zoom camera | **Done, waiting for playtest** |
| 3 | Countries, territory and borders, fog of war | |
| 4 | Units, movement, road-network pathfinding, left-click select and right-click move | |
| 5 | Combat, air defense, air force | |
| 6 | Economy, start screen, panels | |
| 7 | New features, in order: performance and threads, orders and pathing polish, realistic roads and rail tiers, combat supply (ammunition and fuel), aircraft and ship fuel and range, space program, population and labour, research tree, navy and canals, save, load and menus | |

## Architecture (growing as we go)

- `GameClock` (autoload, `scripts/core/game_clock.gd`) owns game time. It emits `sim_step(dt)` once per fixed 0.02 s step. Simulation systems connect to it instead of using `_process`, so the game behaves the same at any speed and frame rate.
- `WorldMap` (`scripts/map/world_map.gd`) holds the terrain: a 1400 × 910 heightmap (0.35 px per km), three terrain pictures (bright, medium and dark, for the fog of war later) and which hexes are land. It generates them on all CPU cores with `WorkerThreadPool` (one task per row, about 8 s on 16 cores) and caches the result in `user://map_cache`, so later launches take 0.1 s. Bump `GENERATOR_VERSION` whenever the generator changes.
- `MapNoise` and `HexGrid` are exact ports of the prototype's noise and hex math. `tests/test_map.gd` checks them, and the coastline, against reference values from the prototype's own JavaScript (`tests/tools/make_map_reference.js`), and checks the terrain balance and the rivers.
- `TerrainShaper` decides heights, terrain kinds and colours. Thresholds: sea below 0.3, beach below 0.312, hills from 0.5, mountains from 0.57, peaks from 0.7. Forest where a moisture noise is above 0.57. The terrain kind of every pixel is stored in `WorldMap.terrain`.
- `RiverGenerator` works on the hex grid: a priority flood from the coast gives every land hex a downstream neighbour, flow is summed downhill, and hexes with flow of at least 140 are rivers. `WorldMap.hex_flow` keeps the flow of every hex for later rules (river crossings, supply by river). Rivers are drawn as smooth lines (`RiverLayer`), wider downstream; small ones are hidden when zoomed out.
- `MapLabels` writes the range names on the map, atlas style.
- `MapView` draws the map. The 100 km grid and the hex outlines are drawn by one shader (`shaders/map_overlay.gdshader`), so they cost almost nothing however many hexes are visible.
- `MapCamera`: wheel zoom towards the mouse, drag (left or middle button) or WASD and arrows to pan. A left click without movement is not a drag, so it stays free for selecting in step 4.
- Planned: the simulation state (map, countries, units, economy) is plain data kept apart from drawing. Then AI, economy and pathfinding can run on `WorkerThreadPool` threads while drawing stays on the main thread.

## Progress log

### Step 1: project set up (2026-12-24)
- Created the Godot 4.8 project, the folder structure, git, the README and this file.
- Added the `GameClock` autoload: Space to pause, 1 to 4 for speeds.
- Start date changed to 1 Jan 1900 00:00 (owner's decision; the prototype started in 1965).
- Sound dropped from the plan (owner's decision).
- Placeholder main scene that shows the date and speed.
- Automated check: `tests/test_step1.gd` (all passing).

### Step 2: map, hex grid, camera (2026-12-24)
- Ported the map generator: same seed, same continent as the prototype (heights, colours and all 54,775 land hexes match).
- Map generation runs on worker threads and is cached on disk.
- 100 km grid (500 km when zoomed out) and 10 km hex outlines on land that fade in as you zoom.
- Pan and zoom camera, scale bar, and a readout of the terrain, hex and position under the mouse.
- Start time changed to 00:00.
- Developer option: `-- --view=x,y,zoom` on the Godot command line starts the camera at a given place.

### Step 2b: a nicer, more readable map (2026-12-24)
- Owner feedback: too many mountains, hard to tell terrain apart, no rivers.
- Kept the prototype's coastline. Replaced the inland terrain: 8 named mountain ranges plus small island ridges (Varn Mountains, Kolvar Range, Serran Mountains, Aldmere Hills, Sierra Castelo, Solvane Uplands, Hoshiyama Range, Besar Peaks), mostly plains, some hill country, large forests with soft edges, snow only on the highest crests.
- Rivers generated from water flow (127 rivers), joining into networks.
- New, clearly different colours for each terrain. Hover readout names the range and shows rivers.
- Land now: plains 62%, forest 20%, hills 9%, mountains 3.5%, peaks 2%, beach 3%.
- The first build takes about 15 s (heights 10 s, rivers 0.6 s, colours 2.4 s on 16 cores); after that the cache loads in 0.1 s.

## Open questions

- Time scale: 1 sim second = 5 game minutes suits watching combat, but at 10× a game year takes about 3 hours of real time. A later step may need faster speeds for peaceful periods.
- Name of the game.
