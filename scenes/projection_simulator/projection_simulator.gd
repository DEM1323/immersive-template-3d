extends Control

const Room := preload("res://scenes/projection_simulator/projection_room.gd")
const ASPECTS := [Vector2i(16, 9), Vector2i(16, 10), Vector2i(4, 3), Vector2i(1, 1)]
const ASPECT_LABELS := ["16:9", "16:10", "4:3", "1:1"]

@export var source_scene: PackedScene

var _room := Room.new()
var _observer_view: SubViewport
var _panel: VBoxContainer
var _status: Label
var _floor_status: Label
var _corner_choice: OptionButton
var _wall_choice: OptionButton
var _aspect_choice: OptionButton
var _mode_choice: OptionButton
var _inputs: Dictionary[String, SpinBox] = {}
var _looking := false


func _ready() -> void:
	var source_path := _argument("--source=")
	if not source_path.is_empty():
		source_scene = load(source_path) as PackedScene
	_build_layout()
	if source_scene == null or not _room.setup(source_scene, self):
		_status.text = "Could not load the source scene."
		get_tree().quit(1)
		return
	_configure_controls()
	if not _apply_startup_options() or not _apply_camera_options():
		get_tree().quit(1)
		return
	_select_corner(0)
	var capture_path := _argument("--capture-dir=")
	if not capture_path.is_empty():
		_capture_corners(capture_path)


func _build_layout() -> void:
	var columns := HBoxContainer.new()
	add_child(columns)
	columns.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 310
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	columns.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 12)
	scroll.add_child(margin)
	_panel = VBoxContainer.new()
	_panel.add_theme_constant_override("separation", 7)
	margin.add_child(_panel)
	_heading("Projection Simulator")
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_status)

	var display := SubViewportContainer.new()
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.stretch = true
	display.mouse_default_cursor_shape = Control.CURSOR_DRAG
	columns.add_child(display)
	display.gui_input.connect(_look_input)
	display.mouse_exited.connect(func() -> void: _looking = false)
	_observer_view = SubViewport.new()
	_observer_view.own_world_3d = true
	_observer_view.gui_disable_input = true
	_observer_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_observer_view.msaa_3d = Viewport.MSAA_2X
	display.add_child(_observer_view)
	_observer_view.add_child(_room)


func _configure_controls() -> void:
	var dimensions := _room.dimensions
	_corner_choice = _choices("Corner", Room.CORNERS, _select_corner)
	_number("eye", "Eye height", 0.12, dimensions.y - 0.12, 0.001,
		dimensions.y * 0.5, "m", _set_eye_height)
	_number("fov", "Observer field of view", 40, 100, 1, 65, "deg", _set_fov)
	_button("Center observer", _center_eye)

	_heading("Capture cameras")
	_mode_choice = _choices("Projection", ["Current rig", "Room matched", "Manual"], _set_mode)
	_floor_status = Label.new()
	_floor_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_floor_status.tooltip_text = "Virtual Y where each bottom ray hits its wall plane. The floor is Y=0."
	_panel.add_child(_floor_status)
	_number("distance", "Virtual center-wall distance", 0.5, 20, 0.01, 4, "m", _set_distance)
	_button("Match to observer position", _match_observer)
	_wall_choice = _choices("Adjust camera", Room.WALLS, _read_wall)
	_number("forward", "Toward wall", -3.5, 3.5, 0.01, 0, "m", _set_wall)
	_number("yaw", "Turn left / right", -45, 45, 0.1, 0, "deg", _set_wall)
	_number("pitch", "Tilt up / down", -45, 45, 0.1, 0, "deg", _set_wall)
	_inputs["distance"].tooltip_text = "Center-to-screen distance used by Room matched mode."
	_inputs["pitch"].tooltip_text = "Positive tilts up. Negative tilts down."
	_inputs["yaw"].tooltip_text = "Positive turns left. Negative turns right."

	_heading("Physical room")
	_number("width", "Left to right", 1, 20, 0.001, dimensions.x, "m", _set_dimensions)
	_number("depth", "Front to back", 1, 20, 0.001, dimensions.z, "m", _set_dimensions)
	_number("height", "Projected height", 1, 10, 0.001, dimensions.y, "m", _set_dimensions)
	_aspect_choice = _choices("Feed aspect", ASPECT_LABELS, _set_aspect)

func _process(delta: float) -> void:
	if not is_instance_valid(_room.player) or get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var motion := Vector3(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		0.0,
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	)
	if not motion.is_zero_approx():
		var heading := Basis(Vector3.UP, _room.observer.rotation.y)
		_room.move_observer(heading * motion.normalized() * delta * 1.4)
		_update_status()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or _corner_choice == null:
		return
	if key.physical_keycode >= KEY_1 and key.physical_keycode <= KEY_4:
		_select_corner(key.physical_keycode - KEY_1)
		get_viewport().set_input_as_handled()


func _look_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_looking = event.pressed
		if _looking:
			get_viewport().gui_release_focus()
	if event is InputEventMouseMotion and _looking:
		_room.observer.rotation.y -= event.relative.x * 0.004
		_room.observer.rotation.x = clampf(
			_room.observer.rotation.x - event.relative.y * 0.004, -1.45, 1.45
		)


func _select_corner(index: int) -> void:
	_corner_choice.select(index)
	_room.show_corner(index)
	_update_floor_status()
	_update_status()


func _center_eye() -> void:
	_room.center_observer()
	_inputs["eye"].set_value_no_signal(_room.observer.position.y)
	_select_corner(_corner_choice.selected)


func _set_eye_height(height: float) -> void:
	_room.observer.position.y = height
	_update_status()


func _set_fov(degrees: float) -> void:
	_room.observer.fov = degrees


func _set_dimensions(_unused: float) -> void:
	_room.set_dimensions(Vector3(_value("width"), _value("height"), _value("depth")))
	_inputs["eye"].max_value = _room.dimensions.y - 0.12
	_inputs["eye"].set_value_no_signal(_room.observer.position.y)
	_select_corner(_corner_choice.selected)


func _set_aspect(index: int) -> void:
	_room.set_source_aspect(ASPECTS[index])
	_update_status()
	await get_tree().process_frame
	_update_floor_status()


func _match_observer() -> void:
	_set_mode(Room.Mode.ROOM_MATCHED)


func _set_mode(index: int) -> void:
	_mode_choice.select(index)
	if index == Room.Mode.ROOM_MATCHED:
		_room.match_to_observer()
	else:
		_room.set_mode(index as Room.Mode)
	_update_floor_status()
	_update_status()


func _set_distance(distance: float) -> void:
	_room.set_screen_distance(distance)
	_update_floor_status()


func _read_wall(index: int) -> void:
	var adjustment := _room.wall_adjustment(index)
	_inputs["forward"].set_value_no_signal(adjustment.x)
	_inputs["yaw"].set_value_no_signal(adjustment.y)
	_inputs["pitch"].set_value_no_signal(adjustment.z)


func _set_wall(_unused: float) -> void:
	var adjustment := Vector3(_value("forward"), _value("yaw"), _value("pitch"))
	_room.set_wall_adjustment(_wall_choice.selected, adjustment)
	_mode_choice.select(Room.Mode.MANUAL)
	_update_floor_status()
	_update_status()


func _update_floor_status() -> void:
	var geometry := _room.corner_geometry(_corner_choice.selected)
	var labels := PackedStringArray()
	for height: Variant in geometry["bottom_y_m"]:
		labels.append("outside wall" if height == null else "%.2f m" % snappedf(height, 0.01))
	_floor_status.text = "Bottom corner height: %s / %s" % [labels[0], labels[1]]


func _update_status() -> void:
	var eye := _room.observer.position
	var dimensions := _room.dimensions
	_status.text = "Drag to look. WASD to walk. 1-4 for corners.\n"
	_status.text += "Eye X %.2f  Y %.2f  Z %.2f m\n" % [eye.x, eye.y, eye.z]
	_status.text += "Wall ratios %.2f side / %.2f front" % [
		dimensions.z / dimensions.y, dimensions.x / dimensions.y
	]
	if _room.mode == Room.Mode.ROOM_MATCHED:
		var match_point := _room.capture_eye
		_status.text += "\nMatched at X %.2f  Y %.2f  Z %.2f m" % [
			match_point.x, match_point.y, match_point.z
		]


func _heading(label: String) -> void:
	var heading := Label.new()
	heading.text = label
	heading.add_theme_font_size_override("font_size", 19)
	_panel.add_child(heading)


func _row(label: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	_panel.add_child(row)
	var caption := Label.new()
	caption.text = label
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	return row


func _choices(label: String, items: Array, selected: Callable) -> OptionButton:
	var choice := OptionButton.new()
	for item in items:
		choice.add_item(item)
	_row(label).add_child(choice)
	choice.item_selected.connect(selected)
	return choice


func _button(label: String, action: Callable, parent: Control = null) -> void:
	var button := Button.new()
	button.text = label
	(parent if parent != null else _panel).add_child(button)
	button.pressed.connect(action)


func _number(
	key: String, label: String, low: float, high: float,
	step_size: float, initial: float, unit: String, changed: Callable
) -> void:
	var spin := SpinBox.new()
	spin.min_value = low
	spin.max_value = high
	spin.step = step_size
	spin.value = initial
	spin.suffix = unit
	_row(label).add_child(spin)
	_inputs[key] = spin
	spin.value_changed.connect(changed)


func _value(key: String) -> float:
	return _inputs[key].value


func _argument(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.trim_prefix(prefix)
	return ""


func _apply_startup_options() -> bool:
	var room_arg := _argument("--room-size=")
	if not room_arg.is_empty():
		var dimensions := _parse_coordinates(room_arg)
		if dimensions.size() != 3:
			push_error("--room-size needs width,height,depth in meters.")
			return false
		_inputs["width"].set_value_no_signal(dimensions[0])
		_inputs["height"].set_value_no_signal(dimensions[1])
		_inputs["depth"].set_value_no_signal(dimensions[2])
		_set_dimensions(0.0)
	_center_eye()

	var eye_arg := _argument("--eye=")
	if not eye_arg.is_empty():
		var eye := _parse_coordinates(eye_arg)
		if eye.size() != 3:
			push_error("--eye needs x,y,z in meters.")
			return false
		_room.observer.position = Vector3(eye[0], eye[1], eye[2])
		_room.move_observer(Vector3.ZERO)
		_inputs["eye"].set_value_no_signal(_room.observer.position.y)

	var aspect_arg := _argument("--feed-aspect=")
	if not aspect_arg.is_empty():
		var aspect_index := ASPECT_LABELS.find(aspect_arg)
		if aspect_index == -1:
			push_error("--feed-aspect must be 16:9, 16:10, 4:3, or 1:1.")
			return false
		_aspect_choice.select(aspect_index)
		_set_aspect(aspect_index)

	var fov_arg := _argument("--observer-fov=")
	if not fov_arg.is_empty():
		if not fov_arg.is_valid_float() or not is_finite(fov_arg.to_float()):
			push_error("--observer-fov needs a vertical angle in degrees.")
			return false
		_inputs["fov"].value = fov_arg.to_float()
	return true


func _apply_camera_options() -> bool:
	var distance_arg := _argument("--screen-distance=")
	if not distance_arg.is_empty():
		if not distance_arg.is_valid_float() or not is_finite(distance_arg.to_float()):
			push_error("--screen-distance needs the virtual center-wall distance in meters.")
			return false
		_inputs["distance"].value = distance_arg.to_float()
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("--wall-adjust="):
			continue
		var adjustment := argument.trim_prefix("--wall-adjust=").split(",", true, 1)
		var index: int = Room.WALLS.find(adjustment[0].strip_edges().capitalize())
		if index == -1 or adjustment.size() != 2:
			push_error("--wall-adjust needs wall,forward_m,yaw_deg,pitch_deg.")
			return false
		var values := _parse_coordinates(adjustment[1])
		if values.size() != 3:
			push_error("--wall-adjust needs three numeric values after the wall name.")
			return false
		_wall_choice.select(index)
		_inputs["forward"].set_value_no_signal(values[0])
		_inputs["yaw"].set_value_no_signal(values[1])
		_inputs["pitch"].set_value_no_signal(values[2])
		_set_wall(0.0)
	return true


func _parse_coordinates(value: String) -> PackedFloat32Array:
	var parts := value.split(",")
	var coordinates := PackedFloat32Array()
	for part in parts:
		var text := part.strip_edges()
		if not text.is_valid_float() or not is_finite(text.to_float()):
			return PackedFloat32Array()
		coordinates.append(text.to_float())
	return coordinates


func _capture_corners(folder: String) -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Corner captures require the GL renderer. Run without --headless.")
		get_tree().quit(1)
		return
	var output := ProjectSettings.globalize_path(folder)
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		push_error("Could not create capture directory: " + output)
		get_tree().quit(1)
		return
	var manifest := {
		"source": source_scene.resource_path,
		"room_m": [_room.dimensions.x, _room.dimensions.y, _room.dimensions.z],
		"eye_m": [_room.observer.position.x, _room.observer.position.y, _room.observer.position.z],
		"observer_vertical_fov_deg": _room.observer.fov,
		"feed_aspect": ASPECT_LABELS[_aspect_choice.selected],
		"screen_distance_m": _room.screen_distance,
		"captures": [],
		"corner_geometry": {}
	}
	var comparison := Room.Mode.ROOM_MATCHED
	var profile_names := ["current-rig", "room-matched"]
	if _room.mode == Room.Mode.MANUAL:
		comparison = Room.Mode.MANUAL
		profile_names[1] = "manual"
		var adjustments := {}
		for index in Room.WALLS.size():
			var value := _room.wall_adjustment(index)
			adjustments[Room.WALLS[index]] = [value.x, value.y, value.z]
		manifest["wall_adjustments_forward_m_yaw_deg_pitch_deg"] = adjustments
	for profile in [Room.Mode.CURRENT_RIG, comparison]:
		_set_mode(profile)
		for index in Room.CORNERS.size():
			_select_corner(index)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var image := _observer_view.get_texture().get_image()
			var name: String = profile_names[0 if profile == Room.Mode.CURRENT_RIG else 1]
			var filename: String = "%s-%s.png" % [name, Room.CORNERS[index].to_lower()]
			if image == null or image.save_png(output.path_join(filename)) != OK:
				push_error("Could not save " + filename)
				get_tree().quit(1)
				return
			manifest["captures"].append(filename)
			manifest["corner_geometry"][filename] = _room.corner_geometry(index)
	var file := FileAccess.open(output.path_join("manifest.json"), FileAccess.WRITE)
	if file == null:
		push_error("Could not write capture manifest.")
		get_tree().quit(1)
		return
	file.store_string(JSON.stringify(manifest, "\t") + "\n")
	file.close()
	print("Saved %d corner captures to %s" % [manifest["captures"].size(), output])
	get_tree().quit()
