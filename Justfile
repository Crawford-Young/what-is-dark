# GODOT overrides; else the winget 4.7.1 console exe on Windows and `godot` on PATH elsewhere (cloud sessions, CI)
godot := env_var_or_default("GODOT", if os() == "windows" { "C:/Users/young/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.1-stable_win64_console.exe" } else { "godot" })

# run the game
run:
    "{{godot}}" --path .

# open the editor
edit:
    "{{godot}}" --path . -e

# run the first course with the blocks gate between Sh9 and G1 (issue #17)
blocks:
    "{{godot}}" --path . scenes/slice_blocks.tscn

# run the kitchen zone (Blender-exported place 2, the 100x greybox, issues #23, #26)
kitchen:
    "{{godot}}" --path . scenes/kitchen.tscn

# run the look lab: the dressed 10x kitchen, not a place in the game (issues #23, #24)
kitchen-look:
    "{{godot}}" --path . scenes/kitchen_look.tscn

# run the wall-jump measurement lab
lab:
    "{{godot}}" --path . scenes/wall_lab.tscn

# headless unit tests
test:
    "{{godot}}" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=.gutconfig.json

# import assets headlessly (after adding new assets)
import:
    "{{godot}}" --headless --path . --import

# rebuild every Blender place from its builder, then export glb + sidecar JSON (issue #23)
export-course:
    sh art/course/build/export_all.sh

# build the rides download for Windows into build/ (issue #26); needs Godot's export templates
export-rides:
    GODOT="{{godot}}" sh tools/rides/export.sh

# read the rides download's recordings and print what each ride answers (issue #26)
ride-report path:
    "{{godot}}" --headless --path . -s scripts/dev/ride_report_cli.gd -- {{quote(invocation_directory_native())}} {{quote(path)}}

# audit a course against its declared intent (course-law harness); course names live in audit_cli.gd
audit course="slice":
    "{{godot}}" --headless --path . -s scripts/dev/audit_cli.gd -- {{course}}

# hold the fade shader to Blender's own values; needs a renderer (headless: prefix with xvfb-run -a)
shader-check:
    "{{godot}}" --audio-driver Dummy --path . -s scripts/dev/shader_check.gd

# headless launch smoke — 600 frames, the gate CI runs
launch:
    "{{godot}}" --headless --path . --quit-after 600

# run the momentum lab (Source-movement evaluation)
momentum-lab:
    "{{godot}}" --path . scenes/momentum_lab.tscn

# run the surf lab (T3 hop-chain array)
surf-lab:
    "{{godot}}" --path . scenes/surf_lab.tscn

# run the gate lab (T7 sightline lanes)
gate-lab:
    "{{godot}}" --path . scenes/gate_lab.tscn

# run the obstacle lab (T11 speed-cost + hard-stop rows)
obstacle-lab:
    "{{godot}}" --path . scenes/obstacle_lab.tscn

# run the pursuit lab (T14 pace-leash void straight)
pursuit-lab:
    "{{godot}}" --path . scenes/pursuit_lab.tscn
