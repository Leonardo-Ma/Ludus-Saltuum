extends ProjectTest

## Verifies report parsing extracts runner report from child log without surrounding engine output

const ENGINE_BANNER: String = "Godot Engine banner"
const LEAK_WARNING: String = "WARNING: ObjectDB instances leaked at exit"


func run_tests() -> void:
	_test_failure_report_excludes_engine_output()
	_test_multiline_error_stays_in_report()
	_test_report_at_log_start()


func _test_failure_report_excludes_engine_output() -> void:
	var report: String = TestRunner.format_failure(
		"test_example: Assertion failed: example",
		PackedStringArray(["at res://tests/test_example.gd:3 in run_tests", "1/2 suites completed in 0.50 s"]),
	)
	var log_lines: PackedStringArray = [
		ENGINE_BANNER,
		"SCRIPT ERROR: Assertion failed: example",
		"   at: run_tests (res://tests/test_example.gd:3)",
		report,
		LEAK_WARNING,
		"",
	]
	assert(TestRunner.failure_summary("\n".join(log_lines)) == report, "Failure summary kept engine output in " + name)
	assert(TestRunner.failure_summary(ENGINE_BANNER + "\nSCRIPT ERROR: crash\n").is_empty(), "Failure summary invented a report in " + name)


func _test_multiline_error_stays_in_report() -> void:
	var report: String = TestRunner.format_failure("test_example: first line\nsecond line", PackedStringArray(["1/2 suites completed in 0.50 s"]))
	var summary: String = TestRunner.failure_summary("\n".join(PackedStringArray([ENGINE_BANNER, report, LEAK_WARNING])))
	assert(summary == report, "Multiline error split runner report in " + name)


func _test_report_at_log_start() -> void:
	var report: String = TestRunner.format_failure("test_example: failed", PackedStringArray())
	assert(TestRunner.failure_summary(report) == report, "Failure report at log start was missed in " + name)
	var passed: String = TestRunner.PASSED_PREFIX + " (1 suites) in 0.50 s"
	assert(TestRunner.passed_summary(passed + "\n") == passed, "Pass line at log start was missed in " + name)
	assert(TestRunner.passed_summary(ENGINE_BANNER).is_empty(), "Pass summary invented a pass line in " + name)
