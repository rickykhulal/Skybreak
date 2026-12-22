# Skybreak 1.2.1 for Windows

Made by GPT 6.3 Astra xhigh. Skybreak remains the project's working title.

## Changes

- Added throttle-driven exhaust heat haze with per-aircraft exhaust envelopes.
- Added progressive scorch and chipped-paint shading that follows player and squadron aircraft health. Aircraft geometry does not deform.
- Updated flight HUD action and wingman prompts to reflect the active keyboard or gamepad bindings.
- Corrected the Windows build and verification scripts to use the checked Godot editor binary on this host, where the console-subsystem copy could not be launched.
- Updated asset inventory, aircraft geometry counts, release metadata and source listing.

## Validation

The integrated Windows verifier passed on December 22, 2026 on one Windows 64-bit PC with a GeForce GTX 1650 and Godot 4.8 stable. The native HUD test passed 127 assertions. Airframe-damage coverage passed 3,405 assertions. The fleet, flight, mission, interface, audio, training and tracker-loopback checks passed. The Windows export and self-test passed locally.

This release has not been checked on a clean second PC. No physical gamepad, live webcam, 16:10 or 21:9 display, weaker PC or human campaign playtest was used. Campaign clear times remain unmeasured. See [Windows validation](Tests.md) for detailed results and limits.

## Rights

Project-created source code and creative work are all rights reserved under [LICENSE.txt](../LICENSE.txt). Public access permits downloading the source and game package. It grants no reuse rights. Third-party materials retain their separate licenses in [Assets and licenses](Assets.md).
