class_name GlassRoomConfig
extends Resource
## Every timing and rule number of the Glass Room in one place (DESIGN.md section 2). Tune in
## `Levels/Glass Room/Data/glass_room_config.tres`; code reads only this resource.

enum GuessMode { INDEPENDENT, TEAM }
enum PerformerFeedback { NONE, COUNT_ONLY, FULL_TEXT }
enum EarlyEnd { OFF, ALL_CORRECT, FIRST_CORRECT }

@export_group("Timings (seconds)")
@export_range(0.0, 30.0) var transit_time := 3.0
@export_range(0.0, 60.0) var prepare_time := 10.0
@export_range(10.0, 300.0) var performance_time := 60.0
@export_range(0.0, 0.5) var late_guess_grace := 0.0      # D9: at most 0.2 recommended
@export_range(0.0, 5.0) var box_lock_warning := 1.0       # box shows as locking this long before the end
@export_range(0.0, 5.0) var closed_time := 1.0
@export_range(0.0, 30.0) var reveal_time := 6.0
@export_range(0.0, 30.0) var scoring_time := 4.0
@export_range(0.0, 10.0) var celebration_time := 2.0
@export_range(0.0, 60.0) var idle_nudge_time := 15.0
@export_range(1.0, 120.0) var load_timeout := 30.0
@export_range(0.0, 10.0) var round_setup_time := 2.0
@export_range(0.0, 10.0) var abort_notice_time := 3.0

@export_group("Guessing")
@export var guess_mode: GuessMode = GuessMode.INDEPENDENT
@export_range(1, 50) var guesses_per_observer := 5
@export_range(1, 100) var team_guess_limit := 10
@export_range(1, 200) var max_guess_length := 60
@export var performer_feedback: PerformerFeedback = PerformerFeedback.FULL_TEXT
@export var early_end: EarlyEnd = EarlyEnd.ALL_CORRECT
@export var allow_performer_confirm := false             # D5 fallback for custom content

@export_group("Secrets")
@export var categories: Array[String] = []              # empty: all categories
@export_range(1, 3) var min_difficulty := 1
@export_range(1, 3) var max_difficulty := 3
@export var custom_library_path := ""                     # optional extra library (same JSON format)

@export_group("Scoring (section 9 hybrid)")
@export var first_correct_points := 10
@export var later_correct_points := 5
@export var performer_points_per_solver := 4
@export var performer_speed_bonus_max := 4
@export var wrong_guess_penalty := 0

@export_group("Modifiers (DESIGN.md section 11)")
@export_range(0.0, 1.0) var modifier_chance := 0.3          # chance that a round gets a handicap for the performer
## Which handicaps may be rolled (ids from GlassRoomModifier); empty = all of them.
@export var modifiers: Array[String] = []
