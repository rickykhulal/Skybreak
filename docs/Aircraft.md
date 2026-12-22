# Skybreak • Airframe catalogue

The fleet uses custom three-dimensional lofts, swept and tapered surfaces, pivot hierarchies and original liveries. The model definitions and shader sources are the editable masters. They are built locally by Godot and cached per kind and faction. There is no external aircraft file to download, import or license separately.

| Asset | Source URL or local master | Rights | Build settings |
|---|---|---|---|
| Kestrel, twin-tail interceptor | game/art/fleet.gd • _fighter | Project original | 7,608 near triangles, 998 distant |
| Wasp, compact single-tail fighter | game/art/fleet.gd • _fighter | Project original | 7,432 / 974 |
| Vector, wide delta fighter | game/art/fleet.gd • _fighter | Project original | 7,608 / 998 |
| Talon, forward-swept fighter | game/art/fleet.gd • _fighter | Project original | 7,608 / 998 |
| Atlas, four-engine bomber | game/art/fleet.gd • _heavy | Project original | 5,700 / 740 |
| Manta, twin-rotor helicopter | game/art/fleet.gd • _helicopter | Project original | 1,816 / 586 |
| Courier, turboprop transport | game/art/fleet.gd • _heavy | Project original | 3,972 / 628 |
| Spire, ground objective | game/art/fleet.gd • _spire | Project original | 508 / 376 |
| Leviathan, airborne carrier | game/art/fleet.gd • _heavy | Project original | 7,748 / 1,152 |
| Scout, fallback for unknown type names | game/art/fleet.gd • _fallback | Project original | 280 / 104 |
| Brushed alloy, seams, fasteners, glass, lights | game/art/fleet.gd • _init and game/art/skin.gdshader | Project original | 256 × 256 RGBA normal and crevice texture, mipmaps, triplanar selection, PBR |
| Animated engine plume and heat haze | game/art/jet.gdshader and game/art/heat_haze.gdshader | Project original | Additive plume plus bounded screen refraction per exhaust, both hidden from shadows |
| Progressive airframe damage | game/art/airframe_damage.gd and game/art/skin.gdshader | Project original | Per-aircraft instance uniforms drive scorch and chipped-paint shading as health falls, without structural deformation |

All positions are in metres. Forward is local −Z, up is +Y. Aircraft use a shared detailed static surface with separately animated parts. Beyond 245 m for light types or the size-adjusted threshold for large craft, a single simplified mesh replaces the close assembly. Beyond 9.7 km all meshes are culled. Node metadata provides local exhausts, wingtips and cockpit. Fleet.animate accepts seconds, flight controls, gear deployment fraction and power.

Run .\.tools\godot.exe --headless --path game --script res://art/fleet_test.gd to check geometry, LOD, animation, exhaust haze thresholds and cache reuse. For a turntable study run .\.tools\godot.exe --path game --script res://art/fleet_test.gd -- --photo to save PNGs in the Godot user folder. Test lighting is isolated from gameplay.

