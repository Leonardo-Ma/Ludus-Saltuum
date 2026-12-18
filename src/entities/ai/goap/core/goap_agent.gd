class_name GoapAgent
extends Node

## This integrates the actor (NPC) with GOAP.

const GOAL_SWITCH_DELAY: float = 0.1
const MIN_REPLAN_DELAY: float = 0.1
const MAX_REPLAN_DELAY: float = 0.25

var _goals: Array[GoapGoal]
var _current_goal: GoapGoal
var _current_plan: Array[GoapAction]
var _current_plan_step: int = 0
var _current_action_started: bool = false

## Memory has actor and blackboard
var _goap_memory: GoapMemory

## Per-entity action planner
var _action_planner: GoapActionPlanner
var _goal_switch_cooldown: float = 0.0
var _replan_cooldown: float = 0.0
var _sorted_goals_cache: Array[GoapGoal] = [] # Cache for performance
# Godot has no per-node tick interval, so frames count down to next tick
var _tick_interval: float = 0.0
# Phase only, never passed as elapsed time
var _time_until_tick: float = 0.0
# Real time since last tick, passed whole to next tick
var _elapsed_since_tick: float = 0.0


## Seconds between ticks, 0 ticks every frame [br]
## Random first phase spreads agents sharing an interval across frames, elapsed time stays real
func set_tick_interval(seconds: float) -> void:
	assert(seconds >= 0.0 and is_finite(seconds), "GoapAgent: invalid tick interval in " + name)
	_tick_interval = seconds
	_time_until_tick = randf() * seconds


## Returns null while no goal is selected
func get_current_goal() -> GoapGoal:
	return _current_goal


## Returns null between actions
func get_current_action() -> GoapAction:
	return _current_plan[_current_plan_step] if _current_action_started else null


func _process(delta: float) -> void:
	_elapsed_since_tick += delta
	_time_until_tick -= delta
	if _time_until_tick > 0.0:
		return
	# Keeps overshoot so period does not stretch with frame time, never schedules past tick
	_time_until_tick = maxf(_time_until_tick + _tick_interval, 0.0)
	var tick_delta: float = _elapsed_since_tick
	_elapsed_since_tick = 0.0
	_tick(tick_delta)


# For every tick, is current goal still highest priority?
# if not request the action planner a new plan for new highest priority
func _tick(delta: float) -> void:
	assert(_goap_memory and _action_planner, "GoapAgent: init() not called in " + name)

	_goal_switch_cooldown -= delta
	_replan_cooldown -= delta

	var blackboard_refreshed: bool = _goap_memory.update_blackboard(delta)
	var blackboard: Dictionary = _goap_memory.get_blackboard()

	if blackboard_refreshed or (_current_plan.is_empty() and _replan_cooldown <= 0.0):
		_evaluate_goals(blackboard)
		if _current_plan.is_empty():
			_replan_cooldown = randf_range(MIN_REPLAN_DELAY, MAX_REPLAN_DELAY)

	if not _current_plan.is_empty():
		_follow_plan(delta, blackboard)


func _evaluate_goals(blackboard: Dictionary) -> void:
	if not _is_current_valid(blackboard):
		_clear_current()

	var best_goal: GoapGoal = _get_best_goal()

	if best_goal == null:
		if _current_goal != null or not _current_plan.is_empty():
			_clear_current()
		return

	var needs_new_plan: bool = false

	if _current_goal == null or _current_plan.is_empty():
		needs_new_plan = true
	elif _goal_switch_cooldown <= 0.0 and best_goal.priority() > _current_goal.priority():
		# Higher priority goal available
		needs_new_plan = true

	if needs_new_plan:
		_try_get_new_plan(blackboard)


func _is_current_valid(blackboard: Dictionary) -> bool:
	# Check current goal
	if _current_goal != null and not _current_goal.is_valid(blackboard):
		return false

	if _current_plan.is_empty():
		return _current_goal == null # Valid if no goal and no plan

	if _current_plan_step < _current_plan.size():
		var current_action: GoapAction = _current_plan[_current_plan_step]
		return _can_continue_action(current_action, blackboard)

	return true


func _try_get_new_plan(blackboard: Dictionary) -> void:
	# Try goals in priority order
	var goals_to_try: Array[GoapGoal] = _get_sorted_goals()

	for potential_goal: GoapGoal in goals_to_try:
		if not potential_goal.is_valid(blackboard):
			continue

		# Don't downgrade goals while current plan is still valid
		if _current_goal != null and not _current_plan.is_empty():
			if potential_goal.priority() <= _current_goal.priority():
				continue

		var new_plan: Array[GoapAction] = _action_planner.get_plan(potential_goal, blackboard)

		if not new_plan.is_empty():
			_exit_current_action()
			_current_goal = potential_goal
			_current_plan = new_plan
			_current_plan_step = 0
			_goal_switch_cooldown = GOAL_SWITCH_DELAY
			return

	if _current_goal == null or not _current_goal.is_valid(blackboard):
		_clear_current()


## Get cached sorted goals (sorted by priority descending)
func _get_sorted_goals() -> Array[GoapGoal]:
	if _sorted_goals_cache.is_empty():
		_sorted_goals_cache = _goals.duplicate()
		_sorted_goals_cache.sort_custom(
			func(a: GoapGoal, b: GoapGoal) -> bool:
				return a.priority() > b.priority(),
		)
	return _sorted_goals_cache


## Exits current action and drops plan, replans after replan delay
func abort_plan() -> void:
	_clear_current()


func _clear_current() -> void:
	_exit_current_action()
	_current_goal = null
	_current_plan = []
	_current_plan_step = 0
	_replan_cooldown = randf_range(MIN_REPLAN_DELAY, MAX_REPLAN_DELAY)


func _exit_current_action() -> void:
	if _current_action_started:
		_current_action_started = false
		_current_plan[_current_plan_step].exit(_goap_memory.get_actor())


func init(actor: Node, goals: Array[GoapGoal], goap_memory: GoapMemory, actions: Array[GoapAction]) -> void:
	assert(actor != null, "GoapAgent: actor missing in " + name)
	assert(goap_memory != null, "GoapAgent: memory missing for agent: " + actor.name)
	assert(not actions.is_empty(), "GoapAgent: No actions provided for agent: " + actor.name)
	assert(not goals.is_empty(), "GoapAgent: No goals provided for agent: " + actor.name)

	_goap_memory = goap_memory
	_goap_memory.init(actor)
	_goals = goals
	_assert_blackboard_keys(goals, actions, actor.name)

	_action_planner = GoapActionPlanner.new()
	_action_planner.set_actions(actions)
	add_child(_action_planner, false, Node.INTERNAL_MODE_BACK)
	for goal: GoapGoal in goals:
		add_child(goal, false, Node.INTERNAL_MODE_BACK)
	for action: GoapAction in actions:
		add_child(action, false, Node.INTERNAL_MODE_BACK)


func _assert_blackboard_keys(goals: Array[GoapGoal], actions: Array[GoapAction], actor_name: String) -> void:
	var blackboard: Dictionary = _goap_memory.get_blackboard()
	for goal: GoapGoal in goals:
		for key: GoapKeys.Fact in goal.get_desired_state():
			assert(
				blackboard.has(key),
				"GoapAgent: goal %s uses unknown key '%s' in %s" % [goal.get_custom_class_name(), GoapKeys.describe(key), actor_name],
			)
	for action: GoapAction in actions:
		for key: GoapKeys.Fact in action.get_preconditions():
			assert(
				blackboard.has(key),
				"GoapAgent: action %s precondition unknown key '%s' in %s" % [action.get_custom_class_name(), GoapKeys.describe(key), actor_name],
			)
		for key: GoapKeys.Fact in action.get_effects():
			assert(
				blackboard.has(key),
				"GoapAgent: action %s effect unknown key '%s' in %s" % [action.get_custom_class_name(), GoapKeys.describe(key), actor_name],
			)


func _get_best_goal() -> GoapGoal:
	var highest_priority: GoapGoal = null
	var highest_value: float = -INF
	var blackboard: Dictionary = _goap_memory.get_blackboard()

	for goal: GoapGoal in _goals:
		if goal.is_valid(blackboard):
			var priority: float = goal.priority()
			if priority > highest_value:
				highest_priority = goal
				highest_value = priority

	return highest_priority


func _can_continue_action(action: GoapAction, blackboard: Dictionary) -> bool:
	if _current_action_started:
		return action.is_valid(blackboard)
	return action.can_start(blackboard)


func _follow_plan(delta: float, blackboard: Dictionary) -> void:
	if _current_plan_step >= _current_plan.size():
		_clear_current()
		return

	var current_action: GoapAction = _current_plan[_current_plan_step]
	assert(current_action, "GoapAgent: null action in plan in " + name)

	if not _can_continue_action(current_action, blackboard):
		_clear_current()
		_try_get_new_plan(blackboard)
		return

	_current_action_started = true
	var is_step_complete: bool = current_action.perform(_goap_memory.get_actor(), delta, blackboard)

	if is_step_complete:
		if _current_plan_step < _current_plan.size() - 1:
			_exit_current_action()
			_current_plan_step += 1
			_goap_memory.force_refresh_blackboard()
		else:
			_clear_current()
