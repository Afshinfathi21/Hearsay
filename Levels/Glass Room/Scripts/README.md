# Scripts

Planned contents (nothing exists yet):

* The host-side round state machine (pure logic, driven by an injectable clock so it can be tested headless).
* Secret selection, answer matching and scoring (pure logic, no scenes).
* The level presenter that connects match events to the HUD, the performer, the observers and sound.

Pattern to follow: the same split used by `Gameplay/BalanceScale/` (rules object, match state machine, presenter).
