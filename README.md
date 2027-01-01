# Autowelt

Drive a car freely through a 3D landscape. Made with Godot 4.8.
Play it in the browser: <https://spiele.fam-bleher.de/auto/> (the game is in German).
Two to four players can drive and build together, each on a device of their own in the same Wi-Fi.

## Goals of this game

- Have a game that is fun to play for children
- Explore the 3D capabilities of Godot
- Explore how good AI can create computer games

This paragraph is the only human-written part in this game. Everything else was
created by AI (with human prompting, of course).

## First start

After cloning, **open the project once in the Godot editor** and let it finish
importing. Godot then creates the `.godot` folder, which is not in the
repository. Without it the terrain is missing. From a terminal:

```sh
godot --headless --path . --import
```

After that, start the game with F5 in the editor or with `godot --path .`.

## Controls

| Key | Action |
|---|---|
| WASD / arrows | Drive |
| Space | Handbrake |
| R | Free a car that is stuck or tipped over; press again to go further back |
| 1-8 | Change car |
| L | Blue lights (police car, ambulance, fire truck) |
| H | Siren |
| N | Next level |
| K | Change camera view (normal, wide, bonnet) |
| B | Build mode ("Bauen"): build ramps, bridges and seesaws from blocks |
| G | Ghost car (the best lap) on or off |
| Enter | Start a timed downhill again ("Nochmal") |
| Esc | Menu: level, time of day, vehicle lights, building, credits, error report, device information, version |

## Playing together

Only in the browser version, for two to four devices in the same network (LAN or Wi-Fi):

1. On one device, choose "Zusammen fahren" in the menu. It shows a code of four digits.
2. On the other devices, choose the same and type in that code. All use the same one.

Everybody then drives in the same level, sees the other cars and can bump into them. The ball is
shared, and all build on one common Bauwerk; everybody's own ones come back afterwards. Animals,
traffic and the ferry are separate on each device.

There are no accounts. The web server only helps the devices find each other; after that, they
talk to each other directly (WebRTC). Guest networks that keep devices apart do not work. For a
server of your own, see [tools/server/README.md](tools/server/README.md).

## Levels

The Hügelland, the race track, the town, the big city, Tokyo, the grand prix circuit,
the Dino-Savanne and the test area with its grid, ramps and a looping follow each other with N. The
web build has only the Hügelland, the Kleinstadt, the circuit, the Dino-Savanne and the test area. The looping needs a run-up: drive
straight at it at full throttle (about 100 km/h). Its size can be changed on
the `Loop` node in `world/test_world.tscn`.

Behind the start (turn round) the test area has a small skate park: quarter pipe,
half pipe, kicker with a landing behind a gap, funbox, bowl and banked turn. Each
is a `SkateRamp` node under `SkatePark`; choose its shape and sizes in the
Inspector, and it is rebuilt at once, also in the editor. Duplicate one to add
more.

The list is on the `Main` node in `root.tscn`. To make a new level:

1. Create a scene with a `Node3D` as root and attach `world/level.gd`.
2. Add a `WorldEnvironment`, a `DirectionalLight3D` and a `Marker3D` named
   `Start`. The car faces the blue arrow of the marker.
3. Add the ground: a Terrain3D, or models below a node with
   `world/mesh_ground.gd`, which makes them solid.
4. Add the scene to `Levels` on the `Main` node.

The race track is built from the parts in `world/race_track/parts`. Turn on grid
snapping with a step of 12 m to add more road; place it below `Track/Road`.

The town works the same way with the parts in `world/town/parts`; put new ones
anywhere below `Solid`. Shop signs are `Label3D` nodes below `Signs`.

The big city (`world/megacity/megacity.tscn`) is built from the Downtown City
MegaKit in `world/megacity/kit`. Streets snap to a 6 m grid (junctions are 24 m);
put new ones below `Solid/Streets` and lane markings below `Markings`. Each
building is a `CityBuilding` node: choose a style (brick, stone, metal or one of
the kit's three finished buildings), its width and depth in 2 m facade parts and
its number of storeys in the Inspector. `tools/make_megacity.gd` laid out the
first version; running it again overwrites the scene, including your changes.

Traffic follows the `Path3D` routes below `Traffic`. To add one, copy a route,
drag its points (keep to the right-hand lane) and list one model per car under
`Models`. Where routes meet there must be a `Junction` (below
`Solid/Junctions`); with `TrafficLight` children it gets working lights, whose
times are set on the junction.

With the siren on, the cars pull over and the lights turn green. Distances and
times are set on the junctions and in `world/traffic/traffic_car.tscn`.

## Marks on the ground

The wheels leave tracks in snow, sand, mud and dirt, and skid marks on other
ground when sliding or braking hard. Hard landings leave a crater. Everything
vanishes when the level changes. Colours, visibility and the largest number are
set on `TireMarks` and `LandingMarks` in `car/car.tscn`.

## Animals

The herds in the hills are markers below `Animals` in `world/hills_world.tscn`.
Move them, change their number, or copy one and choose another species. Size,
speed, behaviour and voice of each species are in `nature/animals/species/`.

## Building

B (or "Bauen" in the menu or on the touch screen) pauses the game and opens build mode in
the Hügelland and the test area. Choose a shape (Quader, Keil, Schanze, Kugel, Zylinder,
Hügel) and its material, then move, resize and turn it with its handles. Dragging the
ground moves the view; two fingers, or the mouse wheel and right button, zoom and turn it
(keys: WASD, Q/E, +/-). Objects are movable unless set to "Fest", so a plank on a block
becomes a seesaw.
Each level keeps up to 20 Bauwerke; the button with the Bauwerk's name lists them, and
"Beispiel" adds the example in the Hügelland. B again goes back to driving.

## Licence

The project's own work (code, scenes, levels, generated sounds and pictures) is dedicated
to the public domain under [CC0 1.0](LICENSE): use it for anything, no attribution needed.
Third-party work keeps its own licence; [CREDITS.md](CREDITS.md) lists each part with
author, source and licence. Some of it requires attribution (CC BY), and a few animal
sounds are CC BY-SA.
