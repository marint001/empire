# Empire (working title)

A single-player, real-time-with-pause military grand strategy game made in **Godot 4.8** (standard edition, not .NET), written in GDScript.
The plan and the progress are in [DESIGN.md](DESIGN.md).

## Open and run the game

1. Start Godot (`Godot_v4.8-stable_win64.exe`).
2. In the Project Manager, click **Import**, choose this folder's `project.godot` file, then **Open**.
   You only do this once. After that the project appears in the Project Manager's list.
3. Press **F5** (or the ▶ Play button at the top right) to run the game.
   Press **F8**, or close the window, to stop it.

You can also run it from VS Code: install the **godot-tools** extension (VS Code suggests it when you open this folder), keep the Godot editor open, and press **F5** in VS Code.

## Controls so far

| Key | What it does |
|---|---|
| Mouse wheel | Zoom in and out, towards the mouse pointer |
| Drag (left or middle button) | Pan the map |
| W A S D or arrow keys | Pan the map |
| Space | Pause or resume |
| 1, 2, 3, 4 | Speed 1×, 2×, 5×, 10× |

The first launch builds the map, which takes about 15 seconds. After that the map loads from a cache in a fraction of a second. If the map ever looks wrong or out of date, delete the folder `%APPDATA%\Godot\app_userdata\Empire (working title)\map_cache` and the game will build it again.

## Where things are

| Folder | What is in it |
|---|---|
| `scenes/` | Godot scenes (`.tscn`): what is on screen and how nodes are arranged |
| `scripts/core/` | Things the whole game shares, such as the game clock |
| `scripts/map/` | Map generation, the hex grid and the camera |
| `scripts/countries/` | Countries, territory, borders, diplomacy |
| `scripts/units/` | Ground units, movement and pathfinding |
| `scripts/combat/` | Combat, air defense, missiles and the air force |
| `scripts/economy/` | Commodities, facilities, budget and population |
| `scripts/ui/` | Panels, menus and the start screen |
| `shaders/` | Small programs for the graphics card (the grid and hex outlines) |
| `assets/` | Sprites and fonts |
| `data/` | Game data such as the mountain ranges, and later equipment and the research tree |
| `tests/` | Automated checks that run without opening a window |
| `reference/` | The browser prototype and the handoff notes. Godot ignores this folder. |

Files ending in `.uid` and `.import` are created by Godot. Keep them, and commit them to git with the file they belong to.

## Running the automated checks

From a terminal in this folder:

```
"C:\Users\Marint\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe" --headless --path . --script res://tests/test_step1.gd
```

Use `test_map.gd` in place of `test_step1.gd` to check the map. Each check prints `PASS` or `FAIL`.

## Words you will see in the code

- **Node**: one building block in Godot (a label, a sprite, a camera...). A **scene** is a tree of nodes saved to a file.
- **Script**: code attached to a node that tells it what to do.
- **Autoload**: a script Godot creates once at startup that every other script can use by name, such as `GameClock`.
- **Signal**: a message a node sends out ("the speed changed!") that other nodes can listen for.
- `_ready()` runs once when a node starts. `_process(delta)` runs every frame, and `delta` is the number of seconds since the last frame.
