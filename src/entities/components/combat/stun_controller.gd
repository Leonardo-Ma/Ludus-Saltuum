class_name StunController
extends Node

## Tracks STUN tag of its entity statuses and clears it when entity is disabled or revived [br]
## Owner reacts to stun_changed, stun application belongs to status sources (parried attacks...)

## Emitted once per change, any STUN-tagged status counts
signal stun_changed(stunned: bool)

## Last state reported through stun_changed
var _reported_stunned: bool

@onready var _status: StatusManager = %StatusManager
@onready var _lifecycle: EntityLifecycleController = %EntityLifecycleController


func _ready() -> void:
	_status.statuses_changed.connect(_on_statuses_changed)
	_lifecycle.disabling.connect(_clear_stun)
	_lifecycle.reviving.connect(_clear_stun)
	# Startup statuses may be applied before this connection, nothing runs yet to cancel
	_reported_stunned = is_stunned()


## Live tag query, may turn true before stun_changed while an outer status mutation is still running
func is_stunned() -> bool:
	return _status.has_status_tag(StatusEffect.Tag.STUN)


## Reacts once per outermost status mutation
func _on_statuses_changed() -> void:
	var stunned: bool = is_stunned()
	if stunned == _reported_stunned:
		return
	_reported_stunned = stunned
	stun_changed.emit(stunned)


func _clear_stun() -> void:
	_status.remove_statuses_with_tags([StatusEffect.Tag.STUN], StatusEffect.RemovalReason.CLEARED)
