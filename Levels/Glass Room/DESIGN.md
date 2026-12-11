# The Glass Room: Stage 1 Design (for approval)

**Stage 1 (sections 0 to 16) was design only. Stage 2 has started: see section 17 for what is built, what was measured
and where the implementation differs from this design.** The branch is `glass-room`, created from `balance-scale`;
no existing file is changed.

Everything in section 5 was measured on the real project files with the Godot 4.7 build; anything not yet tested
is marked **(to verify)**.

---

## 0. Summary

* The idea works, and most of it fits the project: the character already has a procedural animator, Godot 4.7 has the IK
  and look-at nodes needed, and the level can follow the same pattern as Balance Scale (rules object, host state machine,
  presenter).
* **Four facts shape the design** and need your decisions:
  1. **The character has no fingers and no face rig.** Hands are one fused mitten-plus-thumb mesh (about 256 vertices each);
     the skeleton has 23 bones with no finger bones, no face bones, no blend shapes, and no animations. "Show three fingers"
     and "point with the index finger" therefore need new art (section 5).
  2. **There is no multiplayer yet.** `SteamManager` is a scaffold (no lobby, peer or RPC). This level, like Balance Scale,
     needs that foundation first (Milestone M0).
  3. **There is no voice chat.** Observers "talking to each other" needs Steam voice or similar, which does not exist in
     the project.
  4. **A host who is also an observer holds the secret in memory.** With a host-as-player design this cannot be fully
     prevented; section 6.4 states the threat model.
* With voice chat, independent guessing largely collapses into one team result (section 8). That makes the scoring
  choice a design choice about trust and deception, not only about points.
* 15 decisions are listed in section 12, each with a recommendation.

---

## 1. Complete level design

### 1.1 Layout (greybox targets, tunable)

```
                     OBSERVATION ROOM  8.0 x 6.0 x 3.2 m
        +------------------------------------------------+
        |   observers walk, talk, stand anywhere          |
        |        o   o   o         (spawn / standing zone) |
        |                                    [performer   |
        |                                     door]       |
        +=============== GLASS WALL 6.0 x 2.9 m ===========+
        |   . . . . . performer zone 4.0 x 3.5 m . . . .   |
        |                    P                              |
        +------------------------------------------------+
                     PERFORMER ROOM  6.0 x 5.0 x 3.2 m
```

* **Glass wall:** 6.0 m wide, 2.9 m high, **bottom edge at floor level** (thin 5 cm sill) so feet are visible. The two
  floors share one height so the performer's whole body, hands and feet are in view from anywhere in the observation room.
  Frame bars only at the far left and right; nothing crosses the performer zone.
* **Performer zone:** 4.0 x 3.5 m clear floor, marked by a subtle floor line. The performer can walk, turn, crouch,
  kneel and jump inside it. No furniture.
* **Observers** stand 1.0 to 5.0 m from the glass (free movement, no seats needed). Distance matters for hand legibility
  (risk R1, section 15).
* **Transition:** the performer leaves the observation room through a door in its side wall into a short vestibule, then
  enters the performer room. This hides the hand-over. MVP may use a fade and a teleport; the door is polish.
  The existing Exit Room door art (`assets/the_exit_room/doors`) can be reused.

### 1.2 Lighting and atmosphere

* **Performer room = the stage.** A soft, even key light from above-front, two cool rim lights from behind to separate the
  silhouette, matte mid-grey walls with a very faint grid for depth. Strong, face-readable light, no hard shadows over the
  hands. Everything else dark.
* **Observation room = dim, cold.** Low practical lights and a faint glow from the stage. Dark, psychological, aquarium-like.
* Glass: nearly clear, slight edge tint, very low reflectivity so it never hides the performer. No dirt or clutter.
* Builds on the lighting lessons from Balance Scale (real ambient light, no saturated omni lights, spot lights for focus).

### 1.3 Information rules (the level's core invariant)

* **The secret is never in the 3D world.** Observers see the whole performer room, so a card, screen or note in the world
  would leak. The secret appears only in the performer's local HUD.
* The performer cannot speak (their microphone is never transmitted), write (no text input exists for them) or draw
  (no drawing tools or props). Air-writing letters with a hand cannot be reliably detected; it is a house rule for the MVP
  (edge cases, section 10).
* **Performer feedback:** because the performer cannot hear the observers, they would otherwise act blind. Default: the
  performer's HUD shows each submitted guess as a ticker (who said what, wrong or not). Configurable: none, count only, or full text.
* **Observer info:** category and difficulty are shown to observers (they narrow the search); the secret is not.

### 1.4 Audio

* Two audio buses (observation, performer) with a low-pass "glass" filter between them: observers hear a muffled thump
  of the performer's footsteps; the performer hears nothing of the observers.
* Observer voice chat runs among observers only; the performer's microphone is never routed (section 6.5).
* Sounds: timer ticks (last 10 s), round transitions, reveal stinger, correct/incorrect feedback, ambience per room.
  The project has no audio assets; Balance Scale showed that placeholder tones can be synthesised, but final audio needs files.

---

## 2. Final proposed round flow

Your 12 steps, with the points that needed a decision:

| # | Step | Default | Notes |
|---|---|---|---|
| 1 | Select performer | host, in a fixed rotation | everyone performs once per match; no repeats |
| 2 | Move performer to the performer room | 3 s | fade or door; observers see them go |
| 3 | Secret shown privately | to the performer only | category also shown to observers |
| 4 | Preparation | 10 s | performer sees the secret and the gesture help; observers see "preparing" |
| 5 | Performance | 60 s | guessing is open for the whole performance |
| 6 | Observers discuss and guess | during step 5 | voice among observers, guesses via UI |
| 7 | Close submissions | at 0 s (+ optional grace, default 0) | late guesses rejected (host clock) |
| 8 | Reveal answer | 6 s | |
| 9 | Scoring | 4 s | |
| 10 | Return performer | 3 s | |
| 11 | Next performer | | |
| 12 | Repeat until every active player has performed | | then match summary |

**Early end** (configurable): the round ends immediately when its completion condition is met (default: every observer, or
the team, has a correct answer), with a short celebration, so strong pairs are not held waiting.

Every duration and limit lives in one `GlassRoomConfig` resource (prepare 10 s, performance 60 s, grace 0 s, reveal 6 s,
scoring 4 s, transit 3 s, guesses per observer 5, and so on).

---

## 3. State machine (host-authoritative)

Time moves only through an injectable clock so the whole machine is testable headless (as `AuctionMatch` is).

| # | State | Performer sees / can do | Observers see / can do | Hidden | Revealed | On timer expiry | On disconnect |
|---|---|---|---|---|---|---|---|
| 1 | LOADING | loading | loading | everything | - | wait for all ready (timeout then drop) | drop player |
| 2 | ROUND_SETUP | brief "you perform next" | "X performs next" | secret | performer, category | auto | performer: pick next; observer: drop |
| 3 | TRANSIT_OUT | walks/fades to the room | watch them go | secret | - | auto | performer: abort round (section 10) |
| 4 | PREPARATION (10 s) | **secret card**, gesture help; may rehearse | "performer is preparing", category | secret | - | -> PERFORMANCE | performer: abort round |
| 5 | PERFORMANCE (60 s) | acts; sees guess ticker (per config) | watch, talk, submit guesses (limit 5) | secret | guess correct/incorrect (to the guesser) | -> CLOSED | performer: abort; observer: continue |
| 6 | CLOSED (1 s) | "time!" | guess box locks | secret | - | -> REVEAL | - |
| 7 | REVEAL (6 s) | sees answer and results | answer shown to all | - | secret | -> SCORING | any: continue |
| 8 | SCORING (4 s) | points change | points change | - | scores | -> TRANSIT_BACK | any: continue |
| 9 | TRANSIT_BACK (3 s) | returns | watch | - | - | -> next | - |
| 10 | NEXT_PERFORMER | | | | | pick next, or | |
| 11 | MATCH_SUMMARY | final scores | final scores | - | - | -> leave | |

Special transitions: **SOLVED** (PERFORMANCE -> REVEAL early), **ABORTED** (performer left: round void, no points, performer
re-queued), **ABANDONED** (fewer than 2 players left: match ends, survivor result).

---

## 4. Gesture system architecture

### 4.1 Principle

A gesture is **a small set of parameters per body area**, applied to the skeleton every frame, not an animation. Any
combination is possible because areas are independent layers:

```
 local input -> PoseState (parameters) -> controllers -> skeleton
                    |
                    +--> packed (~23 bytes) -> network -> same controllers on every client
```

Example from your brief, as parameters: right arm target = "raised", right hand preset = "three fingers", left arm target =
"pointing left", head = "look left", body = "facing forward". No dedicated animation exists for that combination.

### 4.2 Components (proposed responsibilities, no code yet)

| Component | Responsibility |
|---|---|
| **GestureController** | Owns the PoseState, schedules the controllers after the locomotion animator each frame, handles masks (which areas the gesture layer overrides), blends in and out. |
| **ArmController** | Hand target (and elbow hint) per arm; solves shoulder, upper arm and elbow. Uses Godot's `TwoBoneIK3D` skeleton modifier. |
| **HandPoseController** | Hand preset per hand: open, fist, point, 1 to 5 fingers, thumbs up, and so on, plus wrist bend. Implementation depends on the finger decision (section 5.3). |
| **HeadController** | Look direction, nod, shake, tilt. `LookAtModifier3D` on the neck/head, or direct bone rotation like the existing animator. |
| **BodyPoseController** | Posture (stand, crouch, kneel), lean, twist, bend forward, shrug (shoulder bones), jump layering. |
| **GestureLibrary** | Named reusable poses ("shrug", "think", "cross arms") as data: a PoseState plus which areas it affects. Used for quick-slots and tests; not a set of animations. |

### 4.3 Predefined animations versus procedural

The project has **no authored animations** (`character_base.glb` has no AnimationPlayer); locomotion, sitting and arm swing
are procedural in `Player/character_animator.gd`. So:

* **Procedural** for everything parametric (arm/hand/head/torso poses, crouch, kneel). Smoothed with a critically damped
  spring so motion looks deliberate and never snaps.
* **Layering order:** locomotion animator writes the base pose; the gesture layer then overrides its masked areas.
  Walk while pointing works because legs come from locomotion and arms from gestures.
* **Authored animation (AnimationPlayer)** only where parameters are a poor fit (a possible kneel transition, jump anticipation).
  Not needed for the MVP.
* Do not use `AnimationTree` for this: its strength is blending clips, and there are none.

### 4.4 Godot 4.7 APIs

Checked present in the 4.7 build used for this work: `SkeletonModifier3D`, `TwoBoneIK3D`, `ChainIK3D`, `FABRIK3D`, `CCDIK3D`,
`LookAtModifier3D`, `BoneConstraint3D`, `AimModifier3D`, `BoneAttachment3D`, `MultiplayerSynchronizer`, `MultiplayerSpawner`.
Recommendation: `TwoBoneIK3D` for arms (a hand target is the most natural way to control an arm with a mouse), `LookAtModifier3D`
for the head, direct bone poses (as the existing animator already does) for torso and posture. **(to verify)** how they behave on
this specific rig; the model is built in a T-pose (arm bones lie along the X axis), so IK pole and rest rotations must be
checked in the first spike (M0). Avoid the heavier chain IK nodes; arms are two-bone.

### 4.5 Controls (the hard part: ~20 parameters from keyboard and mouse)

Proposed first scheme, to be playtested **(to verify)**:

| Input | Effect |
|---|---|
| Mouse (free look) | head look direction; body turns with movement (existing behaviour) |
| Hold right mouse | move the **right hand** target with the mouse; wheel = reach depth; release = hand stays (latched) |
| Hold left mouse | same for the **left hand** |
| R / Shift+R | lower right / left arm |
| F, G, X, then digits | hand preset: fist, open, point; digits 1 to 5 for finger count, for the last-used hand |
| C / Z | crouch / kneel (toggle) |
| Q / E | lean left / right, or bend forward (hold) |
| Space | jump (existing) |
| Quick-slots (Alt+1 to 4) | library gestures: shrug, cross arms, think, wave |

Existing actions already in use: `move_*`, `jump`, `interact` (E), `toggle_camera` (V), `transfer_points` (T). The HUD item bar
([1] to [4]) also uses number keys and would be hidden in this level. A gamepad would need a radial menu; out of MVP.

### 4.6 Facial expression

The rig has no face bones or blend shapes; the eyes are a separate skinned mesh. Options in order of cost: (a) none, rely on
head and body (MVP); (b) eye direction through the eye material; (c) face decals via a shader mask; (d) real facial bones or blend
shapes in the Blender script. The "Frozen Face" modifier has no effect until (b)-(d) exist.

---

## 5. Character rig compatibility analysis

### 5.1 What the model is (measured)

| Property | Finding |
|---|---|
| Skeleton | `Skeleton3D`, **23 bones**: Root, Hips, Spine, Chest, UpperChest, Neck, Head, Left/Right Shoulder, UpperArm, LowerArm, Hand, UpperLeg, LowerLeg, Foot, Toes |
| Fingers | **none**: no finger bones |
| Hands | part of the `Char_Body` mesh, about 256 vertices each (16 x 4 x 16 cm): one flat mitten with a separate thumb |
| Face | no face bones, **no blend shapes** anywhere; `Char_Eyes` is a separate mesh skinned to the head |
| Animations | **none** in the file; no AnimationPlayer |
| Rest pose | T-pose (arms along the X axis) |
| Pipeline | generated by `tools/blender_asset_scripts/build_character.py`; clothing and headwear variants share the same skeleton |
| Existing control | `Player/character_animator.gd`: procedural walking, arm swing and sitting by rotating named bones |

### 5.2 Capability matrix

| Requested gesture | Supported by the current rig? |
|---|---|
| Raise right / left arm, move both arms, bend elbows | **Yes** (shoulder, upper arm, lower arm bones; elbow limits must be added) |
| Cross arms | Mostly (IK targets; sleeve and torso intersections need care) |
| Shrug shoulders | **Yes** (Shoulder bones) |
| Nod, shake, turn head | **Yes** (Neck, Head) |
| Bend forward, lean | **Yes** (Spine, Chest, UpperChest) |
| Crouch, kneel | **Yes** (Hips, legs; procedural pose to author) |
| Jump, walk while gesturing | **Yes** (existing locomotion plus layering) |
| Wrist bend | **Yes** (Hand bone) |
| **Point with the index finger** | **No** (no finger geometry or bones) |
| **Show 1 to 5 fingers** | **No** |
| **Open and close the hands** | **No** (the hand is one rigid piece) |
| Facial expressions | **No** |

### 5.3 Options for hands (needs your decision, D1)

| Option | How | Pros | Cons |
|---|---|---|---|
| **A. Hand-pose meshes** | Split the hands out of `Char_Body`; author about 10 hand meshes (open, fist, point, 1 to 5, thumbs up) and swap them on `BoneAttachment3D` nodes | no skeleton change; simple; very readable shapes | swapping can pop; each new pose costs art; combos limited to presets |
| **B. Finger bones** | Add finger bones (full: 30, reduced: about 12) and re-skin; drive them procedurally | most flexible; real combinations; natural transitions | changes the shared skeleton; re-export of the character and variants; most work |
| **C. Hand blend shapes** | Add shape keys on the hand vertices (fist, point, finger counts) and blend them | no skeleton change; smooth transitions between presets; tiny network cost | needs the mesh re-exported with shape keys; presets are authored shapes |
| **D. Do nothing** | rely on body language | zero cost | fails your examples (finger counts, pointing) |

**Recommendation: C for the MVP** (hand shapes as blend shapes through the existing Blender script), keeping B as the long-term
upgrade. It needs no skeleton change, supports smooth transitions and costs about one byte per hand on the network.
All of A, B and C change shared character art, which you asked me not to do without approval, so this is a decision, not an assumption.
Whichever you pick, **hand legibility at distance is the main art risk** (R1): hands are only 16 cm, so presets must be exaggerated.

### 5.4 Reuse by other levels

Because `Gameplay/Gestures/` takes only a skeleton and a PoseState and knows nothing about levels, any level can use it.

---

## 6. Multiplayer architecture

### 6.1 Prerequisite

No networking exists beyond a Steam scaffold (`networking/steam/README.md`): no lobby, no peer, no RPCs, no hand-off of the
player list from the lobby to the level. Milestone M0 builds a small shared foundation (a `NetSession` that can use a local ENet
peer today and the Steam peer later, and a `MatchSetup` hand-off). The same foundation is needed by Balance Scale, so it should be
built once.

### 6.2 Roles

The host owns everything that decides the outcome: performer selection, secret choice and assignment, timers, guess
validation, scoring, round progression. Clients send intent and receive results. Performer id and observer ids are peer ids.

### 6.3 Messages (sender is always `multiplayer.get_remote_sender_id()`, never a field)

| Direction | Message | Reliability | Contains |
|---|---|---|---|
| host -> **performer only** | `secret_assigned(round_id, secret)` | reliable, `rpc_id(performer)` | the secret |
| host -> all | `round_state(seq, state, round_id, performer, category, difficulty, modifiers, time_left)` | reliable | no secret |
| performer -> host -> others | `pose(seq, packed)` | unreliable ordered | the pose parameters |
| observer -> host | `submit_guess(round_id, n, text)` | reliable | the guess |
| host -> guesser | `guess_result(round_id, n, accepted, correct)` | reliable | only that player's result |
| host -> performer | `guess_echo(...)` | reliable | per config |
| host -> all | `reveal(round_id, answer, outcomes)`, `scores(...)` | reliable | answer only after the round |

### 6.4 Secrecy and the threat model

* The secret is sent to exactly one peer. Observers never receive it, not even as an id, a hash, a length or a letter count.
  The `round_state` message deliberately has no field that depends on the secret.
* Guesses are compared on the host. Observers' clients never receive the answer before the reveal.
* **Known limit:** the secret library ships inside the game, so any player can read the whole "deck"; only the current pick
  is secret. And if the host is also an observer, the secret is in their process memory. A cheating host cannot be stopped without a
  dedicated server; this is the accepted host-based trade-off, stated here so it is a decision and not a surprise.
* Proof by test (Milestone M8): record every message each observer client receives during a round and assert the secret text,
  id and category-specific data never appear in any of them (the same idea as the bid-secrecy test in Balance Scale).

### 6.5 Voice

There is no voice code in the project. Steam voice through the GodotSteam extension is the natural choice (the extension is
not vendored; `networking/steam/README.md` explains the Steam plan). Rules:
* Observers hear each other. The performer's microphone is never captured for transmission; the host also drops any voice from the
  performer's peer as a safeguard.
* Voice does not go through Godot RPC; routing and muting must be enforced where the voice packets are produced and accepted.
* If voice is not available (a build without Steam), observers fall back to a quick text chat or nothing: **voice is a hard
  dependency for the intended experience** (D6).

---

## 7. Network synchronization design

### 7.1 What is sent

Only gesture parameters, not bone transforms. A pose packet (about 23 bytes):

| Field | Size | Notes |
|---|---|---|
| sequence number | 2 B | drops late/duplicate packets |
| flags | 1 B | which areas changed, modifiers |
| root position x, z | 4 B | 16-bit each; y comes from posture |
| root yaw | 1 B | |
| each arm: hand target x, y, z | 3 B x 2 | 8 bits per axis inside the reach box (about 4 cm steps) |
| each hand: preset and blend | 1 B x 2 | |
| head yaw, pitch, tilt | 3 B | |
| torso lean, twist | 2 B | |
| posture (stand, crouch, kneel, jump state) | 1 B | |
| expression / eye | 1 B | reserved |

At 15 Hz this is about 350 B/s of payload (about 1 KB/s with transport overhead) per performer, relayed by the host to at most 3
observers. Negligible.

### 7.2 Consistency

* Every client runs the **same controllers** on the same parameters, so they produce the same pose. Smoothing is local.
* Unreliable stream for continuous values plus a **reliable keyframe** whenever a discrete value changes (hand preset, posture),
  so a dropped packet can never leave a client stuck on a wrong hand shape.
* Interpolation buffer of about 100 ms; no extrapolation. If packets stop for 500 ms the pose holds.

### 7.3 Latency, late packets, duplicates, timers

* Late or reordered pose packets: dropped by sequence number. Late guesses: judged by the **host receipt time**; a small grace
  (measured half round trip, capped at 200 ms, **D9**) keeps high-latency players from losing by network luck.
* Duplicate guesses: each guess has a per-round index `n`; the host accepts each `n` once, rate-limits to one guess per 1.5 s,
  and enforces the guess limit.
* Timers: the host sends `time_left` with every state message; clients count down locally and re-sync on each message. Clocks are
  never compared.
* Stale messages: every message carries `round_id`; anything for a finished round is ignored.

### 7.4 Disconnection and reconnection

| Event | Behaviour |
|---|---|
| Performer disconnects | round **aborted**: no points for anyone, performer re-queued, observers see "performer left" |
| Observer disconnects | round continues; their guesses stay; they are dropped from scoring |
| Host disconnects | match ends for everyone, return to menu (no host migration in v1) |
| Reconnection | not supported in v1. Possible v2: a 30 s window with a session token; the host re-sends a full public snapshot (never the secret unless the player is the performer) |

---

## 8. Guessing system

### 8.1 Matching (decision D5)

| Option | How | Strength | Weakness |
|---|---|---|---|
| **A. Free text** | normalise (case, spaces, punctuation, accents), plural/synonym list, small edit distance | most fun, no list to browse | hard for abstract and complex secrets |
| **B. Multiple choice** | observers pick from about 8 to 12 options (answer plus decoys) | robust, no typing | removes much of the fun; list shape hints at the answer |
| **C. Performer confirms** | the performer taps correct / wrong on each guess they see | handles anything, including custom content | performer can lie or grief; needs the guess ticker |
| **D. Concept groups** | a secret defines required keyword groups ("doctor", "wrong patient"); match when enough groups hit | good for situations and scenarios | content authors must define groups |

**Recommendation:** free text with synonyms and a small edit-distance tolerance for objects, actions and abstract concepts (A);
concept groups for situations and complex scenarios (D); performer confirm (C) as an optional fallback for custom content.

### 8.2 Modes

* **Independent guesses** (default): each observer has their own limit (default 5). Feedback "wrong" goes only to the guesser.
* **Shared team guess** (option): one guess box for the group; any observer can submit; one shared limit.
* **Important consequence:** with voice chat on, observers can simply tell each other the answer. Independent guessing therefore
  behaves like a team unless the scoring rewards being first, which creates a **social dilemma (share or hide your answer)**.
  That tension, including lying to each other, fits Hearsay's deception theme; it is a design lever in section 9.
* Wrong guesses are free by default (the limit is the only cost); this keeps guessing lively.
* After a correct guess a player's box locks. The round continues until the completion condition or the timer.

### 8.3 Protection against client-side leaks

Observers' clients store no secret and compare nothing locally. The host never sends the answer, a hash of it, its length, or any
partial reveal before REVEAL. Feedback is only "accepted/rejected" plus "correct" for the guesser's own guess.

---

## 9. Scoring alternatives

Illustrative numbers from a quick Monte-Carlo (observers can talk,
80% chance an answer is shared; individual insight times are exponential; mean 30 s divided by clarity):

| Observers | Clarity | P(at least one correct) | P(all correct) |
|---|---|---|---|
| 1 | 0.6 | 0.70 | 0.70 |
| 2 | 0.6 | 0.91 | 0.81 |
| 3 | 0.3 | 0.83 | 0.60 |
| 3 | 0.6 | 0.97 | 0.81 |
| 3 | 1.0 | 1.00 | 0.92 |

| Model | Effect on behaviour | Balance notes |
|---|---|---|
| **M1: performer scores if at least one observer is correct** | performer is satisfied by one solver; little urge to help slow guessers | easiest, most forgiving; with 3 observers it is almost always awarded (97%) so it hardly separates good from bad performers |
| **M2: performer scores only if everyone is correct** | performer tries to include the weakest observer (good), but weak observers become a liability | harsh with 3 observers (0.60 to 0.81); with voice, sharing answers softens it, so the real effect is delay |
| **M3: speed-based performer reward** | performer rushes; gestures get sloppy; rewards clear, bold acting | best skill signal; with voice, faster teams win, which favours friend groups |
| **M4: observers score for correct answers** | rewards guessing; with a bonus for being first it creates the share-or-hide dilemma and encourages lying | strongest tie to deception, but can make observers hostile to each other |
| **M5: penalty for wrong guesses** | observers stop guessing; fewer guesses means less fun and less feedback for the performer | only useful as spam control (a limit does the same without hurting play) |

**Recommended hybrid (numbers are tunable placeholders):** observers get +10 for the first correct answer and +5 for each later
correct one; the performer gets +4 for every observer who solves it plus up to +4 for speed; no penalty for wrong guesses beyond the
per-observer limit; nobody scores if nobody solves it. This rewards good acting (speed and everyone included), makes sharing
vs hiding a real choice, and keeps guessing free.

**Integration:** the level returns a plain result (`points per player`, `eliminated ids`) to whatever global layer owns points and
survival. That layer does not exist yet (the Exit Room starts players with 10 points; Balance Scale uses 100), so a shared
`PlayerProfile` / match-state decision is needed before integration (D10). This stage does not touch the existing points or
elimination systems.

---

## 10. Edge cases

| # | Scenario | Expected behaviour |
|---|---|---|
| 1 | Only two players | one performer, one observer; team = individual; each performs once (two rounds) |
| 2 | Performer disconnects | round aborted (no points), performer re-queued, observers notified |
| 3 | Observer disconnects | round continues; completion condition recomputed without them |
| 4 | Everyone submits incorrect answers | answer revealed; no points; match continues |
| 5 | Several observers are correct | scoring per recommended hybrid (first correct bonus); completion condition decides early end |
| 6 | Nobody submits | same as all incorrect |
| 7 | Performer does not move | after 15 s of no pose change a private nudge appears on their HUD; no automatic penalty (a statue can be a legitimate choice) |
| 8 | Performer tries to speak | impossible: their microphone is never transmitted and the host drops voice from their peer |
| 9 | Performer tries to write or draw | no text input or tools exist for them; **air-writing with a hand cannot be reliably detected**; MVP treats it as a house rule (optional later: heuristics) |
| 10 | Player joins during a round | rejected; the lobby is locked once the match starts; joins only between matches |
| 11 | Host disconnects | match ends for everyone, return to menu |
| 12 | Timer expires during submission | host clock is final; guesses received after it are rejected except within the grace (D9); the box locks visibly 1 s before |
| 13 | A player is eliminated during the level | they spectate as an observer with no scoring and are not picked as performer afterwards |
| 14 | Performer is also the last observer left | round aborted; match ends if fewer than 2 players remain |
| 15 | Two guesses at the same instant | host processes in arrival order; both are judged; the first correct gets the first-correct bonus |
| 16 | Observer reads the secret from game files | the "deck" is public; only the pick is private (section 6.4) |

---

## 11. Special round modifiers (post-MVP)

| Modifier | Needs | Notes |
|---|---|---|
| Reverse | guess matching on the opposite answer; content with opposites | content-heavy |
| One-Handed | input lock on one arm | easy once ArmController exists |
| Frozen Face | a facial system | no effect until the rig has a face (section 4.6) |
| Slow Motion | clamp on parameter speed | easy; strongly affects readability |
| Limited Movement | root lock | easy |
| Two Concepts | two-step scoring and UI | moderate |
| Shadow | silhouette shader / render path | moderate; art work |
| Objects Only | props and interaction | most work; breaks the "nothing in the room" rule |

None is in the MVP. **Built later (section 21):** One-Handed (left or right), Slow Motion and Limited Movement.
Reverse, Frozen Face, Two Concepts, Shadow and Objects Only are still open.

---

## 12. Decisions needed (recommendation first)

| # | Decision | Recommendation |
|---|---|---|
| D1 | Hands for finger counts and pointing | **Blend shapes on the hands (option C)**; finger bones later |
| D2 | May I modify the shared character art for D1? | needs your explicit yes; otherwise body-language only |
| D3 | Facial expression | none in MVP; eyes/decals later |
| D4 | Control scheme | the section 4.5 scheme, then playtest |
| D5 | Guess matching | free text + concept groups, performer-confirm as optional fallback |
| D6 | Voice chat | Steam voice; hard dependency for the intended experience |
| D7 | Performer sees the guesses | full text ticker by default |
| D8 | Independent vs team guesses | independent by default, team as an option |
| D9 | Late-guess grace | up to 200 ms (half round trip) |
| D10 | Points and survival integration | define a shared match/profile layer first; Glass Room returns a plain result |
| D11 | Scoring | recommended hybrid (section 9) |
| D12 | Performer view | over-the-shoulder camera by default; optional mirror view later |
| D13 | Performer sees observers through the glass | yes (reactions help) |
| D14 | Transition | fade/teleport first, door later |
| D15 | Reconnection | none in v1 |

---

## 13. Proposed folder structure

Following the project's conventions (levels with spaces in their names, `assets/<snake_case>/`, `Gameplay/<PascalCase>/`,
all headless tests in the top-level `tests/` folder):

```
Levels/Glass Room/
    README.md  DESIGN.md
    Scenes/   Scripts/   UI/   Data/
assets/glass_room/
    README.md   models/   materials/   textures/   audio/
Gameplay/Gestures/
    README.md   Controllers/   Data/
tests/        glass_room_*_test.gd   gesture_*_test.gd    (existing location)
```

**Changes from your suggested structure, and why:**
* **No `Tests/` folders.** Every existing level keeps its tests in the top-level `tests/` folder; keeping that is simpler and
  avoids a second place to look. Say the word and I add `Tests/` folders instead.
* **No `assets/glass_room/animations/`.** The character has no authored animations and the gesture system is procedural; the
  folder would stay empty. Explained in `assets/glass_room/README.md`.

Every folder contains only a short `README.md` (git does not keep empty folders, and the READMEs say what belongs there).
There are no scripts, scenes or placeholders.

---

## 14. Implementation roadmap (small milestones, each ends with tests and a commit)

| # | Milestone | Size | Result / acceptance |
|---|---|---|---|
| M0 | **Foundation and spikes** (rig, IK and hand-legibility spikes DONE, section 17; the shared network foundation is NOT started): shared `NetSession` + `MatchSetup` (with Balance Scale); a throwaway rig spike: `TwoBoneIK3D` on this rig, hand-shape approach (D1), readability of hands through glass at 5 m | M | decisions D1/D4 confirmed by evidence |
| M1 | **Gesture data model** (DONE, section 17): pose parameters, quantised packing, `GestureLibrary` | S | pure-data tests: pack/unpack round trips, limits |
| M2 | **Controllers (offline)** (DONE, section 17): arms (IK), head, body/posture, coordinator; sandbox scene | M | headless pose tests plus screenshots |
| M3 | **Hand poses** (DONE with generated meshes, section 17; was: art via the Blender script) + `HandPoseController` | M | all presets visible and distinct at 5 m |
| M4 | **Input layer** (first version DONE, needs playtesting, section 17): the control scheme and gesture help HUD | S | playtest feedback |
| M5 | **Glass Room environment**: greybox rooms, glass, lighting, doors, audio buses | M | rendered visibility test: hands and feet visible from all observer spots |
| M6 | **Secrets and guessing logic**: data schema, library, selection, matching, config | M | matching and selection tests; custom content validation |
| M7 | **Round state machine (no network)** with fake clock and bot performers/observers | M | full match plays offline |
| M8 | **Networking**: RPCs, secret isolation, pose stream, disconnect handling, voice routing | L | tests incl. "no secret in any observer-received message" |
| M9 | **Scoring, UI, reveal** and the result hand-off | M | complete round in the UI |
| M10 | **Polish and modifiers**: audio, atmosphere, first modifiers | M | playtest |

---

## 15. Risks

| # | Risk | Mitigation |
|---|---|---|
| R1 | Hands too small to read through the glass (16 cm hands, up to 5 m away) | exaggerated presets; allow observers closer; measure in M0 |
| R2 | ~20 parameters are hard to control with keyboard and mouse | spike and playtest; quick-slots; simplify |
| R3 | No networking base | M0, shared with Balance Scale |
| R4 | No voice | decide D6; fallback text chat |
| R5 | Host-as-observer can read the secret | accepted limit; document |
| R6 | Art scope (hand shapes, glass, lighting) | greybox first |
| R7 | IK on the T-pose rig behaves badly | spike in M0 before committing |

---

## 16. Git and approval

* Branch: `glass-room`, created from `balance-scale`. This stage adds only new files (this document, READMEs); no existing file
  is modified.
* Nothing is implemented. To start Stage 2, reply with your decisions (for example "D1 C, D2 yes, D6 Steam voice, rest as
  recommended") and I will begin at M0.

---

## 17. Stage 2 progress: the gesture system (milestones M1 to M4, offline)

Built and tested; **not yet networked and not yet part of the Glass Room level.** Try it: open
`Levels/Glass Room/Scenes/gesture_sandbox.tscn` and press F6.

### 17.1 What exists

| Part | Files | Notes |
|---|---|---|
| Pose data and network format | `Gameplay/Gestures/Data/gesture_pose.gd` | arm targets, hand shapes and wrist roll, head, torso, shrug, posture; **17 bytes** per pose (about 255 B/s at 15 Hz); invalid packets are rejected |
| Gesture library | `Gameplay/Gestures/Data/gesture_library.gd` | 17 named poses; they combine freely |
| Arms, head, torso, posture | `Gameplay/Gestures/Controllers/` | arms solved to a wrist target measured on the chest; crouch and kneel with planted feet |
| Hand shapes | `hand_pose_controller.gd`, `Data/hand_shape_data.gd`, `assets/glass_room/build_hands.py` | 9 shapes per hand that **morph smoothly** into each other |
| Smoothing | `spring.gd` | critically damped springs with a top hand speed, identical at any frame rate |
| Input (local) | `gesture_input.gd` | mouse moves the hands, keys pick shapes and posture |
| Sandbox | `Levels/Glass Room/Scenes/gesture_sandbox.tscn` | a real Player with the gesture layer, distance markers, front camera |
| Tests | `tests/gesture_*_test.gd` | 205 checks: pose and format, real-rig measurements, hands, input, real Player walking, precision and smoothness |

### 17.2 Where the implementation differs from the design, and why

| Design said | What was built | Why |
|---|---|---|
| Hands as blend shapes (D1 option C), changing the shared character art | **Hand shapes generated with trimesh and morphed at runtime as blend shapes**, attached to the Hand bones; the baked-in hands are hidden at runtime by collapsing their vertices | Blender is not available in this environment; the generator is the same tool your balance-scale assets already use. **The shared character file is unchanged**, so D2 did not need to be exercised. |
| `TwoBoneIK3D` for the arms | **Own analytic two-bone solver** (also used for the legs) | Deterministic on every client, directly testable and no extra scene nodes. |
| (not foreseen) | **`BoneBase`**: the layer remembers each bone's pose and undoes its own change every frame | The first version piled up its changes frame after frame. Found in a render, fixed, covered by tests. |

### 17.3 Refinement pass (feedback: hands too big, some gestures imprecise, motion not smooth enough)

| Problem | Cause | Fix | Measured result |
|---|---|---|---|
| Hands too big | hands were drawn at 2x to make fingers readable | **natural size** (about 20 cm, a believable adult hand) with better proportions; `hand_scale` is a single setting to enlarge them | finger counts 2 to 5 readable at **3 m**, countable but small at **5 m** (game field of view, 1280 x 720) |
| Hand shapes looked wrong (stick thumbs, blobby palm, fused fingers) | first-draft geometry | rebuilt: boxy palm, tapered chunkier fingers, short thumb on the palm side that really tucks for fist and pointing | see `hands-before-after.png` |
| Palms faced the wrong way (finger counts sideways, shrug palms sideways) | the hand only had a manual roll | **the hand turns by itself** like a real one (palm down for a level arm, forward for a raised forearm, toward the thigh when hanging); `roll` is an extra turn | raised hands: palm toward the observers; shrug: palms up; thumbs-up: thumb points up; pointing: finger along the forearm |
| "Think" missed the chin by 22 cm | hand-picked numbers | numbers found by search on the real rig | fingertips within 5 cm of the chin |
| Hands clipped into the body | no body awareness | the wrist is moved to the surface of the torso (measured ellipse) | tested for targets inside the chest |
| Elbows looked wrong for raised hands | fixed elbow direction | the elbow swings out as the hand rises | 19 cm out for a raised hand |
| Hands moved like a punch (up to 19 cm per frame) and arced oddly | a gesture blended bone rotations over a long distance | **a gesture starts from where the animator's hand really is** and travels in a straight line with a top speed of 3 m/s; releasing returns the same way, then hands over invisibly | largest frame 7 cm, speed changes by at most 1.6 cm per frame, no overshoot, identical at 30 and 144 fps |
| Finger shapes popped | instant swap | all shapes share one mesh and **morph** (blend shapes with spring-smoothed weights) | no frame changes a shape by more than 14 percent; about a quarter of a second to settle |

Two Godot details found on the way (kept as comments in the code so nobody repeats them): (1) the importer reorders each mesh's
vertices separately, so morphing needs the shapes in one file written by the generator; (2) blend shape normals are stored as
unit vectors, so the mesh uses the "normalized" blend mode with absolute shapes (the "relative" mode left dark patches).

### 17.4 Measured: can observers read the fingers? (risk R1)

Rendered with a normal game field of view (70 degrees) at 1280 x 720, software rendering:

* **Natural size:** fingers 2 to 5 are clearly readable at 3 m; at 5 m the hand is about 20 px tall, still countable but small.
* **1.15x and 1.3x** help a little at 5 m (a one-line setting).
* Consequence for the room design: keep the standing zone for observers at **about 3 to 4 m**, and consider a zoom for
  observers later. The same test should be repeated through the real glass and lighting (milestone M5) and on real hardware.

### 17.5 Known limits (honest list)

* **Controls not playtested by a person.** The scheme in section 4.5 is implemented, but it may turn out too fiddly (risk R2).
* The hand shapes are stylised and lit with the base normals only while morphing (shading is exact when a shape has settled).
* Walking while crouched slides the feet; a crouched character keeps the standing collision capsule.
* Elbow and shoulder limits are minimal; extreme poses can make sleeves intersect the torso.
* Not started: networking, the level itself, secrets and guessing, scoring, voice, audio, modifiers (milestones M5 to M10).

---

## 18. Stage 2 progress: the environment (milestone M5)

Try it: open `Levels/Glass Room/Scenes/glass_room.tscn` and press F6 (you spawn in the observation room; a mannequin
stands in the performer zone).

| Part | Files | Notes |
|---|---|---|
| Greybox rooms, glass, doors, markers | `Scripts/glass_room_environment.gd`, `Scenes/glass_room.tscn` | built in code from constants (section 1.1 sizes); markers: performer spawn, observer spawns, transit points, zone rectangles |
| Stage surface | `assets/glass_room/materials/grid_wall.gdshader` | matte mid-grey with a faint grid |
| Audio buses | `Scripts/glass_room_audio.gd` | `GlassObservation`, `GlassPerformer`, `GlassThroughGlass` (low-pass 600 Hz, -10 dB, into observation); no route from observers to the performer |
| Tests | `tests/glass_room_environment_test.gd` | 33 checks, including 4212 visibility rays |

Measured (acceptance for M5): from every point of the standing zone (0.5 m grid, standing and crouched eyes), rays to
the performer's feet, hip, chest and raised-hand positions over the whole performer zone are blocked by nothing but the
glass.

Difference from section 1.1: the **standing zone spans the glass width (6 m), not the room width (8 m).** From the
0.5 m strips beside the glass, close to it, the performer room's side walls hide the far corners of the performer zone.
Players can still walk there; it is only where spawns and later observer hints are placed.

Doors follow D14: closed set dressing plus transit points for fade/teleport. Not yet: a vestibule, final lighting
through real glass on hardware (repeat the hand-legibility check of 17.4 here).

---

## 19. Stage 2 progress: secrets and guessing (milestone M6)

| Part | Files |
|---|---|
| Config (all timings and rule numbers) | `Scripts/glass_room_config.gd`, `Data/glass_room_config.tres` |
| Secret and library (load, validate, pick) | `Scripts/glass_secret.gd`, `Scripts/glass_secret_library.gd`, `Data/secrets.json` |
| Matching (D5: free text + concept groups) | `Scripts/guess_matcher.gd` |
| Per-round guess record (limits, closing time, grace, team mode, performer confirm, ticker) | `Scripts/guess_book.gd` |
| Tests | `tests/glass_room_secrets_test.gd` (56 checks) |

Selection: no repeats within a match (repeats allowed again only when the filtered deck runs out), a different category
from the previous round when possible, deterministic for a seed. Every shipped secret matches its own text and no
secret is matched by another secret's text (tested). Repeating an earlier guess is rejected without using a guess.
Performer confirm (D5 fallback) is off by default. Format: `Data/README.md`. Host-side only; nothing here sends data.

---

## 20. Stage 2 progress: the round state machine (milestone M7, no network)

| Part | Files |
|---|---|
| State machine (section 3, all 11 states plus SOLVED, ABORTED, ABANDONED) | `Scripts/glass_room_match.gd` (`GlassRoomMatch`) |
| Scoring (section 9 hybrid) | `Scripts/glass_room_scoring.gd` |
| Offline bots | `Scripts/glass_room_bot.gd` |
| Tests | `tests/glass_room_match_test.gd` (46 checks) |

* Time moves only through `advance(delta)` (fake clock); timer transitions keep their overshoot, so an unsolved round
  lasts exactly setup + transit + prepare + performance + closed + reveal + scoring + transit.
* All output leaves through one signal, `message(target, kind, data)`: `ALL` or one peer. Kinds: `round_state`,
  `secret_assigned` (performer only), `guess_result` (guesser only: result code and guesses left), `guess_ticker`
  (performer only, per config), `observer_solved`, `box_locking`, `idle_nudge` (performer only), `reveal`, `scores`,
  `round_aborted`, `player_left`, `match_summary`. M8 maps these to RPCs.
* `round_state` carries only state, round, performer, category, difficulty, modifier (section 21) and time left.
* Covered edge cases: 1, 2, 3, 4, 5, 6, 7, 10, 11, 12, 13, 14, 15. Joining is only possible while loading; a loading
  timeout drops players who never get ready.
* New config values: `load_timeout` (30 s), `round_setup_time` (2 s), `abort_notice_time` (3 s).
* Team mode scoring: a correct team answer gives every observer the first-correct points.
* Bots peek at the host's secret to "guess well"; they exist only for offline play and tests.
* Result for the shared layer (D10): `result()` returns points per player, eliminated ids and the end reason.

---

## 21. Stage 2 progress: finishing the level (polish, content, modifiers)

* **Sound** (`glass_room_sfx.gd`, extends the shared `Sfx`): synthesised, no files. Clock ticks in the last 10 s of a
  performance (faster in the last 3 s) and in the last 3 s of preparation; go, round, correct, wrong, reject, someone
  else solved it, box locking, idle nudge, reveal, score, cancelled, win. Replace with real samples by editing `_stream`.
* **Fade** between the rooms: 0.35 s to black, move, 0.5 s back. A second move that starts early finishes the first.
* **HUD** (`glass_room_net.gd`): one column at the top (clock, timer bar that turns red in the last 10 s, role banner,
  handicap banner, secret card), live scores top right, the performer's control hints at the bottom and the performer's
  guess log on the left (last 8 guesses).
* **Content**: 105 secrets (was 44): 28 objects, 30 actions, 18 situations, 16 abstract, 13 scenarios. The deck-overlap
  test caught typo-level clashes (for example "sweeping" and "sleeping", "flight" and "fright"), so new entries must pass
  `glass_room_secrets_test.gd`.
* **Modifiers** (`glass_room_modifier.gd`): `GlassRoomConfig.modifier_chance` (default 0.3) and `modifiers` (empty = all).
  Rolled by the host with its own generator, so they never change which secrets a seed gives and never change points.
  They travel in the public `round_state` (everyone sees the handicap) and are enforced on the performer's machine:
  * *Left / Right arm tied*: the arm hangs down and nothing (mouse, hand keys, library poses) can raise it.
  * *Slow motion*: hand 0.25 m/s, head, torso and wrist 35 degrees/s. The limit applies to what is sent, so observers see it.
  * *Stay on the spot*: the performer is held inside a 0.6 m circle round the spawn point (jumping and gestures still work).
* **Tests**: `glass_room_secrecy_test.gd` records every message an observer could receive over 48 full matches in 6
  config variants (guess mode, ticker, early end, confirm) with a modifier in every round, and fails on any secret, id or
  answer before the reveal; it also checks routing and that the network script has only three RPCs.
  `glass_room_modifier_test.gd` covers the roll, the tied arm, slow motion and the match rules.
  `glass_room_net_test.gd` drives the HUD, ticks, sounds and fade; it needs the autoloads, so it runs as a scene.
* Not done: voice chat (needs Steam voice, not in the project), and a real-network playtest with several players.
