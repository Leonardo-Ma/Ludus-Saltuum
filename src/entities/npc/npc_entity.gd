@abstract class_name NPCEntity
extends AggressiveEntity

## Abstract base for GOAP, perception and persistent enemy identity [br]
## Stats come only from subclass EnemyDefinition, applied before components are ready

const TURN_SPEED: float = 10.0
const MIN_TURN_LENGTH_SQUARED: float = 0.001
const MELEE_RANGE_SQUARED: float = 1.44 # 1.2 * 1.2

@export_category("Perception System")
## Optional placement override of EnemyDefinition perception
@export var perception_config_override: PerceptionConfig
# TODO Replace with Array[Faction] enum export, group strings typed in inspector fail silently
@export var target_groups: Array[String] = [Groups.PLAYERS]
@export var debug_perception: bool = false

@export_category("AI System")
## Optional placement override of EnemyDefinition AI
@export var ai_config_override: AIConfig
## Required when an AI configuration includes MeleeAttack
@export var melee_combat_controller: MeleeCombatController
## Optional simulation level of detail, entity always runs FULL without it
@export var ai_lod: AILODComponent

## Resolved from placement override or EnemyDefinition when entering tree
var ai_config: AIConfig
## Resolved from placement override or EnemyDefinition when entering tree
var perception_config: PerceptionConfig
var goap_agent: GoapAgent

var _brain: NPCBrainController
var _dormant: bool = false
# Restored on wake, keeps any mode set before dormancy
var _awake_process_mode: Node.ProcessMode = Node.PROCESS_MODE_INHERIT

@onready var npc_movement_controller: NPCMovementController = %MovementComponent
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


#region Definition
func _enter_tree() -> void:
	if Engine.is_editor_hint():
		_editor_enter_tree()
	# Re-entering tree keeps stats already applied
	elif goap_agent == null:
		_apply_definition()


## Subclass returns its typed definition export
@abstract func _get_definition() -> EnemyDefinition


## Virtual, applies subclass-only definition data after shared stats
func _child_apply_definition() -> void:
	pass


## Virtual, editor-only setup on entering tree for @tool subclasses
func _editor_enter_tree() -> void:
	pass


## Called by subclass definition setters
func _assert_definition_assignable() -> void:
	assert(Engine.is_editor_hint() or (not is_inside_tree() and goap_agent == null), "Assign EnemyDefinition before adding " + name + " to tree")


func _apply_definition() -> void:
	var enemy_definition: EnemyDefinition = _get_definition()
	assert(enemy_definition, "EnemyDefinition missing in " + name)
	assert(enemy_definition.ai_config, "AIConfig missing in " + name)
	assert(enemy_definition.health and enemy_definition.movement and enemy_definition.attack, "Enemy stats missing in " + name)

	var health_component: HealthComponent = %HealthComponent
	var movement_component: MovementComponent = %MovementComponent
	var melee: AttackComponent = %AttackComponent
	# Inspector values on these exports would be silently replaced below
	assert(
		health_component.health == null and movement_component.movement == null and melee.attack == null,
		"Component stats must come from EnemyDefinition, clear them in " + name,
	)

	ai_config = ai_config_override if ai_config_override else enemy_definition.ai_config
	perception_config = perception_config_override if perception_config_override else enemy_definition.perception_config
	assert(perception_config, "PerceptionConfig missing in " + name)
	health_component.health = enemy_definition.health.duplicate()
	movement_component.movement = enemy_definition.movement.duplicate()
	melee.attack = enemy_definition.attack.duplicate()
	_child_apply_definition()
#endregion


#region Movement
func _physics_process(delta: float) -> void:
	assert(npc_movement_controller, "NPCMovementController missing in " + name)
	npc_movement_controller.move(delta)

	_turn_toward(npc_movement_controller.get_facing_direction(), delta)

	var horizontal_velocity: Vector3 = npc_movement_controller.get_horizontal_velocity()
	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z
	velocity.y = npc_movement_controller.get_vertical_velocity(delta)

	var external_velocity: Vector3 = npc_movement_controller.consume_external_velocity()
	velocity += external_velocity
	npc_movement_controller.apply_knockback_to_motion(external_velocity)
	npc_movement_controller.slide_body()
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
			var cast: CastController = %CastController
			magic_action.setup(cast, self)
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

	if ai_lod:
		_setup_ai_lod()

	add_to_group(Groups.ENEMIES)
	persistent_state.bind(_restore_state)


func _on_dying() -> void:
	print("Disabling GOAP agent ", goap_agent.name)
	_stop_ai()
	persistent_state.set_value(&"killed", true)
	CombatEvents.enemy_killed.emit(persistent_state.entity_id, health.get_killer(), _get_definition().gold_reward)


func _on_revived() -> void:
	velocity = Vector3.ZERO
	perception_system.set_scanning_enabled(true)
	_refresh_brain_activity()
	_set_ai_lod_evaluated(true)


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
	# Death sequence must finish, frozen mid-death would trap corpse until observed
	# Corpses have no AI to rate and would take FULL budget from living subjects, revive rates again
	_set_ai_lod_evaluated(false)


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
		_interrupt_activity()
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


## Stops plan, route and any attack, cast or guard in progress
func _interrupt_activity() -> void:
	# Brain exits its current action first while its state is intact, later calls are idempotent cleanup
	_brain.interrupt()
	npc_movement_controller.stop()
	if melee_combat_controller:
		melee_combat_controller.interrupt_attack()
	_animation.abort_action(AnimKeys.Action.MAGIC)
	_animation.abort_action(AnimKeys.Action.GUARD)
#endregion


#region AI LOD
func _setup_ai_lod() -> void:
	# Seeing or shooting a player at reduced rate would silently degrade combat
	var engagement_range: float = perception_system.get_visual_range()
	if projectile_attack_component and projectile_attack_component.projectile_attack:
		engagement_range = maxf(engagement_range, projectile_attack_component.projectile_attack.max_range)
	assert(ai_lod.covers_radius(engagement_range), "AILODComponent FULL band below engagement range in " + name)

	# Dormant bodies and areas stay in physics space: still solid and hittable, no exit and enter churn on overlapping areas
	var collision_objects: Array[CollisionObject3D] = [self, hitbox, hurtbox]
	for collision_object: CollisionObject3D in collision_objects:
		collision_object.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE

	# Contacts wake before resolution, so defense reads statuses caught up instead of expired ones frozen while dormant (evasion...)
	hurtbox.contact_resolving.connect(ai_lod.wake)
	# Any resolved hit wakes (blocked, parried, direct damage...), not only health loss
	hurtbox.hit_resolved.connect(ai_lod.wake.unbind(1))
	# Target in sight keeps combat ahead in FULL budget
	perception_system.perception_updated.connect(ai_lod.wake.unbind(1))
	ai_lod.tier_changed.connect(_on_ai_lod_tier_changed)
	ai_lod.set_evaluated(true)


func _set_ai_lod_evaluated(evaluated: bool) -> void:
	if ai_lod:
		ai_lod.set_evaluated(evaluated)


## DORMANT freezes whole entity natively, collision stays active [br]
## While DORMANT AI LOD owns root process_mode, independent of process flags owned by lifecycle and stun
func _on_ai_lod_tier_changed(tier: AILODComponent.Tier) -> void:
	if tier == AILODComponent.Tier.DORMANT:
		_interrupt_activity()
		# Interrupt handlers may have woken entity or stopped rating meanwhile
		if ai_lod.get_tier() != AILODComponent.Tier.DORMANT:
			return
		_dormant = true
		_awake_process_mode = process_mode
		process_mode = Node.PROCESS_MODE_DISABLED
		return

	if _dormant:
		_dormant = false
		# Wind keeps blowing on frozen body
		npc_movement_controller.discard_external_motion()
		process_mode = _awake_process_mode
	var reduced: bool = tier == AILODComponent.Tier.REDUCED
	_brain.set_tick_interval(ai_lod.config.reduced_tick_interval if reduced else 0.0)
	perception_system.set_scan_interval_scale(ai_lod.config.reduced_scan_interval_scale if reduced else 1.0)
#endregion
