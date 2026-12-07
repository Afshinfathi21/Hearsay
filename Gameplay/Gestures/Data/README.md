# Data

* `gesture_pose.gd` (`GesturePose`): every parameter of one pose (arm targets, hand shapes and roll, head, torso,
  shrug, posture), clamping, and the packed network format: **17 bytes** per pose, validated on unpack.
* `gesture_library.gd` (`GestureLibrary`): named reusable poses (shrug, cross arms, think, hands up, point, thumbs up,
  one to five fingers, crouch, kneel, bow...). They are ordinary poses that can be combined and changed.
* `hand_shape_data.gd` (`HandShapeData`): reads `assets/glass_room/models/hand_shapes.bin` and builds one mesh per hand whose
  nine shapes are blend shapes. The right hand is the exact mirror of the left.
