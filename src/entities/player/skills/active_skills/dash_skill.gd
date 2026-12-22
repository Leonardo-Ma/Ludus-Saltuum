@icon("uid://d4g1stey2kdtm") # character_move.png
class_name PlayerDashSkill
extends BaseSkill

## Unified dash skill for both ground and air movement

const DASH_SOUND: AudioStream = preload("uid://vo301kuo1mby") # whoosh_2.wav
const DASH_NOISE_LOUDNESS: float = 1.0

var dash_velocity_multiplier: float = 5.0
var dash_duration: float = 0.4
var dash_cooldown: float = 2.0

var _dash_timer: float = 0.0
var _dash_direction: Vector3 = Vector3.ZERO

## Created on ready, instances freed outside tree would orphan it
@onready var _cooldown: Cooldown = Cooldown.new(&"DashCooldown")


func get_hud_mode() -> HUDMode:
	return HUDMode.COOLDOWN


func get_cooldown() -> Cooldown:
	return _cooldown


func _ready() -> void:
	add_child(_cooldown, false, Node.INTERNAL_MODE_BACK)
	skills_controller.movement_controller.knockback_started.connect(_on_knockback_started)


func _exit_tree() -> void:
	if _dash_timer > 0.0:
		_dash_timer = 0.0
		skills_controller.is_sliding = false


func _physics_process(delta: float) -> void:
	assert(skills_controller, "SkillsController missing in " + name)
	if _dash_timer > 0.0:
		_dash_timer -= delta
		if _dash_timer <= 0.0:
			skills_controller.is_sliding = false

	if skills_controller.is_sliding and _dash_timer > 0.0:
		var body: CharacterBody3D = skills_controller.entity
		body.velocity.x = _dash_direction.x
		body.velocity.z = _dash_direction.z
		body.velocity.y = 0.0 # Ignore gravity during dash


func process_input() -> void:
	if skills_controller.is_sliding or not skills_controller.movement_controller.allows_movement_input() or not _cooldown.is_ready():
		return

	if Input.is_action_just_pressed(InputActions.DASH):
		_start_dash()


func _on_knockback_started() -> void:
	if _dash_timer <= 0.0:
		return
	_dash_timer = 0.0
	skills_controller.is_sliding = false
	skills_controller.movement_controller.enable_movement()


func _start_dash() -> void:
	skills_controller.is_sliding = true
	_dash_timer = dash_duration

	AudioManager.play_sound(DASH_SOUND, AudioManager.SoundBus.SFX, skills_controller.entity.global_position)
	PerceptionEvents.emit_noise(skills_controller.entity.global_position, DASH_NOISE_LOUDNESS, skills_controller.entity)
	skills_controller.spawn_ghost_trail(0.4)

	_cooldown.start(dash_cooldown)

	var input_vec: Vector2 = Input.get_vector(InputActions.MOVE_LEFT, InputActions.MOVE_RIGHT, InputActions.MOVE_FORWARD, InputActions.MOVE_BACKWARD)
	if input_vec == Vector2.ZERO:
		input_vec = Vector2(0, -1)

	var camera_basis: Basis = skills_controller.camera.global_transform.basis
	var forward: Vector3 = camera_basis * Vector3(input_vec.x, 0, input_vec.y)
	forward.y = 0.0
	forward = forward.normalized()
	_dash_direction = forward * skills_controller.movement_controller.get_speed() * dash_velocity_multiplier
	skills_controller.movement_controller.disable_movement(dash_duration)
	skills_controller.dash_started.emit(_dash_direction, dash_duration)
