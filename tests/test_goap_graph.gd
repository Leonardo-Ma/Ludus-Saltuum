extends ProjectTest

## Verifies debug graph lists every goal and action without leaking inspected elements

const GRAPH: PackedScene = preload("uid://d02ba53y4brge") # goap_graph_builder.tscn


func run_tests() -> void:
	var graph: GoapGraphBuilder = GRAPH.instantiate()
	add_child(graph)
	graph._update_timer.stop()
	_assert_complete(graph)

	await get_tree().process_frame
	var orphans: int = roundi(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for rebuild: int in 2:
		graph._rebuild_graph()
		_assert_complete(graph)
		await get_tree().process_frame
	assert(roundi(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "Rebuild leaked nodes in " + name)
	graph.free()
	print("GOAP graph test completed")


func _assert_complete(graph: GoapGraphBuilder) -> void:
	var expected: int = _count_scripts(GoapGraphBuilder.GOALS_DIRECTORY) + _count_scripts(GoapGraphBuilder.ACTIONS_DIRECTORY)
	var shown: int = 0
	for child: Node in graph.get_children():
		if child is GraphNode:
			shown += 1
	assert(shown == expected, "Graph shows %d of %d elements in %s" % [shown, expected, name])
	assert(not graph.get_connection_list().is_empty(), "No action connects to goal in " + name)


func _count_scripts(directory: String) -> int:
	var count: int = 0
	for file_name: String in DirAccess.get_files_at(directory):
		if file_name.ends_with(".gd"):
			count += 1
	return count
