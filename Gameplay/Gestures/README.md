# Gestures: reusable full-body gesture system

Lets a player communicate with their whole body: arms, hands, head, torso and posture, combined freely. It is built as
parameters applied to the skeleton (not one animation per combination) and is **not tied to The Glass Room**; any level
may use it. It never modifies the character files: it adds a layer on top of `Player/character_animator.gd`.

**Status: working and tested offline (poses, controllers, hand shapes, input). Not yet networked and not yet in the
Glass Room level.** Try it in `Levels/Glass Room/Scenes/gesture_sandbox.tscn` (press F6). Design and measurements:
`Levels/Glass Room/DESIGN.md`, sections 4 to 7 and 17.

| Folder | Contents |
|---|---|
| `Data/` | `gesture_pose.gd` (the parameters of one body pose + the 17-byte network format), `gesture_library.gd` (named reusable poses), `hand_shape_data.gd` (loads the hand shapes and builds the morphing hand meshes). |
| `Controllers/` | `gesture_controller.gd` (coordinator, smoothing, applies everything after the animator), `arm_controller.gd`, `head_controller.gd`, `body_pose_controller.gd` (torso, shrug, crouch, kneel), `hand_pose_controller.gd` (finger shapes that morph smoothly), `two_bone_solver.gd` (arm and leg solver), `spring.gd` (critically damped smoothing), `bone_base.gd` (keeps the layer from piling up), `gesture_input.gd` (mouse and keyboard to pose, local player only). |

Using it on a character:

```
var gestures := GestureController.new()
character_root.add_child(gestures)          # any node; it runs after the animator (process_priority 1000)
gestures.setup(character_model)             # the node containing Skeleton3D and Char_Body
gestures.set_target_pose(pose)              # smoothed; or apply_pose_immediately(pose)
```

Tests are in the top-level `tests/` folder like the rest of the project: `gesture_pose_test.gd`,
`gesture_controllers_test.gd`, `gesture_hands_test.gd`, `gesture_input_test.gd`, `gesture_player_test.gd`, `gesture_quality_test.gd`
(precision and smoothness).

Rule: this folder must not depend on any level. Levels depend on it.
