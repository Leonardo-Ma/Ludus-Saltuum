# TODO Also queue_free upon hitting generic world collision
class_name Projectile
extends Area3D

## Moves in a straight line and expires on contact, when its lifetime ends or when level is cleared

const MIN_REFLECTED_LIFETIME: float = 0.75
const LAUNCH_NOISE_LOUDNESS: float = 1.0
## Seconds of flight announced ahead, so defenders get same warning at any speed
const THREAT_LEAD_TIME: float = 0.4

@export var sound_effect: AudioStreamOggVorbis

var _velocity: Vector3 = Vector3.ZERO
var _time_left: float = 0.0
var _return_aim_point: Node3D
var _original_shooter_id: int
var _return_target_groups: Array[String] = []
var _deflector_id: int

@onready var _hitbox: Hitbox = %Hitbox
@onready var _threat_zone: ThreatZone = %ThreatZone


func _ready() -> void:
	assert(collision_layer == 0 and collision_mask == 9, name + " must have no layer and mask world and world objects")

	set_physics_process(false)
	body_entered.connect(_on_body_entered)
	CombatEvents.projectile_cleanup_requested.connect(queue_free)


#region Flight
## Call after add_child and positioning, faces -Z along travel
## Return groups capture shooter affiliation at launch. Without groups, only shooter can be hit on return
func launch(
	projectile_attack: ProjectileAttack,
	new_shooter: Node3D,
	direction: Vector3,
	return_aim_point: Node3D,
	return_target_groups: Array[String],
) -> void:
	direction = direction.normalized()
	_velocity = direction * projectile_attack.projectile_speed
	_time_left = projectile_attack.projectile_lifetime
	_return_aim_point = return_aim_point
	_original_shooter_id = new_shooter.get_instance_id()
	_return_target_groups = return_target_groups.duplicate()
	_deflector_id = 0
	_set_source(new_shooter)
	_arm_delivery(projectile_attack, direction)
	scale = new_shooter.global_basis.get_scale()
	_fit_threat_to_speed()
	_face_travel(direction)

	set_physics_process(true)

	AudioManager.play_sound(sound_effect, AudioManager.SoundBus.SFX, global_position)
	PerceptionEvents.emit_noise(global_position, LAUNCH_NOISE_LOUDNESS, new_shooter)


func _physics_process(delta: float) -> void:
	assert(_hitbox.attack, "Projectile moved before launch in " + name)
	global_position += _velocity * delta
	_time_left -= delta
	if _time_left <= 0.0:
		_hitbox.attack.delivery.can_deflect = false
		queue_free()


func _arm_delivery(attack: Attack, direction: Vector3) -> void:
	var delivered_attack: Attack = attack.with_delivery(HitDelivery.Approach.ALONG_TRAVEL, null, direction)
	var delivery: HitDelivery = delivered_attack.delivery
	delivery.can_deflect = _deflector_id == 0
	if _deflector_id != 0:
		delivery.target_filter = _accepts_reflected_target
	delivery.contact_resolved.connect(_on_contact_resolved)
	_hitbox.attack = delivered_attack
	_threat_zone.start(delivered_attack)


## Stretches threat ahead along -Z, shooter scale must not change warning time
func _fit_threat_to_speed() -> void:
	var capsule: CapsuleShape3D = _threat_zone.shape.shape
	capsule.height = maxf(_velocity.length() * THREAT_LEAD_TIME / scale.z, capsule.radius * 2.0)
	_threat_zone.shape.position.z = -capsule.height * 0.5


func _face_travel(direction: Vector3) -> void:
	if not direction.is_zero_approx():
		var up: Vector3 = Vector3.FORWARD if direction.cross(Vector3.UP).is_zero_approx() else Vector3.UP
		look_at(global_position + direction, up)


# NOTE World contact may arrive before damage contact in the same physics step
func _on_body_entered(body: Node3D) -> void:
	if body is AggressiveEntity and body.hurtbox.monitoring:
		return
	if _hitbox.attack:
		_hitbox.attack.delivery.can_deflect = false
	queue_free()


func _on_source_exiting() -> void:
	_hitbox.source_override = null


func _set_source(source: Node3D) -> void:
	if is_instance_valid(_hitbox.source_override) and _hitbox.source_override.tree_exiting.is_connected(_on_source_exiting):
		_hitbox.source_override.tree_exiting.disconnect(_on_source_exiting)
	_hitbox.source_override = source
	source.tree_exiting.connect(_on_source_exiting, CONNECT_ONE_SHOT)


## Evaded contact keeps flight and attack, overlap does not re-enter so projectile passes through
func _on_contact_resolved(defender: Node3D, result: HitResult) -> void:
	if result and result.outcome == HitResult.Outcome.EVADE:
		return
	var delivered_attack: Attack = _hitbox.attack
	set_physics_process(false)
	_hitbox.attack = null
	_threat_zone.end()
	if result and result.outcome == HitResult.Outcome.PROJECTILE_DEFLECT:
		_deflector_id = defender.get_instance_id()
		_set_source(defender)
		_reflect.call_deferred(delivered_attack)
	else:
		queue_free()
#endregion


#region Reflection
## Reflected fire targets original shooter's faction or only that shooter without a faction
func _accepts_reflected_target(defender: Node3D) -> bool:
	var defender_id: int = defender.get_instance_id()
	if defender_id == _deflector_id:
		return false
	if _return_target_groups.is_empty():
		return defender_id == _original_shooter_id
	for group: String in _return_target_groups:
		if defender.is_in_group(group):
			return true
	return false


func _reflect(delivered_attack: Attack) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var direction: Vector3 = -_velocity.normalized()
	var shooter: Node3D = instance_from_id(_original_shooter_id) if is_instance_id_valid(_original_shooter_id) else null
	if (
		shooter and shooter.is_inside_tree() and not shooter.is_queued_for_deletion() and is_instance_valid(_return_aim_point)
		and _return_aim_point.is_inside_tree() and not _return_aim_point.is_queued_for_deletion()
	):
		var toward_shooter: Vector3 = global_position.direction_to(_return_aim_point.global_position)
		if not toward_shooter.is_zero_approx():
			direction = toward_shooter
	_velocity = direction * _velocity.length()
	_time_left = maxf(_time_left, MIN_REFLECTED_LIFETIME)
	_face_travel(direction)
	_arm_delivery(delivered_attack, direction)
	set_physics_process(true)
#endregion
