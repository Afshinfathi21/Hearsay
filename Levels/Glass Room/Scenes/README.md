# Scenes

Planned contents (nothing exists yet):

* `glass_room.tscn`: the level root (observation room, performer room, glass wall, doors, lighting, audio buses).
* Sub-scenes for the two rooms, the glass wall and the performer door if they become reusable.

Level-wide rule: no scene in this folder may ever display the secret in the 3D world, because observers can see the
whole performer room through the glass. The secret is shown only in the performer's local HUD.
