@tool
extends EditorScript

## Used to fix animation library scale factor instead of reimporting original asset and re exporting library


func _run() -> void:
	const SCALE_FACTOR: float = 0.5
	const LIBRARY_PATHS: Array[String] = [
		"res://src/entities/animation/libraries/magic.res",
		"res://src/entities/animation/libraries/movement.res",
		"res://src/entities/animation/libraries/movement_advanced.res",
	]

	for lib_path: String in LIBRARY_PATHS:
		var library: AnimationLibrary = ResourceLoader.load(lib_path) as AnimationLibrary
		assert(library != null, "Failed to load AnimationLibrary: %s" % lib_path)

		for anim_name: StringName in library.get_animation_list():
			var anim: Animation = library.get_animation(anim_name)
			for track_idx: int in range(anim.get_track_count()):
				if anim.track_get_type(track_idx) != Animation.TYPE_POSITION_3D:
					continue
				for key_idx: int in range(anim.track_get_key_count(track_idx)):
					var pos: Vector3 = anim.track_get_key_value(track_idx, key_idx)
					anim.track_set_key_value(track_idx, key_idx, pos * SCALE_FACTOR)

		var err: Error = ResourceSaver.save(library, lib_path)
		assert(err == OK, "Failed to save scaled library: %s" % lib_path)
		print("Scaled position tracks by %.2f in %s" % [SCALE_FACTOR, lib_path])
