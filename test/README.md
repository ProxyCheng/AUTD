# AUTD test frontends

Run from the project root with the project's Godot build and LimboAI installed.
The simulation frontend creates a fresh backend Level, loads the campaign data
and advances by Level.WAVE_STEP without instantiating the battle scene. It
does not load the game HUD, camera, models or audio, or write campaign saves.

## Compare two strategies

```powershell
$godot = 'E:/Projects/CPP/godot/bin/godot.windows.editor.dev.x86_64.console.exe'
$sim = 'res://test/simulation_frontend.gd'
& $godot --headless --script $sim -- --stage=1 --at=0,build,4,3,crossbow --expect=loss
& $godot --headless --script $sim -- --stage=1 --at=0,build,4,3,crossbow --wave=2,research,artillery --wave=2,build,6,3,cannon --expect=win
```

## Observe construction and refunds

```powershell
& $godot --headless --script $sim -- --stage=2 --seconds=25 --at=0,build,5,4,crossbow --at=0,priority,5,4,9 --at=4,cancel,5,4 --at=18,snapshot --expect=running
```

Pass arguments after the standalone `--`. Defaults are `--stage=1`,
`--seconds=180` and `--seed=42`. Stages use player numbering (1 to 3).
The time limit is 1 to 3600 whole simulation seconds. Repeat `--at=N,...`
for commands at second N or `--wave=N,...` for the start of wave N.
Commands due on the same tick execute in argument order. Coordinates use
the backend grid (x,z). Build uses the blueprint's default direction.

| Command | Effect |
| --- | --- |
| `build,x,z,type` | Start construction with normal resource and staffing rules |
| `priority,x,z,value` | Set the building priority from 1 to 9 |
| `research,id` | Spend a research point through the map |
| `cancel,x,z` | Cancel unfinished construction |
| `snapshot` | Record current state |

Parse stdout lines starting with `AUTD ` as JSON after stripping that prefix.
The runner reports wave starts, commands, completions and final outcomes.
`base` counts only items stored at the base. Missing items have zero stock.
Goods still on workers or in transit may return several seconds after a cancellation.
`buildings` tracks sites created by this run. `progress` is the construction
fraction and `ammo` counts the tower's input bag.

Exit 0 means the run completed and any `--expect=win|loss|running` matched.
Exit 1 means outcome mismatch. Exit 2 means an invalid argument, rejected
command or unreached command. In automation, also require a final outcome record
and check Godot's log for script errors.

## Presentation checks

Use the separate tests below for audio routing and scene interactions.
Headless playback tests verify dispatch, not subjective listening quality.

```powershell
& $godot --headless --script res://test/audio_feedback_test.gd
& $godot --headless --script res://test/defense_guide_test.gd
```
