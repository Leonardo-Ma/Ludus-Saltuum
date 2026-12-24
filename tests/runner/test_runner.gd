class_name TestRunner
extends Node

## Runs suites serially in an isolated project and fails on script errors
## Prints one report: pass line, or failure headline followed by indented details

const TEST_DIRECTORY: String = "res://tests/"
## Report format shared with Report parsing region below, isolated_test_runs.gd and .github/workflows/tests.yml
const PASSED_PREFIX: String = "Project tests passed"
const FAILED_PREFIX: String = "Project tests failed: "
const DETAIL_INDENT: String = "\t"


class ScriptErrorLogger extends Logger:
	const FRAME_FORMAT: String = "at %s:%d in %s"

	var _mutex: Mutex = Mutex.new()
	var _failed: bool = false
	var _first_error: String
	var _first_error_frames: PackedStringArray
	var _extra_error_count: int


	## Called from any thread, so frames become plain strings under mutex and nothing is printed here
	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		script_backtraces: Array[ScriptBacktrace],
	) -> void:
		if error_type != Logger.ERROR_TYPE_SCRIPT:
			return

		_mutex.lock()
		# Later errors usually cascade from first one, so only their count is kept
		if _failed:
			_extra_error_count += 1
		else:
			_failed = true
			_first_error = code if rationale.is_empty() else rationale
			_first_error_frames = _format_frames(script_backtraces)
			if _first_error_frames.is_empty():
				_first_error_frames.append(FRAME_FORMAT % [file, line, function])
		_mutex.unlock()


	func has_failed() -> bool:
		_mutex.lock()
		var failed: bool = _failed
		_mutex.unlock()
		return failed


	func get_first_error() -> String:
		_mutex.lock()
		var first_error: String = _first_error
		_mutex.unlock()
		return first_error


	## Returns first error frames followed by count of later script errors
	func get_failure_details() -> PackedStringArray:
		_mutex.lock()
		var details: PackedStringArray = _first_error_frames.duplicate()
		if _extra_error_count > 0:
			details.append("+%d more script errors" % _extra_error_count)
		_mutex.unlock()
		return details


	static func _format_frames(script_backtraces: Array[ScriptBacktrace]) -> PackedStringArray:
		var frames: PackedStringArray = []
		for backtrace: ScriptBacktrace in script_backtraces:
			for frame: int in range(backtrace.get_frame_count()):
				frames.append(FRAME_FORMAT % [backtrace.get_frame_file(frame), backtrace.get_frame_line(frame), backtrace.get_frame_function(frame)])
		return frames


func _ready() -> void:
	var test_data_dir: String = OS.get_environment("LUDUS_TEST_DATA_DIR")
	if (
		not OS.is_debug_build() or not ProjectSettings.get_setting("testing/isolated_run", false)
		or test_data_dir.is_empty() or not OS.get_user_data_dir().begins_with(test_data_dir + "/")
		or SteamWorks.steam_enabled or SaveManager.has_cloud_backend() or not Talo.settings.offline_mode
	):
		_fail("Open %s with the isolated test profile documented in docs/architecture/unit_test.md" % name, [])
		return

	_run_suites.call_deferred()


func _run_suites() -> void:
	var started_msec: int = Time.get_ticks_msec()
	var error_logger: ScriptErrorLogger = ScriptErrorLogger.new()
	OS.add_logger(error_logger)

	# Wait one frame to ensure all systems are initialized
	await get_tree().process_frame

	var suite_files: PackedStringArray = []
	for file_name: String in DirAccess.get_files_at(TEST_DIRECTORY):
		if file_name.begins_with("test_") and file_name.ends_with(".gd"):
			suite_files.append(file_name)

	# Errors logged before first suite starts belong to runner itself
	var current_suite: String = name
	var runner_error: String = ""
	var suites_run: int = 0
	for file_name: String in suite_files:
		current_suite = file_name.get_basename()
		var test_script: GDScript = load(TEST_DIRECTORY.path_join(file_name))
		if test_script == null or not test_script.can_instantiate():
			runner_error = "Cannot instantiate %s" % file_name
			break

		var instance: Object = test_script.new()
		if not (instance is ProjectTest):
			instance.free()
			runner_error = "%s must extend ProjectTest" % file_name
			break

		var suite: ProjectTest = instance
		suite.name = current_suite
		add_child(suite)
		var run_tests: Callable = suite.run_tests
		await run_tests.call()
		suite.queue_free()
		if error_logger.has_failed():
			break
		suites_run += 1

	OS.remove_logger(error_logger)
	var elapsed_seconds: float = (Time.get_ticks_msec() - started_msec) / 1000.0
	var progress: String = "%d/%d suites completed in %.2f s" % [suites_run, suite_files.size(), elapsed_seconds]
	if error_logger.has_failed():
		var details: PackedStringArray = error_logger.get_failure_details()
		details.append(progress)
		_fail("%s: %s" % [current_suite, error_logger.get_first_error()], details)
	elif not runner_error.is_empty():
		_fail(runner_error, [progress])
	elif suites_run == 0:
		_fail("No test suites found in " + TEST_DIRECTORY, [progress])
	else:
		await _release_audio()
		print("%s (%d suites) in %.2f s" % [PASSED_PREFIX, suites_run, elapsed_seconds])
		get_tree().quit()


## Audio thread releases stopped playback later, quitting before that reports leaked audio resources
func _release_audio() -> void:
	MusicController.set_direction_enabled(false)
	var playbacks: Array[WeakRef] = []
	if MusicController._current_player.has_stream_playback():
		playbacks.append(weakref(MusicController._current_player.get_stream_playback()))
	for player: AudioStreamPlayer3D in AudioManager.find_children("*", "AudioStreamPlayer3D", true, false):
		if player.has_stream_playback():
			playbacks.append(weakref(player.get_stream_playback()))
	MusicController.stop(0.0)
	AudioManager.clear_positional_sounds()
	for playback: WeakRef in playbacks:
		while playback.get_ref() != null:
			await get_tree().process_frame


#region Failure report
## Returns failure headline followed by indented details, indenting multiline message continuations so report stays one block
static func format_failure(headline: String, details: PackedStringArray) -> String:
	var report: String = "\n".join(PackedStringArray([headline]) + details)
	return FAILED_PREFIX + report.replace("\n", "\n" + DETAIL_INDENT)


## Prints failure report last so it ends both log file and CI output, then exits with failure
func _fail(headline: String, details: PackedStringArray) -> void:
	printerr(format_failure(headline, details))
	get_tree().quit(1)
#endregion


#region Report parsing
## Returns runner pass line, empty when runner printed none
static func passed_summary(report: String) -> String:
	var lines: PackedStringArray = report.split("\n")
	var passed_line: int = _find_line(lines, PASSED_PREFIX)
	return "" if passed_line == -1 else lines[passed_line].strip_edges()


## Returns runner failure headline with its indented details, empty when runner printed none
static func failure_summary(report: String) -> String:
	var lines: PackedStringArray = report.split("\n")
	var failed_line: int = _find_line(lines, FAILED_PREFIX)
	if failed_line == -1:
		return ""

	var summary: PackedStringArray = [lines[failed_line]]
	for line: String in lines.slice(failed_line + 1):
		if not line.begins_with(DETAIL_INDENT):
			break
		summary.append(line)
	return "\n".join(summary)


## Returns index of first line starting with prefix, -1 when none does
static func _find_line(lines: PackedStringArray, prefix: String) -> int:
	for index: int in range(lines.size()):
		if lines[index].begins_with(prefix):
			return index
	return -1
#endregion
