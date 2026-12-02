extends Node2D

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hitbox: CollisionShape2D = $Area2D/CollisionShape2D
@onready var meow_player: AudioStreamPlayer = $MeowPlayer
@onready var purr_player: AudioStreamPlayer = $PurrPlayer

const ART_FACES_RIGHT := true   # false if your cat art faces left
const EDGE_OVERSHOOT := 50      # px the window may hang past the screen edge
const CLICK_MAX_MOVE := 5.0     # px the mouse may move and still count as a click

const GLIDE_FRICTION := 900.0   # lower = slides longer after you let go
const FOLLOW_SPEED := 220.0
const FOLLOW_ACCEL := 600.0
const FOLLOW_STOP_DISTANCE := 90.0

# food + toy
const SEEK_SPEED := 280.0       # cat speed when going to food or toy
const EAT_DISTANCE := 75.0      # how far from the bowl's center the cat stands
const EAT_TIME := 8.0           # seconds to finish the bowl
const BOWL_SIZE := Vector2i(80, 56)
const TOY_SIZE := Vector2i(48, 48)
const TOY_REACH := 70.0         # cat kicks the toy from this distance
const TOY_FRICTION := 450.0     # lower = ball rolls further
const TOY_INTEREST := 20.0      # seconds the cat plays before getting bored

const KIBBLE_SPOTS := [
	Vector2(8, 20), Vector2(18, 18), Vector2(28, 20), Vector2(38, 17),
	Vector2(48, 20), Vector2(58, 18), Vector2(66, 20), Vector2(14, 10),
	Vector2(26, 9), Vector2(38, 8), Vector2(50, 10), Vector2(60, 11),
]

# sounds
const SOUND_MIN := 25.0
const SOUND_MAX := 70.0
const PURR_MIN := 5.0
const PURR_MAX := 10.0
var meows: Array[AudioStream] = [
	preload("res://game/assets/sounds/cat_mewfood.wav"),
	preload("res://game/assets/sounds/cat_softmew.wav"),
]
var purrs: Array[AudioStream] = [
	preload("res://game/assets/sounds/cat_purrsleepy_loop.wav"),
	preload("res://game/assets/sounds/cat_purractive_loop.wav"),
]
var sound_timer := randf_range(SOUND_MIN, SOUND_MAX)
var purr_left := 0.0
var auto_sound_muted := false

enum Menu { MUTE, FOLLOW, GLIDE, FOOD, TOY, QUIT }
enum Food { NONE, GOING, EATING, DONE }

var menu: PopupMenu
var dragging := false
var press_mouse := Vector2i.ZERO
var drag_offset := Vector2.ZERO
var pos := Vector2.ZERO        # window position as floats (smooth movement)
var velocity := Vector2.ZERO
var follow_mouse := false
var glide_enabled := false

# food state
var bowl: Window = null
var bowl_canvas: Node2D = null
var bowl_food := 0.0
var food_state := Food.NONE

# toy state
var toy: Window = null
var toy_canvas: Node2D = null
var toy_pos := Vector2.ZERO
var toy_vel := Vector2.ZERO
var toy_dragging := false
var toy_drag_offset := Vector2.ZERO
var toy_interest := 0.0
var kick_cooldown := 0.0


func _ready() -> void:
	# popup menus and item windows must be real windows, not clipped to ours
	get_viewport().gui_embed_subwindows = false
	pos = Vector2(DisplayServer.window_get_position())
	_build_menu()
	_update_passthrough()


# ---------- click-through (only the cat's hitbox is clickable) ----------
func _update_passthrough() -> void:
	var shape := hitbox.shape as RectangleShape2D
	var half := shape.size * hitbox.global_scale / 2.0
	var c := hitbox.global_position
	DisplayServer.window_set_mouse_passthrough(PackedVector2Array([
		c + Vector2(-half.x, -half.y),
		c + Vector2(half.x, -half.y),
		c + Vector2(half.x, half.y),
		c + Vector2(-half.x, half.y),
	]))


# ---------- right-click menu ----------
func _build_menu() -> void:
	menu = PopupMenu.new()
	add_child(menu)
	menu.add_check_item("Mute random sounds", Menu.MUTE)
	menu.add_check_item("Follow mouse", Menu.FOLLOW)
	menu.add_check_item("Glide when dropped", Menu.GLIDE)
	menu.add_separator()
	menu.add_item("Give food", Menu.FOOD)
	menu.add_check_item("Cat toy", Menu.TOY)
	menu.add_separator()
	menu.add_item("Quit", Menu.QUIT)
	menu.id_pressed.connect(_on_menu_pressed)

func _set_checked(id: int, value: bool) -> void:
	menu.set_item_checked(menu.get_item_index(id), value)

func _on_menu_pressed(id: int) -> void:
	match id:
		Menu.MUTE:
			auto_sound_muted = not auto_sound_muted
			_set_checked(id, auto_sound_muted)
			if auto_sound_muted:
				meow_player.stop()
				purr_player.stop()
				purr_left = 0.0
		Menu.FOLLOW:
			follow_mouse = not follow_mouse
			velocity = Vector2.ZERO
			_set_checked(id, follow_mouse)
		Menu.GLIDE:
			glide_enabled = not glide_enabled
			_set_checked(id, glide_enabled)
		Menu.FOOD:
			_give_food()
		Menu.TOY:
			_toggle_toy()
		Menu.QUIT:
			get_tree().quit()


# ---------- input ----------
func _input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return

	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			dragging = true
			velocity = Vector2.ZERO
			press_mouse = DisplayServer.mouse_get_position()
			drag_offset = Vector2(press_mouse) - pos
		else:
			dragging = false   # velocity from the drag is kept for glide
			var moved := Vector2(DisplayServer.mouse_get_position() - press_mouse).length()
			if moved <= CLICK_MAX_MOVE:
				_on_clicked()
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		dragging = false
		menu.position = DisplayServer.mouse_get_position()
		menu.popup()

func _on_clicked() -> void:
	meow_player.stop()
	purr_player.stop()
	purr_left = 0.0
	sound_timer = randf_range(SOUND_MIN, SOUND_MAX)
	if randf() < 0.5:
		_do_meow()
	else:
		_do_purr()


# ---------- main loop ----------
func _process(delta: float) -> void:
	_update_sounds(delta)
	_update_toy(delta)

	if dragging:
		_process_drag(delta)
	elif food_state == Food.GOING or food_state == Food.EATING:
		_process_food(delta)
	elif toy != null and toy_interest > 0.0 and not toy_dragging:
		_process_toy_play(delta)
	elif follow_mouse:
		_process_follow(delta)
	else:
		_process_glide(delta)

	_update_animation()

func _process_drag(delta: float) -> void:
	var mouse := DisplayServer.mouse_get_position()
	var lim := _pos_limits(mouse)
	var target := (Vector2(mouse) - drag_offset).clamp(lim.position, lim.end)
	var instant := (target - pos) / maxf(delta, 0.0001)
	velocity = velocity.lerp(instant, 0.3)
	pos = target
	DisplayServer.window_set_position(Vector2i(pos))

func _process_follow(delta: float) -> void:
	var center := pos + Vector2(DisplayServer.window_get_size()) / 2.0
	var to_mouse := Vector2(DisplayServer.mouse_get_position()) - center
	var wanted := Vector2.ZERO
	if to_mouse.length() > FOLLOW_STOP_DISTANCE:
		wanted = to_mouse.normalized() * FOLLOW_SPEED
	velocity = velocity.move_toward(wanted, FOLLOW_ACCEL * delta)
	_apply_velocity(delta)

func _process_glide(delta: float) -> void:
	if glide_enabled:
		velocity = velocity.move_toward(Vector2.ZERO, GLIDE_FRICTION * delta)
	else:
		velocity = Vector2.ZERO
	_apply_velocity(delta)

# walk toward a screen point; returns true once within stop_dist of it
func _seek(target: Vector2, stop_dist: float, speed: float, delta: float) -> bool:
	var center := pos + Vector2(DisplayServer.window_get_size()) / 2.0
	var to := target - center
	var arrived := to.length() <= stop_dist
	var wanted := Vector2.ZERO
	if not arrived:
		wanted = to.normalized() * minf(speed, to.length() * 3.0)
	velocity = velocity.move_toward(wanted, FOLLOW_ACCEL * delta)
	_apply_velocity(delta)
	return arrived

func _apply_velocity(delta: float) -> void:
	if velocity == Vector2.ZERO:
		return
	var lim := _pos_limits(Vector2i(pos) + DisplayServer.window_get_size() / 2)
	pos += velocity * delta
	if pos.x < lim.position.x or pos.x > lim.end.x:
		velocity.x = 0.0
	if pos.y < lim.position.y or pos.y > lim.end.y:
		velocity.y = 0.0
	pos = pos.clamp(lim.position, lim.end)
	DisplayServer.window_set_position(Vector2i(pos))

# allowed range for the cat window's top-left corner on the screen at `ref`
func _pos_limits(ref: Vector2i) -> Rect2:
	var rect := _usable_rect(ref)
	var win := Vector2(DisplayServer.window_get_size())
	var over := Vector2(EDGE_OVERSHOOT, EDGE_OVERSHOOT)
	var min_p := rect.position - over
	var max_p := rect.end - win + over
	return Rect2(min_p, max_p - min_p)

func _usable_rect(ref: Vector2i) -> Rect2:
	var screen := DisplayServer.get_screen_from_rect(Rect2i(ref, Vector2i.ONE))
	return Rect2(DisplayServer.screen_get_usable_rect(screen))


# ---------- animation ----------
func _update_animation() -> void:
	# optional: if you add an "eat" animation to SpriteFrames, it plays while eating
	if food_state == Food.EATING and sprite.sprite_frames.has_animation("eat"):
		if sprite.animation != "eat":
			sprite.play("eat")
		return
	if sprite.animation == "eat":
		sprite.play("idle")

	var speed := velocity.length()
	if abs(velocity.x) > 10.0:
		sprite.flip_h = (velocity.x < 0.0) == ART_FACES_RIGHT
	if speed > 15.0:
		if sprite.animation != "walk":
			sprite.speed_scale = 1.0
			sprite.play("walk")
	elif sprite.animation == "walk":
		sprite.play("idle")


# ---------- food ----------
func _make_window(size: Vector2i, at: Vector2i) -> Window:
	var w := Window.new()
	w.size = size
	w.position = at
	w.borderless = true
	w.unresizable = true
	w.always_on_top = true
	w.transparent = true
	w.transparent_bg = true
	add_child(w)
	return w

func _give_food() -> void:
	if bowl != null:
		return
	var center := pos + Vector2(DisplayServer.window_get_size()) / 2.0
	var r := _usable_rect(Vector2i(center))
	var x := clampf(center.x + randf_range(-450.0, 450.0), r.position.x + 20.0, r.end.x - BOWL_SIZE.x - 20.0)
	var y := clampf(center.y + randf_range(-250.0, 250.0), r.position.y + 20.0, r.end.y - BOWL_SIZE.y - 20.0)
	bowl = _make_window(BOWL_SIZE, Vector2i(int(x), int(y)))
	bowl_canvas = Node2D.new()
	bowl_canvas.draw.connect(_draw_bowl.bind(bowl_canvas))
	bowl.add_child(bowl_canvas)
	bowl_food = EAT_TIME
	food_state = Food.GOING

func _process_food(delta: float) -> void:
	var bowl_center := Vector2(bowl.position) + Vector2(BOWL_SIZE) / 2.0
	var cat_center := pos + Vector2(DisplayServer.window_get_size()) / 2.0

	# carried away mid-meal -> walk back
	if food_state == Food.EATING and cat_center.distance_to(bowl_center) > EAT_DISTANCE + 40.0:
		food_state = Food.GOING

	if food_state == Food.GOING:
		if _seek(bowl_center, EAT_DISTANCE, SEEK_SPEED, delta):
			food_state = Food.EATING
			velocity = Vector2.ZERO
			if abs(bowl_center.x - cat_center.x) > 5.0:
				sprite.flip_h = (bowl_center.x < cat_center.x) == ART_FACES_RIGHT
		return

	# eating
	velocity = Vector2.ZERO
	bowl_food -= delta
	bowl_canvas.queue_redraw()
	if bowl_food <= 0.0:
		food_state = Food.DONE
		meow_player.stop()
		sound_timer = randf_range(SOUND_MIN, SOUND_MAX)
		_do_purr()
		get_tree().create_timer(3.0).timeout.connect(_remove_bowl)

func _remove_bowl() -> void:
	if bowl != null:
		bowl.queue_free()
	bowl = null
	bowl_canvas = null
	food_state = Food.NONE

func _draw_bowl(c: Node2D) -> void:
	c.draw_rect(Rect2(8, 32, 64, 20), Color(0.85, 0.25, 0.3))   # bowl body
	c.draw_rect(Rect2(4, 28, 72, 8), Color(0.95, 0.4, 0.45))    # rim
	var frac := clampf(bowl_food / EAT_TIME, 0.0, 1.0)
	var pieces := ceili(KIBBLE_SPOTS.size() * frac)
	for i in pieces:
		c.draw_rect(Rect2(KIBBLE_SPOTS[i], Vector2(8, 8)), Color(0.55, 0.33, 0.15))


# ---------- toy ----------
func _toggle_toy() -> void:
	if toy != null:
		toy.queue_free()
		toy = null
		toy_canvas = null
		toy_dragging = false
		_set_checked(Menu.TOY, false)
		return

	var center := pos + Vector2(DisplayServer.window_get_size()) / 2.0
	toy_pos = center + Vector2(170, 0) - Vector2(TOY_SIZE) / 2.0
	toy = _make_window(TOY_SIZE, Vector2i(toy_pos))
	toy_canvas = Node2D.new()
	toy_canvas.position = Vector2(TOY_SIZE) / 2.0   # rotate around the ball's center
	toy_canvas.draw.connect(_draw_toy.bind(toy_canvas))
	toy.add_child(toy_canvas)
	toy.window_input.connect(_on_toy_input)
	toy_vel = Vector2(randf_range(-150.0, 150.0), randf_range(-80.0, 80.0))
	toy_interest = TOY_INTEREST
	_set_checked(Menu.TOY, true)

func _on_toy_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			toy_dragging = true
			toy_vel = Vector2.ZERO
			toy_drag_offset = Vector2(DisplayServer.mouse_get_position()) - toy_pos
			toy_interest = TOY_INTEREST
		else:
			toy_dragging = false
			toy_interest = TOY_INTEREST

func _update_toy(delta: float) -> void:
	if toy == null:
		return

	if toy_dragging:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			toy_dragging = false
			toy_interest = TOY_INTEREST
		else:
			var target := Vector2(DisplayServer.mouse_get_position()) - toy_drag_offset
			var instant := (target - toy_pos) / maxf(delta, 0.0001)
			toy_vel = toy_vel.lerp(instant, 0.3)   # kept on release, so you can throw it
			toy_pos = target
	else:
		toy_interest -= delta
		toy_pos += toy_vel * delta
		toy_vel = toy_vel.move_toward(Vector2.ZERO, TOY_FRICTION * delta)

	# keep it on screen, bounce when rolling into an edge
	var r := _usable_rect(Vector2i(toy_pos) + TOY_SIZE / 2)
	var max_p := r.end - Vector2(TOY_SIZE)
	if toy_pos.x < r.position.x:
		toy_pos.x = r.position.x
		if not toy_dragging:
			toy_vel.x = absf(toy_vel.x) * 0.7
	elif toy_pos.x > max_p.x:
		toy_pos.x = max_p.x
		if not toy_dragging:
			toy_vel.x = -absf(toy_vel.x) * 0.7
	if toy_pos.y < r.position.y:
		toy_pos.y = r.position.y
		if not toy_dragging:
			toy_vel.y = absf(toy_vel.y) * 0.7
	elif toy_pos.y > max_p.y:
		toy_pos.y = max_p.y
		if not toy_dragging:
			toy_vel.y = -absf(toy_vel.y) * 0.7

	toy.position = Vector2i(toy_pos)
	toy_canvas.rotation += toy_vel.x * delta / 18.0   # roll

func _process_toy_play(delta: float) -> void:
	var toy_center := toy_pos + Vector2(TOY_SIZE) / 2.0
	var cat_center := pos + Vector2(DisplayServer.window_get_size()) / 2.0
	kick_cooldown -= delta
	if _seek(toy_center, TOY_REACH, SEEK_SPEED + 40.0, delta) and kick_cooldown <= 0.0:
		var dir := (toy_center - cat_center).normalized()
		toy_vel = dir.rotated(randf_range(-0.7, 0.7)) * randf_range(350.0, 650.0)
		kick_cooldown = 0.8

func _draw_toy(c: Node2D) -> void:
	c.draw_circle(Vector2.ZERO, 18.0, Color(0.9, 0.35, 0.55))
	c.draw_arc(Vector2.ZERO, 11.0, 0.3, 2.6, 16, Color(0.7, 0.2, 0.4), 3.0)
	c.draw_arc(Vector2.ZERO, 6.0, 3.5, 5.8, 16, Color(1.0, 0.6, 0.75), 3.0)
	c.draw_line(Vector2(14, 12), Vector2(22, 20), Color(0.9, 0.35, 0.55), 3.0)


# ---------- sounds ----------
func _update_sounds(delta: float) -> void:
	if purr_left > 0.0:
		purr_left -= delta
		if purr_left <= 0.0:
			purr_player.stop()

	if auto_sound_muted or dragging or meow_player.playing or purr_player.playing:
		return

	sound_timer -= delta
	if sound_timer > 0.0:
		return
	sound_timer = randf_range(SOUND_MIN, SOUND_MAX)

	if randf() < 0.5:
		_do_meow()
	else:
		_do_purr()

func _do_meow() -> void:
	meow_player.stream = meows.pick_random()
	meow_player.play()
	if sprite.sprite_frames.has_animation("meow") and sprite.animation == "idle":
		sprite.play("meow")

func _do_purr() -> void:
	purr_player.stream = purrs.pick_random()
	purr_player.play()
	purr_left = randf_range(PURR_MIN, PURR_MAX)
