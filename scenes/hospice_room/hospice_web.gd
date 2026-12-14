extends Node


func _ready() -> void:
	var view := "walls"
	if OS.has_feature("web"):
		view = str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('view')"))
	if view == "simulator":
		get_tree().change_scene_to_file.call_deferred("res://scenes/hospice_room/HospiceSimulator.tscn")
		return
	var cube := preload("res://scenes/hospice_room/HospiceCube.tscn").instantiate()
	add_child(cube)
	if view == "window":
		cube.get_node("Player").set_display_mode(Player.DisplayMode.RIGHT_ONLY)
