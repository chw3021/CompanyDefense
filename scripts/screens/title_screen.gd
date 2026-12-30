# 타이틀 화면. 포스터 중앙의 직원과 복합기가 가려지지 않도록 세로 기준으로 배치한다.
extends Control

const POSTER := preload("res://assets/menu/defiance.png")
const INK := Color("090e29")
const Guide = preload("res://scripts/screens/service_guide.gd")
const Accounts = preload("res://scripts/screens/account_panel.gd")
var _frame := Control.new()
var _elapsed := 0.0


func _ready() -> void:
	clip_contents = true
	Audio.play_bgm("lobby")
	add_child(_frame)
	_frame.size = Vector2(720, 1280)
	resized.connect(_layout)
	_layout()
	_make_heading()
	_make_actions()
	Account.login_done.connect(_login_returned)
	_login_returned.call_deferred("")
	if not Save.recovery_notice.is_empty():
		UI.toast.call_deferred(Save.recovery_notice, UI.WARN, 6.0)
		Save.recovery_notice = ""


func _login_returned(_unused: String) -> void:
	var pending = Account.take_pending()
	if pending != null:
		Accounts.after_login(self, pending)
	elif Account.delete_requested:
		Account.delete_requested = false
		Accounts.request_delete(self)


func _layout() -> void:
	UI.fit_frame(_frame, size, 620.0)


func _make_heading() -> void:
	var tag := UI.label("C O M P A N Y    D E F E N S E", 22, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	tag.add_theme_font_override("font", preload("res://fonts/Pretendard-SemiBold.otf"))
	_place(tag, 65, 40)
	for x in [135, 535]:
		var rule := ColorRect.new()
		rule.color = UI.GOLD
		rule.position = Vector2(x, 84)
		rule.size = Vector2(50, 2)
		_frame.add_child(rule)

	var heading := HBoxContainer.new()
	heading.alignment = BoxContainer.ALIGNMENT_CENTER
	heading.add_theme_constant_override("separation", 18)
	_place(heading, 93, 131)
	for part in ["컴퍼니", "디펜스"]:
		var word := UI.outlined(part, 106, Color.WHITE if part == "컴퍼니" else UI.GOLD, 12)
		word.add_theme_color_override("font_shadow_color", Color("344575") if part == "컴퍼니" else Color("b94c18"))
		word.add_theme_constant_override("shadow_offset_y", 8)
		word.add_theme_constant_override("shadow_outline_size", 4)
		heading.add_child(word)
	heading.pivot_offset = heading.size * 0.5
	heading.rotation_degrees = -3
	var slogan := UI.outlined("회사는 당신을 필요로 하지 않습니다.\n하지만 당신은 월급이 필요합니다.", 28, Color("fff3db"), 6)
	_place(slogan, 239, 78)


func _place(control: Control, y: float, height: float, width := 720.0) -> void:
	_frame.add_child(control)
	control.position = Vector2((720.0 - width) * 0.5, y)
	control.size = Vector2(width, height)


func _make_actions() -> void:
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(INK, 0))
	fade.gradient.set_color(1, Color(INK, 0.98))
	fade.fill_to = Vector2(0, 0.76)
	var shade := TextureRect.new()
	shade.texture = fade
	_place(shade, 860, 420)
	if Save.has_user():
		var greet := UI.outlined("%s 님, 오늘도 무사히 출근하세요!" % Save.user.name, 27)
		greet.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_place(greet, 945, 58, 570)
	var start := UI.button("출근하기" if Save.has_user() else "입사하기", UI.GOLD, _on_start, 46)
	_place(start, 1010, 106, 500)
	for state in ["normal", "hover", "pressed"]:
		var style := UI.button_box(Color("ffe080") if state == "hover" else UI.GOLD, state == "pressed")
		style.border_color = Color("c56a1b")
		style.border_width_top = 4
		style.border_width_bottom = 3 if state == "pressed" else 10
		style.shadow_color = INK
		style.shadow_size = 6
		start.add_theme_stylebox_override(state, style)
	var sound := UI.button("", Color("213153"), Callable(), 22)
	var refresh := func(): sound.text = "소리 끔" if Save.audio_muted() else "소리 켬"
	refresh.call()
	sound.pressed.connect(func():
		Save.toggle_audio_muted()
		refresh.call())
	_place(sound, 1145, 66, 128)
	sound.position.x = 110
	var manage := UI.button("계정 관리", Color("213153"), Accounts.manage.bind(self), 24)
	_place(manage, 1145, 66, 170)
	manage.position.x = 250
	var help := UI.button("이용 안내", Color("213153"), Guide.resources.bind(self), 24)
	_place(help, 1145, 66, 178)
	help.position.x = 432
	var version := UI.version_label()
	version.add_theme_font_size_override("font_size", 20)
	version.modulate = Color("c9d3ec")
	_place(version, 1214, 48, 600)


func _process(delta: float) -> void:
	_elapsed += delta
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	var s := _frame.scale.x
	draw_set_transform(_frame.position, 0, Vector2.ONE * s)
	draw_texture_rect(POSTER, Rect2(0, 0, 720, 1280), false)
	# 복합기 스캐너가 점멸하고 양쪽에서 불티가 위로 흩어진다.
	var pulse := 0.5 + 0.5 * sin(_elapsed * 3.0)
	for i in 9:
		draw_line(Vector2(250, 464), Vector2(460, 464), Color(1, 0.05, 0.03, 0.05 * pulse), 3 + 4 * i)
	for i in 18:
		var t := fposmod(_elapsed * (0.18 + 0.04 * (i % 4)) + i * 0.618, 1.0)
		var x := 12 + (i * 67) % 145 + sin(t * 5 + i) * 20
		var p := Vector2(x if i % 2 else 720 - x, 1190 - t * 540 - (i * 97) % 370)
		draw_line(p, p + Vector2(4, -8), Color(1, 0.78, 0.24, sin(t * PI)), 2 + i % 3, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		Audio.quit_game()


func _on_start() -> void:
	if Account.redirecting:
		UI.toast("계정을 확인하고 있습니다.")
		return
	Guide.require_terms(self, Accounts.first_day.bind(self))


## 닉네임 입력 창. 빈 값이면 기본 이름, 최대 10자. 다른 사람이 쓰는 닉네임이면 오류를 보여 주고 다시 묻는다.
## initial 은 지금 닉네임 (새로 만들 때는 "") 이고, 바꾸는 데 성공하면 서버에서 풀어 준다
static func ask_nickname(title: String, initial: String, on_done: Callable, parent: Node = null, error := "", typed := "") -> void:
	var v := UI.vbox(14)
	var edit := LineEdit.new()
	edit.text = typed if error != "" else initial
	edit.placeholder_text = Save.DEFAULT_NAME
	edit.max_length = Save.NICKNAME_MAX
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size = Vector2(0, 84)
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(edit)
	v.add_child(UI.label("빈칸이면 기본 이름 %s 사용" % Save.DEFAULT_NAME, 23, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	if error != "":
		v.add_child(UI.wrap_label(error, 22, UI.DANGER))
	v.add_child(UI.wrap_label("최대 %d자  /  실명이나 연락처는 사용하지 마세요." % Save.NICKNAME_MAX, 22))
	var submit := func():
		var nick := edit.text.strip_edges().left(Save.NICKNAME_MAX)
		if nick == "":
			nick = Save.DEFAULT_NAME
		if Account.is_linked():
			UI.toast("닉네임을 확인하고 있습니다.")
		var err: String = await Account.claim_name(nick, initial)
		if err != "":
			ask_nickname(title, initial, on_done, parent, err, nick)
			return
		on_done.call(nick)
	var modal := UI.modal(title, v, [["확인", UI.PRIMARY, submit]], parent)
	edit.text_submitted.connect(func(_t):
		UI.close_modal(modal)
		submit.call())
	edit.grab_focus.call_deferred()
