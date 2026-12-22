# Ideas for the future

Collected on 21 December 2026. The goal: a game that children of about 8 to 14 enjoy,
built around exploring the world, interacting with it and changing it. Effort is a rough
guess: small (a day or less), medium (a few days), large (a week or more).

## Explore: a reason to look around

- **Animal photo album ("Tieralbum")**, medium. A camera button takes a picture; an animal in
  it gets a sticker in an album with a short German fact. Rare animals at special times or
  places (an owl at the summit, a polar bear cub) make children go looking. Rewards getting
  close without scaring them.
- **Hidden treasures**, small. 20-30 collectibles (golden horseshoes, crystals) in odd places:
  behind the waterfall, on a ledge only the jump reaches, at the end of the tunnel, under trees.
  "12 / 30" in the menu, kept in the browser like the best times.
- **Secret places**, medium. A cave in a hillside, a hidden valley, a lookout tower with a view
  over the whole map, an old hut. A height map has no caves, but the tunnel shows how to cut one.
- **Day, night and weather**, medium to large. Night with headlights, fireflies, stars and owls;
  rain with puddles and mud. Lights cost performance in browsers: measure on the iPad.
  The time of day (light, sky, stars, menu) is done; next: vehicle lights (one spot light without
  shadows first, measured in the browser), then animals that lie down and sleep at night (no model
  has such an animation; make one by turning bones, like `tools/make_farm_animals.gd`).

## Interact: things that react

- **The car gets dirty**, done in December 2026 (`CarDirt`), with a waterfall at the lake in the
  hills that washes cars driving through it and a room behind it (`Waterfall`). Still open: a car wash.
  Originally: small to medium. Mud and dust collect on the body where it drives
  (`WheelGround` knows the ground per wheel); a lake or a car wash cleans it.
- **Herding sheep**, medium. Drive sheep into a pen like a sheepdog. Animals already flee from
  cars, so it is mostly a pen and counting. Also: duck families crossing the road, birds that
  fly up when the car comes close.
- **Deliveries**, medium. A farmer, a hut on the mountain or a post box asks for something to be
  brought ("Bring die Milch zur Hütte"). Needs a trailer or a load, so careful driving matters.
- **Trailer and tow rope**, medium. Pull a trailer, tow a stuck car, pull logs. Needed for
  deliveries.
- **Things to knock over**, small. Hay bales, big bowling pins, domino rows, a football goal for
  the ball.
- **Fire engine jobs**, medium. A small fire (smoke particles) to put out with water; watering dry
  flowers so they bloom.

## Change the world: traces that stay

- **Building box ("Baukasten")**, large. Build ramps, bridges, tunnels and seesaws from basic
  shapes with free sizes, materials and colours; they react to physics and stay saved. See
  [building_box.md](building_box.md). First version built in December 2026 (hills only).
- **Rolling snowballs**, medium. A snowball grows while pushed across the snowfield; three make a
  snowman that stays. Built on the ball.
- **Planting flowers**, medium. A seed trailer leaves flowers that grow over days of play; children
  can draw patterns. Works like the tyre tracks, but saved and growing.
- **Coloured tyre tracks**, small. Paint puddles colour the tyres for a while: drawing pictures on
  the ground, best seen from a lookout point.
- **Tracks that stay**, small to medium. Option to keep the tracks between visits, with a limit for
  phones.
- **Digging and pushing**, large, risky. A bulldozer or digger. Changing Terrain3D at runtime is
  hard (collision, saving, phones); piles of loose objects are safer.

## New vehicles and places

- Vehicles: tractor (with trailer), snowmobile, amphibious car or boat for the lake, digger.
- Levels: a farm with animals and jobs, a beach with sand castles to knock over, a building site
  with cranes and diggers, a winter village, a moon level with low gravity (big jumps, cheap).

## For this age group

- Little reading: short German sentences, icons and sounds.
- Nothing that takes progress away: counters and albums only grow.
- Phones and tablets first: measure each new thing on the iPad.
- No contact with strangers: no chat, no online gallery. If sharing is wanted, a code to type in
  is safer.

## First choices (December 2026)

1. Animal photo album: puts the animals at the centre of exploring, moderate effort.
2. Treasures and secret places: cheap, a reason to visit every corner of the hills.
3. Building box: the largest step, but the most lasting way to change the world.
