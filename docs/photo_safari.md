# Concept: the photo safari ("Tieralbum")

Status: built, 24 December 2026, steps 1 and 2; step 3 is only an idea. The pictures are the mock-ups from
before. How it is built, and what became different, is in `CLAUDE.md` ("Photo safari").

## Idea

Players photograph the animals of the Hügelland and the Dino-Savanne and collect them in an album.
It gives a reason to explore, and to approach animals carefully instead of driving through the herd.

The game already helps: animals notice a slow car much later than a fast one. A zebra runs from a
standing car at 8 m, at 20 km/h at 17 m, at 50 km/h at 31 m. So creeping up works without any new
rules, and children can find that out by themselves.

## The main question: showing it without overwhelming anybody

**The safari has no permanent place on the screen. It shows up when there is something to
photograph, and otherwise stays out of the way.** Three places, each only when it makes sense:

| When | What the player sees | What it tells them |
|---|---|---|
| An animal is close enough | The round button "Foto" | "I can do something here" |
| After a photo | A small card: the photo, "Neu im Tieralbum!", "4 von 11" | "There is an album, and there are more" |
| In the menu, whenever they like | "Tieralbum 4 von 11", with silhouettes of the missing animals | "These I still have to find" |

Each step leads to the next, so there is nothing to explain. Someone who only wants to drive sees one
extra button now and then, and never has to press it.

### 1. The offer

![The button "Foto" beside the brake while an elephant is near](photo_safari/offer.jpg)

- On the touch screen it stands above the brake, where the right thumb already is. On the keyboard a
  small label "F: Foto" appears at the same moment (F is free); gamepads need a free button.
- It appears when an animal is in view, not hidden, and near enough for a good picture (a fox at about
  20 m, an elephant at 40 m), and the car is slower than about 40 km/h.
- **Loud only when it is worth it:** green with a gentle pulse for an animal that is missing in the album.
  For one that is already there, it is as pale as the other buttons.
- **It gives up:** if a player ignores it five times without ever taking a photo, it no longer
  pulses.
- It waits a moment before appearing and before leaving, so that it does not flicker beside a herd.
- Never during a timed downhill, while building, while a card is open, or on top of "Nochmal".

### 2. The viewfinder

![The view through the camera, with a green frame around the elephant](photo_safari/viewfinder.jpg)

- One press looks out of the car through the camera, already aimed at the animal. A second press takes the
  picture. So the simplest way is two presses in the same corner of the screen.
- Those who want more drag to aim, and zoom with two fingers (mouse: move and wheel).
- The car brakes by itself. **The world goes on:** the zebra may run away, and the T. rex may be on its
  way to the car. That is the fun of it.
- The frame says how it looks *before* the picture: green with the animal's name when it is good,
  white with "Näher ran" or "Versteckt" when not. No photo is ever called bad afterwards.
- "Weiterfahren", or simply the accelerator, leads back.

### 3. The reward

![A card with the photo, "Neu im Tieralbum!" and "4 von 11"](photo_safari/result.jpg)

- A click, a white flash, and a card for about 4 s in the place of the race card. The game does not stop.
- For an animal that is already in the album, only the photo and two buttons: "Ins Album" replaces the
  old picture, doing nothing keeps it. A picture is never lost by accident.

### 4. The album

![The album page of the Dino-Savanne with four photos and four silhouettes](photo_safari/album.jpg)

- A button "Tieralbum" at the top of the menu, beside "Bauen". One page per level.
- **The players' own photos**, not ready-made stickers: "my" lion is worth more than a drawn one.
- Missing animals are silhouettes with a short hint in German about where or how to find them. That is
  the only place that says where to look: no arrows, no animals on the minimap, or there would be
  nothing left to explore.
- A tap on a photo shows it large, with one short fact.
- A full page gets a golden frame. No points, no stars and no time limits.

## Which animals

- **Hügelland, 16:** ibex, horse, white horse, husky, Shiba Inu, cow, bull, alpaca, doe, stag, donkey, fox,
  sheep, pig, wolf, polar bear.
- **Dino-Savanne, 15:** elephant, giraffe, zebra, African buffalo, lion, crocodile, T. rex, Apatosaurus, Brachiosaurus, Ankylosaurus, Stegosaurus,
  Parasaurolophus, Triceratops, Velociraptor, Pteranodon.
- **The four secret ones** (purple cow, unicorn, little dragon and winged horse) stay secret: the album does not mention or count them.
  Whoever photographs one gets an extra page "Geheime Tiere". Until now nothing rewards finding them.

## What I would leave out

- **A camera button that is always there.** Most of the time there would be nothing to photograph, and
  the touch screen already has eight buttons beside steering and pedals.
- **An explanation on arrival**, like the race card. Races need one because nothing in the world shows
  them; here the animals do.
- **Tasks and ratings** ("Fotografiere drei schlafende Löwen", 1-3 stars). They turn exploring into homework.
  See step 3 for a gentler form.
- **Sharing online.** Photos stay on the device. Saving one as a file could come later.

## Technical notes

- An `AnimalSpec` gets a German name, a fact, a hint and "secret". The album follows from the species in the
  level, so a new animal appears in it by itself.
- Which animal can be photographed: checked about five times a second and only for animals within 45 m.
  Its body must be large enough on the screen, and rays to a few points of it must be free.
- The photo is the game's own picture without the interface, 480 x 300 as JPEG (roughly 30-40 kB),
  stored like the best times. 28 animals are about 1 MB, also in the browser.
- The silhouettes are drawn from the models (the mock-up already does that), so they need no files.
- `PhotoMode` can follow `BuildMode`: part of the HUD, with a camera of its own. Unlike there, the game is not paused.
- A phone held upright has less room beside the pedals: the button's place must be tried there.
- Tests: the offer appears and leaves as it should, never during a downhill; a hidden animal does not
  count; photos survive a restart; test runs never touch the player's album.

## Steps

1. **Playable first version:** offer, viewfinder, card and album, for both levels. Then watch how children
   find it. That decides about pulse, distances and texts.
2. **Facts and hints** for all 26 animals and the two secret ones, golden frame, "Geheime Tiere".
3. **Perhaps: special moments.** A second picture beside the first: a sleeping zebra, an angry lion, a
   crocodile snapping. Only shown once one has been photographed by chance, so it never becomes a list of tasks.

The Hügelland's part works in the web build at once; the savanna's page appears with its level.

## Decided with the user

1. The world goes on in the viewfinder.
2. The album holds the players' own photos, not drawn stickers.
3. Each of the animals of the Hügelland has a place of its own, also the white horse and the two dogs. To be tried like that.
