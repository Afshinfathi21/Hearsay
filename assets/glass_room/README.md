# Glass Room assets

Assets made specifically for The Glass Room. Shared assets (the character, common materials) stay in `assets/common/`.

| Folder | Purpose |
|---|---|
| `models/` | Room and glass wall meshes, props, and any hand-pose meshes or extended character variant (only with approval). |
| `materials/` | Glass, floor, wall and light materials. |
| `textures/` | Textures for the above. |
| `audio/` | Ambience, timer ticks, round transitions, reveal stingers. |

There is deliberately **no `animations/` folder**: the project's character has no authored animations (all movement is
procedural, see `Player/character_animator.gd`), and gestures are procedural too. Add one only if a hand-authored
animation library is ever needed.

Generate models with the Blender scripts in `tools/blender_asset_scripts/` like the other asset packs, and follow
`assets/README.md` conventions.
