# Empire (working title)

A single-player, real-time-with-pause military grand strategy game made in **Godot 4.8** (standard edition, not .NET), written in GDScript.
The plan and the progress are in [DESIGN.md](DESIGN.md).

## Just play it (Windows)

1. Get this folder: on GitHub **Code → Download ZIP** and unpack it, or clone it with GitHub Desktop (later, **Pull** brings the newest version).
2. Double-click **`build_game.bat`**. It builds the game and asks whether to start it. You do not need to install anything: the first time it downloads about 110 MB (Godot and an empty Windows program, from Godot's official releases).
3. From then on, start `build\Empire\Empire.exe`. After a pull, run `build_game.bat` again.

Windows may say "Windows protected your PC", because the program is not signed: click **More info → Run anyway**. The first start builds the map, about 20 seconds.

To give the game to somebody who does not want to build it, zip the folder `build\Empire` and send that. It is the whole game (both files belong together).

If building fails, the window says why; all details are in `build\build.log`.

## Open the project in Godot

1. Start Godot (`Godot_v4.8-stable_win64.exe`).
2. In the Project Manager, click **Import**, choose this folder's `project.godot` file, then **Open**.
   You only do this once. After that the project appears in the Project Manager's list.
3. Press **F5** (or the ▶ Play button at the top right) to run the game.
   Press **F8**, or close the window, to stop it.

You can also run it from VS Code: install the **godot-tools** extension (VS Code suggests it when you open this folder), keep the Godot editor open, and press **F5** in VS Code.

## On another PC

1. Get the project with GitHub Desktop (**File → Clone repository**), and download Godot 4.8 (standard edition, not .NET).
2. Import `project.godot` in Godot as above, and let it finish importing before pressing **F5**. The first launch builds the map again, about 20 seconds.
3. Only for VS Code: in `.vscode/settings.json`, change `godotTools.editorPath.godot4` to where Godot is on that PC. For the automated checks, put its path in front: `GODOT="/c/path/to/Godot_console.exe" bash tests/run_all.sh`.

4. Part of the game is a C++ library, `native/bin/empire_native.dll` (Windows, in git); without it the game does not start. Only for changing the C++ code in `native/`: see the top of `native/build.sh` for what it needs. Playing and changing the GDScript code needs no compiler, on Windows.

Before switching PCs, commit and **Push**; on the other PC, **Pull** before you start.

## Controls so far

| Key | What it does |
|---|---|
| Bar at the bottom | Everything you command: the mini map and map buttons at the left, and a tab for each department: Land, State, Money, Goods, Research, Build, Forces, Battle zones (and Sandbox). What you select on the map is shown there too, with its orders |
| Tab | Hide the bar at the bottom, or bring it back (also the button at its right end, or a click on the open tab) |
| Round icons (top left) | News by department. The red number says how much is new. Click one for the list; on a line, click the target to go to the place |
| Point at a unit | Everything about it: fighting power, soldiers, ammunition, fuel, attack against troops, armour and aircraft, range, defence, cover, speed, supply, upkeep. Several units in one hex: a line for each. Select your units and point at an enemy to see how many times as strong yours are |
| Left-click | Select a unit, or all units standing together in a hex; click again to pick them one by one (Shift+click adds more), or look at a city or a building. A building with a unit on it: click the building itself, or click the unit again. While placing a building: build it there (Shift+click to place more) |
| Double-click a unit (or Ctrl+click) | Select every unit of that type. The page Forces does this too, and selects all ground, air or sea units |
| Shift+drag (left button) | Select all your units in a box. Ctrl+A selects every field unit |
| Right-click | Move the selected units there (up to four stand together in one hex, more fill the hexes next to it). On your own unit: join it. On an enemy unit: attack it. On an enemy city: march on it |
| Shift+right-click | Add a further stop to the march |
| H | Halt the selected units; they then hold until you order them |
| T | What the selected units do by themselves: Hold, Defend, Attack or Reserve (or use the order buttons in the bar). Reserve sends them back to their garrison, where they wait until a unit calls for backup; send them somewhere after that, and they wait there |
| Esc | Cancel placing, close a window, or deselect; with nothing to close, open the menu: save, load, settings, main menu, quit |
| Ctrl+S | Quick save |
| Fighting power (the dots) | In the window next to the mouse: how strong a unit is next to the strongest unit in the world. Four green dots are very strong, three yellow strong, two red weak, one red very weak. Hurt units lose dots |
| Mini map (bottom left) | Click or drag on it to go there. Blue dots are your units, red ones enemies you can see, yellow is fighting |
| Z | The page Battle zones: which parts of the world matter most to your generals, and what they do there (see below). Click on the map to pick a battle zone |
| X | Measure distances: click points on the map, one after another. Three points or more also show the area inside. Right-click takes the last point back; X or Esc ends it (also the ruler under the mini map) |
| N | Waters on or off (also the button with waves under the mini map): the solid line is the edge of the territorial waters (12 nautical miles), the dashed one the economic zone (200). Point at the sea to read whose it is |
| C | The sandbox window, in a sandbox game (see below) |
| E | Economy: budget, taxes and spending, goods, building (also railways, roads, ports, forts, air-defence sites, radar stations and missile sites), and people and towns (or the buttons on the pages Money, Goods and Build) |
| B | Production: build new units: ground units at army bases, aircraft at airfields, missile launchers at missile plants, ships at naval shipyards (or Build units on the page Forces, or click such a building twice). Shift+click on Build orders five. Tick "Repeat" on a unit in the queue and the same one is ordered again each time it is finished. Several bases share the work, and a free one takes over a unit that waits at another. Older units can get newer weapons here. The Soldiers tab shows your active soldiers and the reserve, and sets military service |
| R | Research: the Technology tree, the Arms tree, and Nations: who has reached the great milestones, and how far you are (or the page Research). Double-click a technology to put it on your list, with everything it needs first. A gold star marks a milestone. Under "Auto research", tick Technology, Arms or both, and your centres pick for themselves |
| Right-click with aircraft | Inside the ring: patrol there. On an enemy unit or building: attack it, again and again until it is gone. On another airfield of yours: move there. H calls them home. While they wait they fly a racetrack course. Old fighters circle each other with guns; modern ones fire missiles from afar and go home when they have none left. They need the technology "First aeroplanes" and an airfield, and return by themselves to refuel |
| Right-click with missile launchers | On an enemy building or unit inside the ring: fire a salvo at it. You see every missile from launch to impact, with the time that is left. A regiment set to Attack fires by itself at what matters most to the enemy. Launchers come from a missile plant, or are built as a missile site (Economy); they need the technologies under "Missiles and radar" in the Arms tree. Modern air defence shoots missiles down, more often if a radar station helps it |
| Right-click with ships | On the sea: sail there. On one of your ports or shipyards: go in, to refuel, rearm and be repaired. On an enemy ship: attack it. On an enemy building near the coast: shell it with the guns. Red rings show how far guns and missiles reach, yellow ones the air defence. Warships within about 34 km of an enemy port close it: nothing gets in or out, and your troops can land there |
| Landing troops | Right-click an enemy town or coast with ground units. They board ships at your port, if your warships hold the waters in front of that coast |
| Aircraft on a carrier | Right-click your carrier with fighters, scouts or bombers: they move there and fly from it. Heavy aircraft cannot |
| Alert buttons (page Forces) | How ready your ground, air and sea forces are: None, Low, Medium, Full or Attack. On None everyone stays at the garrisons, which is cheapest, and nobody guards the border. Units you gave an order or a stance ignore it until you press "Follow alert" or "hand back" |
| M | Map grid on or off (the slider under the mini map sets how strong it is; moving it also switches the grid on) |
| V | Supply map: where your armies are well supplied (green), thinly (yellow) or not at all (red) |
| P | Population map: where people live |
| L | Government: your leader, how firmly the state holds and why, the next election, reforms, and lands that want independence (see below) |
| G | Diplomacy: war, peace and alliances, and who rules where (or the page State). The buttons above the list choose neighbours, enemies or friends; the box searches all countries |
| Mouse wheel | Zoom in and out, towards the mouse pointer |
| Drag (left or middle button) | Pan the map. East and west it goes round the world |
| W A S D or arrow keys | Pan the map |
| Space | Pause or resume |
| 1 to 8 | Speed 1×, 2×, 5×, 10×, 50×, 100×, 500×, 1000×. From 50× on it goes as fast as your computer can; the top bar shows the real speed when that is less |
| F1, F2, F3, F4 | Map mode: terrain, political, elevation, resources (or the buttons under the mini map) |
| F | Fog of war on or off |
| F10 | Frames per second on or off (also in the menu under Settings) |

Your units stand on **blue**, enemies on **red**, everyone else on grey, and each flies its country's flag. Units stand on their hex, and nothing pushes them aside. Zoomed in, each hex has a picture with a small label: the flag, and an upright strength bar for every unit there (more than six: their number and one bar, the average). Zoomed out, only a plate with the flag is left; a thicker pile means more units. When enemies fight in one hex, or a town or building is there too, each has its own place in the hex. Point at a unit to read about it.

The game opens on the start screen: press "Continue" to go on with your last game, "Load game" for an older one, or start a new game or a quick test: pick where (the made-up continent, or the **Earth**), pick a date (1900, 1910 and so on to 2020, or a great event such as 1914 or 1939), pick a country (in the list or on the map), choose how often strikes, coups, independence and wars of others happen (None, Low, Medium, High), then press "Begin as …". Only then is the game made, and the clock does not run until it is ready. Hover over "?" in the top bar for this list of keys.

In a very big war the computer may not keep up with 50× and more. In the menu under Settings, "In big wars, prefer" says what then counts more: a smooth picture or fast time.

The game saves by itself every 5 minutes of play (change this in the menu under Settings) and when you leave it through the menu or close its window. The last 3 of these are kept. Stopping it with F8 in the editor does **not** save. Saved games are in `%APPDATA%\Godot\app_userdata\Empire (working title)\saves`.

The first launch builds the map, which takes about 20 seconds. After that the map loads from a cache in a fraction of a second. If the map ever looks wrong or out of date, delete the folder `%APPDATA%\Godot\app_userdata\Empire (working title)\map_cache` and the game will build it again.

## The Earth

Choose **Earth** under "Where?" on the start screen. The countries are those of the date you pick: 57 in 1900, 173 in 2020, with their real borders, capitals, towns and (simplified) flags. A colony belongs to its owner until the day it became independent. Pick a country from the list (there is a box to search in) or click it on the map. In 1900, 1914 and 1939 the wars of that day have already begun. From a terminal: `-- --map=earth --start=1939 --player=France`.

While you play on the Earth, countries that came later in reality ask for independence around their time. If the land is yours, you are asked: open Government (L) and agree or refuse within 30 days. You can also let a land go at any time there.

## Governments, elections and alliances

- **Government.** Each country is an absolute monarchy, a constitutional monarchy, a democracy, a one-party state or under authoritarian rule. Each is good at some things and bad at others; the window (L) shows what yours does. The leader's traits add to that.
- **Stability** is in the top bar next to approval. Approval, police and a steady leader raise it; war weariness and lost land lower it. Below 35 there are strikes, below 25 the army or the people may throw the government out.
- **Elections** depend on approval. If you lose, you go on with a new leader who has promised something: keep it within a year, or approval drops.
- **Reform** changes the government in half a year. Until then the state is shakier.
- **Allies** come to your help when you are attacked, and expect the same of you. In the same war your troops and supplies may pass through their land. A country agrees to an alliance when relations are at 50 or more; envoys help (Theaters, Diplomatic focus).

The numbers are in `data/governments.json` and `data/diplomacy.json`.

## Sandbox mode and quick tests

**Quick test** on the start screen starts a ready-made situation at once: a border war, a modern war, a missile war, a naval war, a late game with 4,000 units, a huge war with 30,000 units on three continents, an air war, units cut off behind the enemy's lines, an enemy about to surrender, an attack on you, theaters, or a rich country at peace. They are in `data/situations.json`; you can change them or add your own. From a terminal: `-- --test=border_war`. At the end of the list are other maps to try, from `data/maps.json`.

**Sandbox mode**: tick it under the list of countries when you start a game, or switch it on later in the menu (Esc). C opens its window. Pick a country at the top (any country, or all), then a page:

| Page | What it does |
|---|---|
| Units | Put any model on the map, up to 100 with each click; finished buildings; heal, refill, hurt, move or remove the units you have selected |
| Money | Money and goods; finish everything that is being built |
| Research | Everything up to an age, or one technology; the newest weapons for the whole army |
| Land | Claim land: one hex with each click (or hold the button and drag), with a bigger brush, or a whole country with one click. It works on the sea too: claim the waters around an enemy port, and no troop ship or merchant ship of theirs gets through until the waters are taken back |
| World | War, peace and relations between any two countries; another government or leader; create a country that does not exist; how often strikes, coups, independence and wars of others happen |
| People | Set the population; hold approval, stability, unemployment or GDP where you want them |
| Rules | Build at once, everything free, no research needed, always supplied, cannot be hurt, stands still; and for you: see everything |
| Time | Jump ahead a day, a week, months or years |

Such a game is marked "sandbox" in the list of saved games.

## Theaters and battle zones

A theater is a country, or a part of a big one. A battle zone is a smaller piece of it, about 160 km across. Press Z, or open Battle zones in the bar: the map shows every theater in its own colour, with its name. Pick one on the map or in the list. Click "2 Battle zones" to see the zones of that theater, with the same numbers and colours on the map and in the list. For each you can choose:

| Setting | What it does |
|---|---|
| Military priority | None, Low, Medium, High: how many of your units stand there, compared with elsewhere |
| Military focus | Defensive: guard the towns too and never march out. Balanced: do what the alert level says. Offensive: gather at the border near it and, in a war, take it |
| Garrisons | Maximize: units in every town. Clear: nobody stays in the towns |
| Structure auto repair | On or off. Repairing bombed buildings costs money |
| Release disloyal land | Give land there that was another country's at the start back to it. Relations get better |
| Diplomatic focus (theaters) | None, Limited, Balanced or Aggressive offers: envoys improve relations with the countries there, for money every day |
| Espionage priority (theaters) | None, Cautious, Moderate, Aggressive: spies watch battle zones and steal technology. The bolder they are, the more they bring and the more often they are caught |

A setting for a theater counts for all battle zones in it. Units with your own orders are left alone, and so are those that do not follow the alert level.

## Where things are

| Folder | What is in it |
|---|---|
| `scenes/` | Godot scenes (`.tscn`): what is on screen and how nodes are arranged |
| `scripts/core/` | Things the whole game shares: the game clock, saved games, settings |
| `scripts/map/` | Map generation, the hex grid and the camera |
| `scripts/countries/` | Countries, territory, borders, diplomacy |
| `scripts/units/` | Ground units, movement and pathfinding, aircraft and ships |
| `scripts/combat/` | Combat on the ground, and missiles against targets on the ground (combat at sea is in `scripts/units/navy.gd`) |
| `scripts/economy/` | Commodities, facilities, budget and population |
| `scripts/ui/` | Panels, menus and the start screen |
| `theme/` | How buttons, windows and lists look; made by `tools/make_theme.gd` |
| `shaders/` | Small programs for the graphics card: map modes, borders, fog of war, grid and hex outlines |
| `assets/` | Sprites and fonts |
| `data/` | Game data you can edit: the mountain ranges, the countries, the units (speeds, sight, equipment, what they cost to build), roads and railways, when countries go to war, the economy (goods, buildings, taxes, spending), population (towns, growth, work), the research tree, the start dates, the maps and the quick tests; `data/earth`: the Earth (see below) |
| `tests/` | Automated checks that run without opening a window |
| `reference/` | The browser prototype and the handoff notes. Godot ignores this folder. |

Files ending in `.uid` and `.import` are created by Godot. Keep them, and commit them to git with the file they belong to.

## In the Godot editor

Godot 4.8 runs the game inside the editor, in the **Game** tab at the top. If F5 seems to do nothing, look there: the game may already be running. **F8** stops it. To get a separate, bigger window, turn off "Embed Game on Next Play" in the Game tab's menu.

## Running the automated checks

From Git Bash in this folder, this runs all of them side by side (about a minute, 8 at a time):

```
bash tests/run_all.sh
```

Add names to run only some, for example `bash tests/run_all.sh test_units test_ui`. To run one from any terminal:

```
"C:\Users\Marint\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe" --headless --path . --script res://tests/test_step1.gd
```

Use `test_map.gd` (the map), `test_countries.gd` (countries, borders, cities, resources), `test_units.gd` (units, roads, ships, routes, sight), `test_combat.gd` (war, combat, capture, surrender, the computer generals), `test_air.gd` (airfields, range and fuel, fights in the air, bombs), `test_defence.gd` (anti-aircraft guns and missiles, forts, ports, the fighting power), `test_missiles.gd` (missiles from launch to impact, shooting them down, radar), `test_navy.gd` (ships, fights at sea, submarines, carriers, blockade, landings), `test_economy.gd` (buildings, trade), `test_economy_year.gd` (a year of economy), `test_works.gd` (building roads and railways), `test_supply.gd` (ammunition, supply, computer countries going to war), `test_command.gd` (units acting by themselves, falling back, backup), `test_alerts.gd` (alert levels, neighbours reacting), `test_population.gd` (people, towns, work), `test_production.gd` (building units, the reserve, queues, computer countries recruiting), `test_research.gd` (the tree, money, what technologies give, newer weapons, tanks, auto research), `test_research_years.gd` (computer countries learning for 400 days), `test_starts.gd` (the start dates), `test_save.gd` and `test_save_ui.gd` (saving and loading) , `test_sandbox.gd` (sandbox mode and every quick test), `test_theaters.gd` (theaters and battle zones), `test_waters.gd` (maritime borders, closed ports), `test_earth.gd` (the Earth and its countries by date), `test_governments.gd` (governments, leaders, stability, elections, parliament), `test_alliances.gd` (allies in war and peace), `test_new_countries.gd` (independence, uprisings), `test_maps.gd` (other map sizes, 24 countries), `test_thinking.gd` (the C++ and script versions of the same decisions agree) or `test_ui.gd` (plays the real game: start screen, clicks, orders, economy window, building, keys, speeds; fails on any error) in place of `test_step1.gd`. Each check prints `PASS` or `FAIL`. `bench_fights.gd` measures how often units turn back and how long fights last (`-- 30 1` means 30 days, and the seed 1). `bench_war.gd` measures how fast four wars at once run; `-- 5 2` after its name means armies five times as big, for two game days; a third number adds aircraft of that era (1 to 7). `bench_situation.gd -- late_game 0.35` measures each part of the game in a quick test, `bench_attack.gd` the stutter when a full attack is ordered.

## Where the Earth comes from

The files in `data/earth` were made with `tools/import_earth.py` and `tools/import_nations.py` (their first lines say from what, and where to get it). You do not need them to play or to change the game.

- Borders: **CShapes 2.0** (Schvitz, Rüegger, Girardin, Cederman, Weidmann, Gleditsch; ETH Zürich), https://icr.ethz.ch/data/cshapes/, licence CC BY-NC-SA 4.0. The files made from it (`owners_*.bin`, `nations.json`) are under the same licence: name the source, share alike, and **do not sell** a game with them.
- Coasts, lakes, rivers, mountain ranges, towns and land cover: **Natural Earth**, https://www.naturalearthdata.com, public domain.
- Heights: NOAA National Centers for Environmental Information. 2022: ETOPO 2022 15 Arc-Second Global Relief Model. https://doi.org/10.25921/fd45-gt74

## Words you will see in the code

- **Node**: one building block in Godot (a label, a sprite, a camera...). A **scene** is a tree of nodes saved to a file.
- **Script**: code attached to a node that tells it what to do.
- **Autoload**: a script Godot creates once at startup that every other script can use by name, such as `GameClock`.
- **Shader**: a small program that runs on the graphics card for every pixel. The map modes, borders and fog are shaders, which is why they cost almost nothing.
- **Signal**: a message a node sends out ("the speed changed!") that other nodes can listen for.
- `_ready()` runs once when a node starts. `_process(delta)` runs every frame, and `delta` is the number of seconds since the last frame.
