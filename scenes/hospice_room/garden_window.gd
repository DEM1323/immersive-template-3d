extends Node3D

const FABRIC_SHADER := preload("res://scenes/hospice_room/roller_shade.gdshader")
const POSTER := preload("res://assets/hospice_room/cube/backyard.jpg")
const TRAVEL := 1.76

@export_range(0.5, 8.0, 0.1) var travel_seconds := 2.8
@onready var cloth: MeshInstance3D = $"../ShadeCloth"
@onready var rail: MeshInstance3D = $"../ShadeRail"
@onready var video: VideoStreamPlayer = $GardenVideo
@onready var _cloth_y := cloth.position.y
@onready var _rail_y := rail.position.y

var raised := false
var lift := 0.0
var _fabric := ShaderMaterial.new()
var _outside := StandardMaterial3D.new()
var _motion: Tween


func _ready() -> void:
	var original := cloth.get_active_material(0) as StandardMaterial3D
	_fabric.shader = FABRIC_SHADER
	_fabric.set_shader_parameter("weave", original.albedo_texture)
	cloth.material_override = _fabric
	_outside.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_outside.albedo_texture = POSTER
	$View.material_override = _outside
	$TouchTarget.tapped.connect(_on_tap)
	_set_lift(0.0)
	set_process(false)


func _on_tap(_target: ImmersiveInteractable3D, _hit: Vector3, _wall: int) -> void:
	raised = not raised
	if _motion and _motion.is_valid():
		_motion.kill()
	if raised:
		if not video.is_playing():
			video.play()
		video.paused = false
		set_process(true)
	var target := TRAVEL if raised else 0.0
	var duration := maxf(0.12, travel_seconds * absf(target - lift) / TRAVEL)
	_motion = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_method(_set_lift, lift, target, duration)
	if not raised:
		_motion.tween_callback(_pause_hidden_video)


func _set_lift(distance: float) -> void:
	lift = distance
	cloth.position.y = _cloth_y + distance
	rail.position.y = _rail_y + distance
	_fabric.set_shader_parameter("visible_top", cloth.get_aabb().end.y - distance)


func _process(_delta: float) -> void:
	# Leave the still in place until the decoder has presented its first frame.
	if video.stream_position > 0.04 and video.get_video_texture() != null:
		_outside.albedo_texture = video.get_video_texture()
		set_process(false)


func _pause_hidden_video() -> void:
	video.paused = true
	set_process(false)
