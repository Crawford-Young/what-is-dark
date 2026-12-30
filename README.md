# What Is Dark

First-person parkour about facing your own darkness. Phase 3b: full 1800 m three-zone course built for Source movement.

Spec: `~/code/docs/games/what-is-dark/specs/2026-07-21-what-is-dark-design.md`

## Current state

Phase 3b — full map redesign under Source movement (all three zone feel gates passed; erosion inverted per ruling #14). Phase 3a's movement integration is included below:

- **Source-engine movement is the game's movement** — CS2-style bhop (auto-hop on held jump), air-strafing past the run cap, surf-capable plane clipping; core adopted from the momentum lab into `scripts/player.gd` (`scripts/logic/source_move.gd` + `yaw_drain.gd`)
- Momentum-preserving wall ride — clip-to-plane ride with capped sink, speed-keeping kick-off
- Erosion v3 — **the player never degrades**; movement constants are identical on your first lap and your hundredth. Per-loop pressure is world-side instead: your first lap (loop 0) is the shipped course exactly, pressure then ramps linearly to full at loop 5 and holds there. As it ramps, the dark trails closer (its pace-leash distance shrinks from 60 m to 25 m), fog closes in, margined floors shrink so their gaps drift toward the reach ceiling, and long flat floors **perforate** — holes open and widen until you have to pick a weaving line instead of holding W. Each of the five perforated floors also tears one **full-width chasm** edge to edge (1.5 m per loop → 7.5 m at plateau) that no lane can sidestep, so the weave eventually has to be jumped. Sixteen surfaces erode in total (58 tagged bodies, since a perforated floor is a grid of tiles). At max erosion every gap and every hole still sits inside the reach ceiling
- Snap glance back (hold to look over your shoulder)
- Pace-leash void chase — while you keep moving, the dark matches your pace and holds a trailing distance behind you (glancing back pushes it out to 1.5×, facing it to 2.5×), and only sustained speed above its 25 m/s cap pulls away for real. It never catches you while you keep making ground along the course. Stall there (stop, climb, double back), and it closes in: fastest at your back, about a third as fast while you glance, about an eighth when you face it. The first 150 m of your first lap are pursuit-free: on the kitchen (door at 766 m) that is the length of the rug, and the void gives chase from its end
- Silent swallow on catch — screen fades out, holds, respawns you at a setback marker
- Quick fall reset — falling off the course fades out/in and resets you near your last passed marker
- **1800 m three-zone course** (phase 3b) with shell containment — **Shame** (0–600 m, school corridors: bhop gaps, wall climbs, an elevator shaft), **Grief** (600–1200 m, hospital opening up: surf ramps into flat kicker pads, chained speed gains to ~25 m/s, long ride walls), **Depression** (1200–1800 m, bedroom compressing: low ceilings, duck-or-die arches, narrow strips at the reach ceiling), ending at a lit door — the game's only warm light

## Momentum lab (Source-movement evaluation — ADOPTED into the game)

Isolated evaluation env for CS2-style Source movement (bhop + surf), verdict **ADOPT** (2026-07-24); core adopted into the main game in phase 3a. Lab scene kept as a tuning sandbox.

- `scripts/logic/source_move.gd` — pure Source math (friction, accelerate, air cap, plane clip incl. crease `clip_multi`, jump, gravity), full TDD; all tunables top-of-file, game-wide
- `scripts/logic/yaw_drain.gd` — render-rate mouse yaw buffered across physics ticks (fixes render-rate strafe staleness)
- `scripts/momentum_player.gd` + `scenes/momentum_player.tscn` — lab player
- `scripts/momentum_lab.gd` + `scenes/momentum_lab.tscn` — greybox stations (bhop runway, strafe field, surf stage) + HUD; keys 1/2/3 teleport between stations, R resets
- Constants deliberately break CS2 parity in two user-approved places: `JUMP_SPEED` (airtime parity at game gravity) and `AIR_CAP` 1.5 (2× air-turn window)

## Rides download

One Windows program with every ride that is waiting for a verdict: pick one from a list, ride it, press Backspace for the list again. Nothing to install, no checkout needed.

1. On GitHub, open **Actions**, then **CI**, and pick the newest green run on `main`.
2. Under **Artifacts** at the bottom of that page, download `what-is-dark-rides-windows` (about 40 MB; GitHub asks you to be signed in, and keeps it for 90 days).
3. Unpack the zip and run `WhatIsDarkRides.exe`. Windows warns because the program is not signed: **More info**, then **Run anyway**.

Every ride is written to two CSV files on that computer; please send both. The first has one line per physics tick: position, speed, view direction, floor and wall contact; the progress, the loop and, where there is a dark, how close it is; the lab's station; `held`, 1 while the course holds the rider still after a catch or a fall; `glance`, 1 while the look-behind key turns the view; and last `view_pitch_deg`, how far up (positive) or down the view is. What a ride doesn't have stays empty. The second, `..._frames.csv`, has one line per drawn frame: how long it took, the time the graphics card needed, and the card, its driver, the window size, the screen's refresh rate and vsync. Together that is about 1 MB a minute. **Open the recordings folder** on the list shows the files (`%APPDATA%\Godot\app_userdata\What Is Dark\rides`). They hold no name, no computer name and no file path, and are not sent anywhere. If the disk stops taking a file during the ride, the screen says so; if it refuses the last rows as the ride closes, only the program's log does.

`just ride-report <file or folder>` reads those files back and prints what each ride answers: laps, falls, catches, the kitchen's big gap, stairs and circling, what came before each catch on the pursuit lab, each try at a gate lab lane (on the blocks jump by jump), each try at the stepping blocks on the first course and which spacing crossed, which rows of the obstacle lab were passed clean, clipped or fallen at, the surf lab's rounded joins against its sharp ones, and, when its frames file lies beside the ride, the frame rate for each window and screen setting it had. Rides are read against the course as it is in this checkout, so read an old one at the commit its build came from.

`just export-rides` builds the same folder into `build/`. It needs Godot's export templates.

## Controls

Derived from `project.godot` `[input]`, `scripts/player.gd` and `scripts/course.gd`.

| Action | Input |
|---|---|
| Move | W A S D |
| Jump / wall-jump | Space |
| Glance back (hold) | Q |
| Look | Mouse |
| Open a gate by aiming at its Target, from up to 200 m, once it has appeared (gate lab only so far) | Left mouse button |
| Free the mouse cursor | Esc |
| Take the cursor back | Left mouse button |
| Start the next loop at once (slice, kitchen and look lab; debug builds and the rides download only) | L |
| Back to the list (rides download only) | Backspace |

Wall traversal has no dedicated bind. Hitting a side wall while airborne and moving forward faster than 4 m/s rides it **automatically** — no input required — and the ride ends once you drop to 4 m/s or slower. **Press** Jump during the ride to kick off it; holding Jump through the ride fires nothing, since the kick reads the press edge. Riding preserves along-wall speed with a capped sink; the kick keeps your horizontal speed, pushes you 6 m/s off the wall and adds upward velocity. In the kitchen, the lips of the chasms and barriers never ride; the slice's still do.

## Course-law harness (phase 4)

The shipped course is audited against its own declared intent. `just audit` instantiates the live course scene headlessly and walks it at every erosion loop (0–5) with two independent survey methods — a box-metadata read and a physics ray grid — then applies the course laws (reach, chasm growth/plateau/runout, precision chains, ride budgets, shell breaks) and prints per-pass sample counts, every finding, and a verdict.

- **Declaration contract** — every traversal span names its intended verb in `data/course_declarations.json` (`bare_run`, `carried_speed`, `wall_ride`, `chasm`, `surf_transfer`, `barrier` for a gap that must stay uncrossable on foot; `gate_deploy` is reserved for phase 4.1). An undeclared span is itself a finding: the harness checks geometry against an intent, and absent an intent there is nothing to check.
- **Baseline pin** — each course's spec pins its baseline; for the slice, `Slice.BASELINE_FINDINGS` pins the 46 adjudicated findings the audit is allowed to report, each inline-commented with an issue number or a named ruling. `just audit` exits 0 only when the live finding set equals the pin, so a new defect fails loudly — and a silently fixed one fails loudly too (stale baseline).

## How to run / test

- `just run` — play
- `just edit` — open the Godot editor
- `just test` — headless GUT unit tests
- `just blocks` — the first course with a gate of stepping blocks between Sh9 and G1: aim at its Target and click; B picks the spacing (BLOCKS-3, -5, -6)
- `just kitchen` — run the kitchen zone: place 2 at 100×, a plain-box greybox of its first ~775 m
- `just kitchen-look` — run the look lab: the dressed 10× kitchen, kept to grade the materials against Blender, not a place in the game
- `just export-course` — rebuild every Blender place from its builder and export its glb + sidecar (needs Blender; see the pipeline section of `CLAUDE.md`)
- `just audit [course]` — course-law audit of `slice` (the default) or `kitchen`: walk the live course against its declared intent (see the harness section above)
- `just shader-check` — the course shaders: the per-loop fade against values worked out by Blender, bounce and glass against values worked out by hand, that no hole opens where a rider can stand, and that leaving a lit place raises no engine error (needs a display; `xvfb-run -a just shader-check` without one)
- `just export-rides` — build the rides download (above) for Windows into `build/`
- `just launch` — 600-frame headless launch smoke, fails on any error or warning (the same gate CI runs)
- `just import` — import assets headlessly (after adding new assets, or after any `.tscn` edit)
- `just momentum-lab` — run the momentum lab scene directly
- `just lab` — wall-jump measurement lab: sprint into the wall-jump chain and read distance/height/speed off the HUD (R resets)
- `just surf-lab` — surf lab: range lanes, ramp transfer and chain rigs, and the lip-to-lip seam sweep (N/P cycle stations)
- `just gate-lab` — gate lab: one lane per look-to-open gate variant (retract, deploy, timed, staggered stepping blocks — BLOCKS-3/BLOCKS-5 sized for run speed, where a single flat jump can land (BLOCKS-5 up to ~18 m/s; BLOCKS-3 at 17 m/s only from a 0.2 m take-off band) but chains drift at natural speed; BLOCKS-6 pitched so a chain holds at 15–19 m/s from a well-placed first take-off, and at run speed needs each jump taken near its block's far edge) for the sightline campaign (N/P cycle, R restarts)
- `just obstacle-lab` — obstacle lab: full-height screens whose only lines are slot, window and arch openings, on a solid straight (speed-cost) and mid-gap over void (hard-stop) (N/P cycle, R restarts)
- `just pursuit-lab` — pursuit lab: the pace-leash void on a 1400 m straight with a two-ramp speed feeder; the HUD reads gap, target, player and void rates, and posture (N/P cycle, R restarts, 0/2/5 pick the loop)

CI runs the same gates on every PR against `main` (GitHub Actions, pinned to Godot 4.7.1): asset import, the GUT suite, and a 600-frame headless launch that fails on any error or warning. The test step does not trust the exit code — GUT drops a test file that fails to parse and still exits 0, so CI checks the suite size and the pass count as well. CI also builds the rides download on every PR and every push to `main`, then starts it on a Windows machine and opens every ride from its list.
