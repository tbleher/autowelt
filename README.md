# Car 3D World

Drive a car freely through a 3D landscape. Made with Godot 4.8.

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
| R | Reset car |
| 1-8 | Change car |
| L | Blue lights (police car, ambulance, fire truck) |
| H | Siren |
| K | Change camera view (normal, wide, bonnet) |

Third-party work is listed in [CREDITS.md](CREDITS.md).
