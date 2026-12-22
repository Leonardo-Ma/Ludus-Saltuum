@tool
class_name Portal
extends Area3D

## Teleports player between linked portals after crossing portal plane
## Uses a plane-based detection system and handles cooldowns to prevent teleport loops

const TELEPORT_SOUNDS: Array[AudioStream] = [
	preload("uid://kw3i7ckrkmv8"), # teleport.wav
]
@export var linked_portal: Portal
@export var cooldown_duration_seconds: float = 3.0

@export var portal_vfx: VFXPortalController

# TODO Remove auxiliary variable
var _portal_color: Color = Color("#4db2ff23")

@export var portal_color: Color:
	get:
		return _portal_color
	set(value):
		_portal_color = value
		if Engine.is_editor_hint() and portal_vfx:
			# This only works because meshes > geometry > material override > resource > Local to scene = true
			portal_vfx.set_portal_param("primary_color", value)

			if linked_portal:
				linked_portal.portal_vfx.set_portal_param("primary_color", value)

var is_disabled: bool = false

## Tracks players inside the portal and their last side of the portal plane (positive/negative) [br]
## Filtered on enter only, body may leave Groups.CONTROLLED while inside (entering vehicle)
var _tracked_players: Dictionary[Node3D, float] = { }
## Prevents rapid back-and-forth teleportation, keyed by body instance ID so freed bodies stay safe [br]
## Values are GameplayClock times when body may teleport again
var _cooldown_ends: Dictionary[int, float] = { }
var _vfx_open: bool = true


# TODO Decouple tool logic from teleport logic
func _ready() -> void:
	assert(portal_vfx, "Portal vfx must be assigned for " + name)
	if Engine.is_editor_hint():
		return

	portal_vfx.set_portal_param("primary_color", portal_color)

	# TODO Change the tool aspect to automatically link the other portal
	# Unlinked portal stays inert, release builds strip asserts so crossing would dereference null
	if linked_portal == null:
		push_error("Linked portal missing in " + name)
		set_physics_process(false)
		return

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	set_physics_process(true)


# Re-entered portal (pooled chunk) must not keep sides of bodies that left while outside tree
func _exit_tree() -> void:
	_tracked_players.clear()


func _physics_process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return

	_expire_cooldowns()
	if _tracked_players.is_empty() or is_disabled:
		return

	# Cache the players array to avoid repeated .keys() calls
	var players: Array[Node3D] = _tracked_players.keys()

	for player: Node3D in players:
		if not is_instance_valid(player):
			_tracked_players.erase(player)
			continue

		var previous_side: float = _tracked_players[player]
		var current_side: float = _portal_side(player.global_position)
		_tracked_players[player] = current_side

		# Only front to back crossing teleports, entering from front alone does not
		if previous_side > 0.0 and current_side <= 0.0 and not is_on_cooldown(player) and not linked_portal.is_disabled:
			_teleport(player)


func _teleport(player: Node3D) -> void:
	_tracked_players.erase(player)
	start_cooldown(player)
	linked_portal.start_cooldown(player)

	AudioManager.play_sound(TELEPORT_SOUNDS.pick_random(), AudioManager.SoundBus.SFX, linked_portal.global_position)
	PerceptionEvents.emit_noise(linked_portal.global_position)

	var player_portal_controller: PortalController = player.get_node(^"%PortalController")
	player_portal_controller.begin_portal_transition(linked_portal, player)


func _on_body_entered(body: Node3D) -> void:
	if Engine.is_editor_hint():
		return
	if not body.is_in_group(Groups.CONTROLLED) or body.is_in_group(Groups.ENEMIES) or is_disabled or is_on_cooldown(body):
		return

	_tracked_players[body] = _portal_side(body.global_position)


func _on_body_exited(body: Node3D) -> void:
	if Engine.is_editor_hint():
		return

	_tracked_players.erase(body)


## What side the portal is on
## Positive = front (entry side), Negative = back (exit side)
func _portal_side(world_position: Vector3) -> float:
	return global_transform.basis.z.dot(world_position - global_position)


## Public method to toggle the portal's disabled state
func set_disabled(value: bool) -> void:
	is_disabled = value
	_refresh_vfx()


#region Cooldown
## Blocks body from using this portal for cooldown_duration_seconds, restarts if already cooling down
func start_cooldown(body: Node3D) -> void:
	_cooldown_ends[body.get_instance_id()] = GameplayClock.now() + cooldown_duration_seconds
	_refresh_vfx()


func is_on_cooldown(body: Node3D) -> bool:
	var cooldown_end: float = _cooldown_ends.get(body.get_instance_id(), -INF)
	return GameplayClock.now() < cooldown_end


## Drops finished cooldowns so VFX reopens once no body cools down
func _expire_cooldowns() -> void:
	if _cooldown_ends.is_empty():
		return
	var now: float = GameplayClock.now()
	for body_id: int in _cooldown_ends.keys():
		if _cooldown_ends[body_id] <= now:
			_cooldown_ends.erase(body_id)
	_refresh_vfx()


## Closed while manually disabled or any body cools down
func _refresh_vfx() -> void:
	var should_open: bool = not is_disabled and _cooldown_ends.is_empty()
	if should_open == _vfx_open:
		return
	_vfx_open = should_open
	if should_open:
		portal_vfx.open()
	else:
		portal_vfx.close()
#endregion
