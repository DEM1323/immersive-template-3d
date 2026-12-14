extends "res://scenes/projection_simulator/projection_simulator.gd"

const Cube := preload("res://scenes/hospice_room/hospice_cube.gd")

var _cube: Cube
var _feedback: Label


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
	_heading("Room perspective")
	for key in Cube.CONTROLS:
		var spec: Array = Cube.CONTROLS[key]
		_number(key, spec[0], spec[1], spec[2], spec[3], _cube.settings[key], spec[5], _changed)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(actions)
	_button("Save view", _save_view, actions)
	_button("Reset", _reset_view, actions)
	_button("Headwall", _face_headwall, actions)
	_feedback = Label.new()
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.text = "Affects all four wall feeds."
	_panel.add_child(_feedback)
	_heading("Observer")
	super()
	_corner_choice.add_item("Headwall")
	for spin in _inputs.values():
		spin.custom_minimum_size.x = 122
	_inputs["distance"].step = 0.0001
	_inputs["distance"].value = _room.dimensions.z * 0.5
	_inputs["source_height"].max_value = _height_limit()


func _face_headwall() -> void:
	_room.observer.rotation = Vector3.ZERO
	_corner_choice.select(Room.CORNERS.size())
	_update_floor_status()
	_update_status()


func _select_corner(index: int) -> void:
	if _cube and index == Room.CORNERS.size():
		_face_headwall()
	else:
		super(index)


func _update_floor_status() -> void:
	if _cube and _corner_choice.selected == Room.CORNERS.size():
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
	_feedback.text = "Preview only. Save to keep."


func _reset_view() -> void:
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
