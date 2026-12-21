# Responsive interface architecture

## Screen ownership

The native page host in game/ui/control_screens.gd owns the migrated menu, campaign, briefing, loadout, hangar, loading, pause, result, settings, bindings, help and credits pages. It uses Godot Control nodes, the shared theme in game/ui/skybreak_theme.tres, and existing panel.gd actions. The flight HUD remains in game/ui/hud.gd so telemetry, target, radar and cockpit paths stay available during the migration.

## Layout rules

- New pages use anchors, containers, minimum sizes and viewport-relative layout instead of fixed 1600 by 900 placement.
- The project uses window/stretch/aspect=expand so 16:9 and 16:10 layouts fill the available viewport while optional space remains usable on wider displays.
- Headings, primary actions and critical telemetry stay inside the safe content region. Secondary panels use flexible columns and wrap where needed.
- Focus is visible for keyboard and gamepad navigation. Gamepad Back cancels an armed binding, while face buttons remain assignable.
- Color is paired with labels, shapes or directional markers for team and warning meaning.
- UI scale is saved with the settings profile. Font sizes and control minimums scale together.

## Migrated pages

The current native page host covers splash, main menu with a live aircraft, campaign and route map, briefing, loadout, rotatable hangar, loading, pause and quit, result/debrief, four settings sections, keyboard/gamepad/system bindings, help and credits. The hangar preview is isolated in a studio-lit SubViewport with bounds-aware camera framing.

The flight HUD has full, minimal and off modes. Minimal and off retain the current objective and selected target cues. Full mode separates target labels from health bars. Subtitles, colorblind-safe markers, reduced flashing and separate audio controls are available through settings.

## Validation

The exported self-test, including the new Flight School prompt, was inspected at 1280 by 720 and 1600 by 1000. Requested 2560 by 1080 and 3840 by 2160 launches were constrained by the attached display to a 1924 by 1055 drawable viewport, and the resulting menu, campaign and flight captures remained readable. Exact 21:9 and 4K physical-display review remains a release gate.

Relevant implementation checks include the 258-check smoke suite, 15 input checks, binding capture and cancellation regression checks, export verification and a passing Windows self-test on the GTX 1650 development PC.

## Remaining review gates

Physical gamepad feel, a real 21:9 monitor, a 4K monitor, a second Windows PC and long-session stability still require human or additional hardware testing. The responsive layout is implemented and launchable, but those gates should remain explicit in release notes.
