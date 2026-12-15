# Unit testing

(TO USE IN FUTURE) https://github.com/bitwes/Gut

## Gameplay playground

Open `tests/test_scene.tscn` in Godot and run the current scene (F6). The Isolated Test Runs plug-in launches it with the persistent `editor` profile and writes its startup log under that profile's `logs/` directory.

From the project root, run the same playground with a named profile. Omit `editor` to use a fresh profile on each launch. Profile names use 1–48 lowercase letters, digits, underscores, or hyphens and start with a letter or digit.

```sh
godot --path . --log-file .godot/playground.log --script tests/startup_test_profile.gd -- playground editor
```

Run the automated smoke test headlessly. It uses a fresh profile, exercises the fixtures and the procedural save flow, and prints `Playground smoke passed` on completion.

```sh
godot --headless --path . --fixed-fps 60 --log-file .godot/playground-smoke.log --quit-after 1200 --script tests/startup_test_profile.gd -- playground-smoke
```

Playground profiles keep saves and settings separate from normal play and use offline services. Press F2 or controller Back to reopen the fixture selector during play.
