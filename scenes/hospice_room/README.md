# Hospice patient room

Open `HospiceSimulator.tscn` and press **F6**. The simulator starts facing the headwall. Choose **Headwall** to face it again or use **1-4** for the corners. Drag to look and walk with **WASD**. The **Observer** controls change the preview viewpoint.

## Cube and live perspective

For the four projector feeds, run `HospiceCube.tscn` with **F6**. The 4.191 x 4.191 m floor and 2.286 m height match the default 165 x 90 inch walls. In the scene, `Perspective/Contents` carries the -90 degree turn around Y. The headwall and service rail are centered at X=0 on the center wall. The window is on the right, TV behind, and entry on the left.

**Room perspective** changes all four source feeds together. Positive lateral values move the virtual eye right. Positive depth moves toward the headwall. The turn and tilt fields change the direction of the view. Room scale is relative to the floor center. The default source eye is at 1.143 m, the middle of the projected height. The calibrated cameras stay at 1.5 m. Current rig and Manual compensate by lifting the environment 0.357 m. Room matched starts with a 2.0955 m screen distance and already uses the observer height.

**Save view** stores the six perspective values for the simulator and future runs of the cube scene in `user://hospice_cube.cfg` on this computer. **Reset** previews the defaults. Press **Save view** again to keep them. Observer, physical room and per-wall diagnostic settings are independent and temporary.

## Edit the cube

The editable Blender file is `assets/hospice_room/authoring/HospiceCube.blend`. In Blender the headwall is on -X. Godot rotates the exported model once on import into the scene. The GLB retains the modeled geometry, grouped into 14 assemblies, with Cycles lighting baked into their UV maps. Geometry responds to the viewing position. Reflections and shadows are static. Re-export after moving fixtures to update their shadows.

After saving the Blender file, run the following commands from the project root.

```powershell
$blender = "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe"
$src = (Resolve-Path "assets/hospice_room/authoring").Path
& $blender -b "$src/HospiceCube.blend" --python-exit-code 1 -P "$src/export_cube.py"
.\tools\godot_dev.ps1 import
```

To regenerate the cube from the procedural source, use `build_room.py` with `-- --cube`. This overwrites `HospiceCube.blend`, so preserve any manual edits first. Keep the numbered collections and architectural object names when exporting.

## Verify cube corners

To capture all four corners with both projection modes, run the following command.

```powershell
godot --path . --windowed --resolution 1500x900 res://scenes/hospice_room/HospiceSimulator.tscn -- --capture-dir=res://tools/screenshots/hospice_cube
```
