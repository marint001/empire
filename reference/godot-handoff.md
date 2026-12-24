# Project handoff: military country-building game, moving to Godot

Paste this whole message into Claude Code as your first message, from inside an empty folder for the game. Attach `air-defense-prototype-v6.html` (the browser prototype) to the same message, or put it in the folder.

---

Hi! I'm building a single-player, real-time-with-pause military grand strategy game, similar to Supreme Ruler Ultimate but with combat you can watch on the map. A working browser prototype already exists (`air-defense-prototype-v6.html` in this folder). Now I want to rebuild it properly in **Godot 4** as a desktop game. I'm new to programming, so please keep the code clearly organised and commented in plain English so I can learn from it, and explain how to run things as you go.

## What the browser prototype already does (use it as the reference)

All of its rules and algorithms are in that one HTML file. Port them, don't reinvent them:

- **Map:** an original continent of 4,000 × 2,600 km, made from noise plus a set of land "blobs", with warped coastlines and ridge-noise mountain ranges. It has a Japan-like island arc in the northeast, a large archipelago in the southeast and scattered islands. 1 map unit = 1 km.
- **Hex grid:** 10 km pointy-top hexes, odd rows shifted, used for territory and building placement. A separate 20 km square grid is used for pathfinding.
- **8 fictional countries:** Valdoria, Kharzan, Ostrevia, Marenta, Draskov, Solvane, plus two island nations, Kaishima and the Lumaran Islands. Each has cities, a fort, an air base, radars, SAM sites, a missile site, ground divisions and generated roads and rail. Each uses a Western or Eastern equipment set.
- **Fog of war:** bright where your sensors see right now, dim for your own land, dark elsewhere. Radar sees less of low-flying targets. Enemy installations are known from intelligence, but enemy units must be spotted.
- **Air defense, the signature feature:**
  - Bombers, cruise missiles and ballistic missiles fly visible tracks with trails; ballistic missiles show altitude arcs.
  - SAMs and fighters intercept them. Interceptor missiles burn their motor, then coast and slow down, and can re-engage after a miss while they still have speed.
  - Combat air patrol keeps fighters in the air.
  - Nuclear strikes cause casualties, lasting fallout zones and public shock.
- **Ground war:**
  - Infantry, armor and artillery, with tracers and artillery shells.
  - Strength, supply and repair near bases; AI that defends and attacks.
  - Infantry and armor capture territory hex by hex. A country surrenders below 35% of its starting land, or after losing its capital while below 70%.
- **Economy, Supreme Ruler-style:**
  - 11 commodities, made by facilities on the map that have inputs and outputs.
  - 4 taxes and 8 spending categories, a daily budget, population, unemployment, approval and world-market trade with auto-trade.
  - Facilities can only be built on suitable hexes (deposits, forest, farmland, or near cities).
- **Real equipment names** (M48A3 Patton, T-55, F-4C Phantom II, MiG-21F, MIM-23 HAWK, S-75, Tu-16 and others) with approximate real specs shown in the UI. Game ranges are scaled up for readability.
- **Diplomacy:** declare war and make peace between any countries.

## Decisions already made

- 2D top-down map; real time with pause, plus 1×, 2×, 5× and 10× speed.
- 10 km hexes for now, moving to 5 km later if performance allows.
- Start screen where I pick any country. **All countries start at peace**: AI countries declare war when relations and the balance of strength make it worthwhile, on me or on each other, and I can declare war on anyone.
- Research is **not tied to the calendar**: only prerequisites and money count. Several research centers work in parallel. Tech far ahead of the world average costs moderately more, at realistic rates, not extreme ones. The tree goes from 1900 to today and is our own, based on real history. Do not copy Supreme Ruler's data, art or tech tree.
- All art is original. Unit sprites and Supreme Ruler-style facility scenes are drawn for this game (the prototype draws them in code; they can become real sprite assets later).
- Endless play for now; no fixed win condition.

## New features planned for the Godot version

1. **Performance first.**
   - Run AI countries, the economy and pathfinding on worker threads (Godot's `WorkerThreadPool` or threads) so the game uses all CPU cores.
   - The game must stay smooth late in the game.
2. **Orders and pathing.**
   - Left-click selects, right-click on a hex moves there.
   - Routes use roads and rail when faster. To keep pathfinding cheap, use a precomputed road and rail network graph for long trips, a short local search to get on and off it, cached routes, and background threads.
3. **Roads and railways** that look real when zoomed in. Rail technology tiers (steam, diesel, electric, high-speed) increase troop and supply speed.
4. **Combat supply.** Each unit has an ammunition pool that attacks use up. When it's low the unit weakens; when it's empty the unit pulls back to resupply. Vehicles also use fuel.
5. **Fuel and range for aircraft and ships.**
   - Aircraft always keep enough fuel to reach the nearest friendly air base plus a reserve, and plan long flights through refuelling bases.
   - Ships refuel at ports or from supply ships, and are stranded if they run dry.
6. **Space program.**
   - Communications satellites improve command and supply range.
   - Recon satellites make passes that reveal units and detect missile launches instantly.
   - Early-warning and missile-defense satellites track missiles and pass the tracking to SAMs, so they fire earlier and hit more often.
   - Satellite orbits are shown as ground tracks.
7. **Population and labour.**
   - Workforce comes from population, and conscription reduces it.
   - Unemployment hurts approval, and worker shortages slow facilities.
   - Health and food grow population; education raises skill; automation research reduces the workers each facility needs.
8. **Research tree:** 7 eras from 1900 to today, across land, air, sea, missiles and air defense, electronics and industry. Each unit line gets a model per era with real equipment names.
9. **Navy and canals:** ships, ports and naval combat, and canals that are built hex by hex across narrow land.
10. Save and load games, menus and sound.

## Suggested order of work

1. Set up the Godot 4 project, a folder structure and git. Write a short README that explains how to open and run the game.
2. Port the map generator, the hex grid and a pan/zoom camera, and show the continent.
3. Port countries, territory and borders, then fog of war.
4. Port units, movement and the new road-network pathfinding (left-click and right-click orders).
5. Port combat, air defense and the air force.
6. Port the economy, start screen and panels.
7. Then add the new features in the order listed above.

After each step, run the game, tell me what to test, and wait for my feedback before moving on. Please keep a `DESIGN.md` in the project that stays up to date with the plan and progress.

My full design document is here, if you can open it: https://claude.ai/artifact/C9zPxRtWNRzwD9douaKRFj
