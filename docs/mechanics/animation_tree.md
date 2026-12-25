# Animation Tree
- [Animation tree node](https://docs.godotengine.org/en/latest/tutorials/animation/animation_tree.html) is an advanced way to deal with animation players in Godot.

[Youtube: Miziziziz - Godot Quick Tip - How to use AnimationTrees](https://www.youtube.com/watch?v=WY2cN9uG6W8)

## Graph
Root graph has fixed size, new actions never change it

```
body (stances, jump, fall, dead, respawn)
  -> upper_body (OneShot, filtered)  <- upper_body_speed <- upper_body_actions
  -> full_body  (OneShot)            <- full_body_speed  <- full_body_actions
  -> reaction   (OneShot, Add)       <- reaction_actions
  -> output
```

- Each `*_actions` is state machine of type **Nested**, with one state per clip
- State without way out ends its action, looping state holds until `abort_action()` (guard...)
- Humanoid upper and full body share `graphs/humanoid_actions.tres`, split in one file per category (`combat`, `magic`, `evasion`). Monsters have few clips and keep them directly in layer
- Clip with separate method keys is BlendTree state with nodes `clip`, `cue` and `contact`

## Preview clips
1. Open `tools/animation_preview/humanoid_action_preview.tscn` and select `AnimationTree`
2. Press play on category, then open it
3. Press play on any clip

Scene uses same graphs as game, so edits made there reach game. To see action blended over locomotion, open `player.tscn`, play both states inside `full_body_actions` and set `full_body/request` to Fire

## Add action
1. Add clip as state in its category
2. Add entry to `Action` in `anim_keys.gd`
3. Create `AnimationActionDefinition`: id, layer, group (category), states and rules
4. Add it to `AnimationProfile` of each character that uses it
5. Call `request_action(AnimKeys.Action.NAME)`

Method keys of clip played on upper body need their track path in filter of `upper_body`, otherwise they never fire

### Rules
| Field | Meaning |
|---|---|
| `tags` | Active while action runs |
| `blocked_by` | Refused while any is active |
| `required_tags` | Refused unless all are active, may then play beside action that supplies one |
| `cancelled_by` | Interrupted when tag starts, start is not refused |
| `interrupt_active` | Replaces whatever keeps body busy |
| `upper_body_while_moving` | Legs keep running when it starts while moving |

Upper body and full body count as one body, so only one action runs on both unless rules above say otherwise. Dead characters refuse everything

`AIRBORNE` and `RESPAWNING` come from controller, other tags come from running actions
