@tool
extends EditorPlugin

## Plays playground from editor through isolated startup profile
## Runs isolated startup tests beside editor main scene runs, so shipped scenes never reference tests/
## Startup script replaces user:// and disables online services before autoloads start
## Other scenes keep their normal launch arguments

const STARTUP_PROFILE: GDScript = preload("uid://baur6778081r4") # startup_test_profile.gd
const TEST_RUNNER: GDScript = preload("uid://cntfnfgw6oknr") # test_runner.gd
## Named profile keeps saves and settings between editor runs
const PLAYGROUND_PROFILE: String = "editor"
## Per-developer toggle in Editor Settings
const RUN_TESTS_SETTING: String = "isolated_test_runs/run_tests_on_startup"
const MAX_FAILURE_OUTPUT_LENGTH: int = 2000
const PROCESS_POLL_INTERVAL_SECONDS: float = 0.1

var _test_pid: int = -1


func _enter_tree() -> void:
	var settings: EditorSettings = EditorInterface.get_editor_settings()
	if not settings.has_setting(RUN_TESTS_SETTING):
		settings.set_setting(RUN_TESTS_SETTING, true)
	settings.set_initial_value(RUN_TESTS_SETTING, true, false)


func _exit_tree() -> void:
	_stop_startup_tests()


func _run_scene(scene: String, args: PackedStringArray) -> PackedStringArray:
	_stop_startup_tests()
	var scene_path: String = ResourceUID.ensure_path(scene)
	if scene_path == ResourceUID.ensure_path(ProjectSettings.get_setting("application/run/main_scene")):
		if EditorInterface.get_editor_settings().get_setting(RUN_TESTS_SETTING):
			_run_startup_tests()
		return args
	if scene_path != STARTUP_PROFILE.PLAYGROUND_SCENE:
		return args
	# Godot opens its log before the startup script changes user://
	var profile_directory: String = OS.get_data_dir().path_join(STARTUP_PROFILE.playground_directory(PLAYGROUND_PROFILE, true))
	var log_path: String = profile_directory.path_join("logs/godot.log")
	return args + PackedStringArray(["--log-file", log_path, "--script", STARTUP_PROFILE.resource_path, "--", "playground", PLAYGROUND_PROFILE])


#region Startup tests
# fmt: off
## Runs suites in separate headless process while game runs, then reports to editor Output
func _run_startup_tests() -> void:
	var test_directory: DirAccess = DirAccess.create_temp("ludus_tests")
	assert(test_directory != null, "Could not create test directory in " + name)
	var test_path: String = test_directory.get_current_dir()
	var log_path: String = test_path.path_join("godot.log")
	var arguments: PackedStringArray = [
		"--headless",
		"--fixed-fps", "60",
		"--path", ProjectSettings.globalize_path("res://"),
		"--log-file", log_path,
		"--script", STARTUP_PROFILE.resource_path,
		"--quit-after", "60000",
		"--", test_path,
	]
	print("Running isolated startup tests")
	var started_msec: int = Time.get_ticks_msec()
	var test_pid: int = OS.create_process(OS.get_executable_path(), arguments)
	assert(test_pid > 0, "Could not launch startup tests in " + name)
	_test_pid = test_pid
	while _test_pid == test_pid and OS.is_process_running(test_pid):
		await get_tree().create_timer(PROCESS_POLL_INTERVAL_SECONDS, true, false, true).timeout
		# Stopping game stops its tests, as when they ran inside game
		if _test_pid == test_pid and not EditorInterface.is_playing_scene():
			_stop_startup_tests()
	if _test_pid != test_pid:
		return

	var exit_code: int = OS.get_process_exit_code(test_pid)
	_test_pid = -1
	var report: String = FileAccess.get_file_as_string(log_path) if FileAccess.file_exists(log_path) else ""
	var passed_report: String = TEST_RUNNER.passed_summary(report)
	if exit_code == 0 and not passed_report.is_empty():
		print(passed_report)
		return

	var failure_report: String = TEST_RUNNER.failure_summary(report)
	if not failure_report.is_empty():
		push_error("Startup tests failed in %s\n%s" % [name, failure_report])
		return

	# Runner never reported: crash, --quit-after timeout or parse error before runner, where log tail is most relevant
	var elapsed_seconds: float = (Time.get_ticks_msec() - started_msec) / 1000.0
	push_error(
		"Startup tests did not complete successfully in %s (exit code %d after %.2f s)\n%s"
		% [name, exit_code, elapsed_seconds, report.right(MAX_FAILURE_OUTPUT_LENGTH)]
	)
# fmt: on


func _stop_startup_tests() -> void:
	if _test_pid > 0 and OS.is_process_running(_test_pid):
		OS.kill(_test_pid)
	_test_pid = -1
#endregion
