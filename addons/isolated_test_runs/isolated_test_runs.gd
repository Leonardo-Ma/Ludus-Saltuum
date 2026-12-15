@tool
extends EditorPlugin

## Plays playground from editor through isolated startup profile
## Startup script replaces user:// and disables online services before autoloads start
## Other scenes keep their normal launch arguments

const STARTUP_PROFILE: GDScript = preload("uid://baur6778081r4") # startup_test_profile.gd
## Named profile keeps saves and settings between editor runs
const PLAYGROUND_PROFILE: String = "editor"


func _run_scene(scene: String, args: PackedStringArray) -> PackedStringArray:
	if ResourceUID.ensure_path(scene) != STARTUP_PROFILE.PLAYGROUND_SCENE:
		return args
	# Godot opens its log before the startup script changes user://
	var profile_directory: String = OS.get_data_dir().path_join(STARTUP_PROFILE.playground_directory(PLAYGROUND_PROFILE, true))
	var log_path: String = profile_directory.path_join("logs/godot.log")
	return args + PackedStringArray(["--log-file", log_path, "--script", STARTUP_PROFILE.resource_path, "--", "playground", PLAYGROUND_PROFILE])
