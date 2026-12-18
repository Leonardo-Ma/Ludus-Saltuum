class_name NPCEntity
extends AggressiveEntity

## Abstract base for GOAP, perception and persistent enemy identity

const TURN_SPEED: float = 10.0
const MIN_TURN_LENGTH_SQUARED: float = 0.001
const MELEE_RANGE_SQUARED: float = 1.44 # 1.2 * 1.2

@export_category("Perception System")
@export var perception_config: PerceptionConfig
@export var target_groups: Array[String] = [Groups.PLAYERS]
@export var debug_perception: bool = false

@export_category("AI System")
## Optional placement override when an EnemyDefinition supplies default AI
@export var ai_config: AIConfig
## Required when an AI configuration includes MeleeAttack
@export var melee_combat_controller: MeleeCombatController

var goap_agent: GoapAgent

var _brain: NPCBrainController

@onready var npc_movement_controller: NPCMovementController = %NPCMovementController
@onready var goap_controller: GoapMemory = %GoapController
@onready var perception_system: PerceptionSystem = %PerceptionSystem
@onready var persistent_state: PersistentState = %PersistentState
@onready var _animation: AnimationController = %AnimationController
@onready var _stun: StunController = %StunController

# TODO Decouple from here, GOAP requires a reference from entity
var projectile_attack_component: ProjectileAttackComponent

## Editor-assigned placement ID saved with scene for runtime use
## Storage keeps it out of Inspector
@export_storage var placement_id: StringName


#region Movement
func _physics_process(delta: float) -> void:
	assert(npc_movement_controller, "NPCMovementController missing in " + name)
	npc_movement_controller.move(delta)

	_turn_toward(npc_movement_controller.get_facing_direction(), delta)

	var horizontal_velocity: Vector3 = npc_movement_controller.get_horizontal_velocity()
	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z
	velocity.y = npc_movement_controller.get_vertical_velocity(delta)

	var external_force: Vector3 = npc_movement_controller.consume_external_force()
	velocity += external_force
	npc_movement_controller.apply_knockback_to_motion(external_force)
	move_and_slide()
	_handle_movement_collisions()
	npc_movement_controller.finish_knockback_step(delta)


## Frame-rate independent yaw toward horizontal [param direction]
func _turn_toward(direction: Vector3, delta: float) -> void:
	direction.y = 0.0
	# Near-vertical directions give unstable yaw
	if direction.length_squared() <= MIN_TURN_LENGTH_SQUARED:
		return
	var target_rotation_y: float = atan2(direction.x, direction.z)
	global_rotation.y = lerp_angle(global_rotation.y, target_rotation_y, 1.0 - exp(-TURN_SPEED * delta))


func _handle_movement_collisions() -> void:
	var route_obstructed: bool = false
	var can_replan: bool = not npc_movement_controller.has_knockback()
	var push_force: float = npc_movement_controller.get_speed() * 0.1
	for index: int in get_slide_collision_count():
		var collision: KinematicCollision3D = get_slide_collision(index)
		_push_rigid_body(collision, push_force)
		if not can_replan or (motion_mode == MOTION_MODE_GROUNDED and collision.get_angle() <= floor_max_angle):
			continue
		if npc_movement_controller.is_route_obstructed_by(collision.get_normal(), collision.get_collider() is CharacterBody3D):
			route_obstructed = true

	if route_obstructed:
		npc_movement_controller.handle_route_obstruction()
#endregion


#region AI and Lifecycle
func _child_ready() -> void:
	assert(ai_config, "GOAP Not properly configured for " + name)
	assert(goap_controller, "GoapController missing for " + name)
	assert(npc_movement_controller, "NPCMovementController missing for " + name)
	assert(perception_system, "Perception system missing for " + name)

	assert(
		projectile_attack_component != null or not ai_config.available_actions.has(MagicAttack),
		"ProjectileAttackComponent must be assigned for MagicAttack action to work for " + name,
	)

	var goals: Array[GoapGoal] = ai_config.create_goals()
	var actions: Array[GoapAction] = ai_config.create_actions()
	for action: GoapAction in actions:
		if action is MeleeAttack:
			assert(melee_combat_controller, "MeleeCombatController required by MeleeAttack in " + name)
			var melee_action: MeleeAttack = action
			melee_action.setup(melee_combat_controller)
		elif action is MagicAttack:
			var magic_action: MagicAttack = action
			magic_action.setup(_animation)
	if melee_combat_controller:
		melee_combat_controller.attack_started.connect(perception_system.report_attack)
		melee_combat_controller.swing_parried.connect(_on_swing_parried)

	_brain = NPCBrainController.new()
	_brain.setup(self, goap_controller, goals, actions)
	add_child(_brain)
	goap_agent = _brain.goap_agent

	hurtbox.hit_received.connect(_on_hit_received)
	hurtbox.hit_resolved.connect(_on_hit_resolved)
	_lifecycle.disabling.connect(npc_movement_controller.clear_knockback)
	_lifecycle.reviving.connect(npc_movement_controller.clear_knockback)

	_stun.stun_changed.connect(_on_stun_changed)
	# Startup statuses may have stunned before this connection
	if _stun.is_stunned():
		_on_stun_changed(true)

	add_to_group(Groups.ENEMIES)
	persistent_state.bind(_restore_state)


func _on_dying() -> void:
	print("Disabling GOAP agent ", goap_agent.name)
	_stop_ai()
	persistent_state.set_value(&"killed", true)
	CombatEvents.enemy_killed.emit(persistent_state.entity_id)


func _on_revived() -> void:
	velocity = Vector3.ZERO
	perception_system.set_scanning_enabled(true)
	_refresh_brain_activity()


func _restore_state(state: Dictionary) -> void:
	if state[&"killed"]:
		_stop_ai()
		_lifecycle.restore_dead()
	else:
		revive()


func _stop_ai() -> void:
	_brain.set_active(false)
	perception_system.set_scanning_enabled(false)
	npc_movement_controller.stop()


func _on_death_complete() -> void:
	if persistent_state.is_generated():
		queue_free()


func _on_hit_received(attacker: Node3D) -> void:
	assert(attacker != null, "Hit source missing in " + name)
	perception_system.report_hit(attacker)


func _on_hit_resolved(result: HitResult) -> void:
	if _lifecycle.is_alive():
		npc_movement_controller.apply_knockback(result.knockback_velocity)
#endregion


#region Stun
# TODO Play dedicated stun animation once rigs provide a clip
func _on_stun_changed(stunned: bool) -> void:
	if stunned:
		# Brain exits its current action first while its state is intact, later calls are idempotent cleanup
		_brain.interrupt()
		npc_movement_controller.stop()
		if melee_combat_controller:
			melee_combat_controller.interrupt_attack()
		_animation.abort_action(AnimKeys.MAGIC)
	_refresh_brain_activity()


## Pushes swinger away from its defender when parry left it stunned
func _on_swing_parried(defender: Node3D, attack: Attack) -> void:
	# Live query, stays current even inside an outer status mutation
	if not _stun.is_stunned():
		return
	var away_from_defender: Vector3 = global_position - defender.global_position
	away_from_defender.y = 0.0
	var push_speed: float = attack.knockback_speed * attack.parried_knockback_ratio
	npc_movement_controller.apply_knockback(away_from_defender.normalized() * push_speed)


## Brain runs only while alive and not stunned
func _refresh_brain_activity() -> void:
	_brain.set_active(_lifecycle.is_alive() and not _stun.is_stunned())
#endregion
