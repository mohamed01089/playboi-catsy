extends Node2D

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

# Set to false if your cat art faces LEFT by default
const ART_FACES_RIGHT := true

var dragging := false
var drag_offset := Vector2i.ZERO
var last_pos := Vector2i.ZERO
var still_time := 0.0
const EDGE_OVERSHOOT := 50

func _clamp_to_screen(pos: Vector2i) -> Vector2i:
	var mouse := DisplayServer.mouse_get_position()
	var screen := DisplayServer.get_screen_from_rect(Rect2i(mouse, Vector2i.ONE))
	var rect := DisplayServer.screen_get_usable_rect(screen)
	var win := DisplayServer.window_get_size()
	pos.x = clampi(pos.x, rect.position.x - EDGE_OVERSHOOT, rect.end.x - win.x + EDGE_OVERSHOOT)
	pos.y = clampi(pos.y, rect.position.y - EDGE_OVERSHOOT, rect.end.y - win.y + EDGE_OVERSHOOT)
	return pos
	
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			dragging = true
			last_pos = DisplayServer.window_get_position()
			drag_offset = DisplayServer.mouse_get_position() - last_pos
		else:
			dragging = false
			if sprite.animation == "walk":
				sprite.play("idle")

func _process(delta: float) -> void:
	if not dragging:
		return
	var new_pos := _clamp_to_screen(DisplayServer.mouse_get_position() - drag_offset)
	DisplayServer.window_set_position(new_pos)

	var dx := new_pos.x - last_pos.x
	if new_pos != last_pos:
		still_time = 0.0
		if abs(dx) > 1:
			sprite.flip_h = (dx < 0) if ART_FACES_RIGHT else (dx > 0)
		if sprite.animation != "walk":
			sprite.play("walk")
	else:
		still_time += delta
		# stopped moving while still holding the cat
		if still_time > 0.15 and sprite.animation == "walk":
			sprite.play("idle")

	last_pos = new_pos
