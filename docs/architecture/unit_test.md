# Unit testing

(TO USE IN FUTURE) https://github.com/bitwes/Gut

## Layout

- `tests/test_*.gd`: suites, discovered non-recursively by the runner. Each extends `ProjectTest`
- `tests/runner/`: `TestRunner` (`test_runner.gd`), its `unit_tests.tscn` scene, `ProjectTest` base and `startup_test_profile.gd`
- `tests/playground/`: gameplay playground, its fixtures, encounters and smoke test
- `tests/helpers/`: fakes and fixtures shared by suites
- `tests/config/`: isolated profile overrides
- `tests/saves/`: frozen snapshots for save compatibility and gameplay restoration tests

## Startup tests

Running the main scene from the editor (F5) makes the Isolated Test Runs plug-in launch all suites in a separate headless process with an isolated profile. The pass line or the failure report appears in the editor Output panel. Stopping the game stops the test process. Turn this off per developer in Editor Settings with `isolated_test_runs/run_tests_on_startup`.

Isolated runs ignore physical gamepad buttons and sticks, so playing with a controller while suites run does not send input to them. Suites send gamepad input with `Input.parse_input_event`.

No shipped scene or script references `tests/`. Exports exclude `tests/*` and `addons/isolated_test_runs/*`.

## Gameplay playground

Open `tests/playground/playground.tscn` in Godot and run the current scene (F6). The Isolated Test Runs plug-in launches it with the persistent `editor` profile and writes its startup log under that profile's `logs/` directory.

From the project root, run the same playground with a named profile. Omit `editor` to use a fresh profile on each launch. Profile names use 1–48 lowercase letters, digits, underscores, or hyphens and start with a letter or digit.

```sh
godot --path . --log-file .godot/playground.log --script tests/runner/startup_test_profile.gd -- playground editor
```

Run the automated smoke test headlessly. It uses a fresh profile, exercises the fixtures and the procedural save flow, and prints `Playground smoke passed` on completion.

```sh
godot --headless --path . --fixed-fps 60 --log-file .godot/playground-smoke.log --quit-after 1200 --script tests/runner/startup_test_profile.gd -- playground-smoke
```

Playground profiles keep saves and settings separate from normal play and use offline services. Press F2 or controller Back to reopen the fixture selector during play.
