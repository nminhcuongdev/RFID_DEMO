extends CharacterBody3D
## Nhân vật góc nhìn thứ nhất: WASD di chuyển, chuột nhìn, Shift chạy,
## Space nhảy, Ctrl ngồi, F bật/tắt bay xuyên tường (debug), Esc thả chuột.

@export var walk_speed := 3.5
@export var sprint_speed := 6.5
@export var crouch_speed := 1.8
@export var fly_speed := 10.0
@export var jump_velocity := 4.2
@export var mouse_sensitivity := 0.0025
@export var acceleration := 12.0
@export var stand_eye_height := 1.65
@export var crouch_eye_height := 1.0

var flying := false
var _pitch := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var shape: CollisionShape3D = $CollisionShape3D


func _ready() -> void:
	_setup_input()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _setup_input() -> void:
	var keys := {
		"move_forward": [KEY_W, KEY_UP],
		"move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT],
		"jump": [KEY_SPACE],
		"sprint": [KEY_SHIFT],
		"crouch": [KEY_CTRL, KEY_C],
		"toggle_fly": [KEY_F],
		"fly_down": [KEY_Q],
		"fly_up": [KEY_E],
	}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		_pitch = clamp(_pitch - event.relative.y * mouse_sensitivity, deg_to_rad(-89), deg_to_rad(89))
		head.rotation.x = _pitch
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif event.is_action("toggle_fly"):
			flying = not flying
			shape.disabled = flying
			velocity = Vector3.ZERO


func _physics_process(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	if flying:
		var dir := (camera.global_basis * Vector3(input.x, 0, input.y))
		dir += Vector3.UP * (Input.get_action_strength("fly_up") - Input.get_action_strength("fly_down"))
		var spd := fly_speed * (2.5 if Input.is_action_pressed("sprint") else 1.0)
		velocity = dir.limit_length(1.0) * spd
		global_position += velocity * delta
		return

	var crouching := Input.is_action_pressed("crouch")
	var target_eye := crouch_eye_height if crouching else stand_eye_height
	head.position.y = lerp(head.position.y, target_eye, 1.0 - exp(-12.0 * delta))

	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif Input.is_action_just_pressed("jump") and not crouching:
		velocity.y = jump_velocity

	var speed := walk_speed
	if crouching:
		speed = crouch_speed
	elif Input.is_action_pressed("sprint"):
		speed = sprint_speed

	var wish := (global_basis * Vector3(input.x, 0, input.y)).normalized() * speed
	var t := 1.0 - exp(-acceleration * delta)
	velocity.x = lerp(velocity.x, wish.x, t)
	velocity.z = lerp(velocity.z, wish.z, t)

	move_and_slide()
