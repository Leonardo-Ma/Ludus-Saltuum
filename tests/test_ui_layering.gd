extends ProjectTest

## Guards UI tier order so drawing and GUI input picking keep following tree order

const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const TIER_NODES: Array[NodePath] = [
	^"%HUD",
	^"%Menus",
	^"%ScreenTransitions",
	^"%Popups",
	^"%AchievementToast",
	^"%DebugInterface",
	^"%TextKeyboard",
]
## Back to front siblings inside Gameplay tier
const GAMEPLAY_NODES: Array[NodePath] = [^"%CenterScreenDot", ^"%Overlays", ^"%HUD", ^"%EnvironmentFade"]
## Back to front siblings inside Diagnostics tier
const DIAGNOSTICS_NODES: Array[NodePath] = [^"%DebugInterface", ^"Diagnostics/VersionLabel"]


func run_tests() -> void:
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	_test_tier_order(ui)
	_test_sibling_order(ui, GAMEPLAY_NODES)
	_test_sibling_order(ui, DIAGNOSTICS_NODES)
	_test_no_z_index(ui)
	_test_grayscale_on_top(ui)
	_test_environment_fade_hidden(ui)
	ui.queue_free()
	await get_tree().process_frame


func _test_tier_order(ui: UIView) -> void:
	var previous_index: int = -1
	for path: NodePath in TIER_NODES:
		var tier_index: int = _get_tier_index(ui, ui.get_node(path))
		assert(tier_index > previous_index, "UI tier out of order for " + str(path) + " in " + name)
		previous_index = tier_index


func _test_sibling_order(ui: UIView, paths: Array[NodePath]) -> void:
	var previous: Node = ui.get_node(paths[0])
	for path: NodePath in paths.slice(1):
		var node: Node = ui.get_node(path)
		var is_after_previous: bool = node.get_parent() == previous.get_parent() and node.get_index() > previous.get_index()
		assert(is_after_previous, "UI layer out of order for " + str(path) + " in " + name)
		previous = node


func _test_no_z_index(ui: UIView) -> void:
	for node: Node in ui.find_children("*", "CanvasItem", true, false):
		var item: CanvasItem = node
		assert(item.z_index == 0, "z_index layering on " + str(ui.get_path_to(item)) + " in " + name)


func _test_grayscale_on_top(ui: UIView) -> void:
	var grayscale: CanvasLayer = ui.get_node(^"GrayscaleOverlay")
	assert(grayscale.layer > ui.layer, "Grayscale below UI layer in " + name)
	for node: Node in ui.find_children("*", "CanvasLayer", true, false):
		var canvas_layer: CanvasLayer = node
		if canvas_layer != grayscale:
			assert(canvas_layer.layer < grayscale.layer, "CanvasLayer " + canvas_layer.name + " not below grayscale in " + name)


func _test_environment_fade_hidden(ui: UIView) -> void:
	var fade: EnvironmentFadeOverlay = ui.get_node(^"%EnvironmentFade")
	fade.bind_transition(null)
	assert(not fade.visible and is_zero_approx(fade.modulate.a), "Environment fade visible without coverage in " + name)


## Index of the direct UI child holding node
func _get_tier_index(ui: UIView, node: Node) -> int:
	var tier: Node = node
	while tier.get_parent() != ui:
		tier = tier.get_parent()
	return tier.get_index()
