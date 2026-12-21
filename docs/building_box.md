# Concept: the building box ("Baukasten")

Status: concept, 21 December 2026. Nothing is built yet. Open questions are at the end.

## Idea

Players put down ramps, jumps, loops, cones and other parts anywhere in a level, drive over
them at once, change them, and find them again at the next visit. It turns the hills into
their own stunt park, and gives a reason to come back: "my park" grows over time.

What it must feel like for an 8-year-old on a tablet:

- One tap from driving to building and one tap back ("Bauen" / "Losfahren").
- Parts snap to the ground and look right at once: no menus of numbers, no way to build
  something broken.
- Nothing can be lost by accident: undo, and a question before deleting everything.
- The car can never get trapped: R (rescue) works as everywhere.

## How it plays

1. **Start building.** "Bauen" in the menu (and key B). The game pauses the car where it is;
   the camera rises to a view from above at an angle, looking at the place in front of the car.
2. **Look around.** One finger drags the view, two fingers zoom and turn it (mouse: drag,
   wheel, right drag; keyboard: WASD/arrows, Q/E to turn). It stays within about 150 m of the
   car, so the terrain and its collision are there.
3. **Choose a part.** A row of large picture buttons at the bottom, with the German name
   below. The chosen part follows the middle of the screen as a see-through preview: green
   where it may stand, red where not (water, tunnel, timed courses, too steep, overlapping).
4. **Place it.** "Hinstellen" (or a tap on the preview). Then it is selected: buttons to turn
   it (15° steps, or by dragging a handle), make it smaller or bigger (S / M / L), move it,
   copy it or remove it. A tap on any built part selects it again.
5. **Try it.** "Losfahren" puts the camera back behind the car. Players switch back and forth
   often: building and driving are one game, not two modes.

Undo ("Rückgängig") keeps the last 20 steps. "Alles abreißen" asks first.

## Parts

First version (the ones that make the most fun with the least work; most exist already):

| Part | German | From |
|---|---|---|
| Jump | Schanze | `SkateRamp` KICKER |
| Landing hill | Landehügel | `SkateRamp` LANDING |
| Box | Kasten | `SkateRamp` FUNBOX |
| Quarter pipe | Steilwand | `SkateRamp` QUARTER_PIPE |
| Banked turn | Steilkurve | `SkateRamp` BANKED_TURN |
| Cone | Hütchen | new, small loose body that cars knock over |
| Big block | Klotz | new, a box, solid |

Later:

- Loop (`Loop`), half pipe and bowl (`SkateRamp`).
- Boost pad ("Turbo"): pushes the car forward. Small, big effect, children love it.
- Things to knock over: bowling pins, hay bales, domino stones, stacked boxes.
- Football goal for the ball, and more balls.
- Start gate, gates and finish: players build their own timed course with `LapTimer` and the
  ghost car (see "Own courses" below). This turns building into a game of its own.
- Decoration: flags, signs with arrows, fences, lamps.

Sizes come in three steps instead of free numbers, chosen so that every vehicle can use them
(tested like the skate park: every vehicle over every part and size).

## Where parts may stand

- On the ground of any level, also on other built parts (a jump on a box).
- Not in water, in the tunnel, on the timed courses (their records would no longer be fair)
  or outside the map.
- On a slope the part stays upright and gets a base that reaches into the ground, so no edge
  hangs in the air where a car could catch.
- At most about 60 parts per level at first. The limit is shown ("23 / 60") and raised once
  measured on the iPad.

## Saving

- One small file per level in `user://bauten/`, a list of parts: kind, size, position, angle.
  Version number at the top, so later changes can read old files.
- Saved after each change, so closing the browser loses nothing.
- In the browser `user://` lies in IndexedDB, like the best times. It is lost if browser data is
  cleared, and Safari deletes it after 7 days without a visit unless the game is installed on the
  home screen. So: a "Code kopieren" / "Code einfügen" pair, which turns a park into a short text.
  That is also the safe way to share a park with friends (no server, no gallery, nothing public).

## How it fits the game

- **Code:** a `BuiltPart` scene per kind with its sizes, a `Building` node in each level that
  loads, saves and holds the parts, and the build mode as a part of the HUD (like the menu).
  Parts are `GroundBody`s, so wheels, sounds, dust and tyre tracks work on them as on the
  skate park. Meshes are built once per kind and size and then shared.
- **Tyre tracks** already work on any ground. **Animals** read the terrain height and would walk
  through parts: they avoid the area of a part instead (as the ball already finds them by
  boxes), or the part stays out of herds' areas.
- **Ball:** bounces off parts like off the ground; nothing to do.
- **Minimap:** built parts appear as small icons, drawn on top of the picture.
- **Rescue:** `RescueTrail` already prefers flat, dry places; a part's top may count.
- **Performance:** every part adds draw calls and collision. Shared meshes and simple collision
  shapes (boxes where possible) keep 60 parts cheap; measure on the UHD 630 and on the iPad
  before raising the limit.

## Own courses (second step)

Players place a start, up to ten gates and a finish. Then it is a `LapTimer` with `one_way`,
like the downhills: times, best time, ghost car, "Nochmal". The record belongs to the course and
is dropped when the course changes. A park with a course can be shared as a code, and a friend
can try to beat the time (the ghost is not in the code, to keep it short).

## Steps

1. **First version** (about a week): build mode with camera, the seven parts above in three sizes,
   placing, turning, moving, removing, undo, saving per level, the rules of where parts may stand.
   Test area and hills. Test script: place and remove each part, save and load, every vehicle over
   every part; measurement with 60 parts on desktop and in the browser.
2. **More parts and the minimap** (a few days): loop, boost pad, things to knock over, goal.
3. **Own courses and codes** (about a week).

## Open questions

- In every level, or only in some (hills and test area), or in a new empty level ("Bauplatz")?
- Free building, or parts that are earned (e.g. with treasures found)? Earning gives a goal, but
  younger children may just want to build.
- One park per level, or several saved parks to choose from?
- Should there be ready-made example parks that players can load and change?
