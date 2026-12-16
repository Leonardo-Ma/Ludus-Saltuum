class_name AmbushEncounter
extends Node

## Traps controlled body inside arena: entry portals seal on arrival, reward portals open once every enemy falls or unlock timer ends [br]
## Seal and timeout are runtime only, cleared state derives from enemy health so saved kills reopen reward portals on load

@export var trigger_area: Area3D
## Disabled for good on first arrival
@export var sealed_portals: Array[Portal] = []
## Closed while any enemy is alive, unless unlock timer already ended
@export var reward_portals: Array[Portal] = []
@export var enemies: Array[AggressiveEntity] = []
## One-shot, starts on first arrival, opens reward portals for good even with enemies alive
@export var unlock_timer: Timer

## Defeated enemies leave before generated ones free themselves after death animation
var _alive_enemies: Array[AggressiveEntity] = []
var _is_sealed: bool = false
var _is_timed_out: bool = false


func _ready() -> void:
	assert(not sealed_portals.is_empty() and not sealed_portals.has(null), "Sealed portals missing in " + name)
	assert(not reward_portals.is_empty() and not reward_portals.has(null), "Reward portals missing in " + name)
	assert(not enemies.is_empty() and not enemies.has(null), "Enemies missing in " + name)

	trigger_area.body_entered.connect(_on_trigger_area_body_entered)
	unlock_timer.timeout.connect(_on_unlock_timer_timeout)
	# Enemies expose health and restore saved state in own _ready, sibling order is not guaranteed
	_bind_enemies.call_deferred()


#region Entry seal
## Later arrivals must not restart unlock timer
func _on_trigger_area_body_entered(body: Node3D) -> void:
	if _is_sealed or not body.is_in_group(Groups.CONTROLLED):
		return
	_is_sealed = true
	for portal: Portal in sealed_portals:
		portal.set_disabled(true)
	unlock_timer.start()
#endregion


#region Reward portals
func _bind_enemies() -> void:
	for enemy: AggressiveEntity in enemies:
		enemy.health.health_changed.connect(_on_enemy_health_changed.bind(enemy))
		_track_enemy(enemy, enemy.health.current_health)
	_refresh_reward_portals()


func _on_enemy_health_changed(new_health: int, enemy: AggressiveEntity) -> void:
	_track_enemy(enemy, new_health)
	_refresh_reward_portals()


## Revive on world reset restores health, so enemy can return to alive set
func _track_enemy(enemy: AggressiveEntity, current_health: int) -> void:
	if current_health <= 0:
		_alive_enemies.erase(enemy)
	elif not _alive_enemies.has(enemy):
		_alive_enemies.append(enemy)


func _on_unlock_timer_timeout() -> void:
	_is_timed_out = true
	_refresh_reward_portals()


func _refresh_reward_portals() -> void:
	var is_open: bool = _is_timed_out or _alive_enemies.is_empty()
	for portal: Portal in reward_portals:
		portal.set_disabled(not is_open)
#endregion
