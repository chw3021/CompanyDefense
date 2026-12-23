# 스테이지 화면: 위쪽 HUD, 가운데 맵, 아래쪽 조작 패널.
extends Control

const MAP_CELL := 72.0
const SAVE_INTERVAL_MS := 3000
const WEB_STEP := 0.05
const WEB_MAX_STEPS := 100

var stage_id := 1
var resume_data := {}
var start_coin_ad := false
var battle: Battle
var view: BattleView

var _life_label: Label
var _coin_label: Label
var _wave_label: Label
var _speed_button: Button
var _fx_button: Button
var _mute_button: Button
var _wave_button: Button
var _hire_button: Button
var _hire_team_button: Button
var _relic_button: Button
var _merge_button: Button  # 자동 승진
var _recipe_button: Button  # 신화표 (합성 가능 시 강조)
var _sell_armed: Tower  # 퇴사 버튼을 한 번 눌러 확인을 기다리는 직원
var _sell_token := 0
var _map_area: Control
var _float_layer: Control
var _info_slot: Control
var _hint: VBoxContainer
var _hint_card: PanelContainer
var _team_counts := {}  # 팀 -> 인원 표시 Label
var _card: PanelContainer
var _upgrades: HBoxContainer
var _upgrade_labels := {}
var _upgrade_costs := {}
var _card_widgets := {}
var _pause_modal: Control
var _setup_bar: PanelContainer  # 일시정지/정비 중 맵 위 중앙 모달 바
var _setup_label: Label
var _last_life := 0
var _revive_from_give_up := false
var _web_background: JavaScriptObject
var _web_timer_callback: JavaScriptObject
var _web_timer_id := -1
var _web_last_usec := 0
var _web_pending := 0.0
var _next_save_ms := 0
var _save_failed := false
var _save_dirty := false
var _leaving := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	battle = Battle.new()
	var resuming := not resume_data.is_empty()
	battle.setup(stage_id, MAP_CELL, resuming, start_coin_ad)
	if resuming:
		EndlessRun.restore(battle, resume_data)
		_revive_from_give_up = resume_data.from_give_up
		resume_data = {}
	add_child(battle)
	_build()
	battle.hud_changed.connect(_refresh_hud)
	battle.message.connect(_show_message)
	battle.floating.connect(_show_floating)
	battle.tower_selected.connect(_on_tower_selected)
	battle.game_over.connect(_on_game_over)
	battle.wave_started.connect(func(i: int):
		if view.skip_fx:
			return
		Audio.wave()
		_show_wave_banner(i))
	battle.rest_started.connect(func(_reason: String): _refresh_setup_bar())
	battle.rest_ended.connect(_refresh_setup_bar)
	battle.revive_offered.connect(_on_revive_offered)
	Ads.set_live_battle(not battle.revive_pending)
	Audio.play_stage_bgm(stage_id)
	_last_life = battle.life
	_refresh_hud()
	if resuming:
		_on_tower_selected(battle.selected)
		if battle.revive_pending:
			_show_revive_modal()
	else:
		_show_banner()
	if battle.endless:
		battle.hud_changed.connect(func(): _save_dirty = true)
		battle.wave_started.connect(func(_index: int): _save_run.call_deferred())
		battle.rest_started.connect(func(_reason: String): _save_run.call_deferred())
		_save_run()
	if OS.has_feature("web"):
		# 화면 프레임과 백그라운드 타이머가 같은 시간을 두 번 처리하지 않도록 한다.
		battle.set_process(false)
		_web_last_usec = Time.get_ticks_usec()
		_web_timer_callback = JavaScriptBridge.create_callback(_on_web_timer)
		_web_timer_id = JavaScriptBridge.get_interface("window").setInterval(_web_timer_callback, 500)
		_web_background = JavaScriptBridge.create_callback(_on_web_background)
		JavaScriptBridge.get_interface("document").addEventListener("visibilitychange", _web_background)
		for event in ["blur", "pagehide"]:
			JavaScriptBridge.get_interface("window").addEventListener(event, _web_background)
		if JavaScriptBridge.get_interface("document").hidden:
			_background()


func _exit_tree() -> void:
	if _web_background:
		JavaScriptBridge.get_interface("window").clearInterval(_web_timer_id)
		JavaScriptBridge.get_interface("document").removeEventListener("visibilitychange", _web_background)
		for event in ["blur", "pagehide"]:
			JavaScriptBridge.get_interface("window").removeEventListener(event, _web_background)
	# UI.go는 새 장면을 먼저 추가한다. 새 전투가 설정한 광고 상태는 유지한다.
	var current := get_tree().current_scene
	if not current or current == self or current.get_script() != get_script():
		Ads.set_live_battle(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_toggle_pause()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_background()


func _on_web_background(args: Array) -> void:
	_advance_web_clock(Time.get_ticks_usec())
	if args[0].type != "visibilitychange" or JavaScriptBridge.get_interface("document").hidden:
		_background()


func _on_web_timer(_args: Array) -> void:
	var now := Time.get_ticks_usec()
	if now - _web_last_usec > 200000:
		_advance_web_clock(now)
		_autosave()


## 숨겨진 탭의 타이머까지 멈췄다면 복귀 후 여러 프레임에 나눠 따라잡는다.
func _advance_web_clock(now: int) -> void:
	var elapsed := maxf(0.0, (now - _web_last_usec) / 1000000.0)
	_web_last_usec = now
	if _leaving or battle.finished or battle.setup_frozen():
		_web_pending = 0.0
		return
	if not battle.wave_running:
		_web_pending = 0.0
		battle._process(elapsed)
		return
	_web_pending += elapsed * battle.speed
	view.skip_fx = _web_pending > 0.3
	for i in WEB_MAX_STEPS:
		if _web_pending <= 0.0:
			break
		var step := minf(_web_pending, WEB_STEP)
		_web_pending -= step
		battle.advance(step)
		if battle.setup_frozen() or battle.finished or not battle.wave_running:
			_web_pending = 0.0
			break
	view.skip_fx = false


func _background() -> void:
	if _wave_button == null or _leaving or battle.finished:
		return
	UI.cancel_holds.emit()
	view.cancel_drag()
	if OS.has_feature("mobile") and not OS.has_feature("web") and not battle.setup_frozen():
		battle.paused = true
		_refresh_hud()
	_save_run()


func _save_run() -> bool:
	if _leaving or battle.finished or not battle.endless:
		return false
	_next_save_ms = Time.get_ticks_msec() + SAVE_INTERVAL_MS
	var ok := EndlessRun.write(battle, _revive_from_give_up)
	if not ok and not _save_failed:
		UI.toast("이어하기 저장 실패. 기기의 저장 공간과 권한을 확인해 주세요.", UI.WARN)
	_save_failed = not ok
	_save_dirty = not ok
	return ok


func _save_and_leave() -> void:
	if _save_run():
		_leaving = true
		UI.go("res://scenes/main.tscn")
	elif _save_failed:
		UI.toast("저장할 수 없어 전투에 머무릅니다.", UI.WARN)


func _abandon() -> void:
	_leaving = true
	if battle.endless:
		EndlessRun.clear()
	Ads.set_live_battle(false)
	battle.flush_session()
	UI.go("res://scenes/main.tscn")


# ------------------------------------------------------------------ 레이아웃

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UI.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := UI.vbox(0)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.clip_contents = true
	add_child(root)
	root.add_child(_build_hud())

	_map_area = Control.new()
	_map_area.custom_minimum_size = Vector2(MAP_CELL * 10, MAP_CELL * 10)
	_map_area.clip_contents = true
	root.add_child(_map_area)
	view = BattleView.new()
	_map_area.add_child(view)
	view.setup(battle)
	view.boss_preview_pressed.connect(_show_boss_preview)
	_map_area.gui_input.connect(view.handle_input)
	_float_layer = Control.new()
	_float_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_area.add_child(_float_layer)

	root.add_child(_build_panel())
	# 정비 바는 root VBox 밖 오버레이 (레이아웃 밀림 방지)
	_build_setup_overlay()


func _safe_top() -> float:
	# 노치/상태바 영역만큼 HUD 를 내린다
	var safe := DisplayServer.get_display_safe_area()
	var screen := DisplayServer.screen_get_size()
	if screen.y <= 0:
		return 0.0
	return safe.position.y * get_viewport_rect().size.y / screen.y


func _build_hud() -> Control:
	var hud := UI.panel(UI.PANEL, 0, 0)
	hud.clip_contents = true
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 10 + int(_safe_top()))
	margin.add_theme_constant_override("margin_bottom", 8)
	hud.add_child(margin)
	var row := UI.hbox(6)
	margin.add_child(row)

	# 고리 맵은 목숨 대신 필드에 있는 적 수 (n/100)
	row.add_child(UI.icon("res://assets/enemy/printer.png", 28) if battle.loop else UI.icon("res://assets/icons/heart.svg", 26))
	_life_label = UI.label("", 26)
	_life_label.custom_minimum_size.x = 72 if battle.loop else 36
	_life_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(_life_label)
	# 코인은 줄어들지 않는 알약: 웨이브/버튼에 폭을 빼앗겨도 숫자가 남는다
	var coin_pill := UI.panel(Color(0, 0, 0, 0.4), 12, 6)
	coin_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	coin_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	coin_pill.custom_minimum_size = Vector2(118, 40)
	coin_pill.clip_contents = false
	var coin_row := UI.hbox(4)
	coin_row.alignment = BoxContainer.ALIGNMENT_CENTER
	coin_row.add_child(UI.icon("res://assets/icons/money.svg", 26))
	_coin_label = UI.label("0", 26, UI.GOLD)
	_coin_label.clip_text = false
	_coin_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	coin_row.add_child(_coin_label)
	coin_pill.add_child(coin_row)
	row.add_child(coin_pill)
	_wave_label = UI.label("", 20)
	_wave_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_wave_label.clip_text = true
	_wave_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_wave_label)

	var pause := UI.button("II", UI.CARD_HI, _toggle_pause, 20)
	pause.custom_minimum_size = Vector2(44, 44)
	UI.recolor_compact(pause, UI.CARD_HI, 4)
	row.add_child(pause)
	_speed_button = UI.button("", UI.CARD_HI, _toggle_speed, 18)
	_speed_button.custom_minimum_size = Vector2(44, 44)
	UI.recolor_compact(_speed_button, UI.CARD_HI, 4)
	row.add_child(_speed_button)
	_fx_button = UI.button("", UI.CARD_HI, _toggle_fx, 14)
	_mute_button = UI.button("", UI.CARD_HI, _toggle_mute, 14)
	for b in [_fx_button, _mute_button]:
		b.custom_minimum_size = Vector2(44, 44)
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 30)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
		UI.recolor_compact(b, UI.CARD_HI, 4)
		row.add_child(b)
	return hud


func _build_panel() -> Control:
	var panel := UI.panel(UI.PANEL, 0, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.clip_contents = true
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)
	var col := UI.vbox(8)
	margin.add_child(col)

	# 가운데: 직원 정보 카드 또는 안내 문구
	_info_slot = Control.new()
	_info_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info_slot.clip_contents = true
	col.add_child(_info_slot)
	# 직원을 고르지 않았을 때의 카드: 팀별 인원, 안내 한 줄, 도구 버튼 (자세한 설명은 '도움' 과 '설정' 창)
	_hint_card = UI.panel(UI.CARD, 20, 12)
	_hint_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hint = UI.vbox(10)
	_hint.alignment = BoxContainer.ALIGNMENT_CENTER
	_hint_card.add_child(_hint)
	var counts := UI.hbox(8)
	for team in GameData.TEAMS:
		var chip := UI.panel(GameData.TEAM_COLORS[team].darkened(0.1), 16, 8)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var l := UI.label("", 24, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		chip.add_child(l)
		_team_counts[team] = l
		counts.add_child(chip)
	_hint.add_child(counts)
	_hint.add_child(UI.label("같은 직원끼리 끌어다 놓으면 승진!  직원을 누르면 정보", 20, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var tools := UI.hbox(8)
	_merge_button = UI.button("", UI.SUCCESS, _on_merge_pressed, 22)
	_recipe_button = UI.button("신화표", UI.PURPLE, _on_recipe_pressed, 22)
	var settings := UI.button("설정", UI.CARD_HI, _open_battle_settings, 22)
	var help := UI.button("도움", UI.CARD_HI, _open_help, 22)
	for pair in [[_merge_button, UI.SUCCESS, 1.5], [_recipe_button, UI.PURPLE, 1.0], [settings, UI.CARD_HI, 0.85], [help, UI.CARD_HI, 0.85]]:
		var b: Button = pair[0]
		b.custom_minimum_size = Vector2(0, 64)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = pair[2]
		b.clip_text = true
		UI.recolor_compact(b, pair[1], 6)
		tools.add_child(b)
	_hint.add_child(tools)
	_info_slot.add_child(_hint_card)
	_card = _build_tower_card()
	_card.visible = false
	col.add_child(_card)

	# 팀 업그레이드
	_upgrades = UI.hbox(8)
	for team in GameData.TEAMS:
		_upgrades.add_child(_build_upgrade_card(team))
	col.add_child(_upgrades)

	# 팀 필터 | 큰 고용 버튼 | 웨이브 - 고용이 가운데에서 가장 크게 보이도록
	var actions := UI.hbox(8)
	# 왼쪽 세로 줄: 팀 필터(전체/인사/개발/영업) + 유물 뽑기(보스를 잡아 유물이 있을 때만)
	var side := UI.vbox(6)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_stretch_ratio = 0.7
	_hire_team_button = UI.button("전체", UI.CARD_HI, func():
		Save.cycle_hire_team()
		_refresh_hud(), 22)
	_hire_team_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hire_team_button.custom_minimum_size = Vector2(0, 48)
	UI.recolor_compact(_hire_team_button, UI.CARD_HI, 6)
	side.add_child(_hire_team_button)
	_relic_button = UI.button("유물", UI.PURPLE, _open_relic_picker, 18)
	_relic_button.icon = load("res://assets/icons/relic.svg")
	_relic_button.expand_icon = true
	_relic_button.add_theme_constant_override("icon_max_width", 24)
	_relic_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_relic_button.custom_minimum_size = Vector2(0, 48)
	UI.recolor_compact(_relic_button, UI.PURPLE, 6)
	side.add_child(_relic_button)
	actions.add_child(side)

	_hire_button = UI.hold_button("고용", UI.SUCCESS, battle.hire, 34)
	_hire_button.icon = load("res://assets/icons/work.png")
	_hire_button.expand_icon = true
	_hire_button.add_theme_constant_override("icon_max_width", 48)
	_hire_button.custom_minimum_size = Vector2(0, 108)
	_hire_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hire_button.size_flags_stretch_ratio = 1.5
	UI.recolor_compact(_hire_button, UI.SUCCESS, 8)
	actions.add_child(_hire_button)

	_wave_button = UI.button("야근 시작", UI.DANGER, _on_wave_pressed, 24)
	_wave_button.icon = UI.play_icon()
	_wave_button.custom_minimum_size = Vector2(0, 108)
	_wave_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wave_button.size_flags_stretch_ratio = 1.1
	_wave_button.expand_icon = true
	_wave_button.add_theme_constant_override("icon_max_width", 26)
	_wave_button.clip_text = true
	UI.recolor_compact(_wave_button, UI.DANGER, 8)
	actions.add_child(_wave_button)
	col.add_child(actions)
	# 정비/일시정지 바는 패널 VBox에 넣지 않는다 (넣으면 맵/버튼이 위로 밀린다)
	return panel


## 정비/일시정지 오버레이: 레이아웃을 밀지 않고 화면 중앙에 얹는다
func _build_setup_overlay() -> void:
	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 16)
	pad.add_theme_constant_override("margin_right", 16)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.custom_minimum_size = Vector2(320, 0)
	center.add_child(pad)
	_setup_bar = UI.panel(UI.CARD, 12, 10)
	_setup_bar.visible = false
	_setup_bar.custom_minimum_size = Vector2(300, 0)
	pad.add_child(_setup_bar)
	var setup_col := UI.vbox(6)
	_setup_bar.add_child(setup_col)
	_setup_label = UI.label("", 24, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_setup_label.clip_text = true
	setup_col.add_child(_setup_label)
	setup_col.add_child(UI.label("고용/승진/이동으로 정비 후, 상단 II 또는 계속하기로 진행", 18, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	var setup_row := UI.hbox(8)
	setup_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	setup_col.add_child(setup_row)
	var rest_coin := UI.button("운영비", UI.GOLD, _buy_rest_coin, 20)
	rest_coin.name = "RestCoinBtn"
	rest_coin.custom_minimum_size = Vector2(0, 56)
	rest_coin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.recolor_compact(rest_coin, UI.GOLD, 8)
	setup_row.add_child(rest_coin)
	if battle.endless:
		var leave := UI.button("저장 후 나가기", UI.PRIMARY, _save_and_leave, 20)
		leave.custom_minimum_size = Vector2(150, 56)
		UI.recolor_compact(leave, UI.PRIMARY, 8)
		setup_row.add_child(leave)
	var give_up := UI.button("포기", UI.DANGER, _confirm_give_up, 22)
	give_up.custom_minimum_size = Vector2(0, 56)
	give_up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	give_up.size_flags_stretch_ratio = 0.7
	UI.recolor_compact(give_up, UI.DANGER, 8)
	setup_row.add_child(give_up)


func _on_wave_pressed() -> void:
	if battle.resting:
		battle.end_rest()
	elif battle.paused:
		_resume_setup()
	else:
		battle.start_wave()


func _on_merge_pressed() -> void:
	# 범위/팀은 '설정' 창에서. 자동 승진은 합치기만.
	if battle.merge_auto_pairs_count() == 0:
		UI.toast("합칠 직원이 없습니다. 설정에서 승진 범위를 바꿔 보세요.", UI.MUTED)
		return
	battle.merge_auto()
	_refresh_hud()


## 전투 설정: 자동 승진 범위/팀, 공격 우선순위, 선호 배치 (전투 화면 아래 버튼을 줄이려고 한 창에 모았다)
func _open_battle_settings() -> void:
	var v := UI.vbox(12)
	var add_cycle := func(fmt: Callable, on_press: Callable) -> void:
		var b := UI.button("", UI.PRIMARY, Callable(), 26)
		b.custom_minimum_size.y = 68
		b.text = fmt.call()
		b.pressed.connect(func():
			on_press.call()
			b.text = fmt.call()
			_refresh_hud())
		v.add_child(b)

	if battle.loop:
		v.add_child(UI.endless_rest_option())
	v.add_child(UI.label("자동 승진", 26, UI.GOLD))
	add_cycle.call(func(): return "승진 범위: 1~%d성" % Save.merge_auto_grade(), Save.cycle_merge_auto_grade)
	add_cycle.call(func(): return "팀 필터: %s" % Save.merge_auto_team_label(), Save.cycle_merge_auto_team)

	v.add_child(UI.label("공격 우선순위", 26, UI.GOLD))
	add_cycle.call(func(): return Save.target_mode_label(), func(): battle.target_mode = Save.cycle_target_mode())

	v.add_child(UI.label("선호 배치", 26, UI.GOLD))
	v.add_child(UI.wrap_label("직원을 앉힌 뒤 저장하면, 다음 고용부터 그 자리에 먼저 앉습니다.", 20, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	add_cycle.call(func():
		var n := Save.desk_prefs(battle.stage_id).size()
		return "배치 슬롯 %d (%d자리)" % [Save.desk_pref_slot() + 1, n], Save.cycle_desk_pref_slot)
	var pref_row := UI.hbox(8)
	var save_pref := UI.button("지금 배치 저장", UI.SUCCESS, func(): battle.save_desk_prefs_from_towers(), 22)
	var clear_pref := UI.button("배치 삭제", UI.DANGER, func(): battle.clear_desk_prefs(), 22)
	for b in [save_pref, clear_pref]:
		b.custom_minimum_size.y = 60
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pref_row.add_child(b)
	v.add_child(pref_row)
	var modal := UI.modal("전투 설정", UI.bind_modal_scroll(UI.scroll(v), 560.0, 560.0), [["닫기", UI.CARD_HI]], self)
	if battle.loop:
		# 정비 중에 껐다면 설정창을 닫을 때만 재개한다. 수동 일시정지는 유지한다.
		modal.tree_exited.connect(func():
			if battle.resting and not Save.endless_auto_rest():
				battle.end_rest())


func _build_upgrade_card(team: String) -> Button:
	var b := UI.hold_button("", UI.CARD, battle.upgrade_team.bind(team), 18)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 96)
	b.clip_contents = false
	UI.recolor_compact(b, UI.CARD, 4)
	var v := UI.vbox(2)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	# PNG가 웹에서 SVG보다 브라우저마다 덜 깨진다
	var ic := UI.icon("res://assets/icons/%sup_down.png" % team, 40)
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	v.add_child(ic)
	var name_label := UI.label("", 18, GameData.TEAM_COLORS[team].lightened(0.3), HORIZONTAL_ALIGNMENT_CENTER)
	name_label.clip_text = true
	v.add_child(name_label)
	var cost := UI.coin_row("", 16)
	var coin_icon: TextureRect = cost.get_child(0)
	coin_icon.texture = load("res://assets/icons/money.svg")
	v.add_child(cost)
	b.add_child(v)
	_upgrade_labels[team] = name_label
	_upgrade_costs[team] = cost.get_node("Amount")
	return b


func _build_tower_card() -> PanelContainer:
	# 9:16 보다 넓은 화면은 아래 패널 높이가 고정이라, 전설(신화 조합 줄 포함) 카드가 업그레이드 줄 자리에 들어가도록 촘촘하게 둔다
	var card := UI.panel(UI.CARD, 20, 12)
	var v := UI.vbox(10)
	card.add_child(v)
	var top := UI.hbox(18)
	v.add_child(top)
	var portrait_bg := UI.panel(Color("dbe8ff"), 16, 6)
	portrait_bg.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var portrait := TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	portrait.custom_minimum_size = Vector2(96, 120)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_bg.add_child(portrait)
	portrait_bg.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_open_skill_detail())
	top.add_child(portrait_bg)
	var text := UI.vbox(4)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_label := UI.label("", 34)
	var grade_label := UI.label("", 22)
	var stats := UI.label("", 24, UI.MUTED)
	var skill := UI.label("", 24, Color("c9d4ff"))
	skill.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for l in [name_label, grade_label, stats, skill]:
		text.add_child(l)
	top.add_child(text)
	var move_box := UI.vbox(2)
	move_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	var move_title := UI.label("이동", 18, UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	var move_cd := UI.label("", 22, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	move_cd.custom_minimum_size = Vector2(88, 0)
	move_box.add_child(move_title)
	move_box.add_child(move_cd)
	top.add_child(move_box)

	var row := UI.hbox(12)
	var sell := UI.button("", Color("a0604a"), _on_sell_pressed, 28)
	var trade := UI.button("", Color("3b6ea5"), func():
		if battle.selected:
			battle.trade(battle.selected), 28)
	for b in [sell, trade]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 68
		b.add_theme_constant_override("icon_max_width", 40)
		row.add_child(b)
	sell.icon = load("res://assets/icons/walk_out.svg")
	trade.icon = load("res://assets/icons/negociation.svg")
	sell.expand_icon = false
	var help := UI.button("?", UI.CARD_HI, _open_help, 28)
	help.custom_minimum_size = Vector2(68, 68)
	row.add_child(help)
	v.add_child(row)
	# 전설이면 신화 조합 재료와 각성 버튼
	var mythic := UI.hbox(12)
	var recipe := UI.label("", 22, UI.MUTED)
	recipe.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recipe.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mythic.add_child(recipe)
	var awaken := UI.button("신화 각성", Color("7a3fb0"), func():
		if battle.selected:
			battle.awaken(battle.selected), 24)
	awaken.custom_minimum_size = Vector2(0, 56)
	awaken.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	awaken.clip_text = true
	mythic.add_child(awaken)
	v.add_child(mythic)
	_card_widgets = {"portrait": portrait, "name": name_label, "grade": grade_label, "stats": stats,
			"skill": skill, "sell": sell, "trade": trade, "mythic": mythic, "recipe": recipe, "awaken": awaken,
			"move_cd": move_cd}
	return card


## 신화 조합 상태 (선택한 전설 기준): 재료 이름 옆에 보유/없음
func _fill_recipe(t: Tower) -> void:
	var mythic := battle.mythic_for(t)
	_card_widgets.mythic.visible = mythic != ""
	if mythic == "":
		return
	var parts := battle.recipe_towers(t)
	var names := []
	var recipe: Array = GameData.MYTHICS[mythic].recipe
	for i in recipe.size():
		names.append("%s %s" % [GameData.towers[recipe[i]].towerName, "(보유)" if parts[i] != null else "(없음)"])
	var unlocked := battle.mythic_unlocked(t)
	var lock := ""
	if not unlocked:
		# 카드 높이를 두 줄로 맞추려고 해금 조건을 짧게 붙인다 (자세한 문구는 신화 조합표)
		var p := GameData.mythic_progress(Save.user, mythic)
		lock = " (잠김: %s팀 Lv.%d 이상 %d/%d명)" % [GameData.team_name(GameData.towers[mythic].team), GameData.MYTHIC_UNLOCK_LEVEL, p[0], p[1]]
	_card_widgets.recipe.text = "> %s%s\n재료: %s" % [GameData.MYTHICS[mythic].name, lock, " + ".join(names)]
	var ok := battle.can_awaken(t)
	_card_widgets.recipe.add_theme_color_override("font_color", UI.GOLD if ok else (UI.MUTED if unlocked else UI.DANGER))
	_card_widgets.awaken.disabled = not ok
	if not unlocked:
		_card_widgets.awaken.text = "잠김"
		UI.recolor(_card_widgets.awaken, Color("7a3fb0"))
	elif ok:
		_card_widgets.awaken.text = "신화 각성 !"
		UI.recolor(_card_widgets.awaken, UI.GOLD)
	else:
		_card_widgets.awaken.text = "신화 각성"
		UI.recolor(_card_widgets.awaken, Color("7a3fb0"))


## 하단 카드 초상화: 선택한 직원의 스킬 설명
func _open_skill_detail() -> void:
	var t := battle.selected
	if t == null:
		return
	Audio.click()
	var skill: Dictionary = t.skill.data
	var v := UI.vbox(12)
	var head := UI.hbox(14)
	var frame := UI.panel(Color(GameData.TEAM_COLORS[t.team], 0.25), 14, 8)
	var face := UI.icon_texture(_card_widgets.portrait.texture, 96)
	face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	frame.add_child(face)
	head.add_child(frame)
	var info := UI.vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_child(UI.wrap_label(t.name, 30, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	info.add_child(UI.wrap_label("%s팀 / %s" % [GameData.team_name(t.team), GameData.grade_label(t.data)], 22,
			GameData.tower_color(t.data), HORIZONTAL_ALIGNMENT_LEFT))
	head.add_child(info)
	v.add_child(head)

	var skill_box := UI.panel(UI.CARD, 16, 16)
	var sv := UI.vbox(8)
	skill_box.add_child(sv)
	var skill_head := UI.hbox(10)
	var skill_img: String = str(skill.get("skillImagePath", ""))
	if skill_img != "" and skill_img.ends_with(".png") and ResourceLoader.exists(GameData.asset(skill_img)):
		var skill_icon := UI.icon(GameData.asset(skill_img), 52)
		skill_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		skill_head.add_child(skill_icon)
	var skill_title := UI.label("스킬 " + str(skill.get("skillName", t.skill.name)), 28, Color("9fc3ff"))
	skill_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_title.clip_text = true
	skill_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	skill_head.add_child(skill_title)
	sv.add_child(skill_head)
	var description: String = skill.get("skillDescription", skill.get("description", ""))
	var ready := t.skill.ready_ratio()
	var cool := "쿨타임 %.1f초" % t.skill.cooldown
	if ready < 1.0:
		cool += " (충전 %d%%)" % roundi(ready * 100)
	sv.add_child(UI.wrap_label("%s\n(%s)" % [description, cool], 24, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(skill_box)
	UI.modal("스킬 상세", UI.bind_modal_scroll(UI.scroll(v)), [["닫기", UI.CARD_HI]], self)


## 선택 직원이 각성 가능하면 바로 합성, 아니면 조합표
func _on_recipe_pressed() -> void:
	if battle.selected != null and battle.can_awaken(battle.selected):
		battle.awaken(battle.selected)
		return
	_open_recipes()


## 신화 조합표: 합성 가능 행을 맨 위 + 하이라이트, 초상화 표시
func _open_recipes() -> void:
	var list := UI.vbox(12)
	list.add_child(UI.wrap_label("세 팀의 전설 3명(또는 특수 직원 + 전설 2명)을 모으면 신화로 각성! 첫 번째 직원을 누르고 '신화 각성'.\n재료로 쓴 직원은 사라집니다. 초록색은 지금 필드에 있는 직원.\n신화는 직원 관리에서 그 팀 직원을 모두 레벨 %d 이상으로 올려야 해금됩니다." % GameData.MYTHIC_UNLOCK_LEVEL, 22, UI.MUTED))
	var on_field := func(id: String) -> bool:
		return battle.towers.any(func(t: Tower): return t.id == id)
	var rows: Array = []
	for id in GameData.MYTHICS:
		var m: Dictionary = GameData.MYTHICS[id]
		var unlocked := GameData.mythic_unlocked(Save.user, id)
		var needs: Array = [m.base] + m.recipe
		var ready := unlocked and needs.all(func(need: String): return on_field.call(need))
		rows.append({"id": id, "m": m, "unlocked": unlocked, "needs": needs, "ready": ready})
	rows.sort_custom(func(a, b):
		if a.ready != b.ready:
			return a.ready
		if a.unlocked != b.unlocked:
			return a.unlocked
		return str(a.id) < str(b.id))
	for row in rows:
		var id: String = row.id
		var m: Dictionary = row.m
		var unlocked: bool = row.unlocked
		var ready: bool = row.ready
		var card := UI.panel(Color(UI.GOLD, 0.2) if ready else UI.CARD, 16, 16)
		if ready:
			var sb := UI.box(Color(UI.GOLD, 0.22), 16, 16)
			sb.border_color = UI.GOLD
			sb.set_border_width_all(2)
			card.add_theme_stylebox_override("panel", sb)
		var body := UI.vbox(6)
		card.add_child(body)
		var head := UI.hbox(10)
		head.alignment = BoxContainer.ALIGNMENT_CENTER
		var portrait := TextureRect.new()
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		portrait.custom_minimum_size = Vector2(64, 80)
		portrait.texture = load(GameData.asset(GameData.towers[id].towerImagePath))
		head.add_child(portrait)
		var titles := UI.vbox(2)
		titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		titles.add_child(UI.label(m.name, 30, GameData.grade_color(GameData.MYTHIC_GRADE)))
		titles.add_child(UI.label("%s팀 신화" % GameData.team_name(GameData.towers[id].team), 22, UI.MUTED))
		head.add_child(titles)
		if ready:
			head.add_child(UI.label("합성 가능", 22, UI.GOLD))
		elif not unlocked:
			head.add_child(UI.label("잠김", 22, UI.DANGER))
		body.add_child(head)
		if not unlocked:
			body.add_child(UI.wrap_label(GameData.mythic_lock_text(Save.user, id), 20, UI.DANGER, HORIZONTAL_ALIGNMENT_LEFT))
		var parts := HFlowContainer.new()
		parts.add_theme_constant_override("h_separation", 8)
		parts.add_theme_constant_override("v_separation", 6)
		for need in row.needs:
			var t: Dictionary = GameData.towers[need]
			var have: bool = on_field.call(need)
			var chip := UI.label("%s (%s)" % [t.towerName, GameData.grade_label(t)], 20,
					UI.SUCCESS if have else UI.MUTED)
			chip.add_theme_stylebox_override("normal", UI.box(Color(UI.SUCCESS, 0.15) if have else Color(0, 0, 0, 0.25), 10, 6))
			parts.add_child(chip)
		body.add_child(parts)
		body.add_child(UI.wrap_label("%s: %s" % [m.skill.skillName, m.skill.description], 21, Color("c9d4ff"), HORIZONTAL_ALIGNMENT_LEFT))
		list.add_child(card)
	# 스크롤을 모달 content 로 직접 넘겨 높이를 고정한다 (안쪽 VBox+스크롤 중첩이면 웹에서 스크롤이 먹통이 된다)
	UI.modal("신화 조합표", UI.bind_modal_scroll(UI.scroll(list)), [["닫기", UI.CARD_HI]], self)


## 도움말: 팀 레벨업, 협상, 적 방어력
func _open_help() -> void:
	var v := UI.vbox(12)
	var section := func(title: String) -> void:
		v.add_child(UI.label(title, 30, UI.GOLD))
	var line := func(text: String, color: Color) -> void:
		v.add_child(UI.wrap_label(text, 22, color, HORIZONTAL_ALIGNMENT_LEFT))

	section.call("팀 레벨업 (인사 / 개발 / 영업)")
	line.call("아래 팀 버튼을 누르면 그 팀 직원 모두의 물리/마법 공격력이 레벨당 10%씩 오릅니다.\n비용은 50 x 현재 레벨 코인이고, 이번 스테이지에서만 유지됩니다.", UI.MUTED)
	var roles := {"hr": "공격 속도 증가, 적 방어력 감소, 기절 등 지원", "dv": "마법 피해 스킬", "sl": "물리 피해 스킬과 코인 획득"}
	for team in GameData.TEAMS:
		var lv: int = battle.team_level[team]
		line.call("%s팀 Lv.%d: 공격력 +%d%% > 다음 레벨 +%d%% (%d코인)\n  %s" % [GameData.team_name(team), lv, (lv - 1) * 10, lv * 10, battle.upgrade_cost(team), roles[team]],
				GameData.TEAM_COLORS[team].lightened(0.3))

	section.call("협상")
	var chances := []
	for i in Battle.TRADE_CHANCES.size():
		chances.append("%d성 %d%%" % [i + 1, roundi(Battle.TRADE_CHANCES[i] * 100)])
	line.call("직원을 누르고 '협상'을 누르면 50 x 등급 코인을 내고 같은 등급의 다른 직원으로 바꿉니다.\n실패하면 그 직원은 퇴사하고 코인은 돌려받지 못합니다. 신화와 특수 직원은 협상할 수 없습니다.", UI.MUTED)
	line.call("성공 확률: " + " / ".join(chances), UI.TEXT)

	section.call("자리 이동 / 정비")
	line.call("모든 직원은 빈 책상이나 다른 직원이 앉은 책상으로 끌어 자리를 옮기거나 바꿀 수 있습니다. 이동한 쪽만 쿨이 돌고, 바뀐 상대는 쿨이 없습니다.\n쿨타임: 4성 이하 %d웨이브 / 전설(5성) 이상 %d웨이브." % [Battle.MOVE_COOLDOWN_LOW, Battle.MOVE_COOLDOWN], UI.MUTED)
	line.call("일시정지(II)와 정비 시간에는 전투만 멈추고 고용/승진/이동이 가능합니다. 정비/일시정지는 상단 II 또는 '계속하기'로 이어갑니다.\n무한 야근에서 자동 정비를 켜면 %d라운드마다, 그리고 보스 라운드 직전에 정비가 열립니다. 입장 전이나 전투 설정에서 끌 수 있습니다." % Battle.REST_EVERY, UI.MUTED)
	line.call("선호 배치: 아래 '설정'에서 슬롯을 고르고, 원하는 책상에 직원을 앉힌 뒤 '지금 배치 저장'. 이후 고용 시 저장한 빈자리부터 채웁니다.", UI.TEXT)
	line.call("야근은 %d라운드마다 랜덤 이벤트(수당 2배, 전력 질주, 고용 불가, 업무 폭주)가 납니다." % Battle.EVENT_EVERY, UI.MUTED)

	section.call("고용 / 공격 우선순위")
	line.call("고용 옆 '팀'으로 인사/개발/영업만 고용할 수 있습니다 (비용 %d). 공격 우선순위는 아래 '설정'에서 바꿉니다." % Battle.HIRE_TEAM_COST, UI.MUTED)
	line.call("현재 고용: %s / 우선순위: %s / 시드: %d" % [Save.hire_team_label(), Save.target_mode_label(), battle.run_seed], UI.TEXT)

	section.call("자동 승진")
	line.call("현재 범위 1~%d성 / 팀: %s. 아래 '설정'에서 바꿀 수 있습니다." % [Save.merge_auto_grade(), Save.merge_auto_team_label()], UI.TEXT)

	section.call("적 방어력")
	line.call("물리와 마법 피해는 각각 해당 방어력으로 줄어듭니다. 방어력 20까지는 1당 0.8%씩, 그 이후에는 증가폭이 줄어 최대 85%까지 피해를 막습니다.", UI.MUTED)
	line.call("방어력 감소 스킬은 남은 방어력에 적용됩니다. 50% 감소가 두 번 겹치면 총 75% 감소하며, 최대 95%까지 낮출 수 있습니다.", UI.MUTED)
	line.call("괄호는 피해 감소율입니다. 체력바 옆 '물'(주황)과 '마'(파랑)는 효과적인 공격 유형을 표시합니다.", UI.MUTED)
	var index := battle.wave_index if battle.endless else 0
	if battle.endless:
		line.call("%d라운드 등장 기준입니다. 새로 등장하는 적은 라운드마다 체력과 두 방어력이 높아집니다." % (index + 1), UI.GOLD)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	for head in ["적", "물리", "마법", "약점"]:
		var hl := UI.label(head, 18, UI.MUTED)
		hl.clip_text = true
		grid.add_child(hl)
	for id in StageDefs.ENEMIES:
		var e: Dictionary = StageDefs.ENEMIES[id]
		var defenses := StageDefs.defenses(e, index)
		var gap := defenses.x - defenses.y
		var weak := "-"
		var weak_color := UI.MUTED
		if absf(gap) >= BattleView.WEAK_GAP:
			weak = "마법" if gap > 0 else "물리"
			weak_color = BattleView.DMG_MAGIC if gap > 0 else BattleView.DMG_PHYSICAL
		var name_l := UI.label(e.name, 18, UI.DANGER if e.boss else UI.TEXT)
		name_l.clip_text = true
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_l)
		grid.add_child(UI.label(_defense_text(defenses.x), 17, BattleView.DMG_PHYSICAL))
		grid.add_child(UI.label(_defense_text(defenses.y), 17, BattleView.DMG_MAGIC))
		grid.add_child(UI.label(weak, 18, weak_color))
	v.add_child(grid)
	UI.modal("도움말", UI.bind_modal_scroll(UI.scroll(v)), [["닫기", UI.CARD_HI]], self)


func _defense_text(value: float) -> String:
	var change := -roundi(100.0 * Enemy.damage_reduction(value))
	var sign := "+" if change > 0 else ""
	return "%s (%s%d%%)" % [("%.1f" % value).trim_suffix(".0"), sign, change]


## 보스방 실루엣 클릭: 다음 보스 방어/특수효과 안내
func _show_boss_preview(type_id: String) -> void:
	if not StageDefs.ENEMIES.has(type_id):
		return
	var e: Dictionary = StageDefs.ENEMIES[type_id]
	var body := UI.vbox(12)
	var index := maxi(0, battle.preview_boss_index()) if battle.endless else 0
	var defenses := StageDefs.defenses(e, index)
	var gap := defenses.x - defenses.y
	var weak := "없음"
	var weak_color := UI.MUTED
	if absf(gap) >= BattleView.WEAK_GAP:
		weak = "마법 공격" if gap > 0 else "물리 공격"
		weak_color = BattleView.DMG_MAGIC if gap > 0 else BattleView.DMG_PHYSICAL
	body.add_child(UI.label(e.name, 32, UI.DANGER if e.boss else UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	var stats := UI.vbox(6)
	if battle.endless:
		stats.add_child(UI.label("%d라운드 등장 예정" % (index + 1), 24, UI.GOLD))
	stats.add_child(UI.label("물리 방어력  " + _defense_text(defenses.x), 24, BattleView.DMG_PHYSICAL))
	stats.add_child(UI.label("마법 방어력  " + _defense_text(defenses.y), 24, BattleView.DMG_MAGIC))
	stats.add_child(UI.label("약점  %s" % weak, 24, weak_color))
	body.add_child(stats)
	body.add_child(UI.wrap_label("특수 효과\n%s" % StageDefs.enemy_special_text(e), 24, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	body.add_child(UI.wrap_label("보스방에 등장할 예정입니다. 배치를 미리 정리해 보세요.", 22, UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	UI.modal("다음 보스", body, [["닫기", UI.CARD_HI]], self)


# ------------------------------------------------------------------ 갱신

func _refresh_hud() -> void:
	if battle.loop:
		var n := battle.alive_count()
		_life_label.text = "%d/%d" % [n, battle.max_enemies]
		var ratio := float(n) / battle.max_enemies
		_life_label.add_theme_color_override("font_color", UI.DANGER if ratio >= 0.8 else (UI.WARN if ratio >= 0.5 else UI.TEXT))
	else:
		_life_label.text = str(battle.life)
		if battle.life < _last_life:
			_pulse(_life_label, UI.DANGER)
		_last_life = battle.life
	_coin_label.text = str(battle.coins)
	# 특수문자(/ 등)는 웹 폰트에서 깨져 보일 수 있어 ASCII만 쓴다
	if battle.loop:
		if battle.wave_running:
			_wave_label.text = "라운드 %d  %d초" % [battle.display_wave(), ceili(maxf(0.0, battle.round_left))]
		else:
			_wave_label.text = "라운드 %d" % maxi(1, battle.display_wave())
		if battle.event_id != "":
			_wave_label.text += "  이벤트"
	elif battle.endless:
		_wave_label.text = "웨이브 %d" % battle.display_wave()
	else:
		_wave_label.text = "웨이브 %d/%d" % [battle.display_wave(), battle.wave_count()]
	_speed_button.text = "x%d" % int(battle.speed)
	_fx_button.text = ""
	_fx_button.icon = UI.fx_icon()
	_mute_button.text = ""
	_mute_button.icon = UI.mute_icon(Save.audio_muted())
	var can_start := battle.can_start_wave()
	if battle.resting or battle.paused:
		_wave_button.disabled = false
		_wave_button.text = "계속하기"
	else:
		_wave_button.disabled = not can_start
		var start_text := "야근 시작" if battle.loop else "웨이브 시작"
		_wave_button.text = start_text if can_start else ("진행 중" if battle.wave_running else "종료")
	var cost := battle.hire_cost()
	_hire_button.modulate.a = 0.45 if battle.hire_blocked else (1.0 if battle.coins >= cost else 0.6)
	if battle.hire_blocked:
		_hire_button.text = "고용 막힘"
	else:
		_hire_button.text = "고용 %d" % cost
	if _hire_team_button:
		_hire_team_button.text = Save.hire_team_label()
	_relic_button.visible = battle.relics > 0
	_relic_button.text = "유물 x%d" % battle.relics
	# 범위/팀은 설정 창에서 보여 주고 여기는 합칠 수 있는 쌍 수만
	var pairs := battle.merge_auto_pairs_count()
	_merge_button.text = "자동 승진 %d" % pairs if pairs > 0 else "자동 승진"
	_merge_button.disabled = false
	if _recipe_button:
		var ready := battle.any_can_awaken()
		var sel_ready := battle.selected != null and battle.can_awaken(battle.selected)
		if sel_ready:
			_recipe_button.text = "신화 각성 !"
			UI.recolor_compact(_recipe_button, UI.GOLD, 6)
		elif ready:
			_recipe_button.text = "신화표 !"
			UI.recolor_compact(_recipe_button, UI.GOLD, 6)
		else:
			_recipe_button.text = "신화표"
			UI.recolor_compact(_recipe_button, UI.PURPLE, 6)
	_refresh_setup_bar()
	var per_team := {}
	for t: Tower in battle.towers:
		per_team[t.team] = int(per_team.get(t.team, 0)) + 1
	for team in GameData.TEAMS:
		_upgrade_labels[team].text = "%s Lv.%d" % [GameData.team_name(team), battle.team_level[team]]
		_upgrade_costs[team].text = str(battle.upgrade_cost(team))
		_team_counts[team].text = "%s %d명" % [GameData.team_name(team), int(per_team.get(team, 0))]


func _process(_delta: float) -> void:
	if _web_timer_id >= 0:
		_advance_web_clock(Time.get_ticks_usec())
	_autosave()
	# 공격 속도 버프 등으로 바뀌는 능력치를 카드에 계속 반영
	if _card.visible and battle.selected:
		_fill_stats(battle.selected)
		_fit_upgrades()


func _autosave() -> void:
	if battle.endless and not _leaving and not battle.finished and Time.get_ticks_msec() >= _next_save_ms:
		if _save_dirty or (battle.wave_running and not battle.setup_frozen()):
			_save_run()


func _on_tower_selected(t: Tower) -> void:
	_sell_armed = null
	_card.visible = t != null
	_hint_card.visible = t == null
	if t == null:
		_upgrades.visible = true
		return
	_card_widgets.portrait.texture = load(GameData.asset(t.data.towerImagePath))
	_card_widgets.name.text = t.name
	_card_widgets.grade.text = "%s팀 / %s" % [GameData.team_name(t.team), GameData.grade_label(t.data)]
	_card_widgets.grade.add_theme_color_override("font_color", GameData.tower_color(t.data))
	_card_widgets.sell.text = "퇴사  +%d" % Battle.sell_price(t)
	_card_widgets.trade.text = "협상  -%d (%d%%)" % [Battle.trade_cost(t), roundi(Battle.trade_chance(t) * 100)]
	_card_widgets.trade.disabled = not Battle.can_trade(t)
	_fill_stats(t)
	_fit_upgrades()


## 카드와 팀 업그레이드 줄이 함께 들어갈 높이가 있을 때만 업그레이드 줄을 보여 준다 (낮은 화면에서는 그 자리에 카드).
## 카드가 처음 배치되기 전에는 줄바꿈 높이를 크게 잡으므로 _process 에서 다시 맞춘다
func _fit_upgrades() -> void:
	var col := _card.get_parent() as VBoxContainer
	var sep := col.get_theme_constant("separation")
	# 넘쳐서 col 이 늘어난 상태여도 흔들리지 않게 화면 높이 기준으로 남는 높이를 잰다
	var room: float = size.y - col.global_position.y - col.get_parent().get_theme_constant("margin_bottom")
	var need: float = _card.get_combined_minimum_size().y + _upgrades.size.y + _hire_button.get_parent().size.y + sep * 3
	_upgrades.visible = need <= room


## 퇴사는 되돌릴 수 없어서 두 번 눌러야 한다 (화면이 낮으면 바로 아래 직원 고용 버튼과 붙어 있어 잘못 누르기 쉽다)
func _on_sell_pressed() -> void:
	var t := battle.selected
	if t == null:
		return
	if _sell_armed == t:
		_sell_armed = null
		battle.sell(t)
		return
	_sell_armed = t
	_sell_token += 1
	var token := _sell_token
	_card_widgets.sell.text = "한 번 더 누르면 퇴사"
	get_tree().create_timer(2.0).timeout.connect(func():
		if token == _sell_token and _sell_armed == t:
			_sell_armed = null
			_card_widgets.sell.text = "퇴사  +%d" % Battle.sell_price(t))


func _fill_stats(t: Tower) -> void:
	_fill_recipe(t)
	_card_widgets.stats.text = "물리 %d  /  마법 %d  /  공속 %.1f" % [roundi(t.physical), roundi(t.magic), t.attack_speed]
	var ready := t.skill.ready_ratio()
	_card_widgets.skill.text = "스킬: %s%s" % [t.skill.name, "" if ready >= 1.0 else "  (%d%%)" % roundi(ready * 100)]
	_fill_move_cd(t)


func _fill_move_cd(t: Tower) -> void:
	var lab: Label = _card_widgets.move_cd
	if not t.can_ever_reposition():
		lab.text = "-"
		lab.add_theme_color_override("font_color", UI.MUTED)
		return
	if t.reposition_cd > 0:
		lab.text = "%d웨이브" % t.reposition_cd
		lab.add_theme_color_override("font_color", UI.WARN)
	else:
		lab.text = "가능"
		lab.add_theme_color_override("font_color", UI.SUCCESS)


func _show_floating(text: String, at: Vector2, color: Color) -> void:
	if view.skip_fx:
		return
	var l := UI.outlined(text, 30, color, 8)
	_float_layer.add_child(l)
	l.reset_size()
	l.position = at - l.size / 2
	var tw := l.create_tween().set_parallel()
	tw.tween_property(l, "position:y", l.position.y - MAP_CELL * 0.7, 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


func _show_message(text: String, color: Color) -> void:
	if view.skip_fx:
		return
	var l := UI.outlined(text, 40, color, 10)
	_float_layer.add_child(l)
	l.reset_size()
	l.position = Vector2((MAP_CELL * 10 - l.size.x) / 2, MAP_CELL * 5 - l.size.y / 2)
	l.pivot_offset = l.size / 2
	l.scale = Vector2(0.6, 0.6)
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.1)
	tw.tween_property(l, "modulate:a", 0.0, 0.4)
	tw.tween_callback(l.queue_free)


## 목숨이 줄면 숫자가 빨갛게 튀어 오른다
func _pulse(label: Label, color: Color) -> void:
	label.pivot_offset = label.size / 2
	label.add_theme_color_override("font_color", color)
	var tw := label.create_tween()
	tw.tween_property(label, "scale", Vector2(1.5, 1.5), 0.08)
	tw.tween_property(label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): label.remove_theme_color_override("font_color"))


## 웨이브 시작: 띠가 옆에서 밀려 들어왔다가 빠진다. 보스 웨이브는 빨간 띠
func _show_wave_banner(index: int) -> void:
	var boss := battle.wave_has_boss(index)
	var band := UI.panel(Color(UI.DANGER, 0.88) if boss else Color(0.05, 0.06, 0.08, 0.82), 0, 14)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.custom_minimum_size.x = MAP_CELL * 10
	var v := UI.vbox(0)
	band.add_child(v)
	var last := not battle.endless and index + 1 == battle.wave_count()
	var title := "WAVE %d / %d" % [index + 1, battle.wave_count()]
	if battle.endless:
		title = ("ROUND %d" if battle.loop else "WAVE %d") % (index + 1)
	v.add_child(UI.label(title, 44, UI.GOLD if not boss else UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	if boss or last:
		v.add_child(UI.label("보스 등장!" if boss else "마지막 웨이브!", 26, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	_float_layer.add_child(band)
	band.reset_size()
	var y := MAP_CELL * 2.2 - band.size.y / 2
	band.position = Vector2(-MAP_CELL * 10, y)
	var tw := band.create_tween()
	tw.tween_property(band, "position:x", 0.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.9)
	tw.tween_property(band, "position:x", MAP_CELL * 10, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_callback(band.queue_free)


func _show_banner() -> void:
	var box := UI.panel(Color(0.05, 0.06, 0.08, 0.85), 24, 26)
	var v := UI.vbox(6)
	box.add_child(v)
	v.add_child(UI.label("STAGE %d" % stage_id, 26, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UI.label(battle.def.name, 52, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	var guide := "직원을 고용하고 웨이브 시작을 누르세요"
	if battle.loop:
		guide = "적이 끝없이 몰려옵니다. %d마리가 쌓이면 끝!\n직원을 고용하고 야근 시작을 누르세요" % battle.max_enemies
	v.add_child(UI.label(guide, 24, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_float_layer.add_child(box)
	box.reset_size()
	box.position = Vector2((MAP_CELL * 10 - box.size.x) / 2, MAP_CELL * 5 - box.size.y / 2)
	var tw := box.create_tween()
	box.modulate.a = 0
	tw.tween_property(box, "modulate:a", 1.0, 0.3)
	tw.tween_interval(1.8)
	tw.tween_property(box, "modulate:a", 0.0, 0.4)
	tw.tween_callback(box.queue_free)


# ------------------------------------------------------------------ 일시정지 / 속도

func _toggle_speed() -> void:
	# 1x -> 2x -> 3x -> 1x
	var next := 1.0
	if battle.speed < 1.5:
		next = 2.0
	elif battle.speed < 2.5:
		next = 3.0
	battle.set_speed(next)
	_refresh_hud()


func _toggle_fx() -> void:
	Save.cycle_effect_quality()
	view.apply_effect_settings()
	_refresh_hud()


func _toggle_mute() -> void:
	Save.toggle_audio_muted()
	_refresh_hud()


func _toggle_pause() -> void:
	if battle.finished or battle.revive_pending:
		return
	# 정비 중 II: 정비 종료. 일시정지 중 II: 재개
	if battle.resting:
		battle.end_rest()
		return
	if battle.paused:
		_resume_setup()
		return
	battle.paused = true
	_refresh_setup_bar()
	_refresh_hud()
	_save_run()
	# 맵을 가리지 않도록 전체 모달 대신 안내만. 포기는 하단 바에서
	battle.message.emit("일시정지 - 배치를 수정할 수 있습니다", UI.WARN)


func _resume_setup() -> void:
	if battle.revive_pending:
		return
	if battle.resting:
		battle.end_rest()
		return
	battle.paused = false
	if is_instance_valid(_pause_modal):
		UI.close_modal(_pause_modal)
		_pause_modal = null
	_refresh_setup_bar()
	_refresh_hud()


func _confirm_give_up() -> void:
	var text := UI.label("스테이지를 포기하면 보상을 받을 수 없습니다.", 28, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_pause_modal = UI.modal("포기하기", text, [
		["취소", UI.CARD_HI],
		["포기하기", UI.DANGER, func():
			if battle.can_offer_revive():
				_offer_revive_from_give_up()
			else:
				_abandon()],
	], self, false)


func _buy_rest_coin() -> void:
	if not battle.resting:
		UI.toast("정비 중에만 사용할 수 있습니다.", UI.WARN)
		return
	if battle.rest_coin_used:
		UI.toast("이번 정비에서는 이미 사용했습니다.", UI.MUTED)
		return
	if Save.corp_card() < Save.REST_CORP_COST:
		UI.toast("법인카드가 부족합니다. 로비에서 광고로 충전할 수 있습니다.", UI.WARN)
		return
	battle.buy_rest_coin_bonus()
	_save_run()
	_refresh_setup_bar()
	_refresh_hud()


func _refresh_setup_bar() -> void:
	if _setup_bar == null:
		return
	var frozen := battle.setup_frozen() and not battle.finished
	_setup_bar.visible = frozen
	if not frozen:
		return
	if battle.resting:
		_setup_label.text = battle.rest_reason if battle.rest_reason != "" else "정비 시간"
	else:
		_setup_label.text = "일시정지 - 배치 수정 가능"
	var rest_btn := _setup_bar.find_child("RestCoinBtn", true, false) as Button
	if rest_btn:
		rest_btn.visible = battle.resting
		if battle.resting:
			rest_btn.disabled = battle.rest_coin_used or Save.corp_card() < Save.REST_CORP_COST
			if battle.rest_coin_used:
				rest_btn.text = "사용함"
			else:
				rest_btn.text = "운영비 +%d (%d/%d)" % [Save.REST_COIN_BONUS, Save.REST_CORP_COST, Save.corp_card()]


# ------------------------------------------------------------------ 유물 / 부활

func _open_relic_picker() -> void:
	if battle.finished or battle.relics <= 0:
		return
	var free_check := false
	for c in battle.desk_cells:
		if battle.tower_at_cell(c) == null:
			free_check = true
			break
	if not free_check:
		UI.toast("빈 자리가 없습니다.", UI.DANGER)
		return
	var state := {"id": battle.roll_special_id()}
	var v := UI.vbox(12)
	var name_l := UI.label("", 32, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	var img := TextureRect.new()
	img.custom_minimum_size = Vector2(160, 160)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var hint := UI.label("법인카드 %d장으로 다른 특수 직원을 다시 뽑을 수 있습니다.\n(전투 중 광고 없음)" % Save.REROLL_CORP_COST, 22, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	var refresh := func():
		var spec: Dictionary = GameData.SPECIALS[state.id]
		name_l.text = spec.name
		img.texture = load(GameData.asset(GameData.towers[state.id].towerImagePath))
	refresh.call()
	v.add_child(img)
	v.add_child(name_l)
	v.add_child(hint)
	var reroll_btn := UI.button("리롤 %d장 (보유 %d)" % [Save.REROLL_CORP_COST, Save.corp_card()], UI.PURPLE, Callable(), 24)
	reroll_btn.custom_minimum_size.y = 72
	reroll_btn.pressed.connect(func():
		if not Save.spend_corp_card(Save.REROLL_CORP_COST):
			UI.toast("법인카드가 부족합니다.", UI.WARN)
			return
		state.id = battle.roll_special_id()
		refresh.call()
		reroll_btn.text = "리롤 %d장 (보유 %d)" % [Save.REROLL_CORP_COST, Save.corp_card()]
		UI.toast("특수 직원을 다시 뽑았습니다.", UI.PURPLE))
	v.add_child(reroll_btn)
	UI.modal("유물 사용", v, [
		["취소", UI.CARD_HI],
		["배치하기", UI.SUCCESS, func():
			if not battle.place_special(state.id):
				UI.toast("배치에 실패했습니다.", UI.DANGER)],
	], self, false)


func _on_revive_offered() -> void:
	_revive_from_give_up = false
	Ads.set_live_battle(false)
	_show_revive_modal()


func _offer_revive_from_give_up() -> void:
	_revive_from_give_up = true
	battle.revive_pending = true
	battle.paused = true
	Ads.set_live_battle(false)
	_show_revive_modal()


func _show_revive_modal() -> void:
	_save_run()
	var body := UI.vbox(12)
	body.add_child(UI.label("광고를 보면 한 번 더 이어갈 수 있습니다.\n(판당 1회)", 28, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	UI.modal("비상 예산 투입", body, [
		["그만두기", UI.CARD_HI, func():
			if _revive_from_give_up:
				_abandon()
			else:
				battle.decline_revive()],
		["광고 보고 이어하기", UI.SUCCESS, func():
			_try_revive_ad()],
	], self, false)


func _try_revive_ad() -> void:
	if not await Ads.show_rewarded("revive"):
		if battle.revive_pending and not battle.finished:
			_show_revive_modal()
		return
	_revive_from_give_up = false
	battle.accept_revive()
	_save_run()
	Ads.set_live_battle(true)
	_refresh_hud()
	UI.toast("부활했습니다!", UI.SUCCESS)


# ------------------------------------------------------------------ 종료

func _on_game_over(won: bool, summary: Dictionary) -> void:
	if battle.endless:
		EndlessRun.clear()
	Ads.set_live_battle(false)
	if won:
		Audio.win()
	else:
		Audio.lose()
	await get_tree().create_timer(0.6).timeout
	var v := UI.vbox(10)
	var text := "모든 웨이브를 막아냈습니다!" if won else "회사가 무너졌습니다..."
	if battle.loop:
		text = "적이 %d마리나 쌓였습니다...\n%d라운드를 버텼습니다!" % [battle.max_enemies, summary.wave]
	elif battle.endless:
		text = "웨이브 %d까지 버텼습니다!" % summary.wave
	var headline := UI.label(text, 30, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(headline)
	if battle.endless:
		var record := "최고 기록 경신!" if summary.new_record else "최고 기록: %d라운드" % Save.user.get("round_best", 0)
		v.add_child(UI.label(record, 28, UI.GOLD if summary.new_record else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	var stats := UI.panel(UI.CARD, 16, 18)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	var gold_value := UI.label(str(summary.gold), 28, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	gold_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rows := [
		["처치", str(summary.kills)],
		["획득 골드", gold_value],
		["점수", str(summary.score)],
		["승진", str(summary.get("merges", 0))],
		["고용", str(summary.get("hires", 0))],
		["피해", str(summary.get("damage", 0))],
		["시드", str(summary.get("seed", 0))],
	]
	if int(summary.get("mythics", 0)) > 0:
		rows.insert(6, ["신화", str(summary.mythics)])
	for pair in rows:
		grid.add_child(UI.label(pair[0], 26, UI.MUTED))
		if pair[1] is Control:
			grid.add_child(pair[1])
		else:
			var value := UI.label(str(pair[1]), 28, UI.GOLD if pair[0] == "획득 골드" else UI.TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
			value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(value)
	stats.add_child(grid)
	v.add_child(stats)
	var double_state := {"used": false}
	if int(summary.gold) > 0:
		var double_btn := UI.button("광고 보고 골드 2배", UI.GOLD, Callable(), 26)
		double_btn.custom_minimum_size.y = 72
		double_btn.pressed.connect(func():
			if double_state.used or double_btn.disabled:
				return
			# 연타/대기 중 중복 방지: 누르면 바로 잠그고, 실패 시에만 다시 연다
			double_btn.disabled = true
			if not await Ads.show_rewarded("gold_double"):
				if not double_state.used:
					double_btn.disabled = false
				return
			double_state.used = true
			Save.add_gold(int(summary.gold))
			summary.gold = int(summary.gold) * 2
			gold_value.text = str(summary.gold)
			double_btn.text = "골드 2배 적용됨"
			UI.toast("골드가 2배가 되었습니다!", UI.GOLD))
		v.add_child(double_btn)
	if summary.first_clear:
		var bonus := "첫 클리어 보상이 메일함에 도착했습니다!"
		if stage_id < StageDefs.COUNT:
			bonus += "\n다음 스테이지가 열렸습니다!"
		v.add_child(UI.label(bonus, 24, UI.SUCCESS, HORIZONTAL_ALIGNMENT_CENTER))
	if Missions.claimable_count(Save.user) > 0:
		v.add_child(UI.label("받을 수 있는 미션 보상이 있어요! (메인 화면 > 미션)", 24, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var title := "야근 종료" if battle.endless else ("승리!" if won else "패배")
	var buttons := [
		["다시 하기", UI.CARD_HI, _retry],
		["메인 화면", UI.PRIMARY, func(): UI.go("res://scenes/main.tscn")],
	]
	UI.modal(title, v, buttons, self, false)


func _retry() -> void:
	if _leaving or not battle.finished:
		return
	_leaving = true
	# 결과 화면에서는 스테이지 번호만 넘긴다. 이어하기 데이터와 입장 광고는 판마다 분리한다.
	var id := battle.stage_id
	UI.go("res://scenes/stage.tscn", func(scene): scene.stage_id = id)
