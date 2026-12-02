extends AnimatedSprite2D
const itch_min := 10.0 # seconds between itch episodes (random in this range)
const itch_max := 25.0
const repeat_anim_min := 3 # how many times the itch animation repeats per episode
const repeat_anim_max := 6

const itch_speed := 0.8 # 1.0 = normal speed, below 1.0 = slower (so each loop lasts longer)

var itch_timer := randf_range(itch_min, itch_max)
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
			itch_repeats_left = randi_range(repeat_anim_min, repeat_anim_max)
			speed_scale = itch_speed
			play("itch")
			itch_timer = randf_range(itch_min, itch_max)

func _on_animation_finished() -> void:
	if animation != "itch":
		return
	itch_repeats_left -= 1
	if itch_repeats_left > 0:
		play("itch")
	else:
		speed_scale = 1.0
		play("idle")
