# Scenes

* `gesture_sandbox.tscn`: a small test room for the gesture system (one real Player, distance markers at 2 to 5 m, front
  camera on Tab). Not a game level. Press F6 to try the controls.

Planned (nothing exists yet): `glass_room.tscn`, the level root (observation room, performer room, glass wall,
doors, lighting, audio buses).

Level-wide rule: no scene in this folder may ever display the secret in the 3D world, because observers can see the
whole performer room through the glass. The secret is shown only in the performer's local HUD.
