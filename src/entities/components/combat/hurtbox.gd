class_name Hurtbox
extends Area3D

## Detects overlaps on attack contact layer
## Resolves incoming contacts and publishes combat results for this recipient

## Reports applied health loss or a defensive outcome after resolution
## Emitted after any chip damage from the block has been applied
signal hit_resolved(result: HitResult)
## Emitted after eligible contact resolution, with entity responsible for hit
signal hit_received(hit_source: Node3D)

@export var health: HealthComponent

var _defense_resolvers: Array[Callable] = []


func _ready() -> void:
	assert(collision_layer == 0, name + " must not have a layer") # It's in bits
	assert(collision_mask == 32768, name + " must be in mask 16")
	assert(owner is Node3D and health, "3D owner or health missing in " + name)
	area_entered.connect(_on_area_entered)
	health.direct_damage_applied.connect(_on_direct_damage_applied)


#region Defense Resolvers
## Registers resolver for eligible contacts before damage. Runs in registration order until damage is avoided
func add_defense_resolver(resolver: Callable) -> void:
	if resolver.is_valid() and not _defense_resolvers.has(resolver):
		_defense_resolvers.append(resolver)


## Removes resolver from subsequent contacts
func remove_defense_resolver(resolver: Callable) -> void:
	_defense_resolvers.erase(resolver)
#endregion


#region Contact Resolution
func _on_area_entered(area: Area3D) -> void:
	if not area is Hitbox:
		return
	var hitbox: Hitbox = area
	var attack: Attack = hitbox.attack
	if not attack:
		return

	var hit_source: Node3D = hitbox.get_attributed_actor()
	assert(hit_source, "Hit source missing in " + hitbox.name + " at " + name)
	var defender: Node3D = owner
	if defender == hit_source and not attack.hits_caster:
		return
	var delivery: HitDelivery = attack.delivery
	if delivery and not delivery.accepts_target(defender):
		return

	var result: HitResult
	if health.can_take_damage(attack):
		result = _resolve_contact(attack, hit_source, hitbox.get_contact_position(), defender.global_position)

	if delivery:
		delivery.contact_resolved.emit(defender, result)
	if result:
		hit_resolved.emit(result)
		hit_received.emit(hit_source)


func _resolve_contact(attack: Attack, hit_source: Node3D, contact_position: Vector3, target_position: Vector3) -> HitResult:
	var context: HitContext = HitContext.new(attack)
	for resolver: Callable in _defense_resolvers.duplicate():
		if resolver.is_valid():
			resolver.call(context)
			if not context.applies_damage:
				break
		else:
			_defense_resolvers.erase(resolver)

	var health_lost: int = 0
	if context.applies_damage:
		health_lost = health.apply_damage(attack, context.damage, hit_source)
	var definition: Attack = attack.get_definition()
	var knockback_velocity: Vector3 = Vector3.ZERO
	if (
		context.outcome == HitResult.Outcome.HIT and health_lost > 0
		and health.current_health > 0 and attack.delivery and definition.knockback_speed > 0.0
	):
		knockback_velocity = attack.delivery.get_knockback_velocity(target_position)
	var impact_position: Vector3 = CollisionShapeSurface.get_closest_point(_get_shape_node(), contact_position)
	var impact_direction: Vector3 = Vector3.ZERO
	if attack.delivery:
		impact_direction = attack.delivery.get_impact_direction(target_position)
	return HitResult.new(definition, context.outcome, health_lost, knockback_velocity, impact_position, impact_direction)


func _on_direct_damage_applied(attack: Attack, health_lost: int) -> void:
	hit_resolved.emit(HitResult.new(attack, HitResult.Outcome.HIT, health_lost, Vector3.ZERO, _get_center()))


## World-space center of first shape, impact point for direct damage without contact
func _get_center() -> Vector3:
	return _get_shape_node().global_position


func _get_shape_node() -> CollisionShape3D:
	return shape_owner_get_owner(get_shape_owners()[0])
#endregion
