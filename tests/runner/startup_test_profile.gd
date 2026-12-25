extends SceneTree

## Configures isolated storage and offline services before test-process autoloads start

const TEST_PROFILE: String = "res://tests/config/override.cfg"
const TEST_SCENE: String = "res://tests/runner/unit_tests.tscn"
const TEST_DATA_DIRECTORY: String = "Ludus Saltuum Test Runs"
const PLAYGROUND_SCENE: String = "res://tests/playground/playground.tscn"
const PLAYGROUND_SMOKE: String = "res://tests/playground/smoke_test.gd"
const PLAYGROUND_DATA_DIRECTORY: String = "Ludus Saltuum Playground"
const SHADER_CACHE_DIRECTORY: String = "shader_cache"

var _scene_path: String = TEST_SCENE
var _run_smoke_test: bool = false


#region Startup profile
## Returns profile directory relative to OS.get_data_dir()
static func playground_directory(profile_name: String, named_profile: bool) -> String:
	return PLAYGROUND_DATA_DIRECTORY.path_join("named-" + profile_name if named_profile else profile_name)


func _init() -> void:
	var arguments: PackedStringArray = OS.get_cmdline_user_args()
	var profile: ConfigFile = ConfigFile.new()
	if arguments.is_empty() or profile.load(TEST_PROFILE) != OK:
		OS.crash("Cannot initialize the isolated startup test profile in " + get_script().resource_path)

	var playground: bool = arguments[0] in ["playground", "playground-smoke"]
	for section: String in profile.get_sections():
		for key: String in profile.get_section_keys(section):
			if playground and section == "display" and DisplayServer.get_name() != "headless":
				continue
			ProjectSettings.set_setting(section.path_join(key), profile.get_value(section, key))

	if playground:
		_configure_playground(arguments)
	elif arguments.size() == 1 and DirAccess.dir_exists_absolute(arguments[0]):
		_configure_test_directory(arguments[0])
	else:
		OS.crash("Pass an existing test data directory or playground [profile] to " + get_script().resource_path)

	if not playground or _run_smoke_test:
		_ignore_physical_gamepads()


func _configure_playground(arguments: PackedStringArray) -> void:
	_scene_path = PLAYGROUND_SCENE
	_run_smoke_test = arguments[0] == "playground-smoke"
	if arguments.size() > 2 or (_run_smoke_test and (arguments.size() != 1 or DisplayServer.get_name() != "headless")):
		OS.crash("Pass playground [profile] or use --headless with playground-smoke")

	var named_profile: bool = arguments.size() == 2
	var profile_name: String = arguments[1] if named_profile else "fresh-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var valid_name: RegEx = RegEx.create_from_string("^[a-z0-9][a-z0-9_-]{0,47}\\z")
	if valid_name.search(profile_name) == null:
		OS.crash("Use a lowercase playground profile name with 1–48 letters, digits, underscores or hyphens")

	var original_data_path: String = OS.get_user_data_dir()
	var test_root: String = OS.get_data_dir().path_join(PLAYGROUND_DATA_DIRECTORY)
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name", playground_directory(profile_name, named_profile))
	ProjectSettings.set_setting("testing/playground_profile", profile_name)
	_verify_isolation(original_data_path, test_root)
	_mirror_directories(original_data_path.path_join(SHADER_CACHE_DIRECTORY), OS.get_user_data_dir().path_join(SHADER_CACHE_DIRECTORY))


## Renderer creates its cache folders before this script moves user://, so later cache writes need them in new location
func _mirror_directories(source: String, target: String) -> void:
	if not DirAccess.dir_exists_absolute(source):
		return
	var error: Error = DirAccess.make_dir_recursive_absolute(target)
	if error != OK:
		push_error("Cannot create shader cache directory %s (%s)" % [target, error])
		return
	for directory: String in DirAccess.get_directories_at(source):
		_mirror_directories(source.path_join(directory), target.path_join(directory))


func _configure_test_directory(directory: String) -> void:
	var original_data_path: String = OS.get_user_data_dir()
	var test_root: String = directory
	OS.set_environment("XDG_DATA_HOME", test_root)
	if not OS.get_user_data_dir().begins_with(test_root + "/"):
		test_root = OS.get_data_dir().path_join(TEST_DATA_DIRECTORY)
		ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
		ProjectSettings.set_setting("application/config/custom_user_dir_name", TEST_DATA_DIRECTORY.path_join(directory.get_file()))

	_verify_isolation(original_data_path, test_root)


## Headless process still reads gamepads, so controller held in game running beside tests would reach suites [br]
## Events sent through Input.parse_input_event are not affected
func _ignore_physical_gamepads() -> void:
	Input.ignore_joypad_on_unfocused_application = true
	# Headless process has no window to lose focus, Input learns it only from this notification
	notification(NOTIFICATION_APPLICATION_FOCUS_OUT)


func _verify_isolation(original_data_path: String, test_root: String) -> void:
	var test_data_path: String = OS.get_user_data_dir()
	if (
		test_data_path == original_data_path or not test_data_path.begins_with(test_root + "/")
		or ProjectSettings.globalize_path("user://").trim_suffix("/") != test_data_path or DirAccess.make_dir_recursive_absolute(test_data_path) != OK
	):
		OS.crash("Cannot isolate startup test data in " + get_script().resource_path)
	OS.set_environment("LUDUS_TEST_DATA_DIR", test_root)
#endregion


func _initialize() -> void:
	if _run_smoke_test:
		var smoke_script: GDScript = load(PLAYGROUND_SMOKE)
		var smoke_test: Node = smoke_script.new()
		root.add_child(smoke_test)
	var error: Error = change_scene_to_file(_scene_path)
	if error != OK:
		push_error("Cannot open startup test scene %s (%s)" % [_scene_path, error])
		quit(1)
