class_name NPCBrainController
extends Node

## Builds and owns GoapAgent from configured goals, memory and actions

var goap_agent: GoapAgent

var _actor: NPCEntity
var _memory: GoapMemory
var _goals: Array[GoapGoal]
var _actions: Array[GoapAction]


## Supplies configured actions before this controller enters tree
func setup(actor: NPCEntity, memory: GoapMemory, goals: Array[GoapGoal], actions: Array[GoapAction]) -> void:
	_actor = actor
	_memory = memory
	_goals = goals
	_actions = actions


func _ready() -> void:
	assert(_actor, "Actor missing in " + name)

	goap_agent = GoapAgent.new()
	goap_agent.name = _actor.name

	goap_agent.init(_actor, _goals, _memory, _actions)
	add_child(goap_agent)


func set_active(active: bool) -> void:
	goap_agent.set_process(active)


## Exits current action and drops plan
func interrupt() -> void:
	goap_agent.abort_plan()
