extends Label3D

## Displays health and active GOAP state above enemy in debug builds

@onready var _enemy: NPCEntity = owner
@onready var _animation_controller: AnimationController = %AnimationController


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return


func _process(_delta: float) -> void:
	if not self.visible:
		return

	var agent: GoapAgent = _enemy.goap_agent
	if agent == null:
		text = ""
		return

	var is_damaged: String = "Not damaged"

	if _animation_controller.is_action_running(AnimKeys.Action.HIT):
		is_damaged = "damaged"
	var label_text: String = is_damaged + " \n "
	label_text += str(_enemy.health.current_health) + "\n"

	label_text += "GOAP:\n"
	#for values in _enemy.goap_controller.get_blackboard().values():
	#label_text += str(values) + "\n"
	label_text += "Current goal: "
	var goal: GoapGoal = agent.get_current_goal()
	if goal:
		label_text += goal.get_custom_class_name()

	var action: GoapAction = agent.get_current_action()
	if action:
		label_text += "\nCurrent action: " + action.get_custom_class_name()

	self.text = label_text
