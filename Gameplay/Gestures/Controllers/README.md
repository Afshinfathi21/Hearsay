# Controllers

Each file has one job (see the header comment of each):

* `gesture_controller.gd`: owns the target and smoothed pose, applies the controllers in order after the animator.
  A gesture starts from where the animator's hand really is and moves in a straight, speed-limited line (3 m/s).
* `arm_controller.gd`: moves each wrist to a point in the shoulder frame (follows chest lean and twist), keeps hands out of the
  body, swings the elbow out for a raised hand and turns the hand the way a real one turns (palm down for a level arm,
  forward for a raised forearm). `roll` is only an extra turn on top.
* `head_controller.gd`: look, nod, tilt (neck 40 %, head 60 %).
* `body_pose_controller.gd`: torso lean / side lean / twist, shoulder shrug, crouch and kneel (hips + legs).
* `hand_pose_controller.gd`: finger shapes. The character has no finger bones, so each hand is one mesh whose nine shapes are
  Godot blend shapes; changing shape morphs smoothly. The baked-in hands are hidden at runtime.
* `two_bone_solver.gd`: the analytic two-bone solver used by arms and legs.
* `spring.gd`: critically damped smoothing (eases in and out, never overshoots, same at any frame rate), with a top speed.
* `bone_base.gd`: remembers each bone's pose before the layer changed it and undoes it every frame, so applying a pose any
  number of times gives the same result and releasing a gesture returns the bone to the animator.
* `gesture_input.gd`: local mouse and keyboard to pose. Remote players receive the packed pose instead.
