# The Glass Room

A multiplayer pantomime level. One player (the performer) stands alone in a lit room and
acts out a secret concept using only their body. The other players (the observers) watch
through a large glass wall, discuss by voice, and submit guesses.

**Status: playable. Gesture system, environment, secrets, round logic, networking, HUD, sound, handicaps and a 105-secret deck are built; see DESIGN.md sections 17 to 21.**
Read [`DESIGN.md`](DESIGN.md) for the complete design, architecture and roadmap.

## What lives here

Everything specific to this level. Shared systems stay outside it.

| Folder | Purpose |
|---|---|
| `Scenes/` | The level scene (two rooms, glass, lighting, doors) and its sub-scenes. |
| `Scripts/` | Level logic: host round state machine, secret picking, guess matching, scoring, level presenter. |
| `UI/` | Level-only interface: performer secret card, observer guess panel, reveal and score screens. |
| `Data/` | Level data: secret library (categories, difficulty, accepted answers), `GlassRoomConfig` resource. |

## Related folders (outside this level)

* `Gameplay/Gestures/`: reusable full-body gesture system, usable by any level.
* `assets/glass_room/`: models, materials, textures and audio made for this level.
* `tests/`: headless tests, as for every other level. Glass Room tests are named
  `glass_room_*_test.gd`, gesture tests `gesture_*_test.gd`.

Run the Glass Room tests (`<godot>` = Godot 4.7):

```
for t in glass_room_secrets glass_room_match glass_room_modifier glass_room_secrecy; do
  <godot> --headless --path . --script res://tests/${t}_test.gd
done
<godot> --headless --path . res://tests/glass_room_net_test.tscn      # needs the autoloads, so it runs as a scene
```
