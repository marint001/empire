# Design and progress

This is the living plan for the Godot version. It is kept up to date after every step.
The full design document is the Claude Doc "Military country-building game: design and progress" (https://claude.ai/artifact/C9zPxRtWNRzwD9douaKRFj).
The browser prototype v6 is in `reference/air-defense-prototype-v6.html`. It is the reference for all rules and algorithms: port them, don't reinvent them.

## The game in one paragraph

A single-player, real-time-with-pause military grand strategy game on an original continent. You build a country and fight wars that you can watch on the map: units moving, tracers, artillery arcs, and missiles tracked from launch to impact. It is in the spirit of Supreme Ruler, with no Supreme Ruler art, data or tech tree.

## Decisions

| Topic | Decision |
|---|---|
| Engine | Godot 4.8, standard edition, GDScript; the work done for every unit is in C++ (`native/`), and the game does not start without that library |
| View | 2D top-down map |
| Time | Real time with pause, 1×, 2×, 5×, 10×, 50×, 100×, 500×, 1000× (keys 1 to 8). From 50× on, only as many steps are made as fit in a frame, so the computer sets the real speed; the top bar shows it when it falls short. 1 sim second at 1× = 5 game minutes, so at 100× a game day passes in about 3 seconds. Fixed 0.02 s simulation steps; marching, firing and capture are worked out 10 times a sim second. |
| Scale | 1 map unit = 1 km. World 5,120 × 2,600 km: the prototype's 4,000 km with 560 km of ocean added on each side. |
| Round world | The map wraps around east to west (owner's choice): the camera, ships, sight and distances all cross the join, which lies in open ocean. North and south have an edge. |
| Terrain | The coastline is the prototype's (so countries keep their places), and the land inside is our own design: mostly plains, hand-placed named mountain ranges (`data/mountain_ranges.json`), patches of hill country, large forests, and rivers that follow the land to the sea. Each terrain has a clearly different colour. |
| Grids | 10 km pointy-top hexes with odd rows shifted, for territory and building (5 km later if performance allows). A 20 km square grid for pathfinding. |
| Countries | 8 fictional: Valdoria, Kharzan, Ostrevia, Marenta, Draskov, Solvane, Kaishima (islands), Lumaran Islands. Listed in `data/countries.json` (editable). |
| Borders | Each country spreads from its capital; mountains, hills and big rivers slow it, and each country has its own border noise (the prototype's ±210 km). So borders follow ranges and rivers but still wander. Islands go whole to the nearest capital (island nations count as closer). |
| Map modes | Terrain (with territory tint and fog), Political, Elevation (height colours and 250 m contour lines), Resources. F1 to F4. |
| Fog of war | Terrain mode only: bright within sight of your sensors, dimmed on your own land, dark elsewhere. Other countries' cities and installations are always shown (known from maps); their field units only while seen, then faded where last seen. Toggle with F. |
| Map panel | Bottom right: the four map modes, and switches for fog, supply (V), people (P) and the map grid (M) with a slider for its strength. The grid starts switched off. |
| Whose units | Every unit flies its country's flag (original designs, editable in `data/countries.json`) and stands on a coloured base: blue for the player, red for countries at war with the player, grey for the rest. Zoomed out below 0.75 they are dots in the same colours with a white rim. |
| Stacks | Units of one country in the same hex are drawn as one picture, on that hex, with a strength bar each (more than six: a number and one bar). Nothing moves a picture off its hex. Pointing at it lists every unit. A click selects them all, further clicks pick them one by one. |
| Sight (1900) | Realistic: infantry 8 km, cavalry patrols 20 km, artillery 6 km, cities 15 km, forts 15 km, observation balloons 40 km (the prototype's border radar, before radar exists). Radar, aircraft and satellites come later through research. |
| Waters | As in real life: 12 nautical miles (22.2 km) of territorial waters and 200 nautical miles (370.4 km) of economic zone from the nearest coast; between two coasts the border is the line in the middle. Who takes a coast gets its waters. An enemy can also claim waters with warships (from step 11 on; until then in the sandbox). Ports never close, but troop ships and merchant ships cannot pass through waters that an enemy holds, until an own warship takes them back (step 11; until then the sandbox). Ships already at sea sail on. A country whose ports are all cut off has no trade by sea. Peace gives waters back. |
| Units in 1900 | Infantry and cavalry divisions and artillery regiments (no tanks yet), a fort and a balloon post per country. Real equipment: Lee–Enfield, QF 15-pounder (west); Mosin–Nagant M1891, Putilov M1900 (east). Data in `data/units.json`. |
| Movement | Realistic 1900 speeds (owner's choice, for now): infantry 5 km/h, cavalry 10, artillery 4, by train 30 km/h, troop ships 22 km/h; country roads 1.25×; forest and hills 0.7×, mountains 0.4×. At peace, troops stay in their own country. |
| Orders | Right-click marches, Shift+right-click adds a further stop. A group goes to one hex and stands there together, up to four units; a bigger group fills more hexes side by side, each with its share of the artillery. Right-click on an own unit joins it. Across open land units march straight; on roads and railways they follow the line. |
| Roads and rail | Generated at the start: railways from each capital to its towns; roads to forts, balloon posts and harbours, and across each border between the nearest towns. The player builds new ones from the Build tab, on their own land; computer countries build railways where the way by rail between two towns is a long detour. Tiers in `data/ways.json`: steam, diesel, electric, high-speed; country road, paved road, motorway. Only the first of each can be built until the research tree exists. |
| Towns and ports | Towns can be on islands (the prototype's rule), kept 60 km from the map edge. A town by the sea, or alone on its island, is a port; a country with no port on its home land gets a harbour on its nearest shore. Troops sail between their own country's ports (boarding takes 6 hours). |
| Combat (1900) | Rifles and machine guns at about 3 km, field guns at about 6 km (artillery hits what other units and balloons spot for it), fort guns at 7 km. Every unit has 100 strength. One at full strength takes off about 64 (infantry), 36 (cavalry) or 104 (artillery) a day, less through cover from terrain, standing still and a nearby own fort; a beaten unit on the run takes 1.5 times as much. An even fight is decided in one to two days (about 45 seconds at 10×). It was four times as slow until step 7c-fix; the owner found that too long. Air defence and aircraft arrive later through research. Numbers in `data/units.json`. |
| Capture | Infantry and cavalry take enemy hexes within 10 km unless an enemy field unit is within 20 km. A city or fort goes with its hex; a balloon post is dismantled. Once a day, land cut off from its country's cities and troops falls to the enemy holding the land around it. |
| Government | Five kinds (absolute and constitutional monarchy, democracy, one-party state, authoritarian rule), each with strong and weak sides, and a leader with one or two traits. Real leaders at the start dates up to about 1991, made-up ones after that and as successors. Stability (0 to 100) says whether the state holds: low means strikes, then coups and revolutions. Elections go by approval; losing one brings a new leader with a promise, not the end of the game. The player never has to ask parliament for a war (it was so for a day and was no fun); computer countries with a parliament still need its vote. How often strikes, coups, independence and wars of others happen is chosen when a game is made: none, low, medium or high. Numbers in `data/governments.json`. |
| Alliances | Allies of a country that is attacked join by themselves; the player is asked, and loses the ally by saying no. In the same war they let each other's troops and supplies through, give each other's land back, and make peace together; the player always decides alone. On the Earth the friends of the date are allies from the start. |
| New countries | On the Earth every later country asks for independence around the time it got it in reality, sooner when the state that holds it is shaky. The player says yes or no in the Government window; a no shakes the state and may bring an uprising. Conquered countries can rise again on every map. Numbers in `data/diplomacy.json`. |
| Diplomacy | Computer countries go to war when it looks worthwhile: bad relations, a weaker or distracted neighbour, no other war on their hands. Also against the player (owner's choice), but not in the first 180 days, and with about 12 days' warning ("Intelligence: … is gathering troops at your border"). Relations run from -100 to 100 and shift by chance, border incidents and wars. The player declares war and offers peace in the Diplomacy window (G). Peace is accepted below 85% of starting land, when war-weary, or by chance (25%); a losing or tired enemy offers it itself. Troops in the other country's land march home after a peace. Numbers in `data/diplomacy.json`. |
| Combat supply | Units carry ammunition for 2.5 to 4 days of steady fire. Below 25% they hit less hard; at 0% they cannot fire, and pull back by themselves to resupply if supply is poor where they stand. Supply comes from own cities and forts by train and then wagon (4 km/h), only over own land: full within 12 hours, none beyond 72. Ammunition is taken from the country's military goods. Vehicles will use fuel (petroleum) in the same way; there are none in 1900. Each country starts with a railway from its capital to its border. |
| Units acting by themselves | Each of the player's units has a stance: Hold (only orders), Defend (the start: attacks invaders near its post, falls back when badly hurt), Attack (also marches on the nearest enemy units and cities) or Reserve (goes back to its garrison, waits there, and is first to answer calls for backup; it calls off what the unit was doing). A direct order always comes first, and where it ends is the unit's new post. Halting a unit sets it to Hold. They know only what the player can see. |
| Falling back and backup | Below strength 35 a unit falls back to the nearest own city or fort with no enemy within 40 km, recovers to 70, and returns. In sight of the enemy with strength below 60 or ammunition below 30%, it calls for backup: up to two units that are not in contact come from within 400 km (reserves 800 km), hold the enemy off, and go home when it is over. The same for computer countries. |
| Population | People live on every hex (more on plains and rivers). Settlements grow beside buildings and harbours towards the number of people the work there can feed; railways, harbours and rivers help. Newcomers leave the countryside around. Village from 5,000, town from 20,000 (a real town: name, sight, supply, factories near it, a free country road), city from 100,000. Without work it shrinks again. Natural growth about 0.9% a year, more with health spending, less with hunger and war. Numbers in `data/population.json`. |
| Work | Soldiers are missing from the workforce. Only part of the workers can fill jobs in mines and factories, more where people live in towns; too few workers slow every building. Education slowly makes workers more productive. |
| Unit production | Army bases build ground units, airfields aircraft, missile plants missile launchers (owner's choice: a building of their own), naval shipyards ships. The game always says "build", never "train" (owner's choice). The player places them like other buildings: shipyards on the coast, the others within 90 km of an own city. Every country starts with one army base. A unit costs money, military goods and men from the reserve, paid when work on it starts, and takes 40 to 50 days (infantry $40M, 15 goods, 15,000 men, 45 days). One at a time per building, with a queue of up to 10. Cancelling gives back the cost of the days that are left. At most 10% of the people who can work may be soldiers. Repeat belongs to each unit in the queue: when it is finished, the same one is ordered again. Infantry, cavalry and artillery need no research, nor do shipyards and the first ships; airfields and missile plants do. A captured building loses its queue. Computer countries follow the same rules: they replace losses, want half as many units again in a war, and rebuild a lost army base. |
| Soldiers | Active soldiers are in units and missing from the workforce. The reserve has done its service and works at home. New units and replacements for hurt units come from the reserve; when it is empty no unit can be built and hurt units stay hurt. Military service (slider in Production, Soldiers) sets its size: 3% of the people who can work at the start, up to 12%; it fills in about half a year, costs $0.004M a day per 1,000 men, and costs approval above 4%. Of the men lost in battle a fifth are killed, the rest are back in the reserve after about two months. Computer countries call up 6% in a war. |
| Alert levels | One each for Ground, Air and Sea, on the page Forces of the command bar. None: everyone in reserve at the garrisons, no guards, aircraft stay on the ground. Low: a quarter stand by at their garrisons, the rest in reserve (the start). Medium: half guard the border. Full: all guard the border. Attack: in a war all advance and attack; in peace like Full. In a war they guard the border with the enemy; a country without a land border guards its towns. For aircraft the level says how many of each sort stand ready to take off by themselves (a quarter, half, all); on Attack they also cross the border. Units with an order or stance from the player ignore it until handed back. Upkeep of field units ×0.7, 0.85, 1.0, 1.2 and 1.3. Full alert in peace alarms the neighbours: relations −15 (half with a friendly country), −2 more every 10 days, and they go to full alert too, until 10 days after the player lowers it. While the player is at war they do not mind. |
| Prices and growth | The owner found prices too high for the income. Buildings, railways and units cost half or less, upkeep about two thirds: Valdoria earns about $9M a day at the start instead of $2M. Population grows about 2% a year (the USA of 1900) instead of 0.9%, more with health care and high approval. |
| Beaten units | A unit under fire marches at 15% of its speed until it is out of the hex where the fight caught it (and at least 5 km from there); after that it is not caught again by the same fight. It falls back below strength 25 (was 35) and takes double damage while doing so. In four 60-day tests of four wars, about 40% of beaten units are now destroyed (was 17%). Numbers in `data/units.json`. |
| Research tree | 155 technologies in 7 eras (`data/research.json`): Technology (industry, farming and medicine, energy, transport, electronics, state and society) and Arms (infantry, cavalry and scouts, artillery, tanks, army organisation, scout aircraft, fighters, bombers). Besides units and output they give population growth, faster research, building and training, sight, tax income, approval, repair, supply and fewer dead. Ships are in the tree but locked until the game has them. Auto research has two tick boxes, Technology and Arms, and keeps every centre busy by itself; what the player picked goes first. 17 technologies that change the balance of power are milestones (gold star, `milestone` in the data file); the Nations tab compares every country on them, without units. Each technology has the year it came into general use in the real world (`year`). Each country starts with two research centres; each works on one technology. The Research spending (1% of the economy at the start) pays for it, and what the centres cannot use stays in the treasury. A technology costs 20% more for each era it is ahead of the average country. The later eras cost so much that they need a big research budget. Computer countries choose for themselves and build up to four centres. |
| Unit models | Each line has a model per era with real equipment for west and east. Rifles hardly hurt armour (`damage_hard`, `armour`), and each newer model is tougher (`defence`). Vehicles need fuel. Production offers the newest model of each line and the one before it. A unit in the field can be given the newest model of its line: half the price, 10 days, standing still on its own land, out of battle. |
| Several bases | Orders in the Production window go to the base that can start first, unless the player picks one. A base with nothing to do takes over a unit that waits at another. |
| Aircraft | Scouts, fighters and bombers, 19 models with real equipment, speeds and ranges (`data/units.json`). They live at an airfield (at most 5 units each, within 90 km of a town) and work up to 40% of their range from it, so that they get back; a ring shows it. Right-click: patrol, attack or bomb again and again, or move to another airfield. H calls them home. They come back by themselves when fuel runs low, take about 8 hours to refuel and rearm, and crash if they run dry. Without anything to fight they fly a racetrack course over their place. Fighters of the first ages close in and circle each other with guns; from 1961 on they fire missiles from afar (35, 80 and 130 km by age), keep their distance and go home when the missiles are gone. An aircraft much slower than its enemy hardly gets a shot. Bombs hurt troops, and buildings make less the more they are bombed (repaired 3% a day); troops shoot back a little. Aircraft over a country's own land are always noticed. In peace they stay out of other countries. If the airfield is captured, those with fuel escape to another one. Bombs are military goods; below 20 in store the troops get them first. |
| Missiles | Ballistic missiles (4 models, 180 to 550 km) and cruise missiles (2 models, 1,000 and 1,500 km), as regiments on vehicles or as a missile site (ballistic only). Right-click an enemy building or unit inside the ring to fire a salvo; two salvos are a full load, with 3 hours between them. Every missile flies by itself, slower than in life so that it can be watched (ballistic ones about ten times). Early ones miss by kilometres, modern ones by metres. Air defence from "First SAMs" on stops cruise missiles, only the long-range systems of eras 6 and 7 stop ballistic ones, and only on their way down. Towns themselves are no targets. No country has missiles at a start date; computer countries build and use them by themselves, and keep their last 20 military goods for the troops. |
| Ships | 22 models in 5 lines: gunboats, destroyers (frigates later), battleships (cruisers later), submarines, carriers. Every country with a port begins with a fleet and a shipyard; on the Earth its size follows people, wealth and technology, 1.4 times for island nations. Ships refuel, rearm and are repaired within 40 km of an own port or shipyard, and sail there by themselves when badly hurt or out of ammunition. Guns fire all the time within reach, torpedoes and missiles in salvos; destroyers near the target shoot missiles down. |
| Submarines | Nobody sees them, except for a while after they fire, or when a ship with sonar or an aircraft comes close. Only depth charges and torpedoes reach them. Off enemy ports each stops 5% of the sea trade, at most half. |
| Carriers | A deck is an airfield that sails. It holds light aircraft only, which fly from it as from land. If the carrier sinks, what stood on it is lost, and what is in the air looks for another field. |
| Blockade and landings | A warship within 34 km of an enemy port or coast takes the territorial waters there; two days after the last one has left they are free again. A closed port has no sea trade. Troops may land on an enemy coast whose waters are held, within 140 km of their goal. Computer countries do all this too. |
| Straits, canals, rivers | The Bosporus, Kerch, Suez, the Saint Lawrence and Panama (from August 1914) are open to all ships (`data/earth/passages.json`). Gunboats also sail up the big rivers; other warships do not. |
| Radar | Radar stations (160, 280 and 420 km) see aircraft and missiles, but nothing on the ground; low cruise missiles only at 45% of that. With radar, fighters rise before bombers cross the border, and air defence hits missiles more often. |
| Selecting units | Click, Shift+click, Shift+drag, double-click or Ctrl+click for every unit of that model, and the page Forces: all ground, air or sea units, and one button per model. |
| Screen | Everything the player commands is in one bar along the bottom (the owner chose sample B): the mini map, then a tab for each department (Land, State, Money, Goods, Research, Build, Forces, Battle zones, Sandbox). It can be hidden (Tab, or the button at its right end). What is selected takes its place in the bar. Big windows are for the details. News comes as round icons with a number under the top bar. A plate with flag and name stands at each capital. |
| Heights | Shown in metres on a curved scale: plains 0 to about 300 m, hills about 500 to 700 m, mountains from about 1,200 m, highest peaks about 5,000 m. |
| Start | 1 January 1900, the start of any later decade up to 2020, or a great event: 1914, 1929, 1939, 1947, 1962, 1991 (`data/starts.json`). A later start gives every country the technologies of that year, and people, towns, buildings, roads, units and money to match; 1914 and 1939 open with a war between groups of countries. A start screen lists the countries (capital, people, army, resources, neighbours); the clock stays locked until the player picks one. Everyone starts at peace. |
| Economy (1900) | The prototype's economy with 1900 numbers (`data/economy.json`, editable): 11 goods, 15 kinds of building, taxes, government spending, approval, unemployment. People heat with coal and light with kerosene; electricity is new and cannot be traded abroad. Automatic trade is private business: it does not pay into the treasury (in the prototype it did, and 1900 governments became absurdly rich), but imports pay the tariff. The player's Buy and Sell buttons are government trade. Starting taxes and spending are 1900 levels (income tax 14%, health 1% of GDP...), and approval is measured against those levels, not modern ones. A country starts with about $3B and a budget near balance, enough for a few buildings a year. |
| Building | The player places buildings on green hexes: farms on open farmland, mines on deposits, sawmills in forest, power stations and factories within 90 km of an own city. Construction takes 20 to 60 days. Buildings change hands with their hex in war. Computer countries build for their worst shortage. |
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
| 4 | Units, movement, road-network pathfinding, left-click select and right-click move, early sensors | Done |
| 4b | Realistic sight, island towns, troop ships between ports | Done |
| 5 | Combat for 1900 (rifles, artillery, forts), diplomacy, capture, surrender, computer generals. Air defence and the air force come with research, as there were none in 1900. | Done |
| 6 | Economy, start screen, panels | Done |
| 6b | Round world; clearer taxes and spending | **Done, waiting for playtest** |
| 7a | Performance, orders and pathing polish, realistic roads and railways with tiers and construction | **Done, waiting for playtest** |
| 7b | Combat supply; computer countries can attack the player; selecting units by type | **Done, waiting for playtest** |
| 7c | Units act by themselves, fall back and call for backup; population, towns and labour | **Done, waiting for playtest** |
| 7c-fix | Fixes after the owner's playtest: units that ran back and forth, faster fights, stacks, flags, dots, map panel, building pictures | **Done, waiting for playtest** |
| 7d | Unit production: army bases, airfields and shipyards, the Production window, computer countries build units | **Done, waiting for playtest** |
| 7d-fix | After the owner's playtest: about half the prices, faster population growth, active soldiers and a reserve | **Done, waiting for playtest** |
| 7e | Alert levels for ground, air and sea; neighbours react | **Done, waiting for playtest** |
| 7f | Research tree with 25 ground unit models, armour and fuel, newer weapons for old units; several bases share orders; beaten units no longer slip away | **Done, waiting for playtest** |
| 8 | Save and load, automatic saves, menu and settings; repeat in Production; tidier stacks | **Done, waiting for playtest** |
| 8-fix | After the owner's playtest: free bases take over waiting units, repeat for each unit, auto research, more than twice as many technologies | **Done, waiting for playtest** |
| 9 | Aircraft: airfields, flying with range and fuel, scouts, fighters, bombers; the Air alert level | **Done, waiting for playtest** |
| 9-fix | After the owner's playtest: alert level None, a grid slider that works, 500× and 1000×, separate auto research, start dates, milestones by country, buildings under units | **Done, waiting for playtest** |
| 10a | Air defence: anti-aircraft guns and missiles as regiments and as sites, forts and ports to build, strength dots, countries that begin ahead or behind | **Done, waiting for playtest** |
| E1–E5 | Faster foundation, Earth map, countries by date, politics, alliances: see "Planned: Earth, politics, and all CPU cores" | **Done, waiting for playtest** |
| 10b | Missiles that attack ground targets, tracked from launch to impact; radar stations | **Done, waiting for playtest** |
| 11 | Navy: shipyards, warships, landings, blockade, ships on rivers, canals; the Sea alert level | **Done, waiting for playtest** |
| 12 | Satellites, long-range and nuclear missiles, space programme | |
| 13 | Balance, help for new players, polish | |

## What to test first

How much it would hurt later if a part is broken and nobody noticed. High: later steps are built on it, or a game cannot go on. Medium: a game is less good, and it can be repaired at any time. Low: looks or comfort.

| Part | Rating | Why |
|---|---|---|
| Saving and loading (8) | High | Hours of play can be lost. A test compares a loaded game with the saved one number by number |
| Fights, falling back and backup (7c, 7f) | High | Aircraft and ships use the same rules |
| Aircraft: orders, range, bombs, coming home (9) | High | Air defence and missiles are built on it |
| Production, several bases, repeat, newer weapons (7d, 7f, 8-fix) | High | Airfields and shipyards use the same queues |
| Research (7f) | High | Everything later is unlocked by it |
| Money, goods and fuel over some years (6, 7d-fix, 7f) | High | If money runs out or piles up, every price has to change |
| Supply and ammunition (7b) | High | Fuel for aircraft and ships works the same way |
| Capture, peace and surrender (5) | High | A war that cannot end stops the game |
| Alert levels (7e) | Medium | Air and Sea will use them, but they can be repaired alone |
| Computer countries attacking and building (7b, 7d) | Medium | Too weak or too strong is a matter of numbers |
| Soldiers and reserve (7d-fix) | Medium | Numbers |
| Population and new towns (7c) | Medium | Slow, and mostly numbers |
| Building roads and railways (7a) | Medium | Stands on its own |
| Group orders and stacks (7a, 7c-fix) | Low | Comfort |
| Pictures, flags, dots, grid, map buttons | Low | Looks only |

## Planned: Earth, politics, and all CPU cores

Asked for and decided by the owner on 2026-12-28: this comes before missiles and the navy, and the game will not be sold, so the borders come from CShapes. The owner's goal: **late in the game, with very many units, still a smooth picture and fast time.** E1 to E5 are done (see the progress log). Everything marked "measured" was tried out on the owner's computer (24 threads).

### The list: what is left to build

Thirteen big steps, in this order. Each ends with a playtest by the owner.

| # | Step | Belongs to |
|---|---|---|
| 1 | Units in C++, with sight, contacts, firing, marching and capture. **Done 2026-12-29** | E1 |
| 2 | Drawing thousands of units: ready-made pictures sent to the graphics card in one go, each stack on its own hex, more or less detail by zoom; towns, buildings, roads and borders to match. Also: fps counter, `build_game.bat`. **Done 2026-12-29, waits for the owner's playtest** | E1 |
| 3 | Sandbox mode (cheats), see below. With it: quick tests, a data card for units, the mini map, theaters and battle zones, and a new layout of the screen. **Done 2026-12-29, waits for the owner's playtest** | new |
| 4 | All countries think on all cores: the generals, aircraft, sight and routes in C++. With it: the full controls of theaters and battle zones, envoys and spies, claiming land hex by hex, a measuring tape. **Done 2026-12-29, waits for the owner's playtest** | E1 |
| 5 | Map size as a setting, more than 15 countries. With it: maritime borders, racetrack holding and missile fights for aircraft, no stutter when a full attack is ordered. **Done 2026-12-29, waits for the owner's playtest** | E1 |
| 6 | Earth's land. **Done 2026-12-29, waits for the owner's playtest** | E2 |
| 7 | Countries, borders, cities and armies for every start date. **Done 2026-12-29, waits for the owner's playtest** | E3 |
| 8 | Politics: governments, leaders, elections, coups. **Done 2026-12-29, waits for the owner's playtest** | E4 |
| 9 | Alliances, independence, new countries. **Done 2026-12-29, waits for the owner's playtest** | E5 |
| 9b | The new screen: command bar, news icons, name plates. **Done 2026-12-29, waits for the owner's playtest** | new |
| | More research: the owner brings a list of things to add to the tree (now 170 technologies) | 7f |
| 10 | Missiles against ground targets, radar. **Done 2026-12-29, waits for the owner's playtest** | 10b |
| 11 | Navy: shipyards, warships, landings, blockade, rivers. **Done 2026-12-29, waits for the owner's playtest** | 11 |
| 12 | Satellites, long-range and nuclear missiles, space programme | 12 |
| 13 | Balance, help for new players, polish | 13 |

### How big a late game is

The owner's own late game in Supreme Ruler Ultimate: about 2,000 ground units, 500 to 600 aircraft and 500 to 600 ships; 3,000 to 4,000 units in all. The rest of the world is our own guess (no figures were found):

| Who | Countries | Units each | Together |
|---|---|---|---|
| The player | 1 | 4,000 | 4,000 |
| Other great powers | 7 | about 2,000 | 14,000 |
| Middle powers | 30 | about 250 | 7,500 |
| Small countries | 110 | about 40 | 4,500 |
| **The world** | **about 150** | | **about 30,000** (of them about 4,000 aircraft and 4,000 ships) |

Measured with the code of 2026-12-28, 4,000 units:

| | Now | Goal, with 30,000 units |
|---|---|---|
| Fastest possible speed, four wars | 12× | 100× |
| Longest single step | 82 ms (the generals) | 5 ms |
| Work per frame, 4,000 own units around the capital, clock standing still | 240 to 610 ms with a real window (2 to 4 fps); now 2 to 4 ms (280 fps and more) | 10 ms (60 fps and more): **reached** |

Step 1 has shown that C++ and many cores can do it for the units themselves: with 30,000 of them, marching, sight and combat take 12 ms per sim second (2 ms with 4,000). The generals were what was left: 144 ms with 30,000 units, all on one thread in GDScript. Since step 4 a late game with 10,000 units and a big war reaches 94× to 103× (it was 28×). With 30,000 units on a map of three continents (step 5) it reaches 13× to 22× in a real window, with 116 fps at 1× and 66 fps at 10×: good to play, not yet the goal. For 100× everything together must stay below about 8 ms. If it falls short, small countries far from any war get fewer looks per day.

### Sandbox mode (cheats)

Asked by the owner, who used a Workshop mod for this in Supreme Ruler Ultimate. A switch when starting a game (a running game can switch it on too); such a game is marked "Sandbox" in its saves. A window with these tabs, and everything works for **any** country, not only the player's:

| Tab | What it does |
|---|---|
| Units | Put any model anywhere, as many as wanted, for any country; heal, supply, move or delete units |
| Money and goods | Set or add money and every good |
| Research | Give one technology, an era or all; allow building units without research |
| Land | Claim one hex with a click, paint with a bigger brush, or claim a whole country |
| Diplomacy | War, peace and relations between any two countries; later alliances and governments |
| People | **What the mod could not do:** approval, population, unemployment and GDP. Approval and population can be set. Unemployment and GDP are results, so they are held at a value ("lock") or multiplied until released |
| Rules | Build at once, no upkeep, no fog, units that cannot be hurt, computer countries stand still |

It comes early because it also serves the tests: a late game with thousands of units can be made in a minute. Units, money, goods, technologies, owners of hexes and wars already have a function that changes them.

### The order, and why

The work on speed comes first, because Earth is too big for the code as it is. Earth comes before missiles and the navy (10b, 11), because both would otherwise be made for the small map and then changed. Politics comes after Earth, because real countries need it most.

| # | Step | You can playtest |
|---|---|---|
| E1 | Foundation: map size and number of countries no longer fixed in the code; units and searches in plain arrays; fast parts in C++ | The same game, but faster |
| E2 | Earth's land: coasts, heights, rivers, forests, climate, resources; the map is chosen on the start screen | Looking around on Earth |
| E3 | Countries by date: borders, colonies, capitals, cities, people, flags, for every start date | Playing any country from 1900 on |
| E4 | Politics: governments, leaders, elections, coups | Ruling a country |
| E5 | Alliances, independence of colonies, new countries during the game | A living world |

### Earth map

- **It is possible.** Real borders were drawn on a hex grid for seven start dates: `reference/earth-preview-1900.png` and `earth-preview-1939.png` (each colour is one territory; colonies are not yet joined to their owners).
- **The made-up continent stays** as a second map. It costs little once the size is no longer fixed, it is quick to test on, and the tests depend on it.
- **Size:** 16 km from hex to hex, as the owner remembers it from Supreme Ruler (not confirmed), and 32 km movement cells. Real distances, real speeds. If it turns out too slow, 20 km is the way out; the size becomes a setting of the map in E1.

| | Now | Earth, 20 km | Earth, 16 km | Earth, 10 km |
|---|---|---|---|---|
| Hexes | 155,000 | 1.8 million (measured) | about 2.8 million | about 7 million |
| Land hexes | about 55,000 | 549,000 (measured) | about 860,000 | about 2.2 million |
| Small countries | | Belgium about 90 hexes, Luxembourg about 7 | Belgium about 140, Luxembourg about 12 | Belgium about 350 |

- **Flat map of a round world:** on a flat map the north is stretched; Russia gets 125,000 hexes, about twice its true share. So `Globe.distance` will shorten east-west distances towards the poles, and every row of hexes gets its true area, for people, farms and land share.
- **Sources:**

| For | Source | Licence |
|---|---|---|
| Coasts, lakes, rivers, cities, names of mountain ranges | Natural Earth | Public domain |
| Heights | ETOPO 2022 (NOAA), 466 MB, shrunk once by an import tool; only the small result goes into the project | Terms to be checked |
| Borders, exact to the day, 1886 to 2019 | CShapes 2.0 (ETH Zürich) | CC BY-NC-SA 4.0: free, credit needed, **not in a game that is sold** |
| Borders for a few years, may be sold | historical-basemaps | GPL-3. Its Africa of 1900 is wrong: 12.6% of the world's land has no owner |

- **Countries by date** (territories in CShapes, colonies counted one by one): 149 in 1900, 150 in 1914, 172 in 1939, 169 in 1947, 164 in 1962, 172 in 1991, 181 today. How many are independent has to be sorted out, because CShapes does not say who owned a colony: that table has to be made.
- **To correct by hand:** Greenland and inner Arabia have no owner in 1900; in 1939 Austria is separate from Germany and Manchukuo is missing; nothing after 2019.
- **To make for every country and date:** flag, capital, towns, people, economy, army, technology, relations. Great powers by hand; the rest by rules from people, land and level of industry.
- Very small territories (about 13 have fewer than 20 hexes) get at least their capital's hex.

### Politics

Built in step 8 (see the progress log), without colonies as a government of their own: they are part of their owner until they ask for independence.

Fits onto what is there: approval, taxes, relations, military service, war-weariness. Numbers in a new `data/governments.json`.

| Government | Strong at | Weak at |
|---|---|---|
| Absolute monarchy | Decides alone; loyal army | Slow research; revolution when approval is low |
| Constitutional monarchy | Stable | Middling at everything |
| Democracy | Research, trade, high approval | Elections; tires of war quickly; a computer country needs the vote of its parliament for a war of attack |
| One-party state | Fast building, much military service | Costly police; trade; corruption |
| Military dictatorship | Cheap, large army; wars at any time | Coups; low approval; bad relations |
| Colony | Goods and soldiers for its owner | Wants independence, more so after 1945 |

- **Stability** (0 to 100) is a new number beside approval: approval says whether people are content, stability whether the state holds. Low stability brings strikes, then a coup, revolution or civil war.
- **Leader:** name, age, and two or three traits, such as "general", "reformer" or "warmonger". Historical leaders at the start date, made-up successors afterwards. They leave by election, death or coup.
- **Elections** depend on approval. Losing one does not end the game: the player goes on with the new government, whose promises change what people expect.
- **Changing the government:** by reform (slow, costs stability) or by revolution (sudden).
- **Computer countries** follow the same rules, so a democracy attacks less often than a dictatorship.
- **Alliances** follow in E5; the two blocs do not fit Earth before 1947.

### Using all CPU cores

**What was measured** (48 equal jobs; how many times as fast as on one thread):

| Kind of code | 4 threads | 8 | 16 | 24 |
|---|---|---|---|---|
| GDScript working on objects (as units are now) | 0.9× | 0.2× | 0.1× | 0.1× |
| GDScript working on plain arrays | 3.0× | 5.6× | 9.6× | 11.5× |
| Our route search (arrays, but the queue is an object) | 2.6× | 4.4× | 2.4× | 1.5× |

- **More threads can make it slower.** With objects, 24 threads take 11 times as long as one. So "put everything on threads" would harm the game; the data has to change first. (Measured in the editor's version of Godot; to be repeated in an exported game.)
- **Earth was too much for the code before E1.** 843 units in four wars take 279% of a core at 100×, so the game would reach about 36×. The generals are 55% of it and combat 31%. One search over all of Earth takes 1.8 s; one kept to 25 cells around takes 12 ms.

**The plan, most useful first:**

1. **Do less.** Lists of units per country and per map square instead of going through all units (there are about 60 such loops). Countries at peace and far from the player think once a day instead of once an hour. Searches stay near their goal; long routes go over a coarse grid first.
2. **Arrays instead of objects** for what is worked on most: position, strength, side, ammunition and target of units; costs and owners of cells. `Unit` stays as a thin handle, so windows and saving change little.
3. **C++ for the hot spots** (GDExtension): route search and its queue, supply, combat, finding targets, sight. It works with the standard edition of Godot and needs a C++ compiler on the PC that builds it, not on a player's PC. Expected gain: 10 to 50 times on one core; to be proven on the route search first, before anything else is moved.
4. **One rule for all threads** (done in step 4, a little different from the first plan): C++ goes through all units on every core, only reads, and picks the few that have something to decide (about 1 in 13 in a late game). The script then decides for those, one after another, in the same order as before. So no two threads ever change the same thing, and a game gives the same result on 4 cores or 24, which saving and its tests rely on.
5. **Threads by measurement:** at most 8 for GDScript until step 3 is done, then one fewer than the computer has, so that the picture stays smooth.
6. **Graphics card** for what is only looked at (fog, borders, overlays), as already done.

**Goals:** Earth, 150 countries, 30,000 units (see "How big a late game is"), ten wars: 100× at 60 pictures a second on this computer; loading under 10 s; a save under 1 s.
**Guard:** `tests/bench_war.gd` gets an Earth-sized case, and is run after every step.

**Limits in the code removed in E1** (step 5; the loops over every hex are still there and will count on Earth): at most 15 countries (`PoliticalMap._war_table`, `a * 16 + b`); the owner of a hex is one byte, so 255 countries, which is enough; fixed sizes in `WorldMap`, `HexGrid`, `MovementGrid` and `shaders/hex.gdshaderinc` (`WarField` is told the size by `Army.setup`); loops over every hex in `Economy`, `Population`, `Alerts` and `PoliticalMap`.

## Ships on rivers

Asked by the owner. The biggest rivers (`WorldMap.hex_flow` of at least `river_flow`) are open to gunboats; sea-going warships stay at sea, as in reality. Barges and troop boats on rivers are not made yet.

## Architecture (growing as we go)

- `GameClock` (autoload, `scripts/core/game_clock.gd`) owns game time. It emits `sim_step(dt)` once per fixed 0.02 s step. Simulation systems connect to it instead of using `_process`, so the game behaves the same at any speed and frame rate.
- `WorldMap` (`scripts/map/world_map.gd`) holds the terrain: a heightmap (on the usual map 1792 × 910, 0.35 px per km), the terrain picture, which hexes are land, rivers and natural resources per hex (`hex_deposits`, bit flags as in the prototype). It builds them in stages (coast, heights, rivers, colours, deposits) on all CPU cores with `WorkerThreadPool` (about 17 s on 16 cores) and caches the result in `user://map_cache`, so later launches take well under a second. Bump `GENERATOR_VERSION` whenever the generator changes.
- Coasts: how far each pixel is from the sea comes from a blurred land picture (shrunk 8 times and stretched back, done by Godot's native image code in milliseconds). Lowlands rise gently over about 30 km from the beach, ranges more steeply, so every coast and island rises the same way.
- `MapPlan` (`scripts/map/map_plan.gd`, `data/maps.json`): which map is played and how big it is. `MapPlan.use(id)` sets the sizes of `WorldMap`, `HexGrid`, `MovementGrid`, `Globe` and the shaders (global uniforms) before a `WorldMap` is made; they are `static var`s in capitals, because they never change during a game. `Main` calls it first of all; `Main.play_on(id)` changes the map by starting the scene again. Each map has its own cache and saves know their map.
- The Earth: `Earth` (`scripts/map/earth.gd`) fills a `WorldMap` from `data/earth` and turns latitude and longitude into map km. `Nations` (`scripts/countries/nations.gd`) has the countries of `Nations.date`; `PoliticalMap` asks it instead of dividing the land. `Country.area` is in million km², `Country.labels` where its name is written (one for each piece of land). `Starts.text_of` and `Diplomacy.wars_are_set` are for its dates. On the start screen only `PoliticalMap` is set up (`NationList` shows the countries), and `Main` starts the scene again for another date (`Starts.wanted`).
- `MapTables` (C++, `native/src/map_tables.h`): work that goes through every hex or cell (borders, neighbours, islands, pockets, areas, costs). Use it instead of a loop over `HexGrid.COUNT` in a script: on the Earth that loop takes a third of a second.
- `DrawnPart` (`scripts/map/drawn_part.gd`): the part of the map a layer has drawn; layers skip what is outside and draw again when the screen leaves it.
- `Waters` (`scripts/countries/waters.gd`, held as `PoliticalMap.waters`): whose sea each hex is. `rightful` is by nearest coast (`WarField.nearest_coast`), `held` what an enemy has claimed on top. Warships will call `claim(side, hexes)`. `Army.look_at_seas` then works out in C++ (`MapTables.cut_off`) which sea lanes and ports each holder of foreign waters cuts (`held_lanes`, `held_ports`); route finding leaves out the lanes held by enemies at war, and `Army.open_to_trade` says how much of a country's sea trade still gets through.
- `PoliticalMap` (`scripts/countries/political_map.gd`) holds the countries (`Country`), the owner of every hex (one byte per hex, 0 = nobody) and the cities (`City`). It divides the land at the start (one Dijkstra search per country, run in parallel, plus the prototype's border noise; cached next to the map), places towns like the prototype, and `set_owner()` moves a hex (and its city) to a new owner and emits `hex_changed`.
- Drawing: `shaders/map_base.gdshader` paints the land in the chosen map mode; `shaders/map_overlay.gdshader` adds territory tint, borders, fog, grid and hex outlines on top of the rivers. Both read small one-pixel-per-hex textures (owners, resources) and share hex maths in `shaders/hex.gdshaderinc`. A capture changes one pixel of the owner texture.
- Fog: `FogSensors` draws a soft circle for each of the player's sensors into an off-screen picture of the map (a `SubViewport`, 2 km per pixel, fine enough for 6 km sight circles) on the graphics card; the overlay reads it.
- The screen: `CommandBar` (`scripts/ui/command_bar.gd`) holds the pages: a `DeskPage` for each department (`scripts/ui/desk/`), `TheaterPanel`, and `SelectionPanel`, which says with `shown(tab)` on which page the selected thing belongs. A new department is an entry in `CommandBar.TABS` and a `DeskPage`. `Main` places what lies on the map around the bar (`_place_things`); `show_on_map(at)` puts a place in the middle of the free part of the map: use it instead of `camera.go_to`. `Icons` draws all small pictures from lines of SVG.
- News: `Main._hear` gets every message of the simulation, writes it on the map (`MessageLog`) and gives what matters to `Notices` by topic; `Economy.speaker` says which part of the economy speaks. `Main._warn` sets the warnings that stay while they are true. `PlaceFinder` finds the place a message is about by the names in it.
- `PoliticalLayer` draws cities (square = capital) and the plates at the capitals (country name zoomed out, name of the capital zoomed in); `MapLegend` explains the elevation and resource colours.
- `Army` (`scripts/units/army.gd`) holds all `Unit`s (plain data), places them like the prototype, moves them every simulation step, and works out sight. `UnitTypes` reads `data/units.json`.
- `Globe` (`scripts/map/globe.gd`): distances and directions the short way around the world. Use it instead of `distance_to` for anything that can cross the join.
- `MovementGrid`: the prototype's 20 km pathfinding grid (256 × 130 cells) with land, terrain and owner per cell, plus A* and a bounded Dijkstra ("spread"). `MinHeap` is the shared priority queue (it stores 32-bit costs, so compare with a small tolerance).
- `RoadNetwork` (`scripts/units/road_network.gd`): roads and railways as links between neighbouring cells, each with tiers, and with curves that units follow exactly. Bridges are where a curve crosses a river. `ways` holds, for every cell, which directions lines leave in. `RoadLayer` turns links into meshes, one per 320 km square, and `shaders/roads.gdshader` paints them, so zooming costs nothing.
- `RoadWorks` (`scripts/economy/road_works.gd`): planning, paying for and building lines, stretch by stretch, and the computer countries' railway building. `WayPlanner` is the planning mode on the map. `rail_tech` and `road_tech` are the hooks for the research tree.
- `Supply` (`scripts/units/supply.gd`): hours from the nearest depot for every cell, one country each game hour on a worker thread (the same search as route finding, with `Army.supply_costs`); then each unit's ammunition, pulling back and returning. `SupplyLayer` (V) colours the map with it. `ForcesBar` selects units by type; `Unit.domain` is "land", "air" or "sea".
- `native/`: the C++ part of the game (a GDExtension). `RouteSearch` is the C++ copy of `MovementGrid.spread`, `a_star` and `Pathfinder.find`, which pass their work on to it (`MovementGrid.native`) and do it themselves where the library is missing. **Change both versions together**; `tests/test_native.gd` compares them. `UnitData` holds the numbers of a unit that are read all the time (the list is in `unit_data.h`); `Unit` builds on it, so scripts still write `unit.position`. `WarField` (`Army.field`, always through `Army.sync()`, which tells it about new units, wars and cities) does for all units together: sight, contacts, threats, targets, firing, shells, damage, marching, repair and capture lists, and the searches of aircraft. Scripts keep the decisions, messages, money and men: C++ hands them only the few units that need one (`chasers`, `march`, `take_results`). `in_parallel` (`parallel.h`) shares work over all cores in fixed pieces whose results are put together in order, so the same war comes out on 2 threads and on 24. The finished library (`native/bin/empire_native.dll`) is in git, so only a PC that changes the C++ code needs a compiler: `bash native/build.sh`, with the Godot editor closed. Rule for threads: read shared data, write only to memory of your own, hand in the result.
- `Pathfinder`: the road-network plan. Search about 170 km around the start and around the goal, ride only the roads and railways in between, take the quicker of that and the direct route; fall back to one full search, ships included. Runs on `WorkerThreadPool`, results collected each frame, cached until borders, wars or roads change. `RouteCosts` holds the tables a search reads (open land, road, rail); it is never changed once a search has it. Costs are game hours per km, so a route's cost is its travel time.
- `SeaLanes` (`scripts/units/sea_lanes.gd`): ports and the shortest sea route between every pair of them, worked out on all cores and cached next to the map. Route finding treats each lane as one more link of the road network (`MovementGrid.spread` takes `links`); `Army` turns a jump between two ports into the lane's points, and a unit's `path_sea` marks the stretches by ship.
- `Combat` (`scripts/combat/combat.gd`): volleys, artillery shells, damage with cover, destruction, repair near depots, capture of hexes, and the daily pocket check. It keeps a list of effects (rifle fire, shells, explosions) that `UnitLayer` draws and ages in real time.
- `Diplomacy` (`scripts/countries/diplomacy.gd`): wars and peace, relations, war weariness, the daily surrender check, and the computer countries' decisions for war (`worth()`) and peace. `PoliticalMap.wars` holds the wars; `transfer_all()` hands a surrendered country over in one go (`territory_changed`, one redraw).
- `Governments` (`scripts/countries/governments.gd`, held as `Diplomacy.governments`): how each country is ruled. State is on `Country` (`government`, `leader`, `stability`, `promise`, `reform`...). `Research.bonus(side, what)` adds what government and leader give to what technologies give, so other code asks only there; new keys are "upkeep" and "weary". `ask_for_war()` is called by the Diplomacy window and the computer countries, not inside `declare_war()`, so the sandbox can start any war.
- `Alliances` (`scripts/countries/alliances.gd`, `Diplomacy.alliances`): `Diplomacy.declare_war` calls `war_began`, which brings the allies in at once, without calling itself again. `Diplomacy.settle(a, b)` ends a war between two camps, `make_peace(a, b)` only between two countries. Open borders are the value 2 in `PoliticalMap`'s war table (`may_enter`); C++ reads the same table. `PoliticalMap.home` says whose a hex is by right.
- `NewCountries` (`scripts/countries/new_countries.gd`, `Diplomacy.new_countries`): countries that may still be born are in `PoliticalMap.countries` from the start with `unborn` set; `country_list()` leaves them out. `make(id, from)` wakes one up. Work that goes around the countries uses `PoliticalMap.turns()` and `on_turn()`. A part with numbers for each country needs an `add_country`.
- `ArmyAI` (`scripts/units/army_ai.gd`): the generals, for the computer countries and, as far as each unit's `stance` allows, for the player's. Every game hour per unit: fall back, call for backup, cover, defend; every few days an offensive of up to three units on one target. `Unit.player_order` marks an order of the player, which the generals leave alone; `Unit.home` is its post.
- Order of work in each simulation step: `Army.step` (marching, chasing targets, sight), `Combat.step`, `ArmyAI.step`, `Diplomacy.step`, `Economy.step` (once a game hour). Then `RoadWorks.step`. Units march in ticks of 0.5 sim seconds and are drawn gliding between them. Combat scans once a second for units near an enemy, and only those look for targets. `WarField.sees` answers "can this country see this point" from 40 km squares; every country looks around once per marching tick, after all have marched. In a tick first every unit decides where to go, then all march at once: each sees the others where they stood when the tick began. Countries take turns over the game hour (economy and generals), so the work does not come in one lump. `tests/bench_war.gd` measures it: four wars at 100× take about 9% of one core with 1900 armies, and about 35% with armies five times as big.
- `Economy` (`scripts/economy/economy.gd`): a port of the prototype's econTick, econDaily and seedFac. Every game hour, per country: construction, production (lowest tier first, so mines and power run before factories), what people and the army use, shortages, automatic private trade, taxes and costs, unemployment and approval, city growth. Daily: price drift and computer building. `CountryEconomy` is one country's numbers; `Facility` is one building. Buildings change owner with their hex (`hex_changed`), and a surrendering country's money and goods go to the winner. A year of economy for all 8 countries takes about 6 s headless (about 16 ms per game day).
- `Population` (`scripts/economy/population.gd`, owned by `Economy.people`): country people per hex and a list of `Place`s (old cities and settlements). Each hex is worked out once a month and each place every 10 days, spread over the hours. When a place reaches town size it adds a `City` to `PoliticalMap.cities` (`cities_changed`), so sight, supply, capture and building rules need no special case. `RoadWorks` links new towns with a road. `PopulationLayer` (P) colours the map by density.
- `Production` (`scripts/economy/production.gd`, owned by `Economy.production`): the queues of the buildings that have `trains` in `data/economy.json` (kept on the `Facility`), what units cost (`data/units.json`), and the recruiting of the computer countries. A finished unit comes from `Army.add_unit`. `ProductionPanel` (B) is its window; `UnitArt` holds the unit pictures, for the map and for windows.
- `Personnel` (`scripts/economy/personnel.gd`, owned by `Economy.personnel`): the reserve of each country (numbers in `CountryEconomy`, rules in `data/population.json`). `Production` and `Combat._repair` call men up from it; `Combat.damage` reports losses. The dead are taken from the countryside in the month after (`Population.bury`).
- `Research` (`scripts/economy/research.gd`, owned by `Economy.research`): the tree from `data/research.json`; what a country knows, wants and has spent is in `CountryEconomy`. Other parts ask it: `can_make()` (units, buildings), `tier()` (roads, railways), `bonus()` and `makes_more()`; `learned` is emitted when a country gets a technology. `ResearchPanel` (R) is the window and `ResearchTree` draws one tab of it.
- Unit models: each model is a kind of its own in `data/units.json`, with a `line` (infantry, cavalry, artillery, tank), an `era` and a `picture`. Code that asks what sort of unit something is uses `Unit.line`. `UnitTypes.equip()` turns a unit into another model; `Production.refit()` starts that. `Combat.against()` weighs weapons against armour. `Army.in_battle()` says whether a fight holds a unit up.
- `Alerts` (`scripts/units/alerts.gd`, owned by `ArmyAI.alerts`): turns a country's alert levels (`Country.alert`) into a stance and a post (`Unit.stance`, `Unit.home`) for each unit without `Unit.by_hand`; `ArmyAI` does the marching and fighting. Posts are spread evenly along the border. It runs again when a level, a war or the units change, and every 3 days in a war for guards that the front has left behind. `Diplomacy._react_to_alert` makes the neighbours react. `AlertPanel` shows the buttons.
- `Missiles` (`scripts/combat/missiles.gd`, held as `Combat.missiles`, set up by `AirForce.setup`, stepped by `Combat`): missiles in the air (`flights`), interceptors (`shots`), what became of each salvo (`salvos`), and what radar stations see (`radar_sees`). A launcher is a unit with `strike_km`, a radar station one with `radar_km`. `MissileLayer` draws them. Rules are under "missiles" in `data/units.json`. All in GDScript: the C++ part does not know about radar, so `WarField.spotted` says no and `AirForce.spotted` looks again.
- `Navy` (`scripts/units/navy.gd`, held as `Army.navy`, set up by `AirForce.setup`, stepped by `Combat` after the missiles): harbours, orders, fights at sea, hidden submarines, blockade, landings, and what computer fleets do. A ship is a `Unit` of the domain "sea"; its weapons are in `Navy.arms(kind)`, not in `damage_per_day`, so the C++ part never takes it for a fighting ground unit. A carrier's `deck` is a `Facility` that is not in `Economy.facilities`. Routes are searched on the `MovementGrid` with `SeaLanes.passages` for straits and canals. All in GDScript.
- `AirForce` (`scripts/units/air_force.gd`, held as `Army.air`): everything aircraft do, called by `Army.step` twice a sim second. Aircraft are `Unit`s with `domain` "air", a `base` (their airfield), `flying`, and a `mission` ("patrol", "strike", "intercept" or "ferry"). `Army.order_move`, `order_attack` and `halt` pass aircraft on to it; `ArmyAI`, supply pull-back and routes leave them alone. `Supply._ready_aircraft` refuels them, `Combat._repair` repairs them, `Combat.damage` hurts them. `_scramble` sends fighters up every tick, `_think` gives other missions once a game hour. Rules are under "air" in `data/units.json`. Their `damage_per_day` is 0, so `Unit.fights()` is false: code about ground fighting skips them.
- `FacilityLayer` draws buildings as small badges drawn in code (dots when zoomed out), and in placing mode the green hexes and a preview under the mouse. `EconomyPanel` (E) has Overview, Taxes & spending, Goods and Build tabs. `StartScreen` lists the countries and locks `GameClock` (`GameClock.locked`) until one is chosen.
- `UnitLayer` draws nothing one by one. `UnitSheet` (`scripts/map/unit_sheet.gd`) draws every unit picture, flag, oval and digit once, when the game starts, onto one big picture. Each frame `UnitPainter` (C++, `native/src/unit_painter.h`) works out the stacks, gives each its place in its hex, and lists the "pieces": which part of the sheet, where, in which colour. A `MultiMesh` with `shaders/pieces.gdshader` draws them all with one command. Only the texts are still written by the script. The player's sight circles for the fog of war are one `MultiMesh` too. `Flags` makes the flag pictures from the data file; `BuildingArt` draws the buildings for the map and the Build tab; `UnitTip` is the window next to the mouse; `MapFilter` the mini map and its buttons at the left end of the command bar.
- Units do not dither: `Army._march_straight` (no route planning within 40 km of a target), `_cut_spurs` (routes that run up a line and back), and in `ArmyAI` rules for sticking to a target, finishing the fight a unit is in, letting a beaten enemy go after 100 km, and waiting half a day before going home. `tests/bench_fights.gd` measures it: run it after changing the generals.
- `UnitArt` holds the art of the units (original, in code). A new `picture` in `data/units.json` needs a drawing there and nothing else. Units in contact are only a few km apart, often in one hex: there each stack has its own place, smaller (for drawing only). `SelectionPanel` shows the selected unit or city with real equipment; `MessageLog` shows short messages in colour (green good news, red bad, amber warnings); `DiplomacyPanel` lists the countries with war and peace buttons.
- `MapNoise` and `HexGrid` are exact ports of the prototype's noise and hex math. `tests/test_map.gd` checks them, and the coastline, against reference values from the prototype's own JavaScript (`tests/tools/make_map_reference.js`), and checks the terrain balance and the rivers.
- `TerrainShaper` decides heights, terrain kinds and colours. Hill shading has the light from the top left (north-west), as on printed maps. Thresholds: sea below 0.3, beach below 0.305, hills from 0.5, mountains from 0.57, peaks from 0.7. Forest where a moisture noise is above 0.57. The terrain kind of every pixel is stored in `WorldMap.terrain`.
- `RiverGenerator` works on the hex grid: a priority flood from the coast gives every land hex a downstream neighbour, flow is summed downhill, and hexes with flow of at least 140 are rivers. `WorldMap.hex_flow` keeps the flow of every hex for later rules (river crossings, supply by river). Rivers are drawn as smooth lines (`RiverLayer`), wider downstream; small ones are hidden when zoomed out.
- `MapLabels` writes the range names on the map, atlas style.
- `MapView` puts the drawing layers together and switches map modes.
- `MapCamera`: wraps around east to west; wheel zoom towards the mouse, drag (left or middle button) or WASD and arrows to pan. A left click without movement is not a drag, so it stays free for selecting in step 4.
- `SaveGame` (`scripts/core/save_game.gd`) saves by walking through the objects of the simulation and writing down every script variable by itself, so new variables are saved without extra work. **When adding a part to the game:** a new kind of object goes into `KINDS`, a new system into `_init`, and anything static, drawn, or on another thread into `SKIP`. Raise `VERSION` only if old files can no longer be read. `tests/test_save.gd` saves a game at war, loads it, plays both on for four days and requires them to be identical; so all chance in the simulation must come from a `RandomNumberGenerator` of its own class, never from `randf()` or `shuffle()`. Unit numbers are read from `data/units.json` again when loading. Loading restarts the scene (about 1.5 s) and unpacks before anything is drawn.
- `GameMenu` (Esc) and `GameSettings` (`user://settings.cfg`). Tests and screenshot scripts set `SaveGame.folder` and `GameSettings.path` to their own places.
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

### Step 4b: realistic sight, island towns, ships (2026-12-24)
- Owner: realistic speeds for now; 160 km cavalry sight was too much, so all sight ranges are now realistic (cavalry 20 km); towns may be on islands, with troops travelling by boat from port to port.
- Sight: infantry 8 km, cavalry 20, artillery 6, cities and forts 15, balloons 40. The fog picture is now 2 km per pixel.
- Ports, harbours and sea lanes; troops board (6 h), sail at 22 km/h and land, drawn as troop transports with the sea part of the route in white.
- Towns are kept 60 km from the map edge (some had been placed on it).
- Checks: every island town can be reached by ship; a test voyage takes exactly its estimated time.

### Step 5: war (2026-12-24)
- Diplomacy window (G, or the button in the top bar): declare war, offer peace. Computer countries fight each other.
- Combat: rifle volleys, artillery shells that land a moment later and hurt everything near, forts that fire. Damage depends on strength, luck, terrain cover, standing still and a nearby fort. Destroyed units leave the map. Units out of fire recover near their cities and forts.
- Right-click an enemy unit to attack it (the unit closes to firing range and follows it); right-click an enemy city to march on it. A red line shows the target, a pulsing red ring shows a unit under fire.
- Capture of hexes, cities and forts; cut-off pockets fall to the enemy holding the land around them; surrender hands everything to the winner.
- Computer generals defend their land, pull back when weak, and launch offensives every few days ("Intelligence: … forces are advancing on your lines").
- Messages: spotted enemies, losses, captures, war and peace.
- Developer options `-- --war=N --attack --speed=10 --diplomacy`. Automated checks: `tests/test_combat.gd`; speed check `tests/bench_war.gd`.

### Step 5b: fixes after the first playtest (2026-12-24)
- Owner: clicking a unit froze the game, and the map would not move. Cause: a script error (a typed-list mistake in the click code), which makes Godot's debugger pause the game. A second error (an unsupported number format in the unit panel) would have done the same. Both fixed.
- New `tests/test_ui.gd` plays the real game scene (clicks, Shift+clicks, orders, attack, diplomacy, pause and pan, all speeds) and fails on any error Godot reports.
- Faster speeds 50× and 100× (keys 5 and 6), with the simulation made about 5 times cheaper to afford them.

### Step 6: economy, start screen, panels (2026-12-24)
- Start screen: a card per country (capital, people, towns, army, resources compared with the others, neighbours, rifles). Click a card or the country on the map, then "Begin as …". The clock cannot run before that. `-- --player=N` skips it.
- Economy for every country, balanced for 1900 (see Decisions). Checked over a simulated year: budgets stay near zero, approval settles around 50 to 56%, computer countries build about 25 buildings between them.
- Economy window (E, the Economy button, or click the treasury in the top bar): overview with the daily budget, tax and spending sliders, goods with Buy and Sell, and the Build list. "Place on map" shows where it can go; click a green hex (Shift+click to place more), right-click or Esc to cancel.
- Buildings on the map: badges in the owner's colour, faded with a progress bar while being built. Click one to see what it makes and uses and how hard it works.
- Top bar: treasury, budget per day and approval. The key list moved into the "Keys (?)" tooltip; the "Play as" list is gone.
- An army short of military goods cannot recover strength.
- Developer options `-- --economy=N` (open the window on tab N) and `-- --place=farm`. Automated checks: `tests/test_economy.gd`; `tests/test_ui.gd` now also plays the start screen, the economy window and placing a building.

### Step 6b: round world, taxes and spending (2026-12-24)
- Owner: yes to a map that wraps around, and taxes and social spending should be changeable.
- 560 km of ocean on each side; the join is open sea. The land and borders are unchanged.
- Taxes & spending tab: social spending has its own section, − and + buttons, the budget and where approval is heading at the top, and what pleases or annoys people. Amounts now change at once, even while paused (they did not before, which made the sliders look dead).

### Step 7a: performance, orders, roads and railways (2026-12-24)
- Simulation: four wars at 100× went from 23% to 9% of one core; with armies five times as big, from 158% to about 35%.
- Bug fixed: route searches changed the cost table they share, so some coastal cells became walkable for good.
- Orders: further stops, group formations, box select, Ctrl+A, halt, straight marches over open land, units on the road follow its curves.
- Roads and railways redrawn, with bridges, and sleepers and rails close up. The player and the computer countries can build them.
- Automated checks: `tests/test_works.gd` (new), more in `test_units.gd` and `test_ui.gd`; `bash tests/run_all.sh` runs everything side by side.

### Step 7b: combat supply, wars on the player, selecting by type (2026-12-24)
- Owner: computer countries may attack the player, not right at the start; select all ground, air or sea units, or all of one model.
- Supply as described under Decisions; supply map (V); ammunition bar under a unit's strength when it is not full.
- In a check of ten games of up to three years without fighting, the player was attacked in about 6 to 8, never in the first half year and always after a warning.
- Automated checks: `tests/test_supply.gd` (new), more in `test_ui.gd`.

### Step 7c: units act by themselves, population and towns (2026-12-24)
- Owner: an AI should help command the army while they build or manage money; retreating units should call reserves for backup; population and towns should grow.
- Stance buttons in the bottom bar and the T key; messages when units fall back, call for backup, and return.
- Computer offensives now send up to three units at one target, because scattered attacks no longer decided anything once hurt units could get away.
- Towns: 30 cities and about 74 settlements at the start; about 4 new towns in the first year and 35 after three, then it depends on new buildings.
- People tab in the Economy window, village and town panels, people under the mouse, population map (P).
- Developer options `-- --people --years=4`. Automated checks: `tests/test_command.gd` and `tests/test_population.gd` (new).
- Closing the game now waits for work on other threads, which could make it hang.

### Step 7c-fix: after the owner's playtest (2026-12-24)
- Units running back and forth and spinning: in a check of four wars, a unit turned back about 8.8 times a week, nearly always within a day of the last time. Now about 1.2 times. Causes: a new route every few minutes that began by joining the nearest road, routes that ran up a line and back, changing target every hour, and chasing beaten enemies across the country.
- Fights: damage four times as high. In 30 days of four wars 3 to 5 of 42 units are now destroyed (before: none).
- Stacks, flags, blue and red bases, dots when zoomed out, details at the mouse.
- Map panel at the bottom right with a grid switch; roads and railways 10% wider, rivers 25%.
- Pictures for all 12 kinds of building.
- Developer option `-- --grid`. New checks in `test_units.gd`, `test_combat.gd` and `test_ui.gd`; new `tests/bench_fights.gd`.

### Step 7d: unit production (2026-12-24)
- Army base, airfield and naval shipyard, each with a picture on the map and in the Build tab; the last two need research.
- Production window (button, B, or click an army base twice): Ground, Air and Sea, costs, queue with progress, cancel.
- New units get the next free name of their country ("4th Infantry Division") and appear at the base.
- Computer countries replace losses, grow their army in a war and rebuild a lost base. In four 60-day tests of four wars, between 4 and 11 units were lost.
- Fixed: settlements can start as small as a few hundred people on thinly peopled islands; the check now allows it.
- Developer option `-- --production`. New `tests/test_production.gd`, more in `test_ui.gd`; 431 checks in all.

### Step 7d-fix: prices, growth, soldiers (2026-12-24)
- Buildings, railways, roads and units cost half or less; upkeep about two thirds. A year of peace leaves every country with more money than it started with.
- Population about 2% a year; approval now matters for it. The top bar shows the people and how many more there are each day. The first towns appear within a year.
- Active soldiers, a reserve, wounded and killed; Soldiers tab in the Production window. In 60 days of four wars a country lost up to 27,000 killed and had up to 66,000 wounded, and no computer country ran out of reserves.

### Step 7e: alert levels (2026-12-24)
- Panel at the bottom left; "Follow alert" next to the stances; a button to hand all units back.
- Neighbours react to full alert.
- The legend of the elevation and resources maps moved to the bottom right.
- Developer option `-- --alert=2`. New `tests/test_alerts.gd`; 484 checks in all.

### Step 7f: research tree, and fixes after the owner's playtest (2026-12-25)
- Owner: with several bases only one was used; units do not kill each other and run away too fast; slow them down until they are out of the hex.
- Bases share new orders. Beaten units are held up by the fight.
- Research window (R), 68 technologies, 25 new ground models with pictures, research centres, nuclear power stations and uranium mines, newer weapons for units in the field.
- A building short of a good that it has never had (uranium) now buys it by itself.
- A second building near the same town gets a number in its name.
- The bar at the bottom shows lines instead of models once there are more than five models.
- Developer option `-- --research=1`. New `tests/test_research.gd`; 559 checks in all.

### Step 8: save and load, and three wishes (2026-12-25)
- Owner: start save and load; the bars of a stack do not line up; flags without poles; a repeat option when training units.
- Stacks: all bars are equally long on one dark plate, in whole screen pixels; the flag is centred above the unit, without a pole (buildings too); the number is beside the flag.
- Production: "Repeat" for each army base, or for all at once: a finished unit goes to the end of the queue again.
- Menu (Esc or the button): save under a name, load, delete, settings (full screen, how often it saves by itself), main menu, quit. The start screen has Continue, Load game, Settings and Quit. Ctrl+S is a quick save. The last 3 automatic saves are kept; leaving the game saves too.
- A save takes about 0.13 s and 260 kB at the start of a game.
- Found on the way: a route worked out while a border changed could be kept and used afterwards.
- New `tests/test_save.gd` and `tests/test_save_ui.gd`; 599 checks in all.

### Step 8-fix: training and research (2026-12-25)
- Owner: a free base should take over a unit that waits in another queue; repeat is about the unit, not the base; auto research; the technology path is short.
- Free buildings take over waiting units, except those the player gave to one base ("only here"). Repeat is a tick box on each unit in the queue. Older saves still load.
- Auto research, with a preference. Clearer texts about research spending.
- 68 new technologies, two new branches (state and society, army organisation) and new effects.
- The long simulations of the economy and research tests are files of their own (`test_economy_year.gd`, `test_research_years.gd`), and `run_all.sh` runs 8 tests at a time, the longest first.

### Step 9: aircraft (2026-12-25)
- 19 technologies and 19 models in three lines, each with a picture, from the Blériot XI and Gakkel VII to the F-35, Su-57, B-2 and Tu-160M. Airfields can be built.
- As described under Decisions. Computer countries build an airfield near the border and keep one unit of each sort, two fighters and bombers in a war.
- Found by the tests: fighters that looked for enemies once an hour missed nearly all of them; now they look at every tick. An early bomber used more military goods a day than an arsenal makes; bombs and fuel now cost much less.
- Speed: four wars with 63 modern aircraft units take about half of one core at 100×.
- Developer option `-- --air=3` (after `--war=2`, the enemy gets aircraft too). New `tests/test_air.gd`; 697 checks in all.

### Step 9-fix: start dates, milestones and speed (2026-12-25)
- Owner: a level None; the grid slider does not work; faster; auto research apart for technology and arms; starts at later dates or great events; research progress of every nation on milestones; buildings under units are hard to click.
- `Starts` (`scripts/core/starts.gd`, `data/starts.json`) turns the 1900 world into the world of a later date. All countries get the same technologies.
- `NationsTable` draws the Nations tab. A message tells when a country is the first in the world with a milestone.
- `UnitLayer` draws standing units beside a building instead of on it; a click goes to whichever is nearer, and a second click on the unit goes on to the building.
- The grid slider was locked until the Grid button was on, and its track could not be seen.
- Found on the way: an army base could be built on an islet its units could never leave; the message "is boarding ships" never appeared; at high speed the messages covered the screen.
- Also found: a route search over the whole map could go on for ever, because equally quick ways made copies of the same cell. The unit then never moved, and saving waited for it without end. `MovementGrid.spread` now does each cell once.
- Speed: about 750× in peace and 200 to 260× in the world war of 1939 on the owner's computer.
- Developer option `-- --start=1939`. New `tests/test_starts.gd`; 781 checks in all.

### Step 10a: air defence, ports and strength dots (2026-12-25)
- Owner: trapped troops could be solved with ports; countries with fewer wars or a breakthrough should begin ahead; units seem to bump into each other; four dots for strength (4 green, 3 yellow, 2 and 1 red); how to protect cities.
- Line "airdef": six models from the 3-inch gun to Patriot and S-400. An army base builds them as regiments. An air-defence site (`becomes` in `data/economy.json`) is built like a building and is then a fixed `Unit`; so is a fort. `AirForce._air_defence` works with the part of an aircraft's way that lies inside the circle, because a jet flies 37 km in one tick. Aircraft under fire drop their bombs less well. Computer countries build one site in peace and three in a war.
- Port: a `Facility` that `SeaLanes.open_port` joins to all other ports, on another thread. It is a supply depot too. An army base still needs the mainland or a port on its island.
- `Rating` gives one to four dots: power next to the strongest unit of the same group in the world today.
- Start dates: "history" in `data/starts.json`. A long peace is 2 years ahead; each year of war in the last 30 takes half a year off, down to 2 years behind; breakthroughs come early. In 1900 each country has one discovery.
- Units never blocked each other: only their pictures were pushed apart. Now units of one country pass through each other on the march.
- `tests/test_defence.gd`; 827 checks in all.

### Step E1, first part: less work for the same war (2026-12-28)
- Owner: more pictures a second late in the game, and units that move faster, with many countries fighting and developing.
- `Army.of_side()`: the units of one country, so that nobody has to go through all the units of the world for them. Call `units_changed()` when units come, go or change sides.
- `ArmyAI._gather()`: what a country's generals know about the enemy is looked up once an hour, not once for each unit. Countries at peace cost next to nothing now.
- `Combat._scan_contacts` sorts the enemies of each country by map square; `_capture` no longer asks for the owner of every hex through two other objects.
- The war plays out exactly as before: the new `tests/bench_late.gd` prints a fingerprint of the whole war, and it did not change. Run it after every change that should only make things faster.

| Four wars, one thread | Before | After |
|---|---|---|
| 850 units: fastest possible speed | 32× | 88× |
| 1,700 units: fastest possible speed | 11× | 44× |
| 1,700 units: longest single step | 182 ms | 31 ms |

- 827 checks in all.

### Step E1, second part: route search in C++, on all cores (2026-12-28)
- Owner: yes to a C++ compiler (Visual Studio Build Tools 2022); "is it possible for each worker to have their own page?" Yes: `RouteSearch` (`native/src`) gives every thread working memory of its own and only reads the cost tables.
- The routes are exactly the same as before, and so are the wars (`tests/test_native.gd`, `tests/bench_late.gd`).

| Route search | Before | Now |
|---|---|---|
| One route | 5.4 ms | 0.11 ms (49 times as fast) |
| 24 threads instead of one | 1.5 times as fast | 15 times as fast |
| A search over all of Earth, 32 km cells, one thread | seconds | 85 ms |

- Two stalls in the economy are gone: looking for a building site now goes from the wanted place outwards, and recruiting looks up the newest weapons once and not for every unit. Longest economy step with 1,700 units: 31 ms, now 4 ms.
- `tests/bench_cores.gd` measures how much faster work gets on 1 to all threads.
- 832 checks in all.
- Drawing (`tests/bench_frame.gd`): with 1,000 own units on the screen one frame took 1.3 s, because every picture was compared with every other one. Now 60 ms. Units outside the screen are skipped; selecting thousands of units no longer slows every frame; with more than 100 of the player's units on the march, only the routes of selected ones are drawn; with more than 500 pictures on the screen they are not pushed apart.
- Top speed in the big wars is still 42 to 90×, because marching, sight and combat still run on one thread in GDScript. **Next:** the numbers of the units (place, strength, side, ammunition) in C++ arrays, with contacts, sight, firing and capture on top of them; then all countries thinking at the same time; then the size of the map as a setting, and more than 15 countries. The longest step left is the generals' (about 15 to 25 ms).

### Step E1, third part: the units in C++ (2026-12-29)
- Owner: "start moving the units to C++". New: `UnitData` and `WarField` in `native/src` (see Architecture notes). `SightMap` is gone.
- Done in stages, each compared with the fingerprints of `tests/bench_late.gd`: the C++ code plays exactly the same war as the scripts did. One rule was changed on purpose first: all units march at the same moment instead of one after the other, and every country's sight is renewed right after. So the fingerprints are new: factor 20: `2ac88a46`, `e216b2ff` (day 2); factor 40: `700764d5`; factor 95: `f22c0d9d`; with aircraft: `20 1 air` `e04f556b`, `95 0.3 air` `edf5ece7`.

| Work per sim second, one day of four wars | Before | Now |
|---|---|---|
| 4,000 units: marching and sight | 26.6 ms | 1.1 ms |
| 4,000 units: combat and capture | 60.9 ms | 1.0 ms |
| 4,000 units: everything | 103 ms (10×) | 10 ms (98×) |
| 850 units with 240 aircraft: marching, sight and flying | 21 ms (after the ground units had moved) | 2.7 ms |
| 30,000 units: marching, sight and combat | not measured | 12 ms |
| 30,000 units: everything | not measured | 164 ms (6×), of it 144 ms the generals |

- Smoke and shots that are drawn no longer use the game's dice, so what the player looks at cannot change a battle, and at most 600 of them wait to be drawn.
- Before a save every country looks around, so that a loaded game goes on exactly like the saved one. Games saved before this step can be loaded.
- `tests/test_field.gd` (new) compares the C++ rules with plain, slow versions of them; `bench_late.gd` can add aircraft ("air") and run parts of a day; 841 checks in all.
- **Next for speed:** the generals (step 4) and drawing (step 2: 4,000 own units still take 90 to 200 ms a frame).

### Step E1, fourth part: drawing thousands of units (2026-12-29)
- Owner: "start drawing thousands of units", a `.bat` that builds the game, and an fps counter.
- Why it was slow: every unit was drawn line by line by the script, in every frame, about 100 drawing commands each. How it works now: see `UnitLayer` in the architecture notes.

| 4,048 own units, real window, 1600 × 900 (`tests/shots.gd`) | Before | Now |
|---|---|---|
| Zoomed out (0.35) | 240 ms, 4 fps | 1.7 ms, 580 fps |
| Zoom 1 | 609 ms, 2 fps | 3.6 ms, 280 fps |
| Zoom 2 | 424 ms, 2 fps | 3.5 ms, 290 fps |
| All marching at 1× | | 3.7 ms, 270 fps |
| All marching at 10×, all selected | | 9.4 ms, 106 fps |
| All marching at 100× | | 8.6 ms, 117 fps, 1 frame in 100 over 26 ms |

- (Without the limit of the screen, on the owner's PC.) A new game with a handful of units takes 1.1 to 2.7 ms, so 4,000 units add about 1 ms. The graphics card is busy for 0.3 ms.
- Crowds (replaced by the fifth part, below): with more than 200 pictures on the screen, stacks of one side that stand close together become one picture with a number and one bar (the average). The squares they are joined in lie fixed on the map, so moving the view changes nothing. Below that, everything looks as before.
- The jerks of 20 ms, three times a second, are gone: the buttons at the bottom and the alert panel counted all units in the script, and the fog circles were drawn one by one.
- `line`, `picture`, `damage_air`, `bomb`, `stance`, `player_order` and `by_hand` of a unit moved to `UnitData`; `Rating` does its sums in `UnitRating` (C++). The fingerprints are the same as before.
- Fps counter (`FpsLabel`, F10 or Settings): frames per second, and the slowest frame of the last half second.
- `build_game.bat` (with `tools/build_game.ps1` and `export_presets.cfg`) makes `build/Empire/Empire.exe`. It finds or downloads Godot 4.8, takes only the one file it needs (36 MB) out of Godot's 1.3 GB archive of export templates, and checks both against fixed fingerprints. When the project moves to another version of Godot, change the four values at the top of the script.
- `tests/test_drawing.gd` (new) checks stacks, places, hidden units and speed; `tests/shots.gd` (new, needs a screen) takes pictures and measures fps; 870 checks in all.
- **Next for speed:** at 1× to 10× the drawing is no longer what holds the game back. At 100× and in big wars it is the generals (step 4), which run on one thread in the script.

### Step E1, fifth part: everything lies on its hex (2026-12-29)

After the owner's look at how pictures pushed each other aside ("unit collision"), and at screenshots of another game for how much to show at which zoom. The art and the look are our own.

- One rule for all that stands on the map: it has a size **in km** and a place in its hex, so it grows and shrinks with the map. Labels and names have a size on the screen. Before, pictures had a fixed size on the screen and were pushed apart to fit, away from where they were.
- Units (`UnitPainter::place_in_hexes`): a stack that stands is drawn in the middle of its hex; several in one hex get places in rows, in the order they stand from west to east; on a building or town they take the lower half. On the march a stack is drawn where it really is. Pushing apart, joining crowds and dots are gone.
- By zoom (pixels per km): under 1.5 a plate with the flag, thicker for more units; from 1.5 the picture looks out behind the plate; from 2.4 a label (flag, a bar for each unit) under the picture; from 9 the names. (Strength dots, from 4, were taken off again: they are in the window next to the mouse.) The closest zoom is now 12 (was 6): a hex is 120 pixels wide.
- Towns are pictures (`TownArt`): five sizes by population, three looks each, a palace for a capital. Buildings and towns are drawn once onto a sheet (`MapSheet`; the part it shares with `UnitSheet` is `PictureSheet`) and copied from there.
- Roads and railways (`shaders/roads.gdshader`) have a width in km too; from afar a railway is a dark line with light dashes, close up it has sleepers and rails.
- Borders are drawn over the fog of war, each side in its country's colour. Land that nobody sees is a little less dark.
- Clicks: whichever of a unit and a building is nearer to the mouse.
- Speed with 4,031 own units: zoom 0.35 494 fps, zoom 1 405 fps, zoom 2 416 fps; all marching 390 fps at 1x, 359 at 10x, 125 at 100x (all selected: 123, 113 and 66). A new game at zoom 1 617 fps (398 before this part), as buildings are no longer drawn line by line. The war is the same as before (fingerprints).
- **Unit pictures are placeholders.** All of them come from `UnitArt` onto one sheet, so better art (for example 3D models photographed onto the sheet from several sides) can replace them later without touching anything else.
- Terrain up close is blurry: the picture of the land has 0.35 pixels per km. It needs detail added by the shader (grass, rock, trees). Best done together with the Earth map.

### Step 3 of the list: sandbox mode, quick tests, theaters, a new screen (2026-12-29)

- **Sandbox mode** as planned above, for any country or all. `Cheats` holds the rules and the held numbers (plain data, saved; every part of the game asks `army.cheats.has(rule, side)`), `Sandbox` does things at once, `SandboxPanel` is the window (C). Unhurt units and seeing everything are in C++ (`WarField::set_cheats`). A country that had surrendered and is given land comes back.
- Rules that are off cost nothing and change nothing: the fingerprints are the same as before.
- **Jumping ahead:** `GameClock.run_until` makes the same steps as always, as many as fit in 110 ms a frame.
- **Quick tests** (`Situations`, `data/situations.json`): a start date and a list of steps that `Sandbox` carries out. `test_sandbox.gd` makes and plays every one of them. The late game (about 10,000 units, 4,000 of them the player's) is ready in about 2 seconds.
- **Unit card** (`UnitCard`): the same card in the window next to the mouse and in the one with the selection. Ammunition, fuel, supply and orders only for your own units (or with "See everything").
- **Mini map** (`MiniMap`, `mini_map.gdshader`): colours and borders come from the pictures the large map uses, so it costs next to nothing; the dots are drawn in C++ (`WarField::mini_map`) two or three times a second.
- **Theaters and battle zones** (`Theaters`, `TheaterLayer`, `TheaterPanel`, Z). In Supreme Ruler the priority of a theater decides where the computer sends unassigned units, and battle zones are smaller parts of it with a setting for attack or defence. Ours, in our own way:
  - The land is divided once, by nearness: theaters of about 3,500 hexes (a country, or a half or quarter of it), battle zones of about 250 hexes, about 160 km across, named after their biggest town.
  - Each has a priority and a focus (changed in step 4, see there). An attack draws units to the border within 170 km of it; in a war they march in and take the zone.
  - Only units that follow the alert level take part. Without settings the generals do what they did before.
  - Computer countries do not use theaters yet, and there are none at sea yet (step 11).
- **The screen:** a bar along the top (country, date, speed, treasury, windows), a strip along the bottom (scale, fps, what is under the mouse), and between them blocks that never lie over each other: alert levels left, units by type in the middle, mini map and map buttons right. Windows that go with the map (sandbox, theaters) open on the left. All colours and buttons come from one theme, `theme/empire.tres`, made by `tools/make_theme.gd`.
- **The generals got quicker**, because the late-game test showed a stutter of 0.6 s. Handing out guard posts and finding the nearest target are in C++ now (`WarField.spread`, `nearest_units`, `nearest_point`, `open_place`); what a country's units may attack is gathered once an hour, not once per unit; a call for backup no longer sorts thousands of units the slow way. The wars play out exactly as before (same fingerprints).

| Late-game test, about 10,000 units, a big war | Before | Now |
|---|---|---|
| Longest step of the generals | 599 ms | 99 ms |
| Fastest possible speed | 24× | 32× |
| 1× | 210 fps | 246 fps |
| 10× | 113 fps | 119 fps |
| 100× chosen | 4 fps | 14 fps |

- (The fps "now" were measured while another copy of the game was open, so they are rather too low than too high.)
- Above 10×, a frame now works for at most 24 ms (`SURE_SPEED` in `game_clock.gd`): when the computer cannot keep up, time passes slower instead of the picture stopping, and the top bar shows the real speed. One long step of the generals can still be felt; that is for step 4.
- `tests/bench_situation.gd` measures each part of the game in a quick test: `-- late_game 0.35`.
- `tests/shots_ui.gd` (needs a screen) takes a picture of every window.

### Step 4 of the list: all countries think on all cores, and full theater controls (2026-12-29)

- **The work moved to C++**, and every war still plays out exactly as before (same six fingerprints):
  - `war_field_thinking.cpp`: which units have something to decide (`thinkers`), enemies near a post, who can come as backup.
  - `war_field_flying.cpp`: aircraft that just fly on or circle; who has somebody to fight; who should take off.
  - `war_field_routes.cpp`: smoothing routes, hours left, counting units and what they cost.
  - Far-seeing sensors are kept in 160 km squares, so looking around costs much less.
- **Two decisions are now written twice**, in C++ and in the script: `WarField.has_to_think` with `ArmyAI._think_unit`, and `WarField.fly` with `AirForce._fly`. Change both together. `tests/test_thinking.gd` compares them in the middle of four wars, over 30,000 times.
- `Economy.buildings_of(side)` keeps the buildings by country, so nobody goes through all of them.
- **A crash fixed** that was there before: `Pathfinder.request` looked into the store of finished routes without its lock while another thread was writing to it. At the new speed it crashed about one long run in three; since the fix, none in 40.
- **Captured land no longer slows the picture:** all towns and names were drawn again for each captured hex; now only when a town changes hands.
- **Smooth picture or fast time:** when the computer cannot keep up (from 50× on), the menu under Settings decides how much of each frame goes to the clock: 8, 14 or 24 ms (`GameSettings.frame_budget`).

| Late-game test, about 10,000 units, a big war | Step 3 | Now |
|---|---|---|
| Fastest possible speed, no picture | 28× to 32× | 94× to 103× |
| 1× | 246 fps | about 310 fps |
| 10× | 119 fps | about 220 fps |
| 100× chosen, smooth picture | | 55 to 61 fps, really 68× to 74× |
| 100× chosen, fast time | 14 fps | 30 fps, really about 80× |

- (The "Step 3" fps were measured while another copy of the game was open, so part of the gain comes from that.)
- Still felt: one step of 60 to 75 ms at the very start, when all guard posts are handed out, and 10 to 30 ms once an hour or a day (supply, economy).
- **Theater controls as in Supreme Ruler Ultimate**, rules our own (`Theaters`, `Alerts`, `TheaterPanel`):
  - Priority None, Low, Medium, High = 0, 0.5, 1 and 4 times as many guards. Focus Defensive (guard the towns, never march out), Balanced, Offensive.
  - Garrisons: maximize (two units in every town) or clear. Structure auto repair on or off; repairs now cost money (`repair_cost` in `data/units.json`).
  - Release disloyal land: land that was another country's at the start goes back to it. Not to a country you are at war with.
  - For theaters also a diplomatic focus and an espionage priority (`ForeignAffairs`): envoys improve relations, spies watch battle zones, steal technology and can be caught. Both cost money every day ("Envoys and spies" in the budget). Peace and war stay the player's own decision.
- **Claiming land** in the sandbox: one hex with each click, bigger brushes, or a whole country.
- **Measuring tape** (`MapTools`, X): distances from point to point, and the area inside.

### Step 5 of the list: any map size, waters, and how aircraft fight (2026-12-29)

- **Map size:** all sizes come from `data/maps.json` now. The usual map plays exactly as before. Two maps are there to try it: *Three continents* (15,360 km around, 24 countries) and *The continent, 16 km hexes* (the hexes planned for Earth). Up to 255 countries.
- The quick test **Huge war** puts 30,000 units on three continents, with six wars.

| 30,000 units, six wars, real window | Pictures a second | Real speed |
|---|---|---|
| Paused | 126 | |
| 1× | 116 | 1× |
| 10× | 66 | 10× |
| 100× chosen, fast time | 23 | 22× |
| 100× chosen, smooth picture | 36 | 13× |

- **Ordering a full attack** made the picture stop for 115 and 92 ms with 10,000 units. Finished routes are now turned into marches 3 ms at a time (`Main.ROUTES_MS`), and the generals decide for at most 120 units in one step (`ArmyAI.MOST_AT_ONCE`). Now one frame of 38 ms at the click, then none over 9 ms.
- **Aircraft** hold on a racetrack course instead of circling one hex; the simulation keeps them at one point, the course is drawn (`UnitPainter::on_racetrack`), so it costs nothing. Fights with guns and with missiles as in the table of decisions (`missile_km` in `data/units.json`, `salvos` and the rest under "air").
- **Maritime borders** as in the table of decisions, drawn on the map (Sea button, N).
- Fingerprints of `bench_late.gd` now: `2ac88a46`, `e216b2ff` (20 2), `700764d5` (40 1), `650c5c96` (95 1), with aircraft `7092bf7` (20 1 air), `f0b6cdfc` (95 0.3 air). The last three changed on purpose (decisions of very big armies spread over steps, new air fights).
- New checks: `test_maps.gd`, `test_waters.gd`; `bench_attack.gd` measures the stutter of a full attack.

### Steps 6 and 7 of the list: the Earth, with the countries of each date (2026-12-29)

- **The land:** 40,000 × 15,560 km, 16 km hexes (2.8 million, 0.9 million of them land), 32 km movement cells. Heights from ETOPO 2022, coasts, lakes, rivers and mountain ranges from Natural Earth. `tools/import_earth.py` made the files in `data/earth`; the game only unpacks them (about a second, no building of the map).
- **The countries:** 19 start dates, 57 countries in 1900 and 173 in 2020, borders to the day from CShapes 2.0. Colonies belong to their owner until the day they became independent. Land area is worked out with the true area of each row of hexes: Brazil, Australia, India, Canada and Egypt are within a few percent of the real figures. Flags, capitals, towns, population, wealth, technology, friends, enemies and wars for each date: `tools/import_nations.py`.
- **The start screen** of the Earth only sets up the countries (1.3 s), so another date appears in under 3 s; armies and economy follow at Begin (7.5 s for 2020).
- **Armies** grow with population and technology. They stand along the borders, closest together where the enemy is and around the capital, thinly in far colonies (`_place_earth_units`).
- **What had to become cheaper**, because the Earth has 18 times as many hexes and 20 times as many countries:

| | Before | Now |
|---|---|---|
| Setting up 2020 (no window) | 20 s | 9 s |
| One frame, zoomed far out / near | 37 / 70 ms | 2.5 / 5 ms |
| A game day of simulation, 2020 | 5.0 s | 1.3 s |
| 100× in a real window, 2020 | 52 fps at 49× | 124 fps at 97× |
| Memory after all countries have a supply map | over 1 GB | 460 MB |
| Packing a saved game | 2.2 s | 0.5 s (the file is written on another thread) |

- How: all countries share one route table for each kind of unit (`RouteCosts` holds who may go where, `OpenCosts` reads it); a supply map only keeps the part of the world its country can supply; computer countries on the Earth have their economy worked out 6 times a day with steps 4 times as long (`Economy.ticks_a_day`), and each decides at its own hour; layers draw only what is on the screen (`DrawnPart`); roads finished somewhere reach the route tables one kind of unit after another (`Army.learn_roads`).
- The usual map plays exactly as before (fingerprints as in step 5).
- Played by itself for two months: the Boer War ends after 23 days, Poland falls after 30, the war of 1914 moves slowly on all fronts.
- New checks: `test_earth.gd` (50 checks: who exists when, land area, set-up, peace in 2020, war in 1914, saving and loading).

### Steps 8 and 9 of the list: governments, alliances, new countries (2026-12-29)

- **Governments and leaders** as decided under "Politics". New window: Government (L). The Diplomacy window shows who rules where, offers alliances, and is usable with 173 countries (search, neighbours, at war, allies and friends, hostile). The start screen shows government and leader.
- **Sandbox**: World page: another government or leader at once, and "Create" for a country that does not exist; People page: hold stability.
- **Alliances**: the great wars no longer end one country at a time. The chance of peace in a month is 15% for two countries and smaller the more take part.
- **New countries** get their real land (as far as the country they leave holds it), its towns, people and buildings, the technology of that country, some of its money and a small army. A birth takes 70 to 160 ms once. Played ahead without a player: 59 countries of 1914 are 70 in 1926, 82 of 1950 are 113 in 1962 (in reality 119).
- In peace the old country's troops there are shipped home at once.
- **Also repaired**: the Theaters window and the population view went through all 2.8 million hexes in script again and again; both are in C++ now.
- Speed on the Earth, 2020, in a real window: 1× 230 to 250 fps, 10× 230, 100× about 100 fps at 96×. The usual map without alliances plays as before (same fingerprints: `bench_late.gd` sets up neither governments nor alliances).
- New checks: `test_governments.gd`, `test_alliances.gd`, `test_new_countries.gd`.

### After the playtest of steps 5 to 9 (2026-12-29)

- Owner: asking parliament for a war is no fun; ports should not close, but ships should not get through waters an enemy holds; a choice of how often coups, strikes and independence happen; the start menu should not make anything before everything is chosen; theaters and battle zones are confusing; the screen is not good: "a little bit here, a little bit there".
- **Start screen**: nothing is made until "Begin". The map, borders, towns and people shown there come from `Atlas` (`scripts/map/atlas.gd`): for the Earth straight from `data/earth`, for the continent from `data/continent.json`. That file is written by `tools/make_atlas.gd`; run it again when the map or the countries at the start change (`test_starts.gd` says so). `AtlasView` draws it.
- **Chances** (`scripts/core/chances.gd`): none, low (half), medium, high (twice), for strikes, coups, independence and wars of others; kept in `Diplomacy.chances`; in the sandbox they can be changed on the page World.
- **Waters and ports**: see "Waters" in the table at the top.
- **Theaters** (`TheaterLayer`, `TheaterPanel`): one level at a time. First all theaters, each with its own colour and name; pick one and see its battle zones, with the same numbers and colours on the map and in the window; everything else is dark.
- **Screen**: three samples of a new layout in `img/ui_options` (not in git). The owner chooses; then notifications, name plates and one place for all commands are built.
- 1,228 checks in all; the usual map plays as before (same fingerprints).

### The new screen (2026-12-29)

- Owner: chose sample B, "and if you can like hide it for a bit, there's a button to hide the command bar down". Also: a list of more research will come later; the game has not been tested yet since step 5.
- **Command bar**: see "Screen" in the table at the top. The blocks in the corners, the strip along the bottom, the window on the right for the selected unit and the Theaters window are gone; all of it is in the bar.
- **Selected units**: one unit shows its picture and all its numbers, up to four are cards side by side (a click picks one), more are a table. The orders are big buttons beside them.
- **News**: seven round icons (World, State, Money, Goods, Research, Building, Forces). A red number says how much is new. A click on a line goes to the place, or to the page. Saved with the game.
- **Plates** at the capitals: blue edge for your own, red for an enemy.
- **Names on the Earth**: a village has the name of the real town within 45 km that no other place has yet; where there is none it is named after the nearest one ("South Tver"). 466 villages in 2020 have a real name, none that of a town elsewhere. (Before, names were given from up to 300 km away.) Old saved games keep their old names.
- Speed with 10,000 units in a big war, measured in a real window: 384 fps at 1×, 255 fps at 10×, 65 fps at 100× with a smooth picture (really 71×). Not slower than before.
- `tests/shots_ui.gd` has new parts: "desk" (every page) and "earth" (names and plates).
- 1,260 checks in all; the usual map plays as before (same fingerprints).

### Step 10 of the list: missiles and radar (2026-12-29)

- Missiles, radar stations, their nine technologies (a branch of its own in the Arms tree), two buildings and the quick test "Missile war, 1991". See "Missiles" and "Radar" in the table of decisions, and `Missiles` under Architecture.
- Bombers on their way to a country with radar are met by its fighters outside the border (`AirForce._rise_on_radar`, once in 10 game minutes). Fighters on patrol do not use radar yet: that search is in C++.
- **Reserve** sends units back to their garrison. Before, it only told them to stay where they were, which at the alert level None looked as if nothing happened.
- A late game (10,000 units) is about 3% slower: 68× instead of 71×, with other programs open.
- 51 new checks in `tests/test_missiles.gd`, one of them saves while missiles are in the air.

### Step 11 of the list: the navy (2026-12-29)

- Missile launchers are built in a **missile plant**, no longer at army bases, and everything the player reads says "build" instead of "train" (both asked by the owner).
- Warships, submarines, carriers, blockade, landings, repairs, orders and stances for ships, the Sea alert level, seven technologies, fleets at every start date, computer countries that use all of it, and the quick test "Naval war, 1940". See "Ships" and the rows after it in the table of decisions, and `Navy` under Architecture.
- Found on the way: every missile in the air asked every anti-aircraft unit ten times a second. With ships that fire cruise missiles that took most of the time; now a missile remembers those near its way (`Missiles._near`).
- A late game (10,000 units, 68 ships) runs at 44×; without the ships 63×.
- 85 new checks in `tests/test_navy.gd`; 1,408 in all. A script error in a test now counts as a failure in `run_all.sh`.
- Not made yet: mines, barges and troop boats on rivers, theaters at sea, choosing which harbour a fleet belongs to.

## Open questions

- Navy: do ships sink too fast or too slowly (`gun_hits`, `torpedo_hits` under "navy" in `data/units.json`)? Is blockade too easy (`blockade_km`, `raid`)? Are the starting fleets right (`Navy.fleet_at_start`)? In 1939 Japan begins without a carrier, because its technology is a little behind.

- Missiles: too strong or too weak? `strike`, `miss_km` and `salvo` of each launcher, `stops_cruise` and `stops_ballistic` of the air defence, and "missiles" in `data/units.json` (flight times too).
- Unemployment: here low unemployment has no bad side. Low approval comes from high unemployment, and buildings only work slower when there are more jobs than people. In Supreme Ruler very low unemployment makes labour dearer. Add a mild version, or leave it out?
- Governments: is "Medium" right for strikes, coups, independence and wars of others? In peace most countries are at a stability of 55 to 65, so strikes and coups are rare there. `scripts/core/chances.gd` (the levels) and `data/governments.json`.
- Alliances: in 2020 an attack on one member of a big alliance is a war with all of it. Too hard?
- New countries: names, flags and capitals follow the borders data; a country that loses its empire keeps its old name ("Soviet Union").

- Earth: distances are those of the flat map, so far north east-west ways are longer than in reality (in France about 1.5 times). Areas are right. Should distances be corrected too? It would make marches and flights there shorter, but a circle on the map would become an oval.
- Earth: do armies have the right size? `ARMY_SIZE` and `ARMY_POWER` in `scripts/units/army.gd`.

- Missile fights: do they end too fast? `salvos`, `salvo_hours` and `missile_km` in `data/units.json`.

- Theaters: are the sizes right, and is four times as many guards enough for "High"? What envoys and spies cost and bring is in `data/diplomacy.json`. The numbers of theaters are at the top of `scripts/units/theaters.gd`.

- Head starts: are up to 2 years ahead or behind too little or too much? `history` in `data/starts.json`.

- Start dates: does each one feel like its time? Money, units and buildings are in `data/starts.json`. Should some countries begin ahead of others in technology?

- Aircraft: are they too strong or too weak? `damage_air`, `bomb` and `defence` of each model, and "air" in `data/units.json`. Air defence takes about a fifth off a bomber unit of its own time in one raid (`damage_air` of the line airdef).

- Pace of research: a computer country knows about 20 technologies after two years with the first prices; the later eras have since been made slower. Too fast or too slow? `eras` in `data/research.json`.
- Unit production: are the new prices and the 40 to 50 days right? `cost`, `goods` and `days` in `data/units.json`.
- Speed of play: with realistic 1900 speeds an infantry march across a country takes about a week of game time, about 3 minutes at 10×, and a war takes weeks to months. In a test, four computer wars moved borders only a few percent in 20 game days (10 minutes at 10×). 50× and 100× now exist; more aggressive computer generals may still feel better. Tunable in `data/units.json`.
- War speed: damage is now four times as high (step 7c-fix), and 3 to 5 of 42 units are lost in 30 days of four wars. Does it feel right now? `damage_per_day` in `data/units.json`.

- Name of the game.
