extends Node3D

## Move the source world by the inverse of a single viewing pose. All four
## wall feeds share the same eye, with no changes to the physical rig.
const PROFILE := "user://hospice_cube.cfg"
const CENTER_HEIGHT := 1.143
const WALL_DISTANCE := 2.0955
const WALL_SHADER := preload("res://scenes/hospice_room/fixture_wall.gdshader")
const CONTROLS := {
	"lateral": ["Right / left", -1.25, 1.25, 0.005, 0.0, "m"],
	"depth_offset": ["Toward headwall", -1.25, 1.25, 0.005, 0.0, "m"],
	"source_height": ["Source eye height", 0.2, 2.1, 0.001, CENTER_HEIGHT, "m"],
	"turn": ["Turn right", -180.0, 180.0, 0.1, 0.0, "deg"],
	"tilt": ["Tilt up", -45.0, 45.0, 0.1, 0.0, "deg"],
	"room_scale": ["Room scale", 0.8, 1.6, 0.01, 1.0, "x"],
	"fixtures": ["Fixture size", 60, 100, 1, 80, "%"],
}

var settings: Dictionary = {}
var _mounts: Dictionary[Node3D, Vector3] = {}
var _walls: Array[ShaderMaterial] = []
var _notice: Label
var _fade: Tween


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
	if OS.has_feature("web"):
		var percent := str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('fixtures')"))
		if percent.is_valid_float() and is_finite(percent.to_float()):
			settings.fixtures = clampf(percent.to_float(), CONTROLS.fixtures[1], CONTROLS.fixtures[2])
	_mount("CenterWall", Vector3(-WALL_DISTANCE, 1.35, 0),
			["Headwall", "ServiceRail", "Artwork", "FrontPlates"])
	_mount("RearWall", Vector3(WALL_DISTANCE, 1.35, 0), ["Television", "RearPlates"])
	_mount("WindowWall", Vector3(-0.6, 1.5, -WALL_DISTANCE),
			["Window", "ShadeCloth", "ShadeRail", "GardenWindow"])
	apply_view(false)


func _mount(wall_name: String, anchor: Vector3, parts: Array[String]) -> void:
	var contents := $Perspective/Contents
	var wall := contents.get_node(wall_name) as MeshInstance3D
	var original := wall.get_active_material(0) as StandardMaterial3D
	var material := ShaderMaterial.new()
	material.shader = WALL_SHADER
	material.set_shader_parameter("bake", original.albedo_texture)
	material.set_shader_parameter("window_wall", wall_name == "WindowWall")
	material.set_shader_parameter("pivot", Vector2(anchor.x if wall_name == "WindowWall" else 0.0, anchor.y))
	wall.material_override = material
	_walls.append(material)
	# Preserve Blender coordinates inside each group, including the moving shade.
	var group := Node3D.new()
	group.name = wall_name + "Fixtures"
	contents.add_child(group)
	for part in parts:
		contents.get_node(part).reparent(group, false)
	_mounts[group] = anchor


func _resize_fixtures() -> void:
	var factor: float = settings.fixtures / 100.0
	for group in _mounts:
		group.position = _mounts[group] * (1.0 - factor)
		group.scale = Vector3.ONE * factor
	for wall in _walls:
		wall.set_shader_parameter("fixture_scale", factor)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.ctrl_pressed or event.meta_pressed or event.alt_pressed or get_viewport() != get_window():
		return
	match event.keycode:
		KEY_MINUS, KEY_KP_SUBTRACT:
			settings.fixtures = maxf(CONTROLS.fixtures[1], settings.fixtures - 5)
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
			settings.fixtures = minf(CONTROLS.fixtures[2], settings.fixtures + 5)
		_:
			return
	get_viewport().set_input_as_handled()
	_resize_fixtures()
	if not _notice:
		_notice = Label.new()
		_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_notice.add_theme_constant_override("outline_size", 6)
		_notice.add_theme_font_size_override("font_size", 24)
		add_child(_notice)
	var player := $Player as Player
	var feed := player.ViewportCenter if player.ViewportCenter.visible else player.ViewportRight
	_notice.position = feed.get_global_rect().position + Vector2(16, 16)
	_notice.text = "Fixtures %d%%" % settings.fixtures
	_notice.modulate = Color.WHITE
	if _fade:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(_notice, "modulate:a", 0.0, 0.4).set_delay(1.3)


func save_view() -> Error:
	var config := ConfigFile.new()
	for key in CONTROLS:
		config.set_value("perspective", key, settings[key])
	return config.save(PROFILE)


func apply_view(matched: bool) -> void:
	_resize_fixtures()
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
