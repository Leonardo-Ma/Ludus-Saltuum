class_name ThreatZone
extends Area3D

## Announces strike over area it will land on, from windup or launch until strike is spent [br]
## Lets defenders react before contact (guard, dodge...)

## Emitted once when announced strike is spent, interrupted or leaves tree
signal ended

## Disabled while idle, enabled while strike is announced [br]
## Must cover every strike it announces plus margin, so defenders closing in are warned before contact
@export var shape: CollisionShape3D
## Hitbox delivering announced strike, supplies attribution
@export var hitbox: Hitbox
## World layers stopping strike before it lands, none when strike reaches through them
@export_flags_3d_physics var blocking_mask: int = 0

var _attack: Attack
var _path_result: PhysicsIntersectRayResult3D = PhysicsIntersectRayResult3D.new()


func _ready() -> void:
	assert(collision_layer == 65536, name + " must be in layer 17") # It's in bits
	assert(collision_mask == 0 and not monitoring, name + " must not monitor")
	assert(shape and shape.disabled and hitbox, "Disabled shape or hitbox missing in " + name)


func _exit_tree() -> void:
	end()


## Defenders query attack delivery target filter, so filter must have no side effects [br]
## Each strike must end before next one starts
func start(attack: Attack) -> void:
	assert(attack.delivery, "Announced attack lacks delivery in " + name)
	assert(not _attack, "Previous strike still announced in " + name)
	_attack = attack
	shape.set_deferred(&"disabled", false)


func end() -> void:
	if not _attack:
		return
	_attack = null
	shape.set_deferred(&"disabled", true)
	ended.emit()


## Announced attack, null while idle
func get_attack() -> Attack:
	return _attack


func get_attributed_actor() -> Node3D:
	return hitbox.get_attributed_actor()


## Whether contact carrying [param attack] comes from announced strike
func delivers(attack: Attack) -> bool:
	return _attack != null and hitbox.attack == attack


## Whether world stops announced strike before it comes level with [param target_position]
func is_obstructed(target_position: Vector3) -> bool:
	if blocking_mask == 0:
		return false
	var origin: Vector3 = hitbox.get_contact_position()
	var direction: Vector3 = _attack.delivery.get_impact_direction(target_position)
	var reach: float = (target_position - origin).dot(direction)
	if reach <= 0.0:
		return false
	var path: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + direction * reach, blocking_mask)
	return get_world_3d().direct_space_state.intersect_ray_into(path, _path_result)
