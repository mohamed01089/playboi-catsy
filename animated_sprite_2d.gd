extends AnimatedSprite2D

# seconds between itch episodes (random in this range)
const ITCH_MIN := 10.0
const ITCH_MAX := 25.0

# how many times the itch animation repeats per episode
const REPEAT_MIN := 3
const REPEAT_MAX := 6

# 1.0 = normal speed, below 1.0 = slower (so each loop lasts longer)
const ITCH_SPEED := 0.8

var itch_timer := randf_range(ITCH_MIN, ITCH_MAX)
var itch_repeats_left := 0

func _ready() -> void:
	# play once per call so animation_finished fires and we can count repeats
	sprite_frames.set_animation_loop("itch", false)
	play("idle")
	animation_finished.connect(_on_animation_finished)

func _process(delta: float) -> void:
	if animation == "idle":
		itch_timer -= delta
		if itch_timer <= 0.0:
			itch_repeats_left = randi_range(REPEAT_MIN, REPEAT_MAX)
			speed_scale = ITCH_SPEED
			play("itch")
			itch_timer = randf_range(ITCH_MIN, ITCH_MAX)

func _on_animation_finished() -> void:
	if animation != "itch":
		return
	itch_repeats_left -= 1
	if itch_repeats_left > 0:
		play("itch")
	else:
		speed_scale = 1.0
		play("idle")
