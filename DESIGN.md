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
| Countries | 8 fictional: Valdoria, Kharzan, Ostrevia, Marenta, Draskov, Solvane, Kaishima (islands), Lumaran Islands. Listed in `data/countries.json` (editable). |
| Borders | Each country spreads from its capital; mountains, hills and big rivers slow it, and each country has its own border noise (the prototype's ±210 km). So borders follow ranges and rivers but still wander. Islands go whole to the nearest capital (island nations count as closer). |
| Map modes | Terrain (with territory tint and fog), Political, Elevation (height colours and 250 m contour lines), Resources. F1 to F4. |
| Fog of war | Terrain mode only: bright within sight of your sensors, dimmed on your own land, dark elsewhere. Other countries' cities and installations are always shown (known from maps); their field units only while seen, then faded where last seen. Toggle with F. |
| Early sensors (1900) | Cities 70 km, forts 80 km, infantry 110 km, cavalry scouts 160 km, observation balloons 140 km (the prototype's border radar, before radar exists). Radar, aircraft and satellites come later through research. |
| Units in 1900 | Infantry and cavalry divisions and artillery regiments (no tanks yet), a fort and a balloon post per country. Real equipment: Lee–Enfield, QF 15-pounder (west); Mosin–Nagant M1891, Putilov M1900 (east). Data in `data/units.json`. |
| Movement | Realistic 1900 speeds: infantry 5 km/h, cavalry 10, artillery 4, by train 30 km/h; roads 1.25×; forest and hills 0.7×, mountains 0.4×. At peace, troops stay in their own country. |
| Roads and rail | Railways from each capital to its towns; roads to forts and balloon posts, and across each border between the nearest towns. Towns of mainland countries stay on the capital's land (the prototype put some on islands). |
| Heights | Shown in metres on a curved scale: plains 0 to about 300 m, hills about 500 to 700 m, mountains from about 1,200 m, highest peaks about 5,000 m. |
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
| 2 | Map generator, hex grid, pan and zoom camera | Done |
| 3 | Countries, territory and borders, fog of war, map modes | Done |
| 4 | Units, movement, road-network pathfinding, left-click select and right-click move, early sensors | **Done, waiting for playtest** |
| 5 | Combat, air defense, air force | |
| 6 | Economy, start screen, panels | |
| 7 | New features, in order: performance and threads, orders and pathing polish, realistic roads and rail tiers, combat supply (ammunition and fuel), aircraft and ship fuel and range, space program, population and labour, research tree, navy and canals, save, load and menus | |

## Architecture (growing as we go)

- `GameClock` (autoload, `scripts/core/game_clock.gd`) owns game time. It emits `sim_step(dt)` once per fixed 0.02 s step. Simulation systems connect to it instead of using `_process`, so the game behaves the same at any speed and frame rate.
- `WorldMap` (`scripts/map/world_map.gd`) holds the terrain: a 1400 × 910 heightmap (0.35 px per km), the terrain picture, which hexes are land, rivers and natural resources per hex (`hex_deposits`, bit flags as in the prototype). It builds them in stages (coast, heights, rivers, colours, deposits) on all CPU cores with `WorkerThreadPool` (about 17 s on 16 cores) and caches the result in `user://map_cache`, so later launches take well under a second. Bump `GENERATOR_VERSION` whenever the generator changes.
- Coasts: how far each pixel is from the sea comes from a blurred land picture (shrunk 8 times and stretched back, done by Godot's native image code in milliseconds). Lowlands rise gently over about 30 km from the beach, ranges more steeply, so every coast and island rises the same way.
- `PoliticalMap` (`scripts/countries/political_map.gd`) holds the countries (`Country`), the owner of every hex (one byte per hex, 0 = nobody) and the cities (`City`). It divides the land at the start (one Dijkstra search per country, run in parallel, plus the prototype's border noise; cached next to the map), places towns like the prototype, and `set_owner()` moves a hex (and its city) to a new owner and emits `hex_changed`.
- Drawing: `shaders/map_base.gdshader` paints the land in the chosen map mode; `shaders/map_overlay.gdshader` adds territory tint, borders, fog, grid and hex outlines on top of the rivers. Both read small one-pixel-per-hex textures (owners, resources) and share hex maths in `shaders/hex.gdshaderinc`. A capture changes one pixel of the owner texture.
- Fog: `FogSensors` draws a soft circle for each of the player's sensors into an off-screen 1000 × 650 picture (a `SubViewport`, 4 km per pixel) on the graphics card; the overlay reads it. Units and radars will add their circles in later steps.
- `PoliticalLayer` draws cities (square = capital) and country names; `MapLegend` explains the elevation and resource colours.
- `Army` (`scripts/units/army.gd`) holds all `Unit`s (plain data), places them like the prototype, moves them every simulation step, and works out sight. `UnitTypes` reads `data/units.json`.
- `MovementGrid`: the prototype's 20 km pathfinding grid (200 × 130 cells) with land, terrain, owner and road/rail per cell, plus A* and a bounded Dijkstra ("spread"). `MinHeap` is the shared priority queue.
- `RoadNetwork` builds the roads and railways at the start (the prototype's genRoads, with re-use of existing lines).
- `Pathfinder`: the road-network plan. Search about 170 km around the start and around the goal, ride only the road/rail network in between, take the quicker of that and the direct route; fall back to one full search. Runs on `WorkerThreadPool`, results collected each frame, cached until borders or wars change. Costs are game hours per km, so a route's cost is its travel time. A long route takes about 10 ms.
- `UnitLayer` draws units (original art in code), routes with travel times and the selection; `SelectionPanel` shows the selected unit or city with real equipment; `MessageLog` shows short messages.
- `MapNoise` and `HexGrid` are exact ports of the prototype's noise and hex math. `tests/test_map.gd` checks them, and the coastline, against reference values from the prototype's own JavaScript (`tests/tools/make_map_reference.js`), and checks the terrain balance and the rivers.
- `TerrainShaper` decides heights, terrain kinds and colours. Hill shading has the light from the top left (north-west), as on printed maps. Thresholds: sea below 0.3, beach below 0.305, hills from 0.5, mountains from 0.57, peaks from 0.7. Forest where a moisture noise is above 0.57. The terrain kind of every pixel is stored in `WorldMap.terrain`.
- `RiverGenerator` works on the hex grid: a priority flood from the coast gives every land hex a downstream neighbour, flow is summed downhill, and hexes with flow of at least 140 are rivers. `WorldMap.hex_flow` keeps the flow of every hex for later rules (river crossings, supply by river). Rivers are drawn as smooth lines (`RiverLayer`), wider downstream; small ones are hidden when zoomed out.
- `MapLabels` writes the range names on the map, atlas style.
- `MapView` puts the drawing layers together and switches map modes.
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

### Step 3: countries, borders, fog of war, map modes (2026-12-24)
- Owner feedback on step 2b: mountains looked sunken, plains looked high above the sea, and touching islands had different heights.
  - The hill shading's light came from the bottom right, which makes the eye see mountains as valleys. Now from the top left.
  - The coast now rises the same gentle way everywhere (based on distance from the sea), so islands match and coastal plains are low.
  - Range foothills now fade into the lowlands instead of ending in a small step (that step was the seam on the islands). A test checks the land for seams.
  - Heights shown in metres on a curved scale, so plains read as low.
- The 8 countries from the prototype, with borders that follow mountain ranges and big rivers, and 3 to 4 towns each, placed like the prototype.
- Fog of war (prototype rules): bright near your cities, dimmed over your own land, dark elsewhere.
- Map modes: Terrain, Political, Elevation (with contour lines and a legend), Resources (oil, coal, metal ore, uranium, rubber, with a legend). Natural resources use the prototype's rules; oil and rubber were made rarer to suit the new, lower land.
- Hover readout: city, country, terrain, height in metres, resources, hex, position.
- "Play as" list in the top bar for testing any country.
- Developer options: `-- --mode=N` and `-- --player=N` next to `--view`.
- Automated check: `tests/test_countries.gd`.

### Step 4: units, movement, route finding, early sensors (2026-12-24)
- Owner: yes to early sensors (cavalry scouts, observation balloons, forts).
- Units placed like the prototype, with 1900 kinds: 3 infantry, 2 cavalry, 1 artillery per mainland country (2 infantry and 1 artillery for island nations), a fort and an observation balloon each.
- Roads and railways generated and drawn.
- Left-click selects (Shift adds), right-click moves; the route and the travel time show on the map; Esc deselects.
- Route finding over the road and rail network, on worker threads, with a cache.
- The fog of war now follows units; other countries' field units appear only when seen.
- Towns of mainland countries now stay on the capital's land.
- Developer option `-- --order=x,y`. Automated check: `tests/test_units.gd`.

## Open questions

- Speed of play: with realistic 1900 speeds an infantry march across a country takes about a week of game time, about 3 minutes at 10×. Faster game speeds, or scaled-up unit speeds like the prototype's, may feel better. Tunable in `data/units.json`.
- Ships: units on another island than their capital cannot move home until navies exist (step 7).

- Time scale: 1 sim second = 5 game minutes suits watching combat, but at 10× a game year takes about 3 hours of real time. A later step may need faster speeds for peaceful periods.
- Name of the game.
