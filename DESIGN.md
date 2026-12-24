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
| 1 | Godot project, folders, git, README, game clock with pause and speed | **Done, waiting for playtest** |
| 2 | Map generator, hex grid, pan and zoom camera | Next |
| 3 | Countries, territory and borders, fog of war | |
| 4 | Units, movement, road-network pathfinding, left-click select and right-click move | |
| 5 | Combat, air defense, air force | |
| 6 | Economy, start screen, panels | |
| 7 | New features, in order: performance and threads, orders and pathing polish, realistic roads and rail tiers, combat supply (ammunition and fuel), aircraft and ship fuel and range, space program, population and labour, research tree, navy and canals, save, load and menus | |

## Architecture (growing as we go)

- `GameClock` (autoload, `scripts/core/game_clock.gd`) owns game time. It emits `sim_step(dt)` once per fixed 0.02 s step. Simulation systems connect to it instead of using `_process`, so the game behaves the same at any speed and frame rate.
- Planned: the simulation state (map, countries, units, economy) is plain data kept apart from drawing. Then AI, economy and pathfinding can run on `WorkerThreadPool` threads while drawing stays on the main thread.

## Progress log

### Step 1: project set up (2026-12-24)
- Created the Godot 4.8 project, the folder structure, git, the README and this file.
- Added the `GameClock` autoload: Space to pause, 1 to 4 for speeds.
- Start date changed to 1 Jan 1900 06:00 (owner's decision; the prototype started in 1965).
- Sound dropped from the plan (owner's decision).
- Placeholder main scene that shows the date and speed.
- Automated check: `tests/test_step1.gd` (all passing).

## Open questions

- Time scale: 1 sim second = 5 game minutes suits watching combat, but at 10× a game year takes about 3 hours of real time. A later step may need faster speeds for peaceful periods.
- Name of the game.
