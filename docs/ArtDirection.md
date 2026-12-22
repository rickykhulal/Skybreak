# Skybreak art direction

## Direction

Skybreak should feel like a small, confident Pacific air wing at golden hour. The aircraft and islands carry the spectacle. Flight information stays crisp and calm, with urgency reserved for threats and damage. Keep materials shaped by believable sunlight, with deliberate cinematic color. Preserve the existing procedural world, aircraft silhouettes and squadron identity.

## Palette and light

| Use | Color |
|---|---|
| Deep navy panels and cockpit structure | #0B1825 |
| Warm selection, markings and warning trim | #FFB338 |
| Flight instruments and friendly status | #79EEDE |
| Main lettering | #F9FBFE |
| Secondary lettering | #B2C4D4 |
| Friendly route and objective marker | #60BFFF |
| Hostile and critical state | #FF6659 |

Use warm sunset as the menu's signature. Give aircraft edges a cool sky fill and keep the nose, wings and tail readable against clouds and terrain. Chase combat uses clear daylight when action needs contrast. Rain, fog and night should reduce distant visibility without hiding the horizon, HUD or target silhouettes. Keep bloom and lens effects around bright sources. Build weather and time presets from these rules.

## Type and information

Use the existing Barlow Condensed Bold Italic for large headings, Barlow SemiBold for interface labels and IBM Plex Mono for telemetry and short status values. Keep labels brief. Give mission, threat and aircraft data opaque or dark navy backing when the world behind them is bright. Friendly, hostile and neutral markers always use both color and shape or label. Avoid color alone as a signal.

## Target frames

- **Main menu.** Stage one hero aircraft against a broad warm sky, island coastline and airfield. Keep the left third dark enough for title and menu choices. Use the existing wing crest and gold selection state. Reserve small motion for the aircraft, clouds and light so the menu stays readable.
- **Chase combat.** Keep the player aircraft silhouette, horizon and objective route distinct. Size target labels for a fast glance and keep the central sightline open. Prioritize HUD and threat warnings over bloom, lens flare, film grain and camera shake. Limit shake and motion blur to short combat events.
- **Cockpit.** Preserve a wide, unobstructed forward view. Frame the lower and side edges with a restrained dark navy canopy and functional panel details. Keep speed, altitude, heading, radar and weapon state legible across bright sky and land. Align the instruments with the chase HUD's navy, cyan, gold and red language.

## Performance and rights

Expose bilinear, FSR 1 and FSR 2 upscaling, plus Off, FXAA and SMAA screen-space anti-aliasing. The default uses FSR 2 with screen-space anti-aliasing off.

Target 60 FPS at 1920 × 1080 on the GTX 1650 for menu, chase and cockpit views, including representative combat and weather. Three clear-weather opening-flight samples at a display-limited 1920 × 1055 drawable size reached 102.3 to 102.9 FPS at High, with p95 frame times of 10.747 to 11.528 ms. A separate short stress sample reached 98.7 FPS. These short runs support the target for the tested scenarios, but do not establish performance at exact 1920 × 1080, in long weather-heavy sessions or on weaker hardware. See [the full test conditions and results](Tests.md). Use a 16.67 ms frame-time budget and profile the busiest scene before adding persistent effects. Preserve lower-quality settings for weaker hardware. Phase 2 uses the existing project-original meshes, shaders, textures and audio. If an external asset is introduced, record its source, author, licence and required notices in docs/Assets.md before adding it to the build.

