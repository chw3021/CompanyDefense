## 프롤로그, 사원증 발급, 첫 출근 보상. 다시 보기에서는 실제 저장본을 수정하지 않는다.
extends Control

const Flow = preload("res://scripts/autoload/onboarding.gd")
const STRIP := preload("res://assets/menu/prologue.png")
const PAGES := [
	["월요일    08:59", "평소와 같은 아침", "커피 한 잔, 밀린 메일 열두 통.\n오늘도 정시 퇴근은 어려워 보였다.", "신입사원", "그래도 월급날까지 딱 사흘이다."],
	["월요일    09:00", "인사 발령 공지", "전사 경영 권한이 중앙 AI로 이관되었습니다.\n최적 인원 산출 결과는 0명입니다.", "중앙 AI", "전 직원 해고를 승인합니다.\n통지서를 출력해 드리겠습니다."],
	["월요일    09:01", "복합기가 달려온다", "해고 통지서가 쏟아졌다. 복합기는 책상을\n넘어뜨리며 출입구를 향해 돌진했다.", "인사팀", "잠깐만요. 해고 결재권자는\n아직 저인데요?"],
	["월요일    09:02", "첫 프로젝트, 고용 유지", "영업팀이 협상 결렬을 선언했다.\n개발팀은 서버 전원을 끄러 뛰어갔다.", "전 직원", "우리는 사무기기를 부수기로 했다.\n내일도 출근하기 위해."],
]
var replay := false
var _frame := Control.new()
var _page := 0
var _busy := false


func _ready() -> void:
	UI.lobby_backdrop(self)
	var dim := ColorRect.new()
	dim.color = Color("0b1631e0")
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	add_child(_frame)
	_frame.size = Vector2(720, 1280)
	resized.connect(_layout)
	_layout()
	Audio.play_bgm("lobby")
	if replay or not Save.has_user():
		_show_page(0)
	else:
		_show_badge()


func _layout() -> void:
	UI.fit_frame(_frame, size)


func _put(item: Control, y: int, height: int, width := 620, x := -1) -> void:
	_frame.add_child(item)
	item.position = Vector2(x if x >= 0 else (720 - width) / 2.0, y)
	item.size = Vector2(width, height)


func _text(line: String, y: int, h: int, font_size: int, color := UI.TEXT) -> void:
	var label := UI.label(line, font_size, color, HORIZONTAL_ALIGNMENT_CENTER)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_put(label, y, h, 660)


func _clear() -> void:
	for child in _frame.get_children():
		_frame.remove_child(child)
		child.queue_free()
	_frame.modulate.a = 0.0
	create_tween().tween_property(_frame, "modulate:a", 1.0, 0.18)


func _picture(index: int, y: int) -> void:
	var atlas := AtlasTexture.new()
	atlas.atlas = STRIP
	atlas.region = Rect2(0, 512 * index + 3, 1024, 506)
	var picture := TextureRect.new()
	picture.texture = atlas
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_put(picture, y, 356, 720)


func _show_page(index: int) -> void:
	_clear()
	_page = index
	var page: Array = PAGES[index]
	_put(UI.label("프롤로그     %02d  /  %02d" % [index + 1, PAGES.size()], 28, UI.GOLD), 44, 72, 360, 36)
	_put(UI.button("건너뛰기", UI.CARD, _end_story, 26), 44, 72, 178, 506)
	for i in PAGES.size():
		var bar := ColorRect.new()
		bar.color = UI.GOLD if i <= index else UI.CARD_HI
		_put(bar, 142, 6, 156, 36 + i * 164)
	_picture(mini(index, 2), 184)
	_text(page[0], 584, 46, 26, UI.GOLD)
	_text(page[1], 638, 84, 51)
	_text(page[2], 742, 100, 30, UI.MUTED)
	_put(UI.panel(UI.PANEL, 25, 0, true), 878, 180, 648)
	_text(page[3], 897, 42, 27, UI.DANGER if index == 1 else UI.SUCCESS)
	_text(page[4], 938, 96, 31)
	var last := index + 1 == PAGES.size()
	var caption := ("로비로" if replay else "사원증 만들기") if last else "다음"
	_put(UI.button(caption, UI.GOLD, _end_story if last else _show_page.bind(index + 1), 34), 1114, 96, 470 if index else 648, 214 if index else 36)
	if index:
		_put(UI.button("이전", UI.CARD_HI, _show_page.bind(index - 1), 28), 1114, 96, 162, 36)


func _end_story() -> void:
	if replay:
		UI.go(Flow.MAIN)
		return
	_clear()
	_text("TEAM ACE     /     인사팀", 66, 70, 26, UI.GOLD)
	_text("사원증 신청", 140, 95, 56)
	_picture(0, 276)
	_text("어떤 이름으로 불러 드릴까요?", 684, 72, 35)
	var edit := LineEdit.new()
	edit.max_length = Save.NICKNAME_MAX
	edit.placeholder_text = Save.DEFAULT_NAME
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.add_theme_font_size_override("font_size", 36)
	_put(edit, 780, 92)
	_text("최대 %d자  /  빈칸이면 ‘%s’으로 발급됩니다.\n실명이나 연락처는 입력하지 마세요." % [Save.NICKNAME_MAX, Save.DEFAULT_NAME], 895, 96, 26, UI.MUTED)
	var issue := UI.button("사원증 발급", UI.GOLD, Callable(), 34)
	_put(issue, 1045, 98)
	var submit := func():
		if _busy:
			return
		_busy = true
		issue.disabled = true
		edit.release_focus()
		var nick := edit.text.strip_edges()
		if nick.is_empty():
			nick = Save.DEFAULT_NAME
		var error := await Account.claim_name(nick, "")
		_busy = false
		if error != "":
			issue.disabled = false
			UI.toast(error, UI.WARN)
			return
		if not Save.create_user(nick, true):
			issue.disabled = false
			UI.toast("사원증을 저장할 공간을 확인해 주세요.", UI.WARN)
			return
		_show_badge()
	issue.pressed.connect(submit)
	edit.text_submitted.connect(func(_t): submit.call())
	_text("Google 연동 중" if Account.is_linked() else "게스트  /  이 기기에만 저장", 1160, 52, 24, UI.MUTED)


func _show_badge() -> void:
	_clear()
	var reward := Flow.phase() == "reward"
	_text("첫 출근을 축하합니다!" if reward else "사원증 발급 완료", 78, 95, 52, UI.GOLD)
	var info: Dictionary = Save.user.onboarding
	_put(UI.panel(Color("f6f1dd"), 36, 0, true), 217, 584, 542)
	_put(UI.panel(UI.BG, 10, 0), 250, 19, 98)
	_text("C O M P A N Y    D E F E N S E", 295, 48, 24, UI.CARD_HI)
	_put(UI.panel(Color("b0d6ff"), 35, 0), 365, 204, 204)
	_put(UI.icon_texture(UI.Style.sprite(GameData.towers["tower_hr1"]), 186), 374, 186, 186)
	_text(Save.user.name, 589, 70, 43, UI.BG)
	_text("고용 유지 프로젝트팀", 660, 45, 26, UI.CARD_HI)
	_text("ACE - %06d    /    %s" % [info.number, Time.get_date_string_from_unix_time(int(info.issued))], 718, 44, 24, UI.CARD_HI)
	if reward:
		_text("인사팀에서 보낸 입사 축하금", 857, 64, 31)
		_text("골드 +500       시간 +3", 946, 70, 42, UI.GOLD)
		_put(UI.button("받고 출근하기", UI.GOLD, Flow.collect_welcome, 34), 1080, 98)
	else:
		_text("교육은 설정에서 다시 받을 수 있습니다.\n건너뛰어도 입사 축하금은 동일합니다.", 840, 105, 27, UI.MUTED)
		_put(UI.button("신입사원 교육 시작", UI.GOLD, Flow.start_training, 34), 988, 100)
		_put(UI.button("교육 건너뛰기", UI.CARD, Flow.start_training.bind(true), 27), 1114, 80)


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST or not is_node_ready() or _busy:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit:
		focus.release_focus()
		return
	if get_tree().get_first_node_in_group("ui_modal") != null:
		return
	if replay:
		UI.go(Flow.MAIN)
	elif Save.has_user():
		UI.go("res://scenes/title.tscn")
	elif _page > 0:
		_show_page(_page - 1)
	else:
		UI.go("res://scenes/title.tscn")
