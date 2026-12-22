# Skybreak • Included assets and import checklist

All art, sound, fonts, two source HDRs and the tracker model are included in the distribution. The playable Windows file embeds the runtime game assets. The tracker uses the model beside its Python code. Source links for original work point directly to editable project files.

## Runtime inventory

| Asset | Source | Terms | Project path and import |
|---|---|---|---|
| Kestrel, Wasp, Vector, Talon | [Fleet](../game/art/fleet.gd) | Project originals | game/art/fleet.gd builds four distinct meshes and animated parts at runtime |
| Atlas, Courier, Manta, Leviathan, Spire and spare Scout | [Fleet](../game/art/fleet.gd) | Project originals | Same generator, cached close and distant versions. [Per-model table](Aircraft.md) |
| Alloy, glass, liveries, normals, lights, and health-driven scorch and chipped paint | [Skin](../game/art/skin.gdshader) and [damage driver](../game/art/airframe_damage.gd) | Project originals | game/art, generated normal map with mipmaps and per-aircraft damage uniforms, rendered by Forward+ |
| Throttle-driven exhaust heat haze | [Heat-haze shader](../game/art/heat_haze.gdshader) and [fleet generator](../game/art/fleet.gd) | Project originals | game/art, bounded per-exhaust screen refraction, hidden at idle, rendered by Forward+ |
| Tracers, debris, fire, smoke and trails | [Effects](../game/core/effects.gd) and [combat](../game/core/combat.gd) | Project originals | game/core, runtime meshes and reusable pools |
| Kloppenheim 06 Pure Sky, Greg Zaal | [Poly Haven](https://polyhaven.com/a/kloppenheim_06_puresky) | [CC0](https://polyhaven.com/license) | game/world/kloppenheim_06_puresky.hdr, 2K linear panorama, lossless, mipmaps |
| Kloofendal 48d Partly Cloudy Pure Sky, Greg Zaal | [Poly Haven](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky) | [CC0](https://polyhaven.com/license) | game/world/kloofendal_48d_partly_cloudy_puresky.hdr, 2K linear panorama, lossless, mipmaps |
| Terrain relief and moisture | [Map generator](../game/world/bake.py) | Project original | game/world/relief.png, 769 × 769 linear RGB8, lossless, mipmaps off |
| Surface and cloud variation | [Map generator](../game/world/bake.py) | Project original | game/world/detail.png, lossless, linear RGB, mipmaps and repeat |
| Airfield, town, base and trees | [Scenery](../game/world/scenery.gd) | Project originals | game/world/scenery.gd, runtime MultiMesh batches |
| Water, clouds, sky, land and structures | [Environment code](../game/world/islands.gd) | Project originals | game/world/sea.gdshader, cloud.gdshader, sky.gdshader, land.gdshader and structures.gdshader |
| Flight instruments, map and crest | [UI](../game/ui/ink.gd) and [HUD](../game/ui/hud.gd) | Project originals | game/ui, native vector drawing and an in-memory chart generated from terrain |
| Launcher icon and screen effects | [Icon](../game/icon.svg) and [post shader](../game/ui/post.gdshader) | Project originals | game/icon.svg at 128 × 128 with a Windows icon copy in game/icon.ico, game/ui/post.gdshader compiled by Godot |
| Barlow Condensed Bold Italic | [Barlow](https://github.com/jpt/barlow) | [SIL OFL 1.1](../game/fonts/Barlow-OFL.txt) | game/fonts/Display.ttf, dynamic font, grayscale antialiasing |
| Barlow SemiBold | [Barlow](https://github.com/jpt/barlow) | [SIL OFL 1.1](../game/fonts/Body-OFL.txt) | game/fonts/Body.ttf, same settings |
| IBM Plex Mono Medium | [IBM Plex](https://github.com/IBM/plex) | [SIL OFL 1.1](../game/fonts/Mono-OFL.txt) | game/fonts/Mono.ttf, same settings |
| horizon, pursuit, engine, wind, cockpit, exhaust | [Audio generator](../tools/audio.py) | Project-original audio with no third-party samples or royalty payments | game/audio/*.wav, Godot WAV importer, compression mode 2, loop points set at runtime |
| alarm, burst, click, fail, flare, gun, launch, lock, radio, win | [Audio generator](../tools/audio.py) | Project-original audio with no third-party samples or royalty payments | game/audio/*.wav, compression mode 2, one-shot playback. [Track table](Audio.md) |
| English radio lines | [Mixer](../game/core/sound.gd) | Original script, user-installed Windows voice | game/core/sound.gd, local speech when an English voice is available. No voice model or recorded speech is distributed |
| Hand Landmarker FP16 v1 | [Google AI Edge model](https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task) | MediaPipe, [Apache 2.0 notice](../gesture/LICENSE-MediaPipe.txt) | gesture/hand_landmarker.task, direct MediaPipe Tasks CPU load, SHA-256 checked by setup |

## Recovery and redistribution

Keep all .import files with their source media. Run the import command in the [build guide](../README.md#run-and-build-from-source) after restoring files. The [world notes](World.md) give the original HDR URLs, checksums and terrain generator commands. The [tracker notes](Tracker.md) cover the model checksum and recovery. Unknown aircraft names use Scout. Missing images can fall back to a flat island, neutral detail or procedural sky. Missing fonts use the Godot fallback font and missing sounds are skipped. Core scripts, shader sources and configuration are required.

The release includes the Godot Engine runtime. Keep the [Godot MIT notice](Godot-LICENSE.txt), [third-party notices](Godot-COPYRIGHT.txt) and font licenses with distributed copies. The optional Python environment is installed by the user on each machine. Its packages and dependencies retain their own notices in site-packages. The [Python runtime](https://www.python.org/psf/license/) and [direct requirements](../requirements.txt) are separate from the Windows game. Project-created source code, generated artwork and original music are reserved under [LICENSE.txt](../LICENSE.txt). That notice applies only to project originals and does not override third-party terms.
