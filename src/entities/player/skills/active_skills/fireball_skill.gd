class_name PlayerFireballSkill
extends BaseSkill

## Cooldown projectile skill that releases fireball at cast animation cue

var _cooldown_timer: SceneTreeTimer = null
var _attack_component: ProjectileAttackComponent
var _cast_pending: bool = false

@onready var _animation: AnimationController = skills_controller.entity.get_node(^"%AnimationController")


func get_hud_mode() -> HUDMode:
	return HUDMode.COOLDOWN


func _ready() -> void:
	_attack_component = skills_controller.projectile_attack
	assert(_attack_component != null and _attack_component.projectile_attack != null, "ProjectileAttack missing in " + name)
	_animation.action_cue_reached.connect(_on_action_cue_reached)
	_animation.action_finished.connect(_on_action_ended)
	_animation.action_interrupted.connect(_on_action_ended)
	skills_controller.movement_controller.jumped.connect(_cancel_cast)
	skills_controller.movement_controller.in_air.connect(_cancel_cast)
	skills_controller.entity.health.damaged.connect(_cancel_cast.unbind(1))
	skills_controller.input_enabled_changed.connect(_on_input_enabled_changed)
	is_available = _can_activate()


func process_input() -> void:
	if Input.is_action_just_pressed(definition.input_action) and _can_activate():
		_animation.set_airborne(false)
		_cast_pending = _animation.request_action(AnimKeys.MAGIC)
	is_available = _can_activate()


func _can_activate() -> bool:
	return not _cast_pending and not _is_on_cooldown() and _can_cast_while_controlled() and _animation.can_start_exclusive_action()


func _can_cast_while_controlled() -> bool:
	var entity: PlayerEntity = skills_controller.entity
	return (
		skills_controller.is_physics_processing() and entity.is_physics_processing() and entity.is_on_floor()
		and skills_controller.movement_controller.allows_movement_input() and not skills_controller.is_sliding
	)


func _is_on_cooldown() -> bool:
	return _cooldown_timer != null and _cooldown_timer.time_left > 0.0


func _on_action_cue_reached(action_id: StringName) -> void:
	if action_id != AnimKeys.MAGIC or not _cast_pending:
		return
	_cast_pending = false
	if is_queued_for_deletion() or not _can_cast_while_controlled():
		return

	var entity: PlayerEntity = skills_controller.entity
	var cooldown: float = _attack_component.projectile_attack.rate
	_cooldown_timer = get_tree().create_timer(cooldown, false)
	_cooldown_timer.timeout.connect(_on_cooldown_finished)
	_attack_component.fire_direction(-skills_controller.camera.global_basis.z.normalized(), entity)
	cooldown_started.emit(cooldown)
	entity.magic_casted.emit()


func _on_action_ended(action_id: StringName) -> void:
	if action_id == AnimKeys.MAGIC:
		_cast_pending = false


func _on_cooldown_finished() -> void:
	is_available = _can_activate()
	cooldown_finished.emit()


func _on_input_enabled_changed(enabled: bool) -> void:
	if not enabled:
		_cancel_cast()
	is_available = _can_activate()


func _cancel_cast() -> void:
	_animation.abort_action(AnimKeys.MAGIC)
