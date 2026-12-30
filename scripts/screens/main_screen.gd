# 메인 화면: 위쪽 정보 막대, 탭 내용, 아래쪽 탭 메뉴. 메일함과 메뉴 창도 여기서 연다.
extends Control

const TABS := [
	["스테이지", "res://assets/ui/office.svg", "res://scripts/screens/tabs/stage_tab.gd"],
	["직원", "res://assets/ui/staff.svg", "res://scripts/screens/tabs/employee_tab.gd"],
	["취미", "res://assets/ui/hobby.svg", "res://scripts/screens/tabs/hobby_tab.gd"],
	["사무용품", "res://assets/ui/case.svg", "res://scripts/screens/tabs/equipment_tab.gd"],
	["상점", "res://assets/ui/shop.svg", "res://scripts/screens/tabs/shop_tab.gd"],
]

## 이 화면을 열 때 보여 줄 탭 (UI.go 의 setup 에서 바꿀 수 있다)
var start_tab := 0
var destination := ""
var next_stage := 0

var _gold_pill: PanelContainer
var _time_pill: PanelContainer
var _corp_pill: PanelContainer
var _mail_button: Button
var _mail_badge: Label
var _mission_badge: Label
var _avatar: Avatar
var _content: Control
var _nav_buttons: Array[Button] = []
var _current_tab := -1
var _exit_modal: Control


func _ready() -> void:
	if not Save.has_user():
		Save.create_user(Save.DEFAULT_NAME)
	clip_contents = true
	UI.lobby_backdrop(self)
	var root := UI.vbox(0)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.clip_contents = true
	add_child(root)
	root.add_child(_build_top_bar())
	_content = MarginContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		_content.add_theme_constant_override("margin_" + side, 20)
	_content.add_theme_constant_override("margin_top", 10)
	root.add_child(_content)
	root.add_child(_build_nav())
	Save.changed.connect(refresh_top_bar)
	Save.changed.connect(_refresh_avatar)
	refresh_top_bar()
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(func():
		Save.refresh_time()
		refresh_top_bar())
	add_child(timer)
	show_tab(start_tab)
	match destination:
		"mail": open_mailbox.call_deferred()
		"missions": open_missions.call_deferred()
		"next": _content.get_child(-1).call_deferred("_open_stage", next_stage)
	Audio.play_bgm("lobby")
	# 웹에서 구글 로그인 페이지를 다녀온 결과 (화면보다 먼저 끝났거나, 나중에 끝나거나)
	Account.login_done.connect(_on_redirect_login)
	var pending = Account.take_pending()
	if pending != null:
		_after_login(pending)


func _on_redirect_login(_error: String) -> void:
	var pending = Account.take_pending()
	if pending != null:
		_after_login(pending)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if is_instance_valid(_exit_modal):
			UI.close_modal(_exit_modal)
			return
		_exit_modal = UI.modal("게임 종료", UI.label("게임을 종료할까요?", 30, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER), [
			["취소", UI.CARD_HI],
			["종료", UI.DANGER, Audio.quit_game],
		], self)


# ------------------------------------------------------------------ 위쪽 막대

func _safe_top() -> float:
	var safe := DisplayServer.get_display_safe_area()
	var screen := DisplayServer.screen_get_size()
	return 0.0 if screen.y <= 0 else safe.position.y * get_viewport_rect().size.y / screen.y


func _build_top_bar() -> Control:
	var bar := UI.panel(Color(UI.PANEL, 0.92), 0, 0)
	bar.clip_contents = true
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8 + int(_safe_top()))
	margin.add_theme_constant_override("margin_bottom", 8)
	bar.add_child(margin)

	var row := UI.hbox(6)
	margin.add_child(row)
	_avatar = Avatar.new()
	_avatar.custom_minimum_size = Vector2(44, 44)
	_avatar.pressed.connect(_open_profile)
	row.add_child(_avatar)
	Account.profile_changed.connect(_refresh_avatar)
	_refresh_avatar()

	_gold_pill = UI.pill("res://assets/ui/coin.svg", "", UI.GOLD, true)
	_gold_pill.custom_minimum_size.x = 0
	row.add_child(_gold_pill)
	_corp_pill = UI.pill("res://assets/ui/corp.svg", "", UI.PURPLE, false)
	_corp_pill.custom_minimum_size.x = 72
	_corp_pill.get_child(0).add_child(UI.label("+", 23, UI.SUCCESS))
	_corp_pill.gui_input.connect(_on_corp_pill_input)
	_corp_pill.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_corp_pill.tooltip_text = "법인카드 (탭하여 광고 충전)"
	row.add_child(_corp_pill)
	_time_pill = UI.pill("res://assets/ui/clock.svg", "", UI.TEXT, false)
	_time_pill.custom_minimum_size.x = 84
	_time_pill.get_child(0).add_child(UI.label("+", 23, UI.SUCCESS))
	_time_pill.gui_input.connect(_on_time_pill_input)
	_time_pill.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_time_pill.tooltip_text = "시간 (탭하여 광고 충전)"
	row.add_child(_time_pill)

	var mission_button := _icon_bar_button("res://assets/ui/mission.svg", open_missions, "미션")
	_mission_badge = _badge(mission_button)
	row.add_child(mission_button)

	_mail_button = _icon_bar_button("res://assets/ui/mail.svg", open_mailbox, "메일")
	_mail_badge = _badge(_mail_button)
	row.add_child(_mail_button)

	var menu := _icon_bar_button("res://assets/ui/menu.svg", open_menu, "메뉴")
	row.add_child(menu)
	return bar


func _icon_bar_button(icon_path: String, on_pressed: Callable, tip: String) -> Button:
	var b := UI.button("", UI.CARD_HI, on_pressed)
	b.icon = load(icon_path)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(78, 78)
	UI.recolor_compact(b, UI.CARD, 5)
	b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	b.add_theme_constant_override("icon_max_width", 48)
	b.tooltip_text = tip
	return b


## 버튼 오른쪽 위의 빨간 숫자 배지
func _badge(b: Button) -> Label:
	var badge := UI.label("", 21, UI.OUTLINE, HORIZONTAL_ALIGNMENT_CENTER)
	badge.add_theme_stylebox_override("normal", UI.box(UI.DANGER, 10, 2))
	badge.custom_minimum_size = Vector2(28, 26)
	badge.position = Vector2(52, -2)
	b.add_child(badge)
	return badge


func refresh_top_bar() -> void:
	if not Save.has_user():
		return
	_gold_pill.get_meta("text").text = UI.compact_num(Save.gold())
	_gold_pill.tooltip_text = "골드 %d" % Save.gold()
	_corp_pill.get_meta("text").text = UI.compact_num(Save.corp_card())
	_corp_pill.tooltip_text = "법인카드 %d (탭하여 광고 충전)" % Save.corp_card()
	var t: int = Save.user.time
	var text := str(t) if t > Save.MAX_TIME else "%d/%d" % [t, Save.MAX_TIME]
	var left := Save.seconds_until_next_time()
	if left > 0:
		text += " %d:%02d" % [left / 60, left % 60]
	_time_pill.get_meta("text").text = text
	var unclaimed := Save.unclaimed_mail_count()
	_mail_badge.visible = unclaimed > 0
	_mail_badge.text = str(unclaimed)
	var ready := Missions.claimable_count(Save.user)
	_mission_badge.visible = ready > 0
	_mission_badge.text = str(ready)


func _on_time_pill_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_offer_time_ad()


func _on_corp_pill_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_offer_corp_ad()


func _offer_time_ad() -> void:
	if Save.time_ad_left() <= 0:
		UI.toast("오늘은 시간 광고 한도에 도달했습니다.", UI.MUTED)
		return
	var cool := Save.ad_cooldown_left()
	if cool > 0:
		UI.toast("광고 보상은 %d분 %d초 후에 다시 받을 수 있습니다." % [cool / 60, cool % 60], UI.WARN)
		return
	var body := UI.vbox(10)
	body.add_child(UI.label("광고를 보면 시간 +%d\n오늘 남은 횟수 %d회\n(광고 보상 쿨타임 30분)" % [Save.TIME_AD_AMOUNT, Save.time_ad_left()], 28, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	UI.modal("시간 충전", body, [
		["닫기", UI.CARD_HI],
		["광고 보기", UI.SUCCESS, func(): _watch_time_ad()],
	], self)


func _watch_time_ad() -> void:
	if not await Ads.show_rewarded("time"):
		return
	var n := Save.grant_time_from_ad()
	if n <= 0:
		UI.toast("오늘은 더 이상 충전할 수 없습니다.", UI.WARN)
		return
	UI.toast("시간 +%d!" % n, UI.SUCCESS)
	refresh_top_bar()


func _offer_corp_ad() -> void:
	if Save.corp_ad_left() <= 0:
		UI.toast("오늘은 법인카드 광고 한도에 도달했습니다.", UI.MUTED)
		return
	var cool := Save.ad_cooldown_left()
	if cool > 0:
		UI.toast("광고 보상은 %d분 %d초 후에 다시 받을 수 있습니다." % [cool / 60, cool % 60], UI.WARN)
		return
	var body := UI.vbox(10)
	body.add_child(UI.label("광고를 보면 법인카드 +%d\n오늘 남은 횟수 %d회\n(광고 보상 쿨타임 30분)" % [Save.CORP_AD_AMOUNT, Save.corp_ad_left()], 26, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	UI.modal("법인카드 충전", body, [
		["닫기", UI.CARD_HI],
		["광고 보기", UI.PURPLE, func(): _watch_corp_ad()],
	], self)


func _watch_corp_ad() -> void:
	if not await Ads.show_rewarded("corp_card"):
		return
	var n := Save.grant_corp_from_ad()
	if n <= 0:
		UI.toast("오늘은 더 이상 충전할 수 없습니다.", UI.WARN)
		return
	UI.toast("법인카드 +%d!" % n, UI.PURPLE)
	refresh_top_bar()


# ------------------------------------------------------------------ 탭

func _build_nav() -> Control:
	var bar := UI.panel(Color(UI.PANEL, 0.96), 0, 0)
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 22)
	bar.add_child(margin)
	var row := UI.hbox(8)
	margin.add_child(row)
	for i in TABS.size():
		var b := Button.new()
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 120
		b.icon = load(TABS[i][1])
		b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		b.expand_icon = true
		b.text = TABS[i][0]
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 24)
		b.add_theme_constant_override("icon_max_width", 62)
		b.clip_text = true
		# 고른 탭은 노란 말랑 버튼으로 툭 튀어나오고, 나머지는 파란 버튼
		var idle := UI.box(UI.PANEL, 18, 8)
		var active := UI.button_box(UI.GOLD, false, 8)
		for state in ["normal", "hover", "focus", "disabled"]:
			b.add_theme_stylebox_override(state, idle)
		for state in ["pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, active)
		b.add_theme_color_override("font_color", UI.MUTED)
		b.add_theme_color_override("font_pressed_color", UI.OUTLINE)
		b.add_theme_color_override("font_hover_pressed_color", UI.OUTLINE)
		b.pressed.connect(show_tab.bind(i))
		b.resized.connect(func(): b.pivot_offset = Vector2(b.size.x / 2, b.size.y))
		b.pressed.connect(func():
			Audio.ensure_web_unlocked()
			Audio.click())
		_nav_buttons.append(b)
		row.add_child(b)
	return bar


func show_tab(index: int) -> void:
	for i in _nav_buttons.size():
		var nb: Button = _nav_buttons[i]
		nb.set_pressed_no_signal(i == index)
		# 고른 탭은 아래를 기준으로 살짝 커져 위로 솟는다 (기준점은 _build_nav 에서 크기가 바뀔 때마다 맞춘다)
		nb.create_tween().tween_property(nb, "scale", Vector2.ONE * (1.1 if i == index else 1.0), 0.18) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if index == _current_tab:
		return
	_current_tab = index
	# 상점 탭만 Shop BGM, 나머지는 로비
	Audio.play_bgm("shop" if TABS[index][0] == "상점" else "lobby")
	for child in _content.get_children():
		child.queue_free()
	var tab: Control = load(TABS[index][2]).new()
	tab.set("main", self)
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(tab)
	tab.modulate.a = 0
	tab.create_tween().tween_property(tab, "modulate:a", 1.0, 0.15)


# ------------------------------------------------------------------ 메일함

func open_mailbox() -> void:
	var list := UI.vbox(12)
	var scroll := UI.bind_modal_scroll(UI.scroll(list), 560, clampi(Save.user.mails.size() * 235, 235, 560))
	var actions := UI.hbox(10)
	var claim_all := UI.button("모두 받기", UI.SUCCESS, func():
		for mail in Save.user.mails.duplicate():
			if Save.mail_has_reward(mail) and not mail.claimed:
				Save.claim_mail(mail)
		refresh_top_bar()
		_fill_mails(list), 26)
	var manage := UI.button("메일 관리", UI.CARD_HI, func():
		var notice := UI.wrap_label("보상을 받은 메일과 안내 메일을 삭제할까요?\n삭제하면 광고 추가 보상도 받을 수 없습니다.\n아직 받지 않은 기본 보상은 유지됩니다.", 25, UI.TEXT)
		UI.modal("메일 관리", notice, [["취소", UI.CARD_HI], ["삭제", UI.DANGER, func():
			Save.delete_claimed_mails()
			_fill_mails(list)]], self), 26)
	var update_actions := func():
		var count := Save.unclaimed_mail_count()
		claim_all.visible = count > 1
		manage.visible = Save.user.mails.size() > count
		actions.visible = claim_all.visible or manage.visible
	list.set_meta("refresh_actions", update_actions)
	_fill_mails(list)
	for b in [claim_all, manage]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 76
		actions.add_child(b)
	var v := UI.vbox(16)
	v.add_child(scroll)
	v.add_child(actions)
	UI.modal("메일함", v, [["닫기", UI.CARD_HI]], self)


func _mail_claim(mail: Dictionary, list: VBoxContainer) -> void:
	Save.claim_mail(mail)
	UI.toast("보상을 받았습니다!", UI.GOLD)
	refresh_top_bar()
	_fill_mails(list)


func _mail_ad(mail: Dictionary, list: VBoxContainer) -> void:
	if not mail.get("claimed", false) or mail.get("ad_bonus", false):
		_fill_mails(list)
		return
	if not await Ads.show_rewarded("mail_bonus"):
		return
	if Save.claim_mail_ad_bonus(mail):
		UI.toast("메일 추가 보상을 받았습니다!", UI.GOLD)
	refresh_top_bar()
	_fill_mails(list)


func _fill_mails(list: VBoxContainer) -> void:
	if not is_instance_valid(list):
		return
	list.get_meta("refresh_actions").call()
	_clear_box(list)
	if Save.user.mails.is_empty():
		list.add_child(UI.label("받은 메일이 없습니다.", 28, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		return
	for mail: Dictionary in Save.user.mails:
		var item: Dictionary = mail
		var claimable: bool = Save.mail_has_reward(item) and not item.claimed
		var card := UI.panel(UI.CARD if claimable else Color(UI.CARD, 0.5), 16, 18)
		var v := UI.vbox(8)
		card.add_child(v)
		var head := UI.hbox(10)
		var title := UI.label(item.title, 28, UI.GOLD if claimable else UI.MUTED)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		head.add_child(title)
		if Save.mail_has_reward(item):
			var actions := UI.vbox(6)
			if claimable:
				var b := UI.button("받기", UI.SUCCESS, _mail_claim.bind(item, list), 22)
				b.custom_minimum_size = Vector2(132, 74)
				actions.add_child(b)
			else:
				var done := UI.button("받음", UI.CARD_HI, Callable(), 22)
				done.disabled = true
				done.custom_minimum_size = Vector2(120, 56)
				actions.add_child(done)
				if not item.get("ad_bonus", false):
					var ad_b := UI.button("광고 +50%", UI.PURPLE, _mail_ad.bind(item, list), 20)
					ad_b.custom_minimum_size = Vector2(120, 52)
					actions.add_child(ad_b)
				else:
					var ad_done := UI.label("추가완료", 18, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
					actions.add_child(ad_done)
			head.add_child(actions)
		v.add_child(head)
		v.add_child(UI.wrap_label(item.content, 24, UI.TEXT if claimable else UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		if Save.mail_has_reward(item):
			var rewards := UI.hbox(18)
			if int(item.gold) > 0:
				rewards.add_child(UI.coin_row(str(int(item.gold)), 24))
			if int(item.time) > 0:
				var t := UI.hbox(6)
				t.add_child(UI.icon("res://assets/ui/clock.svg", 24))
				t.add_child(UI.label("시간 %d" % int(item.time), 24, Color("7fd3ff")))
				rewards.add_child(t)
			v.add_child(rewards)
		list.add_child(card)


# ------------------------------------------------------------------ 미션 / 업적

class MissionList extends VBoxContainer:
	signal refresh_requested
	var daily := true
	var ready_end := 0
	var heading := UI.label("미션", 36, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	var receipt: Tween

	func show_receipt(message: String) -> void:
		if receipt:
			receipt.kill()
		heading.text = message
		heading.add_theme_color_override("font_color", UI.GOLD)
		receipt = create_tween()
		receipt.tween_interval(1.5)
		receipt.tween_callback(func():
			heading.text = "미션"
			heading.add_theme_color_override("font_color", UI.TEXT))

	# 먼저 받을 수 있는 카드만 앞으로 옮기고, 같은 그룹 안에서는 기존 순서를 유지한다.
	func add_reward(card: Control, state: String) -> void:
		add_child(card)
		if state == "ready":
			move_child(card, ready_end)
			ready_end += 1


func _mission_tab_badge(tab: Button) -> Label:
	var badge := UI.label("", 23, UI.OUTLINE, HORIZONTAL_ALIGNMENT_CENTER)
	badge.name = "RewardCount"
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_stylebox_override("normal", UI.box(UI.GOLD, 17, 2))
	tab.add_child(badge)
	badge.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	badge.offset_left = -58
	badge.offset_right = -14
	badge.offset_top = -21
	badge.offset_bottom = 15
	return badge


func open_missions() -> void:
	var list := MissionList.new()
	list.add_theme_constant_override("separation", 12)
	var scroll := UI.bind_modal_scroll(UI.scroll(list), 560, 600)
	var tabs := UI.hbox(10)
	var daily_tab := UI.button("일일 미션", UI.PRIMARY, Callable(), 26)
	var achieve_tab := UI.button("업적", UI.CARD_HI, Callable(), 26)
	var daily_badge := _mission_tab_badge(daily_tab)
	var achieve_badge := _mission_tab_badge(achieve_tab)
	for b in [daily_tab, achieve_tab]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 72
		tabs.add_child(b)
	var actions := UI.hbox(10)
	var close := UI.button("닫기", UI.CARD_HI, Callable(), 28)
	var claim_all := UI.button("일괄 수령", UI.SUCCESS, func():
		var gold := Save.gold()
		var time := int(Save.user.time)
		var count := Save.claim_all_mission_rewards(list.daily)
		if count > 0:
			var summary := "%d건 수령 / 골드 +%d" % [count, Save.gold() - gold]
			if Save.user.time > time:
				summary += " / 시간 +%d" % (Save.user.time - time)
			list.show_receipt(summary)
		list.refresh_requested.emit(), 28)
	for b in [close, claim_all]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 76
		actions.add_child(b)
	claim_all.size_flags_stretch_ratio = 1.5
	list.refresh_requested.connect(func():
		var daily_count := Missions.daily_claimable_count(Save.user)
		var achieve_count := Missions.achievement_claimable_count(Save.user)
		daily_badge.text = str(daily_count)
		daily_badge.visible = daily_count > 0
		achieve_badge.text = str(achieve_count)
		achieve_badge.visible = achieve_count > 0
		var count := daily_count if list.daily else achieve_count
		claim_all.disabled = count == 0
		claim_all.text = "일괄 수령 (%d)" % count if count > 0 else "일괄 수령"
		_clear_box(list)
		list.ready_end = 0
		if list.daily:
			_fill_daily(list)
		else:
			_fill_achievements(list))
	var switch_tab := func(daily: bool):
		list.daily = daily
		UI.recolor(daily_tab, UI.PRIMARY if daily else UI.CARD_HI)
		UI.recolor(achieve_tab, UI.CARD_HI if daily else UI.PRIMARY)
		list.refresh_requested.emit()
		scroll.scroll_vertical = 0
	daily_tab.pressed.connect(switch_tab.bind(true))
	achieve_tab.pressed.connect(switch_tab.bind(false))
	var v := UI.vbox(14)
	v.add_child(list.heading)
	v.add_child(tabs)
	v.add_child(scroll)
	v.add_child(actions)
	switch_tab.call(true)
	var modal := UI.modal("", v, [], self)
	close.pressed.connect(UI.close_modal.bind(modal))


func _clear_box(list: VBoxContainer) -> void:
	# 기존 카드는 즉시 분리하고 버튼 신호 처리가 끝난 뒤 해제한다.
	while list.get_child_count() > 0:
		var child := list.get_child(list.get_child_count() - 1)
		list.remove_child(child)
		child.queue_free()


func _fill_daily(list: MissionList) -> void:
	var left := Missions.seconds_until_reset()
	list.add_child(UI.label("매일 자정에 새 미션 (%d시간 %d분 남음)" % [left / 3600, left % 3600 / 60], 24, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	list.ready_end = 1
	var d := Missions.daily(Save.user)
	var done := 0
	for mission: Dictionary in d.missions:
		var def := Missions.daily_def(mission.id)
		var completed := Missions.daily_done(mission)
		if completed:
			done += 1
		var state := "claimed" if mission.claimed else ("ready" if completed else "progress")
		var show_ad: bool = mission.claimed and not mission.get("ad_bonus", false)
		list.add_reward(_mission_card(def.desc % def.goal, "", int(mission.progress), int(def.goal), int(def.gold), 0, state,
				_daily_claim.bind(mission, list), show_ad, _daily_ad.bind(mission, list)), state)
	var bonus_state := "claimed" if d.bonus_claimed else ("ready" if done == d.missions.size() else "progress")
	var show_bonus_ad: bool = d.bonus_claimed and not d.get("bonus_ad", false)
	list.add_reward(_mission_card("오늘의 미션 모두 완료", "보너스", done, d.missions.size(), Missions.DAILY_BONUS_GOLD,
			Missions.DAILY_BONUS_TIME, bonus_state, _daily_bonus_claim.bind(list), show_bonus_ad, _daily_bonus_ad.bind(list)), bonus_state)


func _daily_claim(mission: Dictionary, list: MissionList) -> void:
	if Save.claim_daily(mission):
		list.show_receipt("보상을 받았습니다!")
	list.refresh_requested.emit()


func _daily_ad(mission: Dictionary, list: MissionList) -> void:
	if not mission.claimed or mission.get("ad_bonus", false):
		return
	if not await Ads.show_rewarded("mission_bonus"):
		return
	var granted := Save.claim_daily_ad_bonus(mission)
	if is_instance_valid(list):
		if granted:
			list.show_receipt("미션 추가 보상 수령 완료")
		list.refresh_requested.emit()


func _daily_bonus_claim(list: MissionList) -> void:
	if Save.claim_daily_bonus():
		list.show_receipt("보너스를 받았습니다!")
	list.refresh_requested.emit()


func _daily_bonus_ad(list: MissionList) -> void:
	if not await Ads.show_rewarded("mission_bonus"):
		return
	var granted := Save.claim_daily_bonus_ad()
	if is_instance_valid(list):
		if granted:
			list.show_receipt("보너스 추가 보상 수령 완료")
		list.refresh_requested.emit()


func _fill_achievements(list: MissionList) -> void:
	for ach: Dictionary in Missions.ACHIEVEMENTS:
		var claimed := Missions.claimed_tiers(Save.user, ach)
		var stage := "%s  (%d/%d단계)" % [ach.name, claimed, ach.tiers.size()]
		var value := Missions.stat_value(Save.user, ach.stat)
		var tier := Missions.next_tier(Save.user, ach)
		var state := "ready" if Missions.achievement_ready(Save.user, ach) else "progress"
		if tier.is_empty():
			tier = ach.tiers.back()
			state = "claimed"
		# 일괄 수령으로 넘어간 단계도 추가 보상은 각각 선택할 수 있다.
		var ad_index := claimed - 1
		while ad_index >= 0 and Save.achievement_ad_done(ach, ad_index):
			ad_index -= 1
		var ad_action := _ach_ad.bind(ach, ad_index, list) if ad_index >= 0 else Callable()
		list.add_reward(_mission_card(ach.desc % tier[0], stage, value, int(tier[0]), int(tier[1]), 0, state,
				_ach_claim.bind(ach, list), ad_index >= 0, ad_action, ad_index + 1), state)


func _ach_claim(ach: Dictionary, list: MissionList) -> void:
	if Save.claim_achievement(ach):
		list.show_receipt("업적 달성! %s" % ach.name)
	list.refresh_requested.emit()


func _ach_ad(ach: Dictionary, tier_index: int, list: MissionList) -> void:
	if Save.achievement_ad_done(ach, tier_index):
		return
	if not await Ads.show_rewarded("mission_bonus"):
		return
	var granted := Save.claim_achievement_ad_bonus(ach, tier_index, int(ach.tiers[tier_index][1]))
	if is_instance_valid(list):
		if granted:
			list.show_receipt("업적 추가 보상 수령 완료")
		list.refresh_requested.emit()


## 미션 한 줄: 제목, 진행 막대, 보상, 받기 버튼. state = progress / ready / claimed
## ad_ready 이면 받기 완료 뒤에만 광고 추가 보상 버튼 표시
func _mission_card(title: String, sub: String, value: int, goal: int, gold: int, time: int, state: String, on_claim: Callable, ad_ready: bool, on_ad: Callable, ad_tier := 0) -> Control:
	var ready := state == "ready"
	var card := UI.panel(UI.CARD if state != "claimed" else Color(UI.CARD, 0.5), 16, 16)
	if ready:
		var style := UI.card_box(UI.CARD, 16, 16)
		style.border_color = UI.SUCCESS
		card.add_theme_stylebox_override("panel", style)
	var row := UI.hbox(14)
	card.add_child(row)
	var v := UI.vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	if sub != "":
		v.add_child(UI.label(sub, 22, UI.GOLD if ready else UI.MUTED))
	var title_label := UI.label(title, 27, UI.TEXT if state != "claimed" else UI.MUTED)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(title_label)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	bar.max_value = maxi(1, goal)
	bar.value = mini(value, goal)
	bar.add_theme_stylebox_override("background", UI.box(Color(0, 0, 0, 0.4), 7, 0))
	bar.add_theme_stylebox_override("fill", UI.box(UI.SUCCESS if value >= goal else UI.PRIMARY, 7, 0))
	v.add_child(bar)
	var info := UI.hbox(16)
	info.add_child(UI.label("%d / %d" % [mini(value, goal), goal], 22, UI.MUTED))
	if gold > 0:
		info.add_child(UI.coin_row(str(gold), 22))
	if time > 0:
		var t := UI.hbox(6)
		t.add_child(UI.icon("res://assets/ui/clock.svg", 22))
		t.add_child(UI.label("시간 %d" % time, 22, Color("7fd3ff")))
		info.add_child(t)
	v.add_child(info)
	var col := UI.vbox(6)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if ready and on_claim.is_valid():
		var b := UI.button("받기", UI.SUCCESS, on_claim, 24)
		b.custom_minimum_size = Vector2(120, 64)
		col.add_child(b)
	elif state == "claimed":
		col.add_child(UI.label("수령 완료", 22, UI.SUCCESS))
	if ad_ready and on_ad.is_valid():
		if ad_tier > 0:
			col.add_child(UI.label("%d단계 추가" % ad_tier, 19, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
		var ad_b := UI.button("광고 +50%", UI.GOLD, on_ad, 20)
		ad_b.custom_minimum_size = Vector2(120, 52)
		col.add_child(ad_b)
	elif state == "claimed":
		var ad_done := UI.label("추가완료", 18, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		col.add_child(ad_done)
	row.add_child(col)
	return card


# ------------------------------------------------------------------ 메뉴

func open_menu() -> void:
	var v := UI.vbox(12)
	var name_label := UI.label("사원: " + Save.user.name, 32, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(name_label)
	v.add_child(UI.spacer(6))
	# 람다는 지역 변수를 값으로 잡으므로, 버튼보다 나중에 만들어지는 메뉴 창은 딕셔너리에 담아 넘긴다
	var ctx := {}
	var items := [
		["내 정보", UI.PRIMARY, func():
			UI.close_modal(ctx.modal)
			_open_profile()],
		["내 기록", UI.PRIMARY, _open_records],
		["닉네임 변경", UI.PRIMARY, func():
			UI.close_modal(ctx.modal)
			_change_nickname()],
		["설정", UI.PRIMARY, _open_settings],
		["데이터 관리", UI.CARD_HI, func():
			UI.close_modal(ctx.modal)
			_open_data_menu()],
	]
	var icons := ["staff", "cup", "mission", "menu", "safe"]
	for i in items.size():
		var item: Array = items[i]
		var b := UI.button(item[0], UI.CARD if i < 3 else item[1], item[2])
		UI.decorate(b, icons[i], 48)
		b.custom_minimum_size.y = 86
		v.add_child(b)
	ctx.modal = UI.modal("메뉴", v, [["닫기", UI.CARD_HI]], self)


func _open_data_menu() -> void:
	var v := UI.vbox(16)
	var ctx := {}
	v.add_child(UI.button("세이브 내보내기", UI.PRIMARY, _export_save))
	v.add_child(UI.button("세이브 가져오기", UI.CARD, func():
		UI.close_modal(ctx.modal)
		_import_save()))
	v.add_child(UI.wrap_label("초기화하기 전에 진행 기록을 내보내 보관하세요.", 23))
	v.add_child(UI.button("데이터 초기화", UI.DANGER, _confirm_reset))
	ctx.modal = UI.modal("데이터 관리", v, [["닫기", UI.CARD_HI]], self)


func _open_records() -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 12)
	grid.add_child(UI.label("스테이지", 26, UI.GOLD))
	grid.add_child(UI.label("최고 점수", 26, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT))
	for id in StageDefs.CAMPAIGN:
		var cleared: bool = StageDefs.number(id) <= Save.user.max_cleared
		grid.add_child(UI.label("%d. %s%s" % [StageDefs.number(id), StageDefs.STAGES[id].name, "  (별 %d개)" % Save.stars_for(id) if cleared else ""], 26,
				UI.SUCCESS if cleared else UI.TEXT))
		var best = Save.user.best_scores.get(str(id))
		var score := UI.label(str(best) if best != null else "-", 26, UI.TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
		score.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(score)
	var played: int = Save.user.games_played
	var won: int = Save.user.games_won
	var rate := 0 if played == 0 else roundi(100.0 * won / played)
	var v := UI.vbox(18)
	var box := UI.panel(UI.CARD, 16, 20)
	box.add_child(grid)
	v.add_child(box)
	v.add_child(UI.label("플레이 %d회 / 승리 %d회 (%d%%)\n최고 점수 %d" % [played, won, rate, Save.user.high_score], 28,
			UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	if played == 0:
		v.add_child(UI.wrap_label("입사 첫 주에 도전해 첫 기록을 남겨 보세요.", 25, UI.GOLD))
	else:
		v.add_child(UI.label("무한 야근  /  최고 %d라운드" % Save.user.round_best, 26, UI.GOLD))
	UI.modal("내 기록", v, [["닫기", UI.CARD_HI]], self)


## 내 정보: 계정 요약과 구글 계정 연동 (클라우드 저장)
func _open_profile() -> void:
	var u: Dictionary = Save.user
	var level_sum := 0
	for id in u.towers:
		level_sum += int(u.towers[id])
	var cleared := 0
	var total := 0
	for id in StageDefs.STAGES:
		if StageDefs.is_endless(id):
			continue
		total += 1
		if StageDefs.number(id) <= u.max_cleared:
			cleared += 1
	var v := UI.vbox(16)
	var info := UI.panel(UI.CARD, 16, 20)
	var badge := UI.hbox(16)
	info.add_child(badge)
	var emblem := Avatar.new()
	emblem.custom_minimum_size = Vector2(116, 116)
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	emblem.texture = Account.avatar if Account.avatar else UI.Style.sprite(GameData.towers["tower_hr1"])
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(emblem)
	badge.add_child(UI.wrap_label("사원증  /  %s\n스테이지 클리어: %d / %d\n무한 야근 최고 라운드: %d\n플레이 %d회 / 승리 %d회\n보유 골드: %d\n직원 레벨 합계: %d" % [
			u.name, cleared, total, u.round_best, u.games_played, u.games_won, u.gold, level_sum], 25, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(info)
	var box := UI.panel(UI.CARD, 16, 20)
	var bv := UI.vbox(12)
	box.add_child(bv)
	bv.add_child(UI.label("계정 연동", 30, UI.GOLD))
	var status := UI.wrap_label("", 24, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	bv.add_child(status)
	v.add_child(box)
	# 람다는 지역 변수를 값으로 잡으므로, 나중에 만들어지는 창은 딕셔너리에 담아 넘긴다
	var ctx := {}
	var specs := []
	if Account.is_linked():
		status.text = "구글 계정: %s\n진행 상황이 자동으로 클라우드에 저장됩니다." % Account.email
		specs = [
			["지금 클라우드에 저장", UI.PRIMARY, func():
				UI.toast("클라우드에 저장했습니다." if await Account.upload() else "클라우드 저장에 실패했습니다.", UI.GOLD)],
			["클라우드에서 불러오기", UI.PRIMARY, func():
				UI.close_modal(ctx.modal)
				_load_cloud()],
			["연동 해제", UI.DANGER, func():
				UI.modal("연동 해제", UI.wrap_label("연동을 해제해도 이 기기와 클라우드의 데이터는 지워지지 않습니다.\n해제할까요?", 26, UI.TEXT), [
					["취소", UI.CARD_HI],
					["해제", UI.DANGER, func():
						Account.unlink()
						UI.close_modal(ctx.modal)
						_open_profile()
						UI.toast("계정 연동을 해제했습니다.")],
				], self)],
		]
	elif OS.has_feature("web"):
		status.text = "웹 테스트는 이 브라우저에만 저장됩니다. 정식 서비스에는 이전되지 않습니다."
	else:
		status.text = "현재 이 기기에 저장됩니다. 구글 계정을 연동하면 다른 기기에서도 이어서 플레이할 수 있습니다."
		specs = [["구글 계정 연동", UI.SUCCESS, func():
			UI.close_modal(ctx.modal)
			_start_login()]]
	for spec in specs:
		var b := UI.button(spec[0], spec[1], spec[2], 26)
		b.custom_minimum_size.y = 76
		bv.add_child(b)
	ctx.modal = UI.modal("내 정보", v, [["닫기", UI.CARD_HI]], self)


func _start_login() -> void:
	if Account.use_redirect_login():
		if Account.web_client_id == "":
			UI.toast("계정 연동이 아직 준비되지 않았습니다.", UI.DANGER)
			return
		Save.save()
		Account.start_redirect_login()
		return
	var v := UI.vbox(14)
	var guide := UI.wrap_label("로그인 코드를 받는 중입니다...", 26, UI.TEXT)
	v.add_child(guide)
	var code := UI.label("", 56, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(code)
	var row := UI.hbox(10)
	v.add_child(row)
	var ctx := {"url": "https://www.google.com/device"}
	for spec in [["브라우저 열기", func(): OS.shell_open(ctx.url)], ["코드 복사", func():
			DisplayServer.clipboard_set(code.text)
			UI.toast("코드를 복사했습니다.")]]:
		var b := UI.button(spec[0], UI.PRIMARY, spec[1], 26)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 76
		row.add_child(b)
	row.visible = false
	var modal := UI.modal("구글 계정 연동", v, [["취소", UI.CARD_HI, Account.cancel_device_login]], self, false)
	var on_code := func(user_code: String, verification_url: String):
		ctx.url = verification_url
		code.text = user_code
		guide.text = "브라우저에서 %s 에 접속해 아래 코드를 입력하고 구글 계정으로 로그인해 주세요." % verification_url
		row.visible = true
	Account.device_code_ready.connect(on_code)
	var error: String = await Account.start_device_login()
	Account.device_code_ready.disconnect(on_code)
	UI.close_modal(modal)
	_after_login(error)


## 로그인 직후: 클라우드에 데이터가 있으면 어느 쪽을 쓸지 묻고, 없으면 이 기기 데이터를 올린다
func _after_login(error: String) -> void:
	if error != "":
		UI.toast(error, UI.DANGER)
		return
	if Account.is_super():
		Save.apply_rich_start()
		Save.save()
	var cloud = await Account.download()
	if cloud == null:
		UI.toast("계정은 연동되었지만 클라우드 데이터를 확인하지 못했습니다.", UI.WARN)
	elif cloud.is_empty():
		await Account.upload()
		UI.toast("구글 계정이 연동되었습니다. 이 기기 데이터를 클라우드에 저장했습니다.", UI.SUCCESS)
	else:
		_ask_cloud_or_local(cloud, "구글 계정이 연동되었습니다.\n")


func _load_cloud() -> void:
	var cloud = await Account.download()
	if cloud == null:
		UI.toast("클라우드 데이터를 불러오지 못했습니다.", UI.DANGER)
	elif cloud.is_empty():
		UI.toast("클라우드에 저장된 데이터가 없습니다.", UI.WARN)
	else:
		_ask_cloud_or_local(cloud, "")


func _ask_cloud_or_local(cloud: Dictionary, head: String) -> void:
	var summary := func(u: Dictionary) -> String:
		return "%s / 스테이지 %d 클리어 / 골드 %d" % [u.get("name", ""), int(u.get("max_cleared", 0)), int(u.get("gold", 0))]
	var text := "%s클라우드에 저장된 데이터가 있습니다.\n\n클라우드: %s\n이 기기: %s\n\n어느 데이터를 사용할까요?" % [
			head, summary.call(cloud.user), summary.call(Save.user)]
	UI.modal("데이터 선택", UI.wrap_label(text, 26, UI.TEXT), [
		["이 기기 데이터", UI.PRIMARY, func():
			UI.toast("이 기기 데이터를 클라우드에 저장했습니다." if await Account.upload() else "클라우드 저장에 실패했습니다.", UI.GOLD)],
		["클라우드 데이터", UI.SUCCESS, func():
			Save.replace_user(cloud.user)
			UI.go("res://scenes/main.tscn")
			UI.toast("클라우드 데이터를 불러왔습니다.", UI.SUCCESS)],
	], self, false)


func _change_nickname() -> void:
	const Title = preload("res://scripts/screens/title_screen.gd")
	Title.ask_nickname("새 닉네임", Save.user.name, func(nick: String):
		Save.set_user_name(nick)
		UI.toast("닉네임이 '%s'(으)로 변경되었습니다." % nick, UI.GOLD), self)


func _open_settings() -> void:
	var v := UI.vbox(18)
	v.add_child(UI.version_label())
	v.add_child(UI.label("플레이  /  기본 배속", 27, UI.GOLD))
	var speeds := UI.hbox(8)
	v.add_child(speeds)
	for speed in [1, 2, 3]:
		var b := UI.button("x%d" % speed, UI.PRIMARY if speed == int(Save.game_speed()) else UI.CARD)
		b.custom_minimum_size.y = 76
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			Save.set_game_speed(speed)
			for item in speeds.get_children():
				UI.recolor(item, UI.PRIMARY if item == b else UI.CARD))
		speeds.add_child(b)
	v.add_child(UI.label("그래픽  /  이펙트", 27, UI.GOLD))
	var qualities := UI.hbox(8)
	v.add_child(qualities)
	var quality_refresh := func():
		for item in qualities.get_children():
			UI.recolor(item, UI.PRIMARY if item.get_meta("quality") == Save.effect_quality() else UI.CARD)
	for quality in Save.FX_ORDER:
		var b := UI.button(Save.effect_quality_label(quality), UI.CARD, func():
			Save.set_effect_quality(quality)
			quality_refresh.call(), 26)
		b.set_meta("quality", quality)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 76
		qualities.add_child(b)
	quality_refresh.call()
	# 스킬 이펙트 진하기: 낮출수록 이펙트 뒤의 직원과 적이 잘 보인다
	var fx_label := UI.label("", 26)
	var fx_slider := HSlider.new()
	fx_slider.min_value = 0.0
	fx_slider.max_value = 1.0
	fx_slider.step = 0.05
	fx_slider.value = Save.effect_alpha()
	fx_slider.custom_minimum_size.y = 48
	var fx_refresh := func(value: float): fx_label.text = "스킬 이펙트 진하기: %d%%" % roundi(value * 100)
	fx_slider.value_changed.connect(func(value: float):
		Save.set_effect_alpha(value)
		fx_refresh.call(value))
	fx_refresh.call(fx_slider.value)
	v.add_child(fx_label)
	v.add_child(fx_slider)
	v.add_child(UI.wrap_label("낮출수록 스킬 이펙트가 투명해져 직원과 적이 잘 보입니다. (이펙트 켜기일 때만 적용)", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	var lite_btn := UI.button("", UI.PRIMARY)
	lite_btn.custom_minimum_size.y = 72
	var lite_refresh := func(): lite_btn.text = "투사체 히트 연출: %s" % ("간소화" if Save.lite_projectiles() else "기본")
	lite_btn.pressed.connect(func():
		Save.set_lite_projectiles(not Save.lite_projectiles())
		lite_refresh.call())
	lite_refresh.call()
	v.add_child(lite_btn)
	var low_btn := UI.button("저사양 프리셋 적용", UI.WARN)
	low_btn.custom_minimum_size.y = 72
	low_btn.pressed.connect(func():
		Save.apply_low_perf_preset()
		quality_refresh.call()
		lite_refresh.call()
		UI.toast("저사양 프리셋을 적용했습니다.", UI.GOLD))
	v.add_child(low_btn)
	v.add_child(UI.wrap_label("저사양: 이펙트 끄기 + 투사체 히트 생략 + 데미지 숫자 합치기 강화", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(UI.label("소리  /  음량", 27, UI.GOLD))
	var mute_btn := UI.button("", UI.PRIMARY)
	mute_btn.custom_minimum_size.y = 72
	var mute_refresh := func(): mute_btn.text = "전체 소리: %s" % ("끔" if Save.audio_muted() else "켬")
	mute_btn.pressed.connect(func():
		Save.toggle_audio_muted()
		mute_refresh.call())
	mute_refresh.call()
	v.add_child(mute_btn)
	v.add_child(UI.wrap_label("전체 소리를 끄면 배경음과 효과음이 모두 꺼집니다. 다시 켜면 아래 볼륨이 적용됩니다.", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	for item in [
		["전체 볼륨", Save.volume_master, Save.set_volume_master],
		["BGM", Save.volume_bgm, Save.set_volume_bgm],
		["효과음", Save.volume_sfx, Save.set_volume_sfx],
	]:
		var vol_label := UI.label("", 26)
		var vol_slider := HSlider.new()
		vol_slider.scrollable = false
		vol_slider.min_value = 0.0
		vol_slider.max_value = 1.0
		vol_slider.step = 0.05
		vol_slider.value = item[1].call()
		vol_slider.custom_minimum_size.y = 48
		var title: String = item[0]
		var vol_refresh := func(value: float): vol_label.text = "%s: %d%%" % [title, roundi(value * 100)]
		vol_slider.value_changed.connect(func(value: float):
			item[2].call(value)
			vol_refresh.call(value))
		vol_refresh.call(vol_slider.value)
		v.add_child(vol_label)
		v.add_child(vol_slider)
	var saving := "웹 테스트 기록은 이 브라우저에만 저장됩니다." if OS.has_feature("web") else "데이터는 이 기기에 저장되며, 내 정보에서 구글 계정을 연동하면 클라우드에도 저장됩니다."
	v.add_child(UI.wrap_label(saving + "\n\n사무실 이미지: pikisuperstar / Freepik\n글꼴: Jua, Pretendard (SIL OFL)", 24))
	UI.modal("설정", UI.bind_modal_scroll(UI.scroll(v), 560, 690), [["닫기", UI.CARD_HI]], self)


func _export_save() -> void:
	var text := Save.export_user_json()
	DisplayServer.clipboard_set(text)
	UI.toast("세이브 JSON을 클립보드에 복사했습니다.", UI.GOLD)


func _import_save() -> void:
	var v := UI.vbox(12)
	v.add_child(UI.wrap_label("클립보드의 세이브 JSON을 붙여 넣으세요. 현재 데이터가 덮어씌워집니다.", 24, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	var edit := TextEdit.new()
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size = UI.modal_scroll_size(520, 280)
	edit.placeholder_text = "여기에 JSON 붙여넣기"
	var clip := DisplayServer.clipboard_get()
	if clip.strip_edges().begins_with("{"):
		edit.text = clip
	v.add_child(edit)
	UI.modal("세이브 가져오기", v, [
		["취소", UI.CARD_HI],
		["가져오기", UI.DANGER, func():
			var err := Save.import_user_json(edit.text)
			if err != "":
				UI.toast(err, UI.DANGER)
			else:
				UI.toast("세이브를 불러왔습니다.", UI.SUCCESS)
				UI.go("res://scenes/main.tscn")],
	], self)


func _confirm_reset() -> void:
	var linked_note := "\n구글 계정 연동은 해제되며, 클라우드 데이터는 지워지지 않습니다." if Account.is_linked() else ""
	var text := UI.wrap_label("모든 진행 상황(골드, 레벨, 기록)이 삭제됩니다.%s\n정말 초기화할까요?" % linked_note, 28, UI.TEXT)
	UI.modal("데이터 초기화", text, [
		["취소", UI.CARD_HI],
		["초기화", UI.DANGER, func():
			# 새로 만든 데이터가 클라우드 데이터를 덮어쓰지 않도록 연동부터 푼다
			Account.unlink()
			Save.reset()
			UI.go("res://scenes/title.tscn")],
	], self)


# ------------------------------------------------------------------ 프로필 사진

func _refresh_avatar() -> void:
	_avatar.visible = Account.is_linked() or Save.user.get("frame", "") != ""
	_avatar.texture = Account.avatar
	var nick := Account.profile_name() if Account.is_linked() else str(Save.user.get("name", ""))
	_avatar.initial = nick.left(1).to_upper()
	_avatar.tooltip_text = nick
	_avatar.queue_redraw()


## 동그란 프로필 사진 버튼. 사진이 없으면 이름 첫 글자
class Avatar extends Button:
	var texture: Texture2D
	var initial := ""

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _draw() -> void:
		var c := size / 2
		var r := minf(size.x, size.y) / 2 - 3
		var frame: String = Save.user.get("frame", "")
		var tint: Color = GameData.TEAM_COLORS.get(frame, UI.PRIMARY)
		draw_circle(c, r + 3, tint)
		if frame != "":
			draw_arc(c, r + 1.5, PI, TAU, 36, UI.GOLD, 2.0, true)
			for direction in [-1, 1]:
				draw_circle(c + Vector2(r * direction, 0), 3, UI.GOLD)
		if texture:
			# 원 모양 다각형에 사진을 입힌다 (가운데 정사각형 부분)
			var tex_size := texture.get_size()
			var side := minf(tex_size.x, tex_size.y)
			var origin := (tex_size - Vector2(side, side)) / 2
			var points := PackedVector2Array()
			var uvs := PackedVector2Array()
			for i in 32:
				var d := Vector2.from_angle(i * TAU / 32)
				points.append(c + d * r)
				uvs.append((origin + (d * 0.5 + Vector2(0.5, 0.5)) * side) / tex_size)
			draw_polygon(points, PackedColorArray([Color.WHITE]), uvs, texture)
		else:
			draw_circle(c, r, UI.CARD_HI)
			var font := get_theme_default_font()
			var fs := int(r * 1.1)
			var w := font.get_string_size(initial, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, c + Vector2(-w / 2, fs * 0.35), initial, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UI.TEXT)
