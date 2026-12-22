## 짧은 탭은 손을 뗄 때 한 번, 길게 누르면 누르고 있는 동안만 반복한다.
extends Button

const DELAY_MS := 400
const INTERVAL_MS := 150

var action: Callable  # 이번 동작이 실패하면 false를 반환해 반복을 끝낸다.
var _next_ms := 0
var _skip_release := false


func _ready() -> void:
	set_process(false)
	button_down.connect(_begin)
	button_up.connect(func(): set_process(false))
	pressed.connect(_tap)
	mouse_exited.connect(cancel_hold)
	focus_exited.connect(cancel_hold)
	visibility_changed.connect(cancel_hold)
	get_window().focus_exited.connect(cancel_hold)


func _begin() -> void:
	_skip_release = false
	_next_ms = Time.get_ticks_msec() + DELAY_MS
	set_process(true)


func cancel_hold() -> void:
	if is_processing():
		_skip_release = true
		set_process(false)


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
		return
	# 느린 프레임에서 밀린 횟수만큼 한꺼번에 재화를 쓰지 않는다.
	_next_ms = now + INTERVAL_MS
	_skip_release = true
	Audio.click()
	if not action.call():
		cancel_hold()
