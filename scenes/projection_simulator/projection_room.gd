extends Node3D

const RIG := preload("res://Player.tscn")
const PROJECTED_WALL := preload("res://scenes/projection_simulator/projected_wall.gdshader")
const WALLS := ["Left", "Center", "Right", "Back"]
const CORNERS := ["Left-Center", "Center-Right", "Right-Back", "Back-Left"]
const WALL_YAWS := [90.0, 0.0, -90.0, 180.0]
const WALL_WIDTH_PX := 768
const DEFAULT_DIMENSIONS := Vector3(165.0, 90.0, 165.0) * 0.0254

enum Mode { CURRENT_RIG, ROOM_MATCHED, MANUAL }

var dimensions := DEFAULT_DIMENSIONS
var source_aspect := Vector2i(16, 9)
var screen_distance := 4.0
var mode := Mode.CURRENT_RIG
var capture_eye := Vector3.ZERO

var observer: Camera3D
var source_viewport: SubViewport
var player: Player
var _wall_meshes: Array[MeshInstance3D] = []
var _wall_materials: Array[ShaderMaterial] = []
var _rig_cameras: Array[Camera3D] = []
var _test_cameras: Array[Camera3D] = []
var _wall_adjustments: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _floor: MeshInstance3D
var _ceiling: MeshInstance3D


func setup(source: PackedScene, source_parent: Node) -> bool:
	source_viewport = SubViewport.new()
	source_viewport.name = "ProjectorFeeds"
	source_viewport.own_world_3d = true
	source_viewport.gui_disable_input = true
	source_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	set_source_aspect(source_aspect)
	source_parent.add_child(source_viewport)

	var content := source.instantiate()
	if not content is Node3D:
		content.free()
		push_error("Simulator source must have a Node3D root.")
		return false
	player = content.get_node_or_null("Player") as Player
	if player == null:
		player = RIG.instantiate() as Player
		content.add_child(player)
	player.display_mode = Player.DisplayMode.WALLS_4
	source_viewport.add_child(content)
	player.set_display_mode(Player.DisplayMode.WALLS_4)
	player.set_process_unhandled_key_input(false)

	var feeds: Array[ViewportTexture] = []
	var containers := player.get_subviewport_containers()
	for index in WALLS.size():
		var feed := containers[index].get_node("SubViewport") as SubViewport
		feed.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var rig_camera := player.get_cameras()[index]
		_rig_cameras.append(rig_camera)
		var test_camera := Camera3D.new()
		test_camera.name = "SimulatorCamera"
		test_camera.keep_aspect = Camera3D.KEEP_WIDTH
		test_camera.cull_mask = rig_camera.cull_mask
		test_camera.environment = rig_camera.environment
		feed.add_child(test_camera)
		_test_cameras.append(test_camera)
		feeds.append(feed.get_texture())
	var floor_feed := containers[4].get_node("SubViewport") as SubViewport
	floor_feed.render_target_update_mode = SubViewport.UPDATE_DISABLED

	for index in WALLS.size():
		var material := ShaderMaterial.new()
		material.shader = PROJECTED_WALL
		material.set_shader_parameter("wall_image", feeds[index])
		_wall_materials.append(material)
		_wall_meshes.append(_make_surface(WALLS[index], material))

	var finish := StandardMaterial3D.new()
	finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	finish.albedo_color = Color("#282a31")
	_floor = _make_surface("UnprojectedFloor", finish)
	_ceiling = _make_surface("UnprojectedCeiling", finish)
	_floor.rotation_degrees.x = -90.0
	_ceiling.rotation_degrees.x = 90.0

	observer = Camera3D.new()
	observer.name = "Observer"
	observer.near = 0.025
	observer.fov = 65.0
	add_child(observer)
	observer.make_current()
	set_dimensions(dimensions)
	set_mode(Mode.CURRENT_RIG)
	return true


func set_source_aspect(aspect: Vector2i) -> void:
	source_aspect = aspect
	var height := roundi(float(WALL_WIDTH_PX * aspect.y) / aspect.x)
	source_viewport.size = Vector2i(WALL_WIDTH_PX * WALLS.size(), height)
	if not _test_cameras.is_empty():
		_update_cameras()


func set_dimensions(value: Vector3) -> void:
	dimensions = value
	var half_x := value.x * 0.5
	var half_z := value.z * 0.5
	var centers := [
		Vector3(-half_x, 0.0, 0.0), Vector3(0.0, 0.0, -half_z),
		Vector3(half_x, 0.0, 0.0), Vector3(0.0, 0.0, half_z)
	]
	for index in WALLS.size():
		var wall := _wall_meshes[index]
		var center: Vector3 = centers[index]
		wall.position = center + Vector3.UP * value.y * 0.5
		wall.rotation_degrees.y = WALL_YAWS[index]
		(wall.mesh as QuadMesh).size = Vector2(value.z if index % 2 == 0 else value.x, value.y)

	(_floor.mesh as QuadMesh).size = Vector2(value.x, value.z)
	(_ceiling.mesh as QuadMesh).size = Vector2(value.x, value.z)
	_ceiling.position.y = value.y
	move_observer(Vector3.ZERO)
	capture_eye = _inside_room(capture_eye)
	_update_cameras()


func center_observer() -> void:
	observer.position = Vector3(0.0, dimensions.y * 0.5, 0.0)


func show_corner(index: int) -> void:
	var corners := [
		Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)
	]
	var corner: Vector2 = corners[index]
	var target := Vector3(corner.x * dimensions.x * 0.5, dimensions.y * 0.43,
		corner.y * dimensions.z * 0.5)
	observer.look_at(target)


func move_observer(delta: Vector3) -> void:
	observer.position = _inside_room(observer.position + delta)


func _inside_room(point: Vector3) -> Vector3:
	var limit := Vector3(dimensions.x * 0.5 - 0.12, dimensions.y - 0.12,
		dimensions.z * 0.5 - 0.12)
	return point.clamp(Vector3(-limit.x, 0.12, -limit.z), limit)


func wall_adjustment(index: int) -> Vector3:
	return _wall_adjustments[index]


func set_wall_adjustment(index: int, adjustment: Vector3) -> void:
	_wall_adjustments[index] = adjustment
	set_mode(Mode.MANUAL)


func match_to_observer() -> void:
	capture_eye = observer.position
	set_mode(Mode.ROOM_MATCHED)


func set_screen_distance(distance: float) -> void:
	screen_distance = distance
	_update_cameras()


func set_mode(value: Mode) -> void:
	mode = value
	_update_cameras()


func corner_geometry(index: int) -> Dictionary:
	var next := (index + 1) % WALLS.size()
	var right_edge := _screen_ray(index, Vector2(1.0, 1.0))
	var left_edge := _screen_ray(next, Vector2(0.0, 1.0))
	return {
		"bottom_ray_angle_deg": rad_to_deg(right_edge.angle_to(left_edge)),
		"bottom_y_m": [_screen_plane_height(index, right_edge),
			_screen_plane_height(next, left_edge)]
	}


func _screen_ray(index: int, uv: Vector2) -> Vector3:
	var camera := _active_camera(index)
	var feed_scale: Vector2 = _wall_materials[index].get_shader_parameter("feed_scale")
	var ndc := (uv * 2.0 - Vector2.ONE) * feed_scale * Vector2(1.0, -1.0)
	var local := camera.get_camera_projection().inverse() * Vector4(ndc.x, ndc.y, 0.0, 1.0)
	return (camera.global_basis * Vector3(local.x, local.y, local.z)).normalized()


func _screen_plane_height(index: int, ray: Vector3) -> Variant:
	var wall := _wall_meshes[index]
	var normal := wall.global_basis.z
	var origin := _active_camera(index).global_position
	var toward_wall := normal.dot(ray)
	if toward_wall >= -0.000001:
		return null
	var wall_in_scene := wall.global_position * (screen_distance * 2.0 / dimensions.z)
	var distance := normal.dot(wall_in_scene - origin) / toward_wall
	if distance < 0.0:
		return null
	return (origin + ray * distance).y


func _active_camera(index: int) -> Camera3D:
	return _rig_cameras[index] if mode == Mode.CURRENT_RIG else _test_cameras[index]


func _update_cameras() -> void:
	var physical_scale := screen_distance * 2.0 / dimensions.z
	var aspect := float(source_viewport.size.x / float(WALLS.size())) / source_viewport.size.y
	for index in WALLS.size():
		var rig := _rig_cameras[index]
		var test_camera := _test_cameras[index]
		var feed_scale := Vector2.ONE
		match mode:
			Mode.CURRENT_RIG:
				rig.make_current()
			Mode.ROOM_MATCHED:
				feed_scale = _fit_wall(index, test_camera, rig, physical_scale, aspect)
			Mode.MANUAL:
				var adjustment := _wall_adjustments[index]
				var angles := Vector3(deg_to_rad(adjustment.z), deg_to_rad(adjustment.y), 0.0)
				test_camera.keep_aspect = rig.keep_aspect
				test_camera.global_transform = rig.global_transform * Transform3D(
					Basis.from_euler(angles), Vector3(0.0, 0.0, -adjustment.x)
				)
				test_camera.set_perspective(rig.fov, rig.near, rig.far)
		if mode != Mode.CURRENT_RIG:
			test_camera.make_current()
		_wall_materials[index].set_shader_parameter("feed_scale", feed_scale)


func _fit_wall(
	index: int, camera: Camera3D, rig: Camera3D, scale: float, aspect: float
) -> Vector2:
	var wall := _wall_meshes[index]
	# A shared eye and frusta that pass through the actual screen corners.
	camera.global_transform = Transform3D(wall.global_basis, capture_eye * scale)
	var center := camera.to_local(wall.global_position * scale)
	var near_scale := rig.near / -center.z
	var screen_size := (wall.mesh as QuadMesh).size * scale * near_scale
	# Pad the frustum to the feed aspect, then crop the unused pixels on the wall.
	var feed_width := maxf(screen_size.x, screen_size.y * aspect)
	var feed_size := Vector2(feed_width, feed_width / aspect)
	# Camera3D's frustum projection queries also assume a vertical extent in Godot 4.6.
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.set_frustum(feed_size.y, Vector2(center.x, center.y) * near_scale, rig.near, rig.far)
	return screen_size / feed_size


func _make_surface(label: String, material: Material) -> MeshInstance3D:
	var surface := MeshInstance3D.new()
	surface.name = label
	surface.mesh = QuadMesh.new()
	surface.material_override = material
	add_child(surface)
	return surface
