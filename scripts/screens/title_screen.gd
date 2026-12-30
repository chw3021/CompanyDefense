# 타이틀 화면. 처음이면 닉네임을 받아 계정을 만들고, 아니면 바로 출근한다.
extends Control

var _starting := false


func _ready() -> void:
	clip_contents = true
	Audio.play_bgm("lobby")
	UI.backdrop(self, "res://assets/menu/clock_in.png", 0.0)
	# 아래쪽을 어둡게 해서 버튼과 글자가 잘 보이게
	var grad := TextureRect.new()
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color(UI.BG, 0.0))
	g.gradient.set_color(1, Color(UI.BG, 0.95))
	g.fill_from = Vector2(0, 0.69)
	g.fill_to = Vector2(0, 1)
	grad.texture = g
	grad.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	grad.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(grad)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	margin.add_theme_constant_override("margin_top", 102)
	margin.add_theme_constant_override("margin_bottom", 66)
	add_child(margin)
	var v := UI.vbox(10)
	margin.add_child(v)

	var tag := UI.label(" C O M P A N Y    /    D E F E N S E ", 23, UI.OUTLINE, HORIZONTAL_ALIGNMENT_CENTER)
	tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tag.add_theme_stylebox_override("normal", UI.box(UI.GOLD, 16, 8))
	v.add_child(tag)
	var title := UI.outlined("컴퍼니 디펜스", 94, UI.TEXT, 16)
	title.add_theme_color_override("font_shadow_color", UI.BG)
	title.add_theme_constant_override("shadow_offset_y", 10)
	title.clip_text = true
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(title)
	var subtitle := UI.outlined("몰려오는 사무기기로부터 회사를 지켜라!", 30, Color("fff3ae"), 10)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(subtitle)
	v.add_child(UI.spacer())
	if Save.has_user():
		var greet := UI.outlined("%s 님, 오늘도 화이팅!" % Save.user.name, 30, UI.GOLD, 8)
		greet.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		greet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(greet)
	var start := UI.button("출근하기" if Save.has_user() else "입사하기", UI.GOLD, _on_start, 40)
	start.custom_minimum_size = Vector2(0, 110)
	UI.decorate(start, "staff", 62)
	start.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(start)

	# 버튼 아래 기존 여백을 사용해 시작 버튼의 위치는 유지한다.
	var version := UI.version_label()
	add_child(version)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	version.offset_top = -58
	version.offset_bottom = -8

	# 제목이 살짝 떠다니는 연출
	title.resized.connect(func(): title.pivot_offset = title.size / 2)
	var tw := title.create_tween().set_loops()
	tw.tween_property(title, "position:y", -8.0, 1.6).as_relative().set_trans(Tween.TRANS_SINE)
	tw.tween_property(title, "position:y", 8.0, 1.6).as_relative().set_trans(Tween.TRANS_SINE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		Audio.quit_game()


func _on_start() -> void:
	if _starting:
		return
	if Save.has_user():
		_starting = true
		UI.go("res://scenes/main.tscn")
		return
	ask_nickname("닉네임을 입력하세요", "", func(nick: String):
		_starting = true
		Save.create_user(nick)
		UI.go("res://scenes/main.tscn"))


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
	v.add_child(UI.label("최대 %d자  /  실명이나 연락처는 사용하지 마세요." % Save.NICKNAME_MAX, 22, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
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
