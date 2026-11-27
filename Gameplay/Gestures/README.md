# Gestures: reusable full-body gesture system

Lets a player communicate with their whole body: arms, hands, head, torso and posture, combined freely. It is built as
parameters applied to the skeleton (not one animation per combination) and is **not tied to The Glass Room**; any level
may use it.

**Status: design only. No code exists yet.** See `Levels/Glass Room/DESIGN.md`, sections 6 to 8.

| Folder | Purpose |
|---|---|
| `Controllers/` | Planned: one controller per body area (arms, hands, head, torso/posture) and the coordinator. |
| `Data/` | Planned: gesture/pose resources, the reusable gesture library, and the compact network pose format. |

Tests do not live in this folder: the project keeps all headless tests in the top-level `tests/` folder, so gesture
tests will be `tests/gesture_*_test.gd`.

Rule: this folder must not depend on any level. Levels depend on it.
