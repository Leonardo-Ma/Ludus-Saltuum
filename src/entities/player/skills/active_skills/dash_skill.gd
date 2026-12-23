@icon("uid://d4g1stey2kdtm") # character_move.png
class_name PlayerDashSkill
extends BaseSkill

## Unified dash skill for both ground and air movement [br]
## Grants evasion window from dash start, ended with dash on completion, knockback, control loss or replacement

const DASH_SOUND: AudioStream = preload("uid://vo301kuo1mby") # whoosh_2.wav
const EVASION_STATUS: StatusEffect = preload("uid://xxjtxnm1dcr8") # dash_evasion.tres
const DASH_NOISE_LOUDNESS: float = 1.0

var dash_velocity_multiplier: float = 5.0
var dash_duration: float = 0.4
var dash_cooldown: float = 2.0

var _dash_direction: Vector3 = Vector3.ZERO
## Set only while dashing, may already be expired when window is shorter than dash
var _evasion: ActiveStatusEffect

## Created on ready, instances freed outside tree would orphan it
@onready var _cooldown: Cooldown = Cooldown.new(&"DashCooldown")
@onready var _dash_timer: Timer = Timer.new()


#region Setup and HUD
func get_hud_mode() -> HUDMode:
	return HUDMode.COOLDOWN


func get_cooldown() -> Cooldown:
	return _cooldown


func is_dashing() -> bool:
	return not _dash_timer.is_stopped()


func _ready() -> void:
	add_child(_cooldown, false, Node.INTERNAL_MODE_BACK)
	_dash_timer.one_shot = true
	_dash_timer.process_callback = Timer.TIMER_PROCESS_PHYSICS
	_dash_timer.timeout.connect(_end_dash)
	add_child(_dash_timer, false, Node.INTERNAL_MODE_BACK)
	skills_controller.movement_controller.knockback_started.connect(cancel)
	skills_controller.movement_controller.movement_locked.connect(cancel)
	skills_controller.input_enabled_changed.connect(_on_input_enabled_changed)
	skills_controller.entity.motion_resolving.connect(_on_motion_resolving)


func _exit_tree() -> void:
	cancel()
#endregion


#region Activation and movement
func _on_motion_resolving(_delta: float, external_velocity: Vector3) -> void:
	if not _dash_timer.is_stopped():
		skills_controller.entity.velocity = _dash_direction + external_velocity # Ignore gravity during dash


func process_input() -> void:
	if not skills_controller.movement_controller.allows_movement_input() or not _cooldown.is_ready():
		return

	if Input.is_action_just_pressed(InputActions.DASH):
		_start_dash()


func _start_dash() -> void:
	assert(dash_duration > 0.0, "Dash duration must be positive in " + name)
	if not skills_controller.movement_controller.try_begin_traversal(self):
		return

	var input_vec: Vector2 = Input.get_vector(InputActions.MOVE_LEFT, InputActions.MOVE_RIGHT, InputActions.MOVE_FORWARD, InputActions.MOVE_BACKWARD)
	if input_vec == Vector2.ZERO:
		input_vec = Vector2(0, -1)

	var camera_basis: Basis = skills_controller.camera.global_transform.basis
	var forward: Vector3 = camera_basis * Vector3(input_vec.x, 0, input_vec.y)
	forward.y = 0.0
	forward = forward.normalized()
	_dash_direction = forward * skills_controller.movement_controller.get_speed() * dash_velocity_multiplier
	_dash_timer.start(dash_duration)
	_cooldown.start(dash_cooldown)
	if _dash_timer.is_stopped():
		return

	var evasion_spec: StatusSpec = StatusSpec.new(EVASION_STATUS)
	evasion_spec.source_id = get_instance_id()
	var evasion: ActiveStatusEffect = skills_controller.entity.status_manager.apply_status(evasion_spec)
	if _dash_timer.is_stopped():
		skills_controller.entity.status_manager.remove_status(evasion)
		return
	_evasion = evasion

	AudioManager.play_sound(DASH_SOUND, AudioManager.SoundBus.SFX, skills_controller.entity.global_position)
	PerceptionEvents.emit_noise(skills_controller.entity.global_position, DASH_NOISE_LOUDNESS, skills_controller.entity)
	skills_controller.spawn_ghost_trail(0.4)
	skills_controller.dash_started.emit(_dash_direction, dash_duration)
#endregion


#region Termination
## Ends active dash and its evasion at once
func cancel() -> void:
	if _dash_timer.is_stopped():
		skills_controller.movement_controller.release_traversal(self)
		return
	_dash_timer.stop()
	_end_dash()


## Leaves movement lock to its owner, death keeps its own lock
func _end_dash() -> void:
	skills_controller.movement_controller.release_traversal(self)
	var evasion: ActiveStatusEffect = _evasion
	_evasion = null
	if evasion:
		skills_controller.entity.status_manager.remove_status(evasion)


## Death, respawn, vehicle and menus all disable skill input
func _on_input_enabled_changed(enabled: bool) -> void:
	if not enabled:
		cancel()
#endregion
