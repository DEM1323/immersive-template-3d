# Hospice patient room

Open `HospiceSimulator.tscn` and press **F6**. The simulator starts facing the headwall. Choose **Headwall** to face it again or use **1-4** for the corners. Drag to look and walk with **WASD**. The **Observer** controls change the preview viewpoint.

## GitHub Pages

[Four projector feeds](https://dem1323.github.io/immersive-template-3d/hospice/) | [Window only](https://dem1323.github.io/immersive-template-3d/hospice/?view=window) | [Simulator](https://dem1323.github.io/immersive-template-3d/hospice/?view=simulator)

**Fixture size** defaults to 80% of the Blender model. In the projector feeds or window view, press **-** or **+** to preview changes in steps of five percentage points. The current size appears briefly. Use [70%](https://dem1323.github.io/immersive-template-3d/hospice/?fixtures=70), [80%](https://dem1323.github.io/immersive-template-3d/hospice/?fixtures=80) or [original size](https://dem1323.github.io/immersive-template-3d/hospice/?fixtures=100) for repeatable comparisons. The optional `fixtures` URL parameter overrides the saved value on load and accepts 60 through 100.

To keep a size, adjust **Fixture size** in the simulator and choose **Save view**. Then open the four feeds without the URL override in the same browser profile. The headwall, service rail, art, wall plates, TV and window scale around their wall mounts. The door, trim, room dimensions and camera calibration stay fixed.

Tap or click the right-hand window to raise the shade. Tap anywhere on the exposed window to lower it. A second tap during travel reverses it. In the simulator, choose **Window** first. Dragging to look around is separate from tapping. The silent loop pauses when the shade is down.

The backyard footage comes from [Serene Backyard with Sunlit Foliage and Fence](https://www.pexels.com/video/serene-backyard-with-sunlit-foliage-and-fence-34551328/) by Dominik Gryzbon, used under the [Pexels license](https://www.pexels.com/license/). The in-room version is cropped, color adjusted, crossfaded into an 18-second loop and encoded as silent Ogg Theora. The still is derived from the opening frame. The scene loads both locally.

Run `python tools/export_hospice.py` to export the committed cube sources at HEAD into `exports/hospice/`. This does not publish or change the root site. The Pages build lives in the `hospice/` directory on `gh-pages`. A full orphan-branch redeploy of the root site would remove this directory unless it is included again.

## Cube and live perspective

For the four projector feeds, run `HospiceCube.tscn` with **F6**. The 4.191 x 4.191 m floor and 2.286 m height match the default 165 x 90 inch walls. In the scene, `Perspective/Contents` carries the -90 degree turn around Y. The headwall and service rail are centered at X=0 on the center wall. The window is on the right, TV behind, and entry on the left.

**Room perspective** changes all four source feeds together. Positive lateral values move the virtual eye right. Positive depth moves toward the headwall. The turn and tilt fields change the direction of the view. Room scale is relative to the floor center. The default source eye is at 1.143 m, the middle of the projected height. The calibrated cameras stay at 1.5 m. Current rig and Manual compensate by lifting the environment 0.357 m. Room matched starts with a 2.0955 m screen distance and already uses the observer height.

**Save view** stores the six perspective values and fixture size for the simulator and future runs of the cube scene in `user://hospice_cube.cfg` on this computer. **Reset** previews the defaults. Press **Save view** again to keep them. Observer, physical room and per-wall diagnostic settings are independent and temporary.

## Edit the cube

The editable Blender file is `assets/hospice_room/authoring/HospiceCube.blend`. In Blender the headwall is on -X. Godot rotates the exported model once on import into the scene. The GLB retains the modeled geometry, grouped into 16 assemblies with independent shade fabric and bottom rail, with Cycles lighting baked into their UV maps. Geometry responds to the viewing position. Reflections and shadows are static. Re-export after moving fixtures to update their shadows.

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
