extends "res://scenes/projection_simulator/projection_simulator.gd"

const Cube := preload("res://scenes/hospice_room/hospice_cube.gd")

const MOUSE_POINTER := -2

var _cube: Cube
var _feedback: Label
var _fixture_choice: OptionButton
var _fixture_slider: HSlider
var _fixture_default: Button
var _selected := "Headwall"
var _tap_start := Vector2.ZERO
var _pointer := -1


func _ready() -> void:
	super()
	if _cube and _argument("--capture-dir=").is_empty():
		get_window().title = "Hospice Cube | Projection Simulator"
		_face_headwall()
		if _argument("--observer-fov=").is_empty():
			_fit_headwall.call_deferred()


func _fit_headwall() -> void:
	# Show both ends of the wall on startup, including in a narrow preview.
	var viewport_size := _observer_view.size
	var aspect := float(viewport_size.x) / maxi(1, viewport_size.y)
	_inputs["fov"].value = maxf(65.0, ceilf(rad_to_deg(2 * atan(1.01 / aspect))))


func _row(label: String) -> HBoxContainer:
	if _cube:
		match label:
			"Virtual center-wall distance":
				label = "Wall distance"
			"Observer field of view":
				label = "Observer FOV"
			"Corner":
				label = "Face"
	return super(label)


func _configure_controls() -> void:
	_cube = _room.player.get_parent() as Cube
	if not _cube:
		super()
		return
	_heading("Fixture size")
	var labels := []
	for item in Cube.Fixtures.ITEMS.values():
		labels.append(item[0])
	_fixture_choice = _choices("Edit", labels, _select_fixture)
	_fixture_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fixture_slider = HSlider.new()
	_fixture_slider.min_value = Cube.Fixtures.MIN_SIZE
	_fixture_slider.max_value = Cube.Fixtures.MAX_SIZE
	_fixture_slider.step = 1
	_fixture_slider.custom_minimum_size.y = 30
	_panel.add_child(_fixture_slider)
	_fixture_slider.value_changed.connect(_size_changed)
	var row := HBoxContainer.new()
	_panel.add_child(row)
	_fixture_default = Button.new()
	_fixture_default.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fixture_default.pressed.connect(_use_default)
	row.add_child(_fixture_default)
	var spin := SpinBox.new()
	_fixture_slider.share(spin)
	spin.suffix = "%"
	row.add_child(spin)
	_inputs["individual"] = spin
	_refresh_fixture()
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(actions)
	_button("Save view", _save_view, actions)
	_button("Reset", _reset_view, actions)
	_button("Window", _face_window, actions)
	_feedback = Label.new()
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.text = "Pick a fixture in the room or use Edit."
	_panel.add_child(_feedback)
	_heading("Room perspective")
	for key in Cube.CONTROLS:
		var spec: Array = Cube.CONTROLS[key]
		_number(key, spec[0], spec[1], spec[2], spec[3], _cube.settings[key], spec[5], _changed)
	_heading("Observer")
	super()
	for label in ["Entry", "Headwall", "Window", "TV"]:
		_corner_choice.add_item(label)
	for input_box in _inputs.values():
		input_box.custom_minimum_size.x = 122
	_inputs["distance"].step = 0.0001
	_inputs["distance"].value = _room.dimensions.z * 0.5
	_inputs["source_height"].max_value = _height_limit()


func _select_fixture(index: int) -> void:
	_selected = Cube.Fixtures.ITEMS.keys()[index]
	_face_wall(Cube.Fixtures.ITEMS[_selected][1])
	_refresh_fixture()


func _refresh_fixture() -> void:
	_fixture_choice.select(Cube.Fixtures.ITEMS.keys().find(_selected))
	var base: float = _cube.settings.fixtures
	_fixture_slider.set_value_no_signal(_cube.fixtures.percent(_selected, base))
	_fixture_default.text = "Use %d%%" % (Cube.Fixtures.DOOR_SIZE if _selected == "Door" else base)
	_fixture_default.disabled = not _cube.fixtures.overrides.has(_selected)


func _size_changed(value: float) -> void:
	_cube.fixtures.overrides[_selected] = value
	_cube.fixtures.resize(_cube.settings.fixtures)
	_fixture_default.disabled = false
	_feedback.text = "Preview only. Save to keep."


func _use_default() -> void:
	_cube.fixtures.overrides.erase(_selected)
	_cube.fixtures.resize(_cube.settings.fixtures)
	_refresh_fixture()
	_feedback.text = "Preview only. Save to keep."


func _face_headwall() -> void:
	_face_wall(1)


func _face_window() -> void:
	_select_fixture(Cube.Fixtures.ITEMS.keys().find("Window"))


func _face_wall(wall: int) -> void:
	_room.observer.rotation_degrees = Vector3(0.0, Room.WALL_YAWS[wall], 0.0)
	_corner_choice.select(Room.CORNERS.size() + wall)
	_update_floor_status()
	_update_status()


func _select_corner(index: int) -> void:
	if _cube and index >= Room.CORNERS.size():
		_face_wall(index - Room.CORNERS.size())
	else:
		super(index)


func _update_floor_status() -> void:
	if _cube and _corner_choice.selected >= Room.CORNERS.size():
		_floor_status.text = "Select a corner to compare floor heights."
	else:
		super()


func _height_limit() -> float:
	return minf(2.1, _value("room_scale") * 2.286 - 0.12)


func _changed(_new_value: float) -> void:
	_inputs["source_height"].max_value = _height_limit()
	for key in Cube.CONTROLS:
		_cube.settings[key] = _value(key)
	_cube.apply_view(_room.mode == Room.Mode.ROOM_MATCHED)
	_refresh_fixture()
	_feedback.text = "Preview only. Save to keep."


func _reset_view() -> void:
	_cube.fixtures.overrides.clear()
	_inputs["source_height"].max_value = 2.1
	for key in Cube.CONTROLS:
		_inputs[key].set_value_no_signal(Cube.CONTROLS[key][4])
	_changed(0.0)


func _save_view() -> void:
	var err := _cube.save_view()
	_feedback.text = "Saved for the hospice cube." if err == OK else error_string(err)


func _set_mode(index: int) -> void:
	super(index)
	if _cube:
		_cube.apply_view(index == Room.Mode.ROOM_MATCHED)


func _set_wall(value: float) -> void:
	super(value)
	if _cube:
		_cube.apply_view(false)


func _look_input(event: InputEvent) -> void:
	super(event)
	if not _cube or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_pointer_event(MOUSE_POINTER, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenTouch:
		_pointer_event(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventMouseMotion and _pointer == MOUSE_POINTER:
		_check_drag(event.position)
	elif event is InputEventScreenDrag and _pointer == event.index:
		_check_drag(event.position)


func _check_drag(point: Vector2) -> void:
	if point.distance_to(_tap_start) > 8.0:
		_pointer = -1


func _pointer_event(id: int, point: Vector2, down: bool, canceled: bool) -> void:
	if down:
		if _pointer == -1 or _pointer == id:
			_pointer = id
			_tap_start = point
	elif _pointer == id:
		_pointer = -1
		if not canceled and point.distance_to(_tap_start) <= 8.0:
			_tap_projected_wall(point)


func _tap_projected_wall(point: Vector2) -> void:
	# First intersect the observer ray with the physical screen. Then use the
	# active feed's cropped projection to raycast in the separate source world.
	var origin := _room.observer.project_ray_origin(point)
	var direction := _room.observer.project_ray_normal(point)
	for index in Room.WALLS.size():
		var wall := _room._wall_meshes[index]
		var plane := Plane(wall.global_basis.z, wall.global_position)
		var hit: Variant = plane.intersects_ray(origin, direction)
		if hit == null:
			continue
		var local := wall.to_local(hit)
		var size := (wall.mesh as QuadMesh).size
		var uv := Vector2(0.5 + local.x / size.x, 0.5 - local.y / size.y)
		if not Rect2(Vector2.ZERO, Vector2.ONE).has_point(uv):
			continue
		var eye := _room._active_camera(index).global_position
		var ray := _room._screen_ray(index, uv)
		var query := PhysicsRayQueryParameters3D.create(eye, eye + ray * 30.0)
		var world := _room._active_camera(index).get_world_3d()
		var target := world.direct_space_state.intersect_ray(query)
		if target.get("collider") is ImmersiveInteractable3D:
			target.collider.trigger_tap(target.position, index)
			_selected = "Window"
		else:
			var key := _cube.fixtures.pick(eye, ray)
			if key.is_empty():
				return
			_selected = key
		_refresh_fixture()
		return
