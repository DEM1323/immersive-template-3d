extends Node3D

## Move the source world by the inverse of a single viewing pose. All four
## wall feeds share the same eye, with no changes to the physical rig.
const PROFILE := "user://hospice_cube.cfg"
const CENTER_HEIGHT := 1.143
const CONTROLS := {
	"lateral": ["Right / left", -1.25, 1.25, 0.005, 0.0, "m"],
	"depth_offset": ["Toward headwall", -1.25, 1.25, 0.005, 0.0, "m"],
	"source_height": ["Source eye height", 0.2, 2.1, 0.001, CENTER_HEIGHT, "m"],
	"turn": ["Turn right", -180.0, 180.0, 0.1, 0.0, "deg"],
	"tilt": ["Tilt up", -45.0, 45.0, 0.1, 0.0, "deg"],
	"room_scale": ["Room scale", 0.8, 1.6, 0.01, 1.0, "x"],
}

var settings: Dictionary = {}


func _ready() -> void:
	$Player.set_display_mode(Player.DisplayMode.WALLS_4)
	var config := ConfigFile.new()
	if FileAccess.file_exists(PROFILE):
		var err := config.load(PROFILE)
		if err != OK:
			push_warning("Could not load hospice perspective. Using defaults.")
			config.clear()
	for key in CONTROLS:
		var spec: Array = CONTROLS[key]
		var value: Variant = config.get_value("perspective", key, spec[4])
		if not (value is float or value is int) or not is_finite(value):
			value = spec[4]
		settings[key] = clampf(value, spec[1], spec[2])
	apply_view(false)


func save_view() -> Error:
	var config := ConfigFile.new()
	for key in CONTROLS:
		config.set_value("perspective", key, settings[key])
	return config.save(PROFILE)


func apply_view(matched: bool) -> void:
	var size: float = settings.room_scale
	# Keep the eye inside a scaled room, with space for the ceiling fixtures.
	settings.source_height = minf(settings.source_height, 2.286 * size - 0.12)
	var eye := Vector3(settings.lateral, settings.source_height, -settings.depth_offset)
	var angles := Vector3(deg_to_rad(settings.tilt), -deg_to_rad(settings.turn), 0.0)
	var inverse_pose := Basis.from_euler(angles).transposed()
	# Matched frusta already include observer displacement. Preserve that displacement.
	var neutral := CENTER_HEIGHT if matched else 1.5
	$Perspective.transform = Transform3D(
		inverse_pose.scaled(Vector3.ONE * size), Vector3.UP * neutral - inverse_pose * eye
	)
