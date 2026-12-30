# 개발사 인트로. 타이틀로 돌아올 때는 재생하지 않는다.
extends Control

const LOGO := preload("res://assets/menu/team_ace.svg")
var _intro: Tween
var _leaving := false


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	if Dev.out_dir == "":
		play_intro()


func _piece(region: Rect2, offset_y: float) -> TextureRect:
	var atlas := AtlasTexture.new()
	atlas.atlas = LOGO
	atlas.region = region
	var part := TextureRect.new()
	part.texture = atlas
	part.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	part.size = region.size * 0.32
	part.pivot_offset = part.size * 0.5
	part.modulate.a = 0
	add_child(part)
	part.set_anchors_preset(Control.PRESET_CENTER)
	part.position = size * 0.5 + Vector2(-part.size.x * 0.5, offset_y)
	return part


func play_intro() -> void:
	var mark := _piece(Rect2(0, 0, 1200, 680), -158)
	var word := _piece(Rect2(0, 720, 1200, 200), 86)
	mark.scale = Vector2.ONE * 0.78
	_intro = create_tween()
	_intro.tween_property(mark, "modulate:a", 1.0, 0.45)
	_intro.parallel().tween_property(mark, "scale", Vector2.ONE, 0.58).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_intro.tween_callback(Audio.play.bind("click", 0.85))
	_intro.tween_property(word, "modulate:a", 1.0, 0.3)
	_intro.parallel().tween_property(word, "position:y", -14.0, 0.3).as_relative().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_intro.tween_interval(1.02)
	_intro.tween_property(mark, "modulate:a", 0.0, 0.45)
	_intro.parallel().tween_property(word, "modulate:a", 0.0, 0.45)
	_intro.tween_callback(_finish)


func _input(event: InputEvent) -> void:
	if not _intro or _leaving:
		return
	if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_intro.kill()
		_finish()


func _finish() -> void:
	if _leaving:
		return
	_leaving = true
	UI.go("res://scenes/title.tscn")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		Audio.quit_game()
