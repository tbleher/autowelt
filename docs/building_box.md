# Concept: the building box ("Baukasten")

Status: step 1 (the first version) is built, 21 December 2026; steps 2 and 4 on 22 December 2026,
the example Bauwerk the same day. See "What is built" at the end. The rest is still a concept.

Decided with the user: only in the hills for now; free building, nothing to earn; objects may
stand anywhere in the level; one Bauwerk per level at first, stored so that several can follow
(several were then built together with step 2); no example Bauwerk at first (added on 22 December); a bouncy rubber
material is wanted; error reports carry the Bauwerke, to reproduce problems.

## Idea

Players build their own things anywhere in a level from a few basic shapes, drive over and
into them at once, change them, and find them again at the next visit: ramps, bridges, tunnels,
walls to knock down, a seesaw. Basic shapes with free sizes give far more freedom than
ready-made parts (the first version of this concept had jumps and pipes from the skate park).
It turns the hills into the player's own world, and gives a reason to come back.

Everything built in a level at one time is one **Bauwerk**: a collection of objects, not a place,
so one Bauwerk can have a ramp at the lake, a bridge near the tunnel and a seesaw on the mountain.

What it must feel like for an 8-year-old on a tablet:

- One tap from driving to building and one tap back ("Bauen" / "Losfahren").
- Everything is placed and sized by touching it in the world: no number fields, nothing to
  type. Things snap, so they line up without effort.
- Nothing can be lost by accident: undo, and a question before deleting everything.
- The car can never get trapped: R (rescue) works as everywhere.
- Nothing is ever destroyed. There is no damage: blocks can bury a car or be pushed away, but
  they stay whole.

## How it plays

1. **Start building.** "Bauen" in the menu (and key B). The game pauses: the car and all
   physics stop, and the camera rises to a view from above at an angle, looking at the place in
   front of the car.
2. **Look around.** One finger drags the view, two fingers zoom and turn it (mouse: drag,
   wheel, right drag; keyboard: WASD/arrows, Q/E to turn). It may go anywhere in the level; a tap
   on the map jumps the view there. The hills' terrain is solid everywhere (Terrain3D collision
   mode "full"), not only near the car, so objects far away do not fall through it.
3. **Choose a shape.** A row of large picture buttons at the bottom, with the German name below.
4. **It stands at once** in the middle of the view, or at the nearest place within 10 m where it may
   stand (see "Where things may stand"); if there is none, the reason is shown. It is selected and
   shows handles (the first version had a see-through preview that followed the middle of the screen
   until "Hinstellen": the user found it unintuitive that dragging moved the view, so the preview
   seemed to move the wrong way):
   - drag the object itself to move it over the ground (and onto other objects), snapping to
     a 0.25 m grid, so that pieces meet and stack exactly;
   - a handle on each face to make it longer, wider or higher, in steps of 0.25 m;
   - a ring to turn it, in 15° steps;
   - a handle to lift it, and one to tilt it, in 5° steps;
   - buttons for material, colour, "Fest" (fixed), copy and remove.
   A tap on any built object selects it again.
5. **Try it.** "Losfahren" puts the camera back behind the car and lets physics run again.
   Movable objects that were placed in the air now fall and settle by themselves; that is also
   the easy way to place them: hold them a little above the ground and let go. Players switch
   back and forth often: building and driving are one game, not two modes.

Undo ("Rückgängig") keeps the last 20 steps. "Alles abreißen" asks first. "Alles zurückstellen"
puts every object that was pushed around back where it was built (see "Saving").

Turning freely about all three axes is hard on a tablet, so there is no such control: turning
about the vertical axis, lifting and one tilt cover ramps, bridges and walls, and movable objects
find their own way to lie when they fall.

## Shapes

| Shape | German | Sizes |
|---|---|---|
| Cuboid | Quader | length, width, height |
| Wedge | Keil | length, width, height |
| Curved ramp | Schanze | length, width, height |
| Sphere | Kugel | diameter |
| Cylinder | Zylinder | diameter, length |
| Hill (hump) | Hügel | length, width, height |

- The wedge is the important one for jumps. A tilted cuboid also makes a ramp, but its lower
  edge then sticks out above the ground and cars catch on it: in a test, cars got stuck on the end
  of a plank only 30 cm thick. A wedge lies flat on the ground.
- Sizes in steps of 0.25 m, from 0.25 m to about 30 m. Heights matter most: the wheels are about
  35 cm high, so 0.5 m steps were too coarse for ramps and kerbs, and four steps to the metre make
  blocks add up evenly (0.75 m on 0.25 m is 1 m). Small, fast objects get continuous collision
  detection, so that they do not pass through others.
- The hill was a half cylinder at first, meant for seesaws; but the wedge serves those as well, and
  its vertical sides made a wall for cars. Its top is now a slice of a circle, with the ridge along
  its length, at most half as high as it is wide, which is the old half cylinder. Low and wide (1 : 8),
  every vehicle drives over it smoothly. Saved half cylinders load as hills, turned to stand as before.
- The ramp ("Schanze") rises like the wedge, but curved like a circle over its first two thirds and
  straight at the lip, like the skate park's kickers: a curved lip lets cars leave turning backwards.
  Its lip is at most 30° (3/8 as high as deep). Godot's wheels feel only the ground under their hub,
  so on a steeper slope the front of the body catches before the wheels climb: at 35° the fire
  engine stopped, at 40° three vehicles, at 61° all but the race car. At 30° every vehicle jumps
  (2-3 m up at 40 km/h) and lands on its wheels.
- Each shape is one simple collision shape (box, sphere, cylinder, convex hull for the wedge and
  the hill), so physics stays cheap and stable. The ramp is not convex: it has one convex column
  under each of its 13 steps.

Later, as tools rather than shapes:

- **Hinge ("Gelenk"):** tap two objects, and they are joined at that point. A seesaw needs it: a
  plank on a high hill rocks for a moment and then slides off sideways. The same tool gives
  drawbridges and swinging doors.
- **Start, gates and finish** for own courses (see below). The boost ("Turbo") is built: a property of fixed
  cuboids, wedges and ramps rather than a shape of its own.

## Materials and colour

Each object has a material and a colour. The material sets how heavy it is, through a density,
so that a big object is heavier than a small one of the same material. Children understand
"foam, wood, stone" better than a number.

| Material | German | Density | Feels like |
|---|---|---|---|
| Foam | Schaumstoff | 50 kg/m³ | flies away when hit; a 1 m cube weighs 50 kg |
| Wood | Holz | 500 kg/m³ | can be pushed; planks, crates |
| Stone | Stein | 2500 kg/m³ | barely moves; a 1 m cube weighs as much as two cars |
| Rubber | Gummi | 150 kg/m³ | bounces, like a hollow ball (solid rubber would be over a tonne per m³) |

And a separate switch, **"Fest" (fixed)**: the object does not move at all, whatever its
material. It is a static body then, not a very heavy one: very different masses touching each
other make physics engines jitter or fling things away, and static bodies cost less. Ramps,
bridges and tunnels are usually fixed; new objects are fixed by default, except spheres.

Rubber bounces off the ground, other objects and the car's body. The car itself does not bounce
when it drives onto rubber: its wheels are rays, which ignore how bouncy a surface is. For a
trampoline, the car gets a push of its own when its wheels land on rubber, like a boost pad;
tune it so that cars do not tip over.

The colour is free (a palette of about twelve), and the material can also give its look
(wood grain, stone), tinted by the colour.

The vehicles weigh from 750 kg (race car) to 3600 kg (fire truck). Measured with the small car:
it pushes a 100 kg box away at full speed, and a 3000 kg box stops it dead.

## Physics: what happens when

Tried out in the test area (December 2026):

- **A seesaw does not tip yet.** The wheels are rays that look for the ground. Godot's vehicle
  pushes only itself up and never pushes down on what it stands on, so only the car's body moves
  things it touches. A car drove over the whole length of a plank on a hinge, and the plank did
  not move. Fix: `Car` applies each wheel's load as a force on a movable object under it
  (`WheelGround` already knows per wheel what it touches). Then heavy vehicles tip a seesaw more
  easily than light ones. Test that it changes nothing on normal ground.
- **Something falls on the car.** An 8000 kg block from 4 m pressed the springs down 36 cm,
  and the car could not move; R gets it out. 1000 kg and 60 kg stayed on the roof, and the car
  drove off carrying them. Nothing breaks, and the car stays upright.
- **The car pushes objects** like any physics body; they stay wherever they end up.

## Where things may stand

- On the ground of any level and on other objects. Fixed objects may reach into the ground
  (useful for ramps); movable ones must not overlap anything when placed, or physics pushes them
  apart violently, so the object turns red.
- Anywhere in the level, at as many places as players like. Not on the timed courses (their
  records would no longer be fair), not in the tunnel, not outside the map. Placing in water is allowed only for fixed objects until movable ones can
  float (see "Later").
- At most about 60 objects in the level at first, wherever they stand; resting objects sleep in
  the physics engine and cost almost nothing, however far away. The limit is shown ("23 / 60") and raised once
  measured on the iPad.

## Saving

- A Bauwerk is one small file: its name, the level, and a list of objects (shape, sizes,
  material, colour, fixed or not, the place where it was built, and, for movable objects, where
  it is now). Version number at the top, so later changes can read old files.
- First version: one Bauwerk per level, without choosing or naming. It is already stored as one
  of several, so that slots can come later without breaking anything built:
  `user://bauten/<level>/<id>.json` with its own name, plus `user://bauten/<level>/current.txt`
  saying which one is in the world. The first one is called "Mein Bauwerk".
- Later, several per level: only one is in the world at a time, chosen in build mode; each keeps
  its own positions of pushed objects. A small screen names, chooses, copies and deletes them.
  This is for siblings sharing a tablet, starting something new without tearing down the old,
  and loading a friend's code as a new Bauwerk instead of replacing one's own. An example
  Bauwerk (a seesaw, a bridge, a wall to knock down) then fits in as one more to choose and change.
- Saved after each change in build mode, and while driving whenever all moved objects have come
  to rest, so closing the browser loses nothing.
- Moved objects stay where the car pushed them, also at the next visit. "Alles zurückstellen" in
  build mode puts them back, and a selected object can be put back alone. Objects that fall off
  the map or into deep water return to their place by themselves.
- In the browser `user://` lies in IndexedDB, like the best times. It is lost if browser data is
  cleared, and Safari deletes it after 7 days without a visit unless the game is installed on the
  home screen. So: a "Code kopieren" / "Code einfügen" pair, which turns a Bauwerk into a short
  text. That is also the safe way to share one with friends (no server, no gallery, nothing
  public). While there is only one, pasting a code replaces it after asking.

## How it fits the game

- **Code:** a `BuiltObject` (`RigidBody3D`, frozen when fixed) that builds its mesh and
  collision shape from its shape and sizes, a `Building` node in each level that loads, saves
  and holds the objects, and the build mode as a part of the HUD (like the menu). One shared
  material per material kind, with the colour per object, so that many objects stay cheap to draw
  (measure in the browser).
- **Ground under the wheels:** grip, tyre sound and dust depend on the ground type, which
  `WheelGround` takes from a `GroundBody`. That is a static body, so it needs a small extension
  for movable objects: each material counts as a ground (wood and stone like cobblestone or
  asphalt, foam like grass).
- **Rescue:** `RescueTrail` must only remember places on the terrain or on fixed objects: a place
  on a movable object is wrong once it moves. Before putting the car back it checks that no
  object now stands there.
- **Small, fast objects** get continuous collision detection, so they do not pass through others.
- **Animals** have no collision shape and read their height from the terrain, so they walk
  through objects. Acceptable at first; later they could avoid them, as the ball already finds
  animals by boxes.
- **Ball:** collides with objects normally, so goals made of blocks work.
- **Camera:** it collides with the ground layer, and objects are on it, so it does not go
  through walls.
- **Skate park help:** the help that keeps cars from flipping in the air after vertical ramps
  (`SkateRamp.wall_at`) does not know built objects, so built quarter pipes act like real ones.
- **Minimap:** built objects appear as small shapes, drawn on top of the picture.
- **Performance:** resting objects cost almost nothing. Many moving at once (a tower of 50
  blocks falling) is heavy in the browser, and each object may be one draw call. Measure with 60
  objects on the UHD 630 and on the iPad, also while a tower falls, before raising the limit.

## Own courses (later step)

Players place a start, up to ten gates and a finish. Then it is a `LapTimer` with `one_way`,
like the downhills: times, best time, ghost car, "Nochmal". The record belongs to the course and
is dropped when the course changes. A Bauwerk with a course can be shared as a code, and a friend
can try to beat the time (the ghost is not in the code, to keep it short).

## Steps

1. **First version (built):** build mode with camera; the five shapes with sizes, materials, colour and
   "Fest"; placing, moving, turning, lifting, tilting, removing, undo; one Bauwerk per level,
   saved as described (ready for several), including where moved objects are now, and "Alles
   zurückstellen"; the wheels' load on movable objects; the rules of where things may stand.
   Hills only (the test area for automated tests). Test script: place and remove each shape, save
   and load, every vehicle over a wedge, a heavy object on the car, pushing light and heavy ones;
   measurement with 60 objects on desktop and in the browser.
2. **Ground types and rescue rules** for objects; objects on the minimap. (Built.)
3. **Rubber trampoline, hinge, floating, codes:** the push for cars landing on rubber; the hinge
   tool (seesaw, drawbridge); buoyancy so that foam, wood and rubber float in the lake (rafts);
   share codes.
4. **Several Bauwerke per level and an example Bauwerk.** (Built.)
5. **Building together** over the network, with fixed parts. (Built, see `CLAUDE.md`.) Then movable parts.
6. **Own courses.**

## Open questions

- More levels later (test area, circuit, a new empty "Bauplatz")?
- Example Bauwerke, once there can be several, if players do not find out what is possible by
  themselves.

## What is built

Steps 1, 2 and 4, with these differences and additions:

- **Tilting** is done with two buttons ("Kippen", 5° steps, up to 90°), not with a handle: one more
  handle made small objects hard to grab on a phone. Cylinders also have
  "Aufstellen" / "Hinlegen", which stands them upright at one tap (pillars, posts); standing, their
  length handle is only at the top, and they grow upwards from their foot.
- **Not yet:** a tap on the map to jump the view; a wood texture (stone uses the rock texture, the
  rest is plain).
- **Example Bauwerk** (hills only): "Beispiel" in the list of Bauwerke puts a copy into the world as
  a new Bauwerk called "Beispiel", to drive and to change. Three lanes beside the start: a Schanze
  and two Hügel; a seesaw (a foam plank across a low Hügel) and behind it a wall of twelve foam
  blocks; a bridge from two Keile and a deck on four stone pillars, high enough for small cars to
  drive under. It is not in the world by itself: a player's first Bauwerk starts empty.
- **Grounds and rescue:** each material counts as a ground (foam and wood as cobblestone, stone and
  rubber as asphalt: no dust, no dirt), movable objects get no tyre marks, and the rescue trail does
  not remember places on them. A rescue skips places where something has been built since; if even
  the start is built over, the car is put on top.
- **Minimap:** objects are drawn as their outlines seen from above, in their colours, at their true
  size (a 2 m block is about 2 pixels at the usual zoom).
- **Several Bauwerke:** the button with the name of the one in the world (top row of build mode) opens
  the list: tap one to put it into the world, "Neu" (empty, called "Bauwerk 2" and so on), "Kopieren",
  "Umbenennen", "Löschen" (asks first; deleting the last leaves an empty one), and "Alles
  zurückstellen" / "Alles abreißen", which used to be under "Alles …". At most 20 per level. Undo starts
  anew with each. Error reports carry the one in the world of each level with objects.
- **Handles** stay at least 34 pixels away from the object on the screen. A finger on the object
  moves it; only a finger right on a handle uses the handle.
- **Placing:** fixed objects stand on the lowest ground below them, movable ones on the highest, so
  they settle without starting inside the ground. Both stand on top of any object below any part of
  them (the user's wish: "Stößt an etwas" for a plank whose end lay on a block felt wrong); parts
  touching side by side stay beside each other, and a part that fits under a bridge stays under it.
- **Gravity while building** ("Schwerkraft", on by default): physics runs in build mode, so movable
  objects settle and a seesaw tips as soon as it is let go; the object being edited is held still, and
  so is the car. Switched off, everything stays where it is put until driving.
- **Refused places:** when a change would put an object where it may not stand, it turns red with the
  reason at the top, and goes back to its last good place on release.
- **Mass** is limited to 40 t, because very different masses touching each other make physics jitter.
- **Seesaw:** with the wheels pressing on objects, a foam plank lying across a high hill tips when
  the car passes its middle, and stayed on it in the test. A hinge is still needed for anything that
  turns further (step 3).
- **Measured** on the UHD 630: 60 objects in view cost no measurable GPU time, on the desktop and in
  the browser's renderer; a tower of 50 blocks falling adds about 0.5 ms physics time per step. Not yet
  measured on a phone or an iPad.
