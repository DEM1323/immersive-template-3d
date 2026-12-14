extends RefCounted

const WALL_DISTANCE := 2.0955
const WALL_SHADER := preload("res://scenes/hospice_room/fixture_wall.gdshader")
const SHADOW := preload("res://scenes/hospice_room/fixture_shadow.gdshader")
const MIN_SIZE := 60
const MAX_SIZE := 100
const DOOR_SIZE := 85
# Labels and wall indices follow the physical four-feed order.
const ITEMS := {
	"Headwall": ["Headwall cabinet", 1],
	"ServiceRail": ["Medical service rail", 1],
	"Artwork": ["Framed artwork", 1],
	"CallStation": ["Nurse call station", 1],
	"BedSwitch": ["Headwall switch", 1],
	"ServiceKey": ["Service key plate", 1],
	"BedOutlet1": ["White outlet 1", 1],
	"BedOutlet2": ["White outlet 2", 1],
	"BedOutlet3": ["Red outlet 1", 1],
	"BedOutlet4": ["Red outlet 2", 1],
	"Window": ["Window and shade", 2],
	"Television": ["Television", 3],
	"BackOutlet1": ["TV wall left outlet", 3],
	"BackOutlet2": ["TV wall right outlet", 3],
	"Door": ["Entry door", 0],
	"EntrySwitch": ["Entry switch", 0],
	"EntryThermostat": ["Thermostat", 0],
}
const WALLS := {"Headwall": "CenterWall", "Television": "RearWall", "Window": "WindowWall"}

var overrides: Dictionary[String, float] = {}
var _groups: Dictionary[String, Node3D] = {}
var _anchors: Dictionary[String, Vector3] = {}
var _walls: Dictionary[String, ShaderMaterial] = {}
var _meshes: Dictionary[String, MeshInstance3D] = {}


func mount(contents: Node3D) -> void:
	for key in ITEMS:
		var part := contents.get_node(key) as MeshInstance3D
		var anchor := part.position
		match ITEMS[key][1]:
			0:
				anchor.z = WALL_DISTANCE
			1:
				anchor.x = -WALL_DISTANCE
			2:
				anchor = Vector3(-0.6, 1.5, -WALL_DISTANCE)
			3:
				anchor.x = WALL_DISTANCE
		if key == "Door":
			anchor.y = 0.0
		elif key == "Headwall" or key == "Television":
			anchor.y = 1.35
		var group := Node3D.new()
		group.name = WALLS.get(key, key) + "Fixtures"
		contents.add_child(group)
		part.reparent(group, false)
		if key == "Window":
			# Preserve the shade's local travel and the window's touch volume.
			for node in ["ShadeCloth", "ShadeRail", "GardenWindow"]:
				contents.get_node(node).reparent(group, false)
		if key in WALLS:
			var wall := contents.get_node(WALLS[key]) as MeshInstance3D
			var original := wall.get_active_material(0) as StandardMaterial3D
			var material := ShaderMaterial.new()
			material.shader = WALL_SHADER
			material.set_shader_parameter("bake", original.albedo_texture)
			material.set_shader_parameter("window_wall", key == "Window")
			material.set_shader_parameter("shadow_width", 0.65 if key == "Television" else 1.5)
			material.set_shader_parameter("pivot", Vector2(anchor.x if key == "Window" else 0.0, anchor.y))
			wall.material_override = material
			_walls[key] = material
		else:
			_add_shadow(group, part, anchor, ITEMS[key][1])
		_groups[key] = group
		_anchors[key] = anchor
		_meshes[key] = part


func _add_shadow(group: Node3D, part: MeshInstance3D, anchor: Vector3, wall: int) -> void:
	var proxy := MeshInstance3D.new()
	var size := part.get_aabb().size
	var face := Vector2(size.x if wall == 0 else size.z, size.y)
	if part.name == "ServiceRail":
		# The flow tubes extend above the opaque faceplate.
		face.y = 0.145
	var blur := clampf(face.y * 0.085, 0.012, 0.055)
	var quad := QuadMesh.new()
	quad.size = face + Vector2.ONE * blur * 4.0
	var material := ShaderMaterial.new()
	material.shader = SHADOW
	material.set_shader_parameter("face", face)
	material.set_shader_parameter("blur", blur)
	quad.material = material
	proxy.mesh = quad
	proxy.rotation.y = [PI, PI / 2, 0.0, -PI / 2][wall]
	proxy.position = anchor + proxy.basis.z * 0.001
	proxy.position.y = part.position.y - blur * 0.55
	if part.name == "ServiceRail":
		proxy.position.y -= 0.025
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.add_child(proxy)


func percent(key: String, base: float) -> float:
	return overrides.get(key, DOOR_SIZE if key == "Door" else base)


func resize(base: float) -> void:
	for key in _groups:
		var scale := percent(key, base) / 100.0
		var anchor := _anchors[key]
		var group := _groups[key]
		group.scale = Vector3.ONE * scale
		group.position = anchor * (1.0 - scale)
		if key in _walls:
			_walls[key].set_shader_parameter("fixture_scale", scale)
		elif ITEMS[key][1] != 0:
			# Keep the original group spacing. Individual edits change only size.
			var center := Vector3(anchor.x, 1.35, 0.0)
			group.position += (anchor - center) * (base / 100.0 - 1.0)


func pick(eye: Vector3, ray: Vector3) -> String:
	var nearest := INF
	var selected := ""
	for key in _meshes:
		if key == "Window":
			continue
		var part := _meshes[key]
		var hit: Variant = part.get_aabb().intersects_segment(
			part.to_local(eye), part.to_local(eye + ray * 30.0)
		)
		if hit != null:
			var distance := eye.distance_squared_to(part.to_global(hit))
			if distance < nearest:
				selected = key
				nearest = distance
	return selected
