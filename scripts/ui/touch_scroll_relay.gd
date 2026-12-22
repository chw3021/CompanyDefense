# ScrollContainer 자식으로 붙여 모바일/웹 터치 드래그 스크롤을 보장한다.
# 카드/패널이 터치를 먹어도 _input 단계에서 세로 스크롤을 직접 민다.
extends Node

var _armed := false
var _dragging := false
var _origin := Vector2.ZERO
var _mouse_origin := Vector2.INF

const DEADZONE := 16.0


func _ready() -> void:
	set_process_input(true)
	_scroll().get_v_scroll_bar().value_changed.connect(_cancel_pressed_button.unbind(1))


func _scroll() -> ScrollContainer:
	return get_parent() as ScrollContainer


## 휠이나 직접 스크롤은 ScrollContainer의 드래그 시작 알림이 없을 수 있다.
## 눌린 버튼만 취소해 손을 뗄 때 클릭으로 처리되지 않게 한다.
func _cancel_pressed_button() -> void:
	var button := get_viewport().gui_get_focus_owner() as BaseButton
	if button and button.button_pressed and _scroll().is_ancestor_of(button):
		button.notification(Control.NOTIFICATION_SCROLL_BEGIN)


func _input(event: InputEvent) -> void:
	var s := _scroll()
	if s == null or not s.is_visible_in_tree():
		return
	var rect := s.get_global_rect()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_origin = event.position if event.pressed and rect.has_point(event.position) else Vector2.INF
	elif event is InputEventMouseMotion and _mouse_origin != Vector2.INF:
		# 목록 끝이나 짧은 드래그는 스크롤 값이 바뀌지 않아도 클릭을 취소한다.
		if event.position.distance_to(_mouse_origin) >= DEADZONE:
			_cancel_pressed_button()
			_mouse_origin = Vector2.INF
	elif event is InputEventScreenTouch:
		if event.pressed:
			_armed = rect.has_point(event.position)
			_dragging = false
			_origin = event.position
		else:
			_armed = false
			_dragging = false
	elif event is InputEventScreenDrag and _armed:
		if not _dragging:
			if event.position.distance_to(_origin) < DEADZONE:
				return
			_dragging = true
			_cancel_pressed_button()
			UI.cancel_holds.emit()
		s.scroll_vertical -= int(event.relative.y)
		get_viewport().set_input_as_handled()
