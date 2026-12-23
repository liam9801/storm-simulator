# Storm Simulator

A real-time severe-weather simulator for Godot 4.7 and 4.8, on a computer or an iPad.
You stand on a country road in south-east Queensland while a supercell builds, drops a
tornado, throws a shelf cloud over you and finally clears to a rainbow.

![Tornado under a rotating wall cloud](docs/tornado.jpg)

| | |
|---|---|
| ![Supercell at sunset](docs/supercell.jpg) | ![Shelf cloud with a ground strike](docs/shelf.jpg) |
| ![Inside the core](docs/core.jpg) | ![Night lightning](docs/night.jpg) |

Clouds, terrain, trees, rain, lightning and sound are all generated in code when the
project starts. There are no textures, models or audio files to download.

## Run it

### On an iPad

[Xogot](https://apps.apple.com/us/app/xogot-godot-for-ipad-iphone/id6469385251) runs
Godot projects on an iPad with iPadOS 18 and an A12 chip or later.

1. On GitHub choose **Code**, then **Download ZIP**, and tap the ZIP in the Files app to
   unpack it.
2. Hold the unpacked folder, choose **Copy**, open **On My iPad**, then **Xogot**, and
   paste it there.
3. Restart Xogot, open **Storm Simulator** in the Project Manager and press **Play**.

### On a computer

1. Install [Godot 4.7 or 4.8](https://godotengine.org/download) (the standard build).
2. Import `project.godot` and press **F5**.

It needs a GPU that supports the Forward+ renderer (Vulkan, Direct3D 12 or Metal).

The first launch compiles shaders, so expect a pause before the sky fades in.

## Controls

| Touch | Action |
|---|---|
| Drag | Look around |
| Pinch | Zoom |
| Left thumb | Walk; push past the ring to go faster |
| Strike | Trigger a ground strike ahead of you |
| Weather | Conditions: rain, hail, wind, tornado, time of day, quality, volume |
| Fly / Pause | Leave the ground / freeze the storm |
| Hide | Clear the screen; tap to bring the controls back |

![Touch controls on a tablet](docs/ipad.jpg)

The buttons along the bottom jump to a scenario or play the full storm (7½ minutes).

| Keyboard and mouse | Action |
|---|---|
| Click / Esc | Look around / release the mouse |
| W A S D, Shift | Walk, faster |
| F, then Q / E | Fly, down / up |
| Mouse wheel | Zoom |
| 1 to 6 | Jump to a scenario |
| P | Play the full storm |
| Space | Trigger a ground strike ahead of you |
| Tab | Conditions panel |
| K / H | Pause / hide the interface |
| F11 / F12 | Fullscreen / save a screenshot to `user://` |

## Quality

The starting level depends on the graphics chip: Low on most tablets, Medium on an M1 or
M2, High on an M3 or later and on desktop graphics cards. It steps down by itself if the
frame rate stays low, until you choose a level under **Quality** in the conditions panel.

| Level | Sky panorama | 3D view up to | Extras |
|---|---|---|---|
| Low | 1536 × 480 | 1.0 megapixels | |
| Medium | 2048 × 640 | 1.7 megapixels | 2× MSAA |
| High | 3072 × 960 | 3.0 megapixels | 2× MSAA, drifting mist |
| Ultra | 4096 × 1280 | 9.0 megapixels | 4× MSAA, drifting mist |

Text and buttons always use the full resolution of the screen. Drifting mist needs the
Forward+ renderer, so tablets go without it.

## What is simulated

- **Storm structure.** A volumetric density field with a rotating updraft, climbing
  cauliflower towers, stacked striations, wall cloud, inflow bands, anvil and mammatus. It is ray-marched with
  multiple-scattering approximations into a sky panorama, a sixteenth at a time.
- **Light.** Single-scattering atmosphere with the real sun path for 28° S in early
  December. Clouds, haze, terrain and reflections all take their colour from it.
- **Lightning.** Flashes arrive as a Poisson process. Ground strikes have stepped
  leaders, branches and several return strokes. Each one lights the cloud from inside.
- **Thunder.** Built from the shape of the channel that caused it: every segment sends
  a shock wave that arrives at the speed of sound. Count the seconds and you can work
  out the distance; the instrument panel does it for you.
- **Rain and hail.** Drop size follows the rain rate and sets the fall speed. Visibility,
  splashes, puddles, wet bitumen and drops on the lens follow from that.
- **Wind.** Gusts sweep across the grass and through the trees, power lines, windpump and
  sound at the same moment.

It is a visual and acoustic simulation with real relationships behind it. It does not
solve the equations of atmospheric motion, so do not use it to forecast weather.

## Project layout

| Path | Contents |
|---|---|
| `scenes/main.tscn` | The only scene |
| `scripts/main.gd` | Start-up, input and per-frame wiring |
| `scripts/storm/` | Weather state, scenarios, lightning, thunder |
| `scripts/sky/`, `shaders/` | Atmosphere, clouds, surfaces, precipitation |
| `scripts/world/` | Terrain, vegetation, roadside, rain, tornado |
| `scripts/audio/`, `scripts/ui/`, `scripts/player/` | Ambience, instruments, camera |
| `tests/run_tests.gd` | Headless tests |

To add a scenario, add an entry to `PRESETS` and `ORDER` in
`scripts/storm/storm_presets.gd`. The buttons and sliders are built from those tables.

## Tests and stills

```sh
godot --headless --path . --script res://tests/run_tests.gd
godot --path . -- --capture=supercell,shelf --out=/tmp
```

The second command renders scenarios to PNG. Add `--set=hour:18.2,rain:20` to change
conditions, or `--flash=cg:252:3.2:0.07` to freeze a strike (kind, bearing, distance in
km, age in seconds).
