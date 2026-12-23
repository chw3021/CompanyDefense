## 짧은 탭은 손을 뗄 때 한 번, 길게 누르면 누르고 있는 동안만 반복한다.
extends Button

const DELAY_MS := 400
const INTERVAL_MS := 150

var action: Callable  # 이번 동작이 실패하면 false를 반환해 반복을 끝낸다.
var _next_ms := 0
var _skip_release := false
var _progress: ColorRect


func _ready() -> void:
	set_process(false)
	_progress = ColorRect.new()
	_progress.color = Color(1, 1, 1, 0.75)
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_progress.offset_top = -10
	_progress.offset_bottom = -5
	_progress.offset_left = 14
	_progress.hide()
	add_child(_progress)
	button_down.connect(_begin)
	button_up.connect(_stop)
	pressed.connect(_tap)
	mouse_exited.connect(cancel_hold)
	focus_exited.connect(cancel_hold)
	visibility_changed.connect(cancel_hold)
	get_window().focus_exited.connect(cancel_hold)


func _begin() -> void:
	_skip_release = false
	_next_ms = Time.get_ticks_msec() + DELAY_MS
	set_process(true)


func _stop() -> void:
	set_process(false)
	_progress.hide()


func cancel_hold() -> void:
	if is_processing():
		_skip_release = true
		_stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_SCROLL_BEGIN or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		cancel_hold()


func _tap() -> void:
	if not _skip_release and not disabled:
		action.call()
		UI._click_feedback(self)


func _process(_delta: float) -> void:
	if disabled or not button_pressed or not is_visible_in_tree():
		cancel_hold()
		return
	var now := Time.get_ticks_msec()
	if now < _next_ms:
		var ratio := clampf(1.0 - float(_next_ms - now) / DELAY_MS, 0, 1)
		_progress.visible = ratio > 0.15
		_progress.offset_right = 14 + (size.x - 28) * ratio
		return
	_progress.offset_right = size.x - 14
	# 느린 프레임에서 밀린 횟수만큼 한꺼번에 재화를 쓰지 않는다.
	_next_ms = now + INTERVAL_MS
	_skip_release = true
	Audio.click()
	if not action.call():
		cancel_hold()
