# 스테이지 화면: 위쪽 HUD, 가운데 맵, 아래쪽 조작 패널.
extends Control

const ReportView = preload("res://scripts/stage/battle_report_view.gd")
const PolicyView = preload("res://scripts/stage/policy_view.gd")
const Story = preload("res://scripts/stage/story.gd")
const MAP_CELL := 72.0
const SAVE_INTERVAL_MS := 3000
const WEB_STEP := 0.05
const WEB_MAX_STEPS := 100

var stage_id := 1
var audit_week := 0
var resume_data := {}
var start_coin_ad := false
var battle: Battle
var view: BattleView

var _life_label: Label
var _coin_label: Label
var _wave_label: Label
var _pause_button: Button
var _speed_button: Button
var _fx_button: Button
var _mute_button: Button
var _wave_button: Button
var _hire_button: Button
var _hire_price: Label
var _hire_discount: Label
var _hire_team_button: Button
var _relic_button: Button
var _merge_button: Button  # 자동 승진
var _recipe_button: Button  # 신화표 (합성 가능 시 강조)
var _recipe_modal: Control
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
var _training_labels := {}
var _training_policy_count := 0
var _card_widgets := {}
var _pause_modal: Control
var _policy_button: Button
var _cooperation_button: Button
var _policy_modal: Control
var _policy_toast: PanelContainer
var _brief: Control
var _lesson: PanelContainer
var _resume_after_overlay := false
var _setup_bar: PanelContainer
var _setup_label: Label
var _status: Label
var _order_row: HBoxContainer
var _order_buttons := {}
var _guide: Label
var _notice_timer: Timer
var _progress: ProgressBar
var _boss: Enemy
var _boss_hp: ProgressBar
var _encounters := {}
var _office: TextureRect
var _last_life := 0
var _revive_from_give_up := false
var _web_background: JavaScriptObject
var _web_timer_callback: JavaScriptObject
var _web_timer_id := -1
var _web_last_usec := 0
var _web_pending := 0.0
var _next_save_ms := 0
var _save_failed := false
var _result_started := false
var _hud_queued := false
var _reward_totals := {}
var _reward_time := 0.0
var _save_dirty := false
var _leaving := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	battle = Battle.new()
	var resuming := not resume_data.is_empty()
	battle.setup(stage_id, MAP_CELL, resuming, start_coin_ad, audit_week)
	stage_id = battle.stage_id
	if resuming:
		EndlessRun.restore(battle, resume_data)
		_revive_from_give_up = resume_data.from_give_up
		resume_data = {}
	add_child(battle)
	_build()
	battle.hud_changed.connect(_queue_hud)
	battle.message.connect(_show_message)
	battle.enemy_spawned.connect(_remember_enemy)
	for enemy: Enemy in battle.enemies:
		_remember_enemy(enemy)
	battle.floating.connect(_show_floating)
	battle.tower_selected.connect(_on_tower_selected)
	battle.mythic_born.connect(func(_t: Tower):
		if audit_week:
			return
		Save.save()
		_save_run())
	battle.game_over.connect(_on_game_over)
	battle.wave_started.connect(func(i: int):
		if view.skip_fx:
			return
		Audio.wave()
		_show_wave_banner(i))
	battle.rest_started.connect(func(_reason: String):
		_refresh_setup_bar()
		_offer_rest_policy.call_deferred())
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
		elif battle.resting:
			_offer_rest_policy.call_deferred()
	else:
		_show_banner()
		if audit_week:
			_lesson = Story.teach("weekly")
		else:
			_brief = Story.enter(self, stage_id)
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


func _clear_guidance() -> void:
	if is_instance_valid(_lesson):
		_lesson.queue_free()
	if is_instance_valid(_policy_toast):
		_policy_toast.queue_free()


func _exit_tree() -> void:
	_clear_guidance()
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
		if is_instance_valid(_brief):
			UI.close_modal(_brief)
		else:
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


func _update_boss_hp() -> void:
	if _boss != null:
		_boss_hp.value = _boss.hp / maxf(1.0, _boss.max_hp)
		if _boss.dead or not battle.enemies.has(_boss):
			_boss = null
			_boss_hp.visible = false
			for other: Enemy in battle.enemies:
				if other.is_boss() and not other.dead:
					_remember_enemy(other)
					break
			_notice_timer.stop()
			_refresh_tip()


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
	if OS.has_feature("mobile") and not OS.has_feature("web"):
		_resume_after_overlay = false
		if not battle.setup_frozen():
			battle.paused = true
			_refresh_hud()
	_save_run()


func _save_run() -> bool:
	if _leaving or battle.finished or not battle.endless:
		return false
	_next_save_ms = Time.get_ticks_msec() + SAVE_INTERVAL_MS
	var ok := EndlessRun.write(battle, _revive_from_give_up)
	_save_dirty = not ok
	var failed := not ok
	if _save_failed != failed:
		_save_failed = failed
		_refresh_tip()
		if failed and _card.visible and not battle.setup_frozen():
			_show_message("이어하기 저장 불가 / 기기 저장 공간과 권한을 확인하세요", UI.WARN)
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
	_progress = _meter(UI.SUCCESS)
	root.add_child(_progress)

	_map_area = Control.new()
	_map_area.custom_minimum_size = Vector2(MAP_CELL * 10, MAP_CELL * 10)
	_map_area.clip_contents = true
	_map_area.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	root.add_child(_map_area)
	view = BattleView.new()
	_map_area.add_child(view)
	view.setup(battle)
	view.boss_preview_pressed.connect(_show_boss_preview)
	view.boss_move_preview_changed.connect(_refresh_boss_reach)
	_map_area.gui_input.connect(view.handle_input)
	_float_layer = Control.new()
	_float_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_area.add_child(_float_layer)

	_order_row = UI.hbox(6)
	root.add_child(_order_row)
	_status = UI.wrap_label("", 21, UI.GOLD)
	_status.custom_minimum_size.y = 64
	_status.max_lines_visible = 2
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.add_theme_stylebox_override("normal", UI.box(UI.BG, 0, 4))
	for id in battle.orders:
		var data: Dictionary = Battle.Orders.DEFS[id]
		var button := UI.button(data.name, UI.PRIMARY, _cast_order.bind(id), 21)
		button.name = "Order_" + id
		button.custom_minimum_size = Vector2(146, 66)
		button.tooltip_text = data.desc
		button.clip_text = true
		UI.recolor_compact(button, UI.PRIMARY, 4)
		_order_buttons[id] = button
		_order_row.add_child(button)
		if _order_row.get_child_count() == 1:
			_order_row.add_child(_status)
	_refresh_orders()
	_notice_timer = Timer.new()
	_notice_timer.one_shot = true
	_notice_timer.timeout.connect(_refresh_tip)
	add_child(_notice_timer)
	_boss_hp = _meter(UI.DANGER)
	_boss_hp.visible = false
	root.add_child(_boss_hp)
	root.add_child(_build_panel())
	_build_setup_overlay()
	resized.connect(_fit_upgrades)


func _meter(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 7
	bar.max_value = 1.0
	bar.step = 0.001
	bar.add_theme_stylebox_override("background", UI.box(UI.BG, 0, 0))
	bar.add_theme_stylebox_override("fill", UI.box(color, 0, 0))
	return bar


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
	var row := UI.hbox(5)
	margin.add_child(row)

	# 고리 맵은 목숨 대신 필드에 있는 적 수 (n/100)
	row.add_child(UI.icon_texture(UI.symbol("printer" if battle.loop else "heart"), 34))
	_life_label = UI.label("", 26)
	_life_label.custom_minimum_size.x = 72 if battle.loop else 36
	if battle.loop:
		_life_label.add_theme_font_size_override("font_size", 22)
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
	coin_row.add_child(UI.icon_texture(UI.symbol("cash"), 36))
	_coin_label = UI.label("0", 26, UI.GOLD)
	_coin_label.clip_text = false
	_coin_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	coin_row.add_child(_coin_label)
	coin_pill.add_child(coin_row)
	row.add_child(coin_pill)
	_wave_label = UI.label("", 23, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_wave_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wave_label.custom_minimum_size.x = 100
	_wave_label.clip_text = true
	_wave_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_wave_label)

	_pause_button = UI.button("", UI.CARD_HI, _toggle_pause, 20)
	_pause_button.expand_icon = true
	_pause_button.add_theme_constant_override("icon_max_width", 36)
	_pause_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_button.custom_minimum_size = Vector2(76, 76)
	row.add_child(_pause_button)
	_speed_button = UI.button("", UI.CARD_HI, _toggle_speed, 26)
	_speed_button.custom_minimum_size = Vector2(76, 76)
	UI.recolor_compact(_speed_button, UI.CARD_HI, 4)
	row.add_child(_speed_button)
	_fx_button = UI.button("", UI.CARD_HI, _toggle_fx, 14)
	_mute_button = UI.button("", UI.CARD_HI, _toggle_mute, 14)
	_speed_button.tooltip_text = "배속"
	_fx_button.tooltip_text = "이펙트"
	_mute_button.tooltip_text = "전체 소리"
	for b in [_fx_button, _mute_button]:
		b.custom_minimum_size = Vector2(76, 76)
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 46)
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
	_hint_card = UI.panel(UI.CARD, 20, 9)
	_hint_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hint = UI.vbox(8)
	_hint.alignment = BoxContainer.ALIGNMENT_CENTER
	_hint_card.add_child(_hint)
	var wall: String = UI.Style.equipped().wall
	_office = UI.office(stage_id - 1 if wall == UI.Style.BASE else UI.Style.CATALOG.wall[wall].art, 0)
	_office.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hint.add_child(_office)
	var counts := UI.hbox(8)
	for team in GameData.TEAMS:
		var chip := UI.panel(UI.PANEL, 12, 6)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var l := UI.label("", 24, GameData.TEAM_COLORS[team].lightened(0.36), HORIZONTAL_ALIGNMENT_CENTER)
		chip.add_child(l)
		_team_counts[team] = l
		counts.add_child(chip)
	_cooperation_button = UI.button("협업 0", UI.CARD_HI, _open_cooperation, 27)
	_cooperation_button.custom_minimum_size = Vector2(112, 54)
	UI.recolor_compact(_cooperation_button, UI.CARD_HI, 6)
	counts.add_child(_cooperation_button)
	if battle.endless:
		_policy_button = UI.button("사내 정책", UI.PRIMARY, _open_policies, 25)
		_policy_button.custom_minimum_size = Vector2(182, 54)
		UI.decorate(_policy_button, "contract", 32)
		counts.add_child(_policy_button)
	_hint.add_child(counts)
	_guide = UI.label("", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_hint.add_child(_guide)
	var tools := UI.hbox(8)
	_merge_button = UI.button("", UI.SUCCESS, _on_merge_pressed, 22)
	_recipe_button = UI.button("신화표", UI.PURPLE, _on_recipe_pressed, 22)
	var settings := UI.button("설정", UI.CARD_HI, _open_battle_settings, 22)
	var help := UI.button("도움말", UI.CARD_HI, _open_help, 22)
	UI.decorate(_merge_button, "promote", 40)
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
	_info_slot.resized.connect(func(): _office.visible = _info_slot.size.y > 270)
	_card = _build_tower_card()
	_card.visible = false
	_info_slot.add_child(_card)
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 팀 업그레이드
	_upgrades = UI.hbox(8)
	for team in GameData.TEAMS:
		_upgrades.add_child(_build_upgrade_card(team))
	col.add_child(_upgrades)

	# 팀 필터 | 큰 고용 버튼 | 웨이브 - 고용이 가운데에서 가장 크게 보이도록
	var actions := UI.hbox(8)
	# 유물 수가 달라져도 고용 대상과 고용 버튼은 같은 위치를 유지한다.
	var side := UI.hbox(6)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_stretch_ratio = 0.73
	_hire_team_button = UI.button("전체", UI.CARD_HI, func():
		Save.cycle_hire_team()
		_refresh_hud(), 22)
	_hire_team_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hire_team_button.custom_minimum_size = Vector2(0, 48)
	UI.recolor_compact(_hire_team_button, UI.CARD_HI, 6)
	side.add_child(_hire_team_button)
	_relic_button = UI.button("유물", UI.PURPLE, _open_relic_picker, 18)
	UI.decorate(_relic_button, "relic", 32)
	_relic_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_relic_button.custom_minimum_size = Vector2(100, 72)
	_relic_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_relic_button.size_flags_stretch_ratio = 0.58
	UI.recolor_compact(_relic_button, UI.PURPLE, 6)
	actions.add_child(side)
	actions.add_child(_relic_button)

	_hire_button = _build_hire_button()
	actions.add_child(_hire_button)

	_wave_button = UI.button("야근 시작", UI.PRIMARY, _on_wave_pressed, 26)
	UI.decorate(_wave_button, "play", 32)
	_wave_button.custom_minimum_size = Vector2(0, 96)
	_wave_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wave_button.size_flags_stretch_ratio = 1.1
	_wave_button.clip_text = true
	UI.recolor_compact(_wave_button, UI.PRIMARY, 8)
	actions.add_child(_wave_button)
	col.add_child(actions)
	return panel


## 정비 중에는 상태 줄 대신 같은 위치에 조작부를 표시한다.
func _build_setup_overlay() -> void:
	_setup_bar = UI.panel(UI.PANEL, 0, 4)
	_setup_bar.visible = false
	_order_row.add_sibling(_setup_bar)
	var setup_col := UI.hbox(6)
	_setup_bar.add_child(setup_col)
	_setup_label = UI.wrap_label("", 22, UI.GOLD)
	setup_col.add_child(_setup_label)
	var setup_row := UI.hbox(8)
	setup_row.size_flags_horizontal = Control.SIZE_SHRINK_END
	setup_col.add_child(setup_row)
	var rest_coin := UI.button("운영비", UI.GOLD, _buy_rest_coin, 20)
	rest_coin.name = "RestCoinBtn"
	rest_coin.custom_minimum_size = Vector2(0, 64)
	rest_coin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.recolor_compact(rest_coin, UI.GOLD, 8)
	setup_row.add_child(rest_coin)
	if battle.endless:
		var leave := UI.button("저장 후 나가기", UI.PRIMARY, _save_and_leave, 20)
		leave.custom_minimum_size = Vector2(164, 64)
		UI.recolor_compact(leave, UI.PRIMARY, 8)
		setup_row.add_child(leave)
	var give_up := UI.button("포기", UI.DANGER, _confirm_give_up, 22)
	give_up.custom_minimum_size = Vector2(98, 64)
	give_up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	give_up.size_flags_stretch_ratio = 0.7
	UI.recolor_compact(give_up, UI.DANGER, 8)
	setup_row.add_child(give_up)


func _cast_order(id: String) -> void:
	if _leaving or get_tree().has_group("ui_modal"):
		return
	if Battle.Orders.activate(battle, id):
		_refresh_orders()
		_save_run()


func _refresh_orders() -> void:
	for id in _order_buttons:
		var button: Button = _order_buttons[id]
		var active := ceili(battle.order_active.get(id, 0.0))
		var cd := ceili(battle.order_cooldowns.get(id, 0.0))
		var caption: String = Battle.Orders.DEFS[id].name
		if active > 0:
			caption += "\n발동 중 %d초" % active
		elif cd > 0:
			caption += "\n대기 %d초" % cd
		if button.text != caption:
			button.text = caption
			UI.recolor_compact(button, UI.GOLD if active else UI.PRIMARY, 4)
			if active:
				button.add_theme_stylebox_override("disabled", button.get_theme_stylebox("normal"))
				button.add_theme_color_override("font_disabled_color", button.get_theme_color("font_color"))
			else:
				button.remove_theme_color_override("font_disabled_color")
		button.disabled = not battle.wave_running or battle.setup_frozen() or battle.finished or cd > 0


func _on_wave_pressed() -> void:
	if _leaving or battle.finished or battle.revive_pending or get_tree().has_group("ui_modal"):
		return
	if battle.resting:
		battle.end_rest()
	elif battle.paused:
		_resume_setup()
	elif battle.wave_running:
		battle.skip_round()
	else:
		battle.start_wave()


## 자동 정비를 끄면 전투를 막지 않고 정책 버튼에 대기 건수만 표시한다.
func _offer_rest_policy() -> void:
	if battle.resting and not battle.policy_options.is_empty() and (battle.wave_index + 1) % Battle.Policies.EVERY == 0:
		if not get_tree().has_group("ui_modal"):
			_open_policies()


func _pause_for_overlay() -> void:
	_clear_guidance()
	view.cancel_drag()
	_resume_after_overlay = not battle.setup_frozen() and battle.wave_running
	if _resume_after_overlay:
		battle.paused = true
		_refresh_hud()


func _resume_from_overlay() -> void:
	if _resume_after_overlay:
		battle.paused = false
		_resume_after_overlay = false
		_web_last_usec = Time.get_ticks_usec()
		_web_pending = 0.0
	_refresh_hud()


func _open_policies() -> void:
	if not battle.endless or battle.finished or battle.revive_pending or _leaving or is_instance_valid(_policy_modal):
		return
	_pause_for_overlay()
	var count := battle.policy_history.size()
	_policy_modal = PolicyView.open(self, battle, _pick_policy.bind(battle.policy_round()))
	await _policy_modal.tree_exited
	_policy_modal = null
	if not is_inside_tree() or _leaving or battle.finished:
		return
	if battle.policy_history.size() > count:
		var id: String = battle.policy_history.back().id
		var name_text: String = Battle.Policies.DEFS[id].name
		if id in Battle.Policies.TRAINING:
			name_text += " Lv.%d" % battle.training_level(id.trim_prefix("train_"))
		var info := "%s 채택\n%s" % [name_text, PolicyView.DURATION]
		var first := Story.first("policy")
		if first:
			info += "\n" + Story.LESSONS.policy[1]
		_policy_toast = UI.toast(info, UI.SUCCESS, 5.0 if first else 2.0)
	_resume_from_overlay()


func _open_cooperation() -> void:
	if battle.finished or battle.revive_pending or _leaving or get_tree().has_group("ui_modal"):
		return
	_pause_for_overlay()
	var popup := battle.cooperation.open(self, battle.selected)
	await popup.tree_exited
	if is_inside_tree() and not _leaving and not battle.finished:
		_resume_from_overlay()


func _pick_policy(id: String, offered_round: int) -> bool:
	if _leaving or not battle.choose_policy(id, offered_round):
		return false
	_save_run()
	_refresh_hud()
	return true


func _on_merge_pressed() -> void:
	if battle.merge_auto_pairs_count() == 0:
		UI.toast("현재 범위에서 합칠 직원이 없습니다. 설정에서 등급과 팀을 확인하세요.", UI.MUTED)
		return
	battle.merge_auto()
	_refresh_hud()


## 전투 설정: 자동 승진 범위/팀, 공격 우선순위, 선호 배치 (전투 화면 아래 버튼을 줄이려고 한 창에 모았다)
func _open_battle_settings() -> void:
	_clear_guidance()
	var v := UI.vbox(12)
	v.add_child(UI.version_label())
	if battle.loop:
		v.add_child(UI.endless_rest_option())
	v.add_child(UI.label("자동 승진  /  대상 등급과 팀", 26, UI.GOLD))
	var grades := ["1성"]
	for grade in range(2, GameData.MAX_GRADE):
		grades.append("1~%d성" % grade)
	v.add_child(UI.choices(grades, Save.merge_auto_grade() - 1, func(i):
		Save.set_merge_auto_grade(i + 1)
		_refresh_hud()))
	var teams := [""] + GameData.TEAMS
	v.add_child(UI.choices(teams.map(Save.merge_auto_team_label), teams.find(Save.merge_auto_team()), func(i):
		Save.set_merge_auto_team(teams[i])
		_refresh_hud()))

	v.add_child(UI.label("공격 우선순위", 26, UI.GOLD))
	v.add_child(UI.choices(Save.TARGET_MODES.map(Save.target_mode_label), Save.TARGET_MODES.find(Save.target_mode()), func(i):
		Save.set_target_mode(Save.TARGET_MODES[i])
		battle.target_mode = Save.target_mode()
		_refresh_hud(), 3))

	if audit_week:
		v.add_child(UI.wrap_label("주간 특별 감사에서는 선호 배치 대신 같은 시드로 책상을 정합니다.", 22))
	else:
		_add_desk_settings(v)
	var modal := UI.modal("전투 설정", UI.bind_modal_scroll(UI.scroll(v), 560.0, 780.0), [["닫기", UI.CARD_HI]], self)
	if battle.loop:
		# 정비 중에 껐다면 설정창을 닫을 때만 재개한다. 수동 일시정지는 유지한다.
		modal.tree_exited.connect(func():
			if battle.resting and not Save.endless_auto_rest():
				battle.end_rest())


func _add_desk_settings(v: VBoxContainer) -> void:
	var slots := UI.label("", 26, UI.GOLD)
	var update_count := func():
		slots.text = "선호 배치  /  %d자리 저장됨" % Save.desk_prefs(battle.stage_id).size()
	update_count.call()
	v.add_child(slots)
	v.add_child(UI.wrap_label("직원을 앉힌 뒤 저장하면 다음 고용부터 그 자리에 먼저 앉습니다.", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	var labels := []
	for i in Save.DESK_SLOTS:
		labels.append("슬롯 %d" % (i + 1))
	v.add_child(UI.choices(labels, Save.desk_pref_slot(), func(i):
		Save.set_desk_pref_slot(i)
		update_count.call()))
	var pref_row := UI.hbox(8)
	var save_pref := UI.button("지금 배치 저장", UI.SUCCESS, func():
		battle.save_desk_prefs_from_towers()
		update_count.call(), 22)
	var clear_pref := UI.button("배치 삭제", UI.DANGER, func():
		battle.clear_desk_prefs()
		update_count.call(), 22)
	for b in [save_pref, clear_pref]:
		b.custom_minimum_size.y = 60
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pref_row.add_child(b)
	v.add_child(pref_row)


func _build_hire_button() -> Button:
	var button := UI.hold_button("", UI.SUCCESS, battle.hire)
	button.custom_minimum_size = Vector2(0, 96)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_stretch_ratio = 1.5
	UI.recolor_compact(button, UI.SUCCESS, 8)
	var col := UI.vbox(0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	col.offset_bottom = -10
	var row := UI.hbox(8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(UI.icon_texture(UI.symbol("hire"), 46))
	_hire_price = UI.label("", 34, UI.OUTLINE)
	row.add_child(_hire_price)
	col.add_child(row)
	_hire_discount = UI.label("", 24, UI.OUTLINE, HORIZONTAL_ALIGNMENT_CENTER)
	col.add_child(_hire_discount)
	button.add_child(col)
	return button


func _refresh_hire_button() -> void:
	var cost := battle.hire_cost()
	_hire_button.modulate.a = 0.45 if battle.hire_blocked else (1.0 if battle.coins >= cost else 0.6)
	var caption := "고용 막힘" if battle.hire_blocked else "고용 %d" % cost
	if _hire_price.text == caption:
		return
	_hire_price.text = caption
	var discounts: Array[String] = []
	if not battle.hire_blocked:
		var policy := battle.hire_policy_multiplier()
		var cooperation := battle.hire_cooperation_multiplier()
		if policy < 1.0:
			discounts.append("정책 -%d%%" % roundi((1.0 - policy) * 100))
		if cooperation < 1.0:
			discounts.append("협업 -%d%%" % roundi((1.0 - cooperation) * 100))
	_hire_discount.text = " · ".join(discounts)
	_hire_discount.visible = not discounts.is_empty()
	_hire_button.accessibility_name = _hire_price.text
	_hire_button.accessibility_description = _hire_discount.text


func _build_upgrade_card(team: String) -> Button:
	var b := UI.hold_button("", UI.CARD, battle.upgrade_team.bind(team), 18)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 78)
	UI.recolor_compact(b, UI.CARD, 4)
	var v := UI.vbox(1)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	var name_label := UI.label("", 24, GameData.TEAM_COLORS[team].lightened(0.4), HORIZONTAL_ALIGNMENT_CENTER)
	name_label.clip_text = true
	v.add_child(name_label)
	var cost := UI.coin_row("", 22, UI.GOLD, "cash")
	var training := UI.label("", 22, UI.TEXT)
	training.hide()
	cost.add_child(training)
	_training_labels[team] = training
	v.add_child(cost)
	b.add_child(v)
	_upgrade_labels[team] = name_label
	_upgrade_costs[team] = cost.get_node("Amount")
	return b


func _build_tower_card() -> PanelContainer:
	# 9:16 보다 넓은 화면은 아래 패널 높이가 고정이라, 전설(신화 조합 줄 포함) 카드가 업그레이드 줄 자리에 들어가도록 촘촘하게 둔다
	var card := UI.panel(UI.CARD, 20, 7)
	var v := UI.vbox(5)
	card.add_child(v)
	var top := UI.hbox(12)
	top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(top)
	var portrait_bg := UI.panel(Color("dbe8ff"), 16, 6)
	portrait_bg.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var portrait := TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	portrait.custom_minimum_size = Vector2(106, 78)
	portrait_bg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_bg.add_child(portrait)
	portrait_bg.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_open_skill_detail())
	top.add_child(portrait_bg)
	var text := UI.vbox(1)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_label := UI.label("", 29)
	var grade_label := UI.label("", 22)
	var stats := UI.label("", 22, UI.MUTED)
	var skill := UI.label("", 22, UI.MUTED)
	var identity := UI.hbox(12)
	name_label.clip_text = true
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_child(name_label)
	identity.add_child(grade_label)
	text.add_child(identity)
	for l in [stats, skill]:
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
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
	var detail := UI.wrap_label("", 23, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	detail.add_theme_stylebox_override("normal", UI.box(UI.PANEL, 14, 14))
	detail.visible = false
	v.add_child(detail)

	var row := UI.hbox(8)
	var sell := UI.button("", Color("934252"), _on_sell_pressed, 23)
	var trade := UI.button("", UI.PRIMARY, func():
		if battle.selected:
			battle.trade(battle.selected), 23)
	for b in [sell, trade]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 68
		b.add_theme_constant_override("icon_max_width", 40)
		row.add_child(b)
	UI.decorate(sell, "leave", 34)
	UI.decorate(trade, "trade", 34)
	UI.recolor_compact(sell, Color("934252"), 6)
	UI.recolor_compact(trade, UI.PRIMARY, 6)
	var lock_btn := UI.button("잠금", UI.CARD_HI, func(): battle.toggle_lock(battle.selected), 22)
	lock_btn.custom_minimum_size = Vector2(132, 68)
	UI.decorate(lock_btn, "lock", 28)
	row.add_child(lock_btn)
	var link := UI.button("협업", UI.CARD_HI, _open_cooperation, 27)
	link.custom_minimum_size = Vector2(98, 68)
	UI.recolor_compact(link, UI.CARD_HI, 4)
	row.add_child(link)
	v.add_child(row)
	# 전설이면 신화 조합 재료와 각성 버튼
	var mythic := UI.hbox(12)
	var recipe := UI.label("", 22, UI.MUTED)
	recipe.size_flags_stretch_ratio = 2.0
	recipe.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recipe.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mythic.add_child(recipe)
	var awaken := UI.button("신화 각성", Color("7a3fb0"), _on_recipe_pressed, 24)
	awaken.custom_minimum_size = Vector2(0, 56)
	awaken.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	awaken.clip_text = true
	mythic.add_child(awaken)
	v.add_child(mythic)
	_card_widgets = {"portrait": portrait, "name": name_label, "grade": grade_label, "stats": stats,
			"skill": skill, "sell": sell, "trade": trade, "mythic": mythic, "recipe": recipe, "awaken": awaken,
			"move_cd": move_cd, "detail": detail, "frame": portrait_bg, "lock_btn": lock_btn, "link": link}
	return card


## 선택 카드에는 진행 수를, 조합표에는 재료 이름과 보유 여부를 표시한다.
func _fill_recipe(t: Tower) -> void:
	var mythic := battle.mythic_for(t)
	_card_widgets.mythic.visible = mythic != ""
	if mythic == "":
		return
	var parts := battle.recipe_towers(t)
	var unlocked := battle.mythic_unlocked(t)
	var status := "재료 %d/%d" % [parts.size() - parts.count(null), parts.size()]
	if not unlocked:
		var p := GameData.mythic_progress(Save.user, mythic)
		status = "해금 %d/%d명" % [p[0], p[1]]
	_card_widgets.recipe.text = "%s  /  %s" % [GameData.MYTHICS[mythic].name, status]
	var ok := battle.can_awaken(t)
	_card_widgets.recipe.add_theme_color_override("font_color", UI.GOLD if ok else (UI.MUTED if unlocked else UI.DANGER))
	if _card_widgets.awaken.get_meta("recipe_state", []) == [ok, unlocked]:
		return
	_card_widgets.awaken.set_meta("recipe_state", [ok, unlocked])
	if not unlocked:
		_card_widgets.awaken.text = "해금 조건"
		UI.recolor(_card_widgets.awaken, Color("7a3fb0"))
	elif ok:
		_card_widgets.awaken.text = "신화 각성 !"
		UI.recolor(_card_widgets.awaken, UI.GOLD)
	else:
		_card_widgets.awaken.text = "재료 확인"
		UI.recolor(_card_widgets.awaken, Color("7a3fb0"))


## 하단 카드 초상화: 선택한 직원의 스킬 설명
func _open_skill_detail() -> void:
	var t := battle.selected
	if t == null:
		return
	_clear_guidance()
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
	UI.add_skill_icon(skill_head, skill)
	var skill_title := UI.label("스킬 " + str(skill.get("skillName", t.skill.name)), 28, Color("9fc3ff"))
	skill_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_title.clip_text = true
	skill_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	skill_head.add_child(skill_title)
	sv.add_child(skill_head)
	var description: String = str(skill.get("skillDescription", skill.get("description", ""))).replace("타워", "직원")
	var ready := t.skill.ready_ratio()
	var cool := "쿨타임 %.1f초" % t.skill.cooldown
	if ready < 1.0:
		cool += " (충전 %d%%)" % roundi(ready * 100)
	sv.add_child(UI.wrap_label("%s\n(%s)" % [description, cool], 24, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if t.skill.ally_buff_duration() > t.skill.duration:
		sv.add_child(UI.wrap_label("회식비 지원 적용 후 아군 강화 %.1f초" % t.skill.ally_buff_duration(), 22, UI.SUCCESS))
	if battle.has_policy("remote"):
		sv.add_child(UI.wrap_label("재택근무 적용 후 기본 공격 사거리 %.1f칸" % (t.range_px / battle.cell), 22, UI.SUCCESS))
	v.add_child(skill_box)
	UI.modal("스킬 상세", UI.bind_modal_scroll(UI.scroll(v)), [["닫기", UI.CARD_HI]], self)


func _request_awakening(base: Tower = null) -> void:
	var t := base if base != null else battle.selected
	if t == null or not battle.can_awaken(t):
		return
	var locked_members := battle.locked_for_awakening(t)
	if base == null and locked_members.is_empty():
		battle.awaken(t)
		return
	var names := PackedStringArray()
	for member: Tower in locked_members:
		names.append(member.name)
	var result: String = GameData.MYTHICS[battle.mythic_for(t)].name
	var cost := "각성하면 재료 직원 두 명은 사라집니다."
	if battle.has_policy("venture"):
		cost = "재료 직원 두 명을 사용합니다. 사내 벤처 효과로 30% 확률로 한 명이 남습니다."
	var parts := battle.recipe_towers(t)
	var text := UI.vbox(12)
	text.add_child(UI.wrap_label("%s → %s" % [t.name, result], 30, UI.GOLD))
	text.add_child(UI.wrap_label("각성 위치  %d행 %d열\n재료  %s + %s" % [t.cell.y + 1, t.cell.x + 1, parts[0].name, parts[1].name], 26, UI.TEXT))
	if not names.is_empty():
		text.add_child(UI.wrap_label("잠근 직원  " + ", ".join(names), 26, UI.DANGER))
	text.add_child(UI.wrap_label(cost, 25))
	var confirm := func():
		if not battle.can_awaken(t) or battle.locked_for_awakening(t) != locked_members:
			return
		battle.awaken(t, locked_members)
		if is_instance_valid(_recipe_modal):
			UI.close_modal(_recipe_modal)
	UI.modal("잠근 직원 사용" if not names.is_empty() else "신화 각성 확인", text, [
		["취소", UI.CARD_HI],
		["각성하기", UI.DANGER if not names.is_empty() else UI.GOLD, confirm],
	], self, false)


## 선택 직원이 각성 가능하면 조합을 확인하고, 그 외에는 조합표를 연다.
func _on_recipe_pressed() -> void:
	if battle.selected != null and battle.can_awaken(battle.selected):
		_request_awakening()
		return
	_open_recipes()


## 선택한 직원의 조합을 먼저 표시하고, 나머지는 각성 가능한 순으로 정렬한다.
func _open_recipes() -> void:
	if battle.finished or battle.revive_pending or _leaving or get_tree().has_group("ui_modal"):
		return
	_pause_for_overlay()
	var list := UI.vbox(12)
	list.add_child(UI.wrap_label("세 명을 모으면 아래에서 바로 각성할 수 있습니다.\n첫 번째 직원이 각성하고 나머지 두 명은 재료로 쓰입니다.", 24, UI.TEXT))
	list.add_child(UI.wrap_label("같은 4성 직원 둘을 합치면 5성 전설이 됩니다.", 23, UI.GOLD))
	if audit_week:
		list.add_child(UI.wrap_label("주간 감사에서는 모든 신화가 임시 해금되며 도감에는 등록되지 않습니다.", 22))
	# 같은 직원이 여러 명이면 잠금이 없는 직원을 먼저 제안한다.
	var on_field := {}
	for t: Tower in battle.towers:
		if not on_field.has(t.id) or (on_field[t.id].locked and not t.locked):
			on_field[t.id] = t
	var rows: Array = []
	var pins := {}
	var refresh_pins := func():
		for key in pins:
			var pinned: bool = Save.user.mythic_goal == key
			pins[key].text = "목표 해제" if pinned else "목표 지정"
			UI.recolor_compact(pins[key], UI.GOLD if pinned else UI.CARD_HI, 6)
	for id in GameData.MYTHICS:
		var m: Dictionary = GameData.MYTHICS[id]
		var unlocked := audit_week > 0 or GameData.mythic_unlocked(Save.user, id)
		var needs: Array = [m.base] + m.recipe
		var ready := on_field.has(m.base) and battle.can_awaken(on_field[m.base])
		rows.append({"id": id, "m": m, "unlocked": unlocked, "needs": needs, "ready": ready})
	var selected_id := battle.mythic_for(battle.selected)
	rows.sort_custom(func(a, b):
		if a.id == selected_id or b.id == selected_id:
			return a.id == selected_id and b.id != selected_id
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
		portrait.texture = UI.Style.sprite(GameData.towers[id])
		head.add_child(portrait)
		var titles := UI.vbox(2)
		titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		titles.add_child(UI.label(m.name, 30, GameData.grade_color(GameData.MYTHIC_GRADE)))
		titles.add_child(UI.label("%s팀 신화" % GameData.team_name(GameData.towers[id].team), 22, UI.MUTED))
		head.add_child(titles)
		if not unlocked:
			head.add_child(UI.label("잠김", 22, UI.DANGER))
		var pin := UI.button("", UI.CARD_HI, func():
			Save.set_mythic_goal("" if Save.user.mythic_goal == id else id)
			refresh_pins.call(), 20)
		pin.custom_minimum_size = Vector2(114, 60)
		pins[id] = pin
		head.add_child(pin)
		body.add_child(head)
		if not unlocked:
			body.add_child(UI.wrap_label("로비 직원 탭에서 " + GameData.mythic_lock_text(Save.user, id), 23, UI.WARN, HORIZONTAL_ALIGNMENT_LEFT))
		var parts := UI.hbox(6)
		for need in row.needs:
			var t: Dictionary = GameData.towers[need]
			var have := on_field.has(need)
			var chip := UI.panel(Color(UI.SUCCESS, 0.16) if have else Color(0, 0, 0, 0.25), 10, 6)
			chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var member := UI.vbox(2)
			var state := UI.hbox(4)
			state.alignment = BoxContainer.ALIGNMENT_CENTER
			state.add_child(UI.icon_texture(UI.Style.sprite(t), 48))
			state.add_child(UI.label("보유" if have else "필요", 21, UI.SUCCESS if have else UI.MUTED))
			member.add_child(state)
			member.add_child(UI.wrap_label(t.towerName, 21, UI.TEXT))
			chip.add_child(member)
			parts.add_child(chip)
		body.add_child(parts)
		if ready:
			var awaken := UI.button("신화 각성", UI.GOLD, _request_awakening.bind(on_field[m.base]), 28)
			awaken.name = "Awaken_" + id
			awaken.custom_minimum_size.y = 80
			body.add_child(awaken)
		body.add_child(UI.wrap_label("%s: %s" % [m.skill.skillName, m.skill.description], 21, Color("c9d4ff"), HORIZONTAL_ALIGNMENT_LEFT))
		list.add_child(card)
	refresh_pins.call()
	# 스크롤을 모달 content 로 직접 넘겨 높이를 고정한다 (안쪽 VBox+스크롤 중첩이면 웹에서 스크롤이 먹통이 된다)
	_recipe_modal = UI.modal("신화 조합표", UI.bind_modal_scroll(UI.scroll(list), 560, 880), [["닫기", UI.CARD_HI]], self)
	await _recipe_modal.tree_exited
	_recipe_modal = null
	if is_inside_tree() and not _leaving and not battle.finished:
		_resume_from_overlay()


## 도움말: 팀 레벨업, 협상, 적 방어력
func _open_encounters() -> void:
	var list := UI.vbox(12)
	for data: Dictionary in _encounters.values():
		var card := UI.panel()
		var v := UI.vbox(6)
		v.add_child(UI.label(data.name, 28, UI.GOLD))
		v.add_child(UI.wrap_label(StageDefs.enemy_special_text(data), 24, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		card.add_child(v)
		list.add_child(card)
	UI.modal("이번 판에 등장한 적", UI.bind_modal_scroll(UI.scroll(list)), [["닫기", UI.CARD_HI]], self)


func _open_help() -> void:
	_clear_guidance()
	var v := UI.vbox(12)
	if not _encounters.is_empty():
		var enemies := UI.button("이번 판에 등장한 적  (%d종)" % _encounters.size(), UI.CARD_HI, _open_encounters, 26)
		enemies.custom_minimum_size.y = 78
		v.add_child(enemies)
	var section := func(title: String) -> void:
		v.add_child(UI.label(title, 30, UI.GOLD))
	var line := func(text: String, color: Color) -> void:
		v.add_child(UI.wrap_label(text, 22, color, HORIZONTAL_ALIGNMENT_LEFT))

	if battle.audit_week:
		section.call("주간 특별 감사")
		line.call("같은 주에는 모든 참가자의 성장 수치와 시드가 같습니다. 완료한 웨이브가 많을수록 높은 점수를 받습니다. 클리어하면 남은 목숨과 전투 시간, 패배하면 처치 수가 반영됩니다.", UI.TEXT)
		line.call("3웨이브 완료와 클리어 보상은 매주 한 번씩 우편으로 지급됩니다. 일반 스테이지, 미션, 신화 인사기록부에는 기록되지 않습니다.", UI.MUTED)
	section.call("대표이사 스킬")
	line.call("전투 중 점수 양옆의 버튼을 눌러 사용하세요. 웨이브 준비, 정비, 일시정지 중에는 효과 시간과 대기시간이 줄지 않습니다.", UI.MUTED)
	for id in battle.orders:
		var order: Dictionary = Battle.Orders.DEFS[id]
		line.call("%s  /  대기 %d초\n%s" % [order.name, order.cooldown, order.desc], UI.TEXT)
	section.call("협업과 신화 목표")
	line.call("같은 4성 직원 둘을 합치면 5성 전설이 됩니다. 필요한 직원을 모으면 신화표에서 직접 각성할 수 있습니다. 전투 중 팀 강화와 로비 직원 레벨은 별개입니다.", UI.TEXT)
	line.call("직원을 선택하고 협업을 누르면 그 직원이 필요한 조합부터 보입니다. 표시된 직원을 상하좌우로 붙이면 청록색으로 연결됩니다. 경영진 회의는 위치와 관계없이 적용됩니다. 같은 효과는 중복되지 않습니다.", UI.TEXT)
	line.call("직원 탭의 신화 인사기록부에서 목표를 정하면 전투 중 각성에 필요한 직원에게 금색 표시가 붙습니다.", UI.MUTED)
	section.call("팀 레벨업 (인사 / 개발 / 영업)")
	line.call("아래 팀 버튼을 누르면 그 팀 직원 모두의 물리/마법 공격력이 레벨당 10%씩 오릅니다.\n비용은 50 x 현재 레벨 코인이고, 이번 스테이지에서만 유지됩니다.", UI.MUTED)
	var roles := {"hr": "공격 속도 증가, 적 방어력 감소, 기절 등 지원", "dv": "마법 피해 스킬", "sl": "물리 피해 스킬과 코인 획득"}
	for team in GameData.TEAMS:
		var lv: int = battle.team_level[team]
		var steps := battle.team_bonus_steps(team)
		line.call("%s팀 Lv.%d: 공격력 +%d%% > 다음 레벨 +%d%% (%d코인)\n  %s" % [GameData.team_name(team), lv, steps * 10, (steps + 1) * 10, battle.upgrade_cost(team), roles[team]],
				GameData.TEAM_COLORS[team].lightened(0.3))

	section.call("협상")
	var chances := []
	for i in Battle.TRADE_CHANCES.size():
		chances.append("%d성 %d%%" % [i + 1, roundi(Battle.TRADE_CHANCES[i] * 100)])
	line.call("직원을 누르고 '협상'을 누르면 50 x 등급 코인을 내고 같은 등급의 다른 직원으로 바꿉니다.\n실패하면 그 직원은 퇴사하고 코인은 돌려받지 못합니다. 신화와 특수 직원은 협상할 수 없습니다.", UI.MUTED)
	line.call("성공 확률: " + " / ".join(chances), UI.TEXT)

	section.call("자리 이동 / 정비")
	line.call("직원을 끌면 빈자리에 +가 표시됩니다. 보라색 테두리는 자리 교환, 금색 테두리는 승진 대상입니다. 손을 떼면 선택이 해제됩니다.", UI.TEXT)
	line.call("직원 카드에서 잠그면 승진, 퇴사, 협상을 막습니다. 자리 이동과 교환은 가능하며 신화 각성에 사용할 때는 먼저 확인합니다.", UI.MUTED)
	if battle.has_boss_room:
		line.call("정비와 일시정지 중에는 중앙 보스가 기본 공격 사거리 안에 있으면 O, 밖이면 X가 표시됩니다. 직원을 끌면 공격 가능한 인원이 늘어나는 자리가 초록색으로 표시됩니다.", UI.TEXT)
	line.call("이동 쿨타임은 끌어서 옮긴 직원에게만 적용됩니다.\n4성 이하 %d웨이브 / 전설(5성) 이상 %d웨이브." % [Battle.MOVE_COOLDOWN_LOW, Battle.MOVE_COOLDOWN], UI.MUTED)
	line.call("일시정지와 정비 시간에는 전투만 멈추고 고용/승진/이동이 가능합니다. 상단 재생 버튼이나 하단 '계속하기'를 누르면 전투가 재개됩니다.\n무한 야근에서 자동 정비를 켜면 %d라운드마다, 그리고 보스 라운드 직전에 정비가 열립니다. 입장 전이나 전투 설정에서 끌 수 있습니다." % Battle.REST_EVERY, UI.MUTED)
	if not battle.audit_week:
		line.call("선호 배치 설정에서 슬롯을 고르고 원하는 책상에 직원을 앉힌 뒤 '지금 배치 저장'을 누르세요. 이후 고용 시 저장한 빈자리부터 채웁니다.", UI.TEXT)

	if battle.endless:
		line.call("이번 라운드에 나올 적을 모두 처치하면 오른쪽 아래 '다음 라운드'로 남은 시간을 건너뛸 수 있습니다. 보너스와 정비는 그대로 적용됩니다.", UI.TEXT)
		line.call("야근은 %d라운드마다 랜덤 이벤트(수당 2배, 전력 질주, 고용 불가, 업무 폭주)가 납니다." % Battle.EVENT_EVERY, UI.MUTED)
		section.call("사내 정책")
		line.call("10라운드마다 세 가지 중 하나를 채택합니다. 효과는 이번 야근이 끝날 때까지 누적됩니다. 자동 정비를 꺼도 선택 기회는 쌓입니다.", UI.TEXT)
		line.call("직원 선택을 해제하고 팀 인원 옆 정책 버튼을 누르면 보류한 정책을 선택하거나 적용 중인 효과를 볼 수 있습니다. 남은 기본 정책이 3개 미만이면 팀 연수도 제안합니다.", UI.MUTED)
		line.call("연수 1회마다 해당 팀의 연수 레벨이 1 오르고 공격력이 10%씩 추가됩니다. 코인으로 올리는 팀 강화 레벨과 비용은 그대로입니다.", UI.TEXT)

	section.call("고용 / 공격 우선순위")
	line.call("아래 '고용 대상'에서 인사/개발/영업만 고용할 수 있습니다 (비용 %d). 공격 우선순위는 아래 '설정'에서 바꿉니다." % battle.hire_cost("hr"), UI.MUTED)
	line.call("현재 고용: %s / 우선순위: %s / 시드: %d" % [Save.hire_team_label(), Save.target_mode_label(), battle.run_seed], UI.TEXT)

	section.call("자동 승진")
	line.call("기본 범위는 1~4성입니다. 자동 승진을 누르면 같은 직원끼리 5성 전설까지 합칩니다. 잠근 직원은 제외됩니다.", UI.TEXT)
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
	_clear_guidance()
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

# 광역 공격과 웹의 누적 시간 처리 중에도 같은 프레임의 변경은 한 번만 반영한다.
func _queue_hud() -> void:
	if not _hud_queued:
		_hud_queued = true
		_flush_hud.call_deferred()


func _flush_hud() -> void:
	if _hud_queued and not _leaving:
		_refresh_hud()


func _teach_firsts(can_awaken: bool) -> void:
	if audit_week or battle.finished or _leaving or battle.revive_pending or battle.paused:
		return
	if is_instance_valid(_lesson) or is_instance_valid(_policy_toast) or get_tree().has_group("ui_modal"):
		return
	if battle.policy_pending_count() > 0:
		# 자동 정비 중에는 바로 정책 선택 창이 열린다.
		if battle.resting:
			return
		_lesson = Story.teach("policy")
	if not is_instance_valid(_lesson) and can_awaken:
		_lesson = Story.teach("mythic")
	if not is_instance_valid(_lesson) and battle.relics > 0 and (battle.endless or battle.wave_index < battle.wave_count() - 1):
		_lesson = Story.teach("relic")
	if not is_instance_valid(_lesson) and not battle.cooperation.active.is_empty():
		_lesson = Story.teach("cooperation")


func _refresh_hud() -> void:
	_hud_queued = false
	if battle.loop:
		var n := battle.alive_count()
		_life_label.text = "%d/%d" % [n, battle.max_enemies]
		if _life_label.text.length() > 7:
			_life_label.text = "%d/%s" % [n, UI.compact_num(battle.max_enemies)]
		var ratio := float(n) / battle.max_enemies
		_life_label.add_theme_color_override("font_color", UI.DANGER if ratio >= 0.8 else (UI.WARN if ratio >= 0.5 else UI.TEXT))
	else:
		_life_label.text = str(battle.life)
		if battle.life < _last_life:
			_pulse(_life_label, UI.DANGER)
		_last_life = battle.life
	_coin_label.text = str(battle.coins) if battle.coins < 1000000 else UI.compact_num(battle.coins)
	_coin_label.add_theme_font_size_override("font_size", 21 if _coin_label.text.length() >= 5 else 26)
	# 특수문자(/ 등)는 웹 폰트에서 깨져 보일 수 있어 ASCII만 쓴다
	if battle.loop:
		if battle.wave_running:
			_wave_label.text = "라운드 %d\n%d초" % [battle.display_wave(), ceili(maxf(0.0, battle.round_left))]
		else:
			_wave_label.text = "라운드 %d" % maxi(1, battle.display_wave())
		if battle.event_id != "":
			_wave_label.text += "  이벤트" if battle.wave_running else "\n이벤트"
	elif battle.endless:
		_wave_label.text = "웨이브 %d" % battle.display_wave()
	else:
		_wave_label.text = "웨이브 %d/%d" % [battle.display_wave(), battle.wave_count()]
		if audit_week:
			_wave_label.text = "주간 감사\n%d/%d" % [battle.display_wave(), battle.wave_count()]
	_speed_button.text = "x%d" % int(battle.speed)
	_fx_button.text = ""
	_fx_button.icon = UI.fx_icon()
	_mute_button.text = ""
	_mute_button.icon = UI.mute_icon(Save.audio_muted())
	if battle.resting or battle.paused:
		_wave_button.disabled = false
		_wave_button.text = "계속하기"
	elif battle.can_skip_round():
		_wave_button.disabled = false
		_wave_button.text = "다음 라운드"
	else:
		var can_start := battle.can_start_wave()
		_wave_button.disabled = not can_start
		var start_text := "야근 시작" if battle.loop else "웨이브 시작"
		_wave_button.text = start_text if can_start else ("진행 중" if battle.wave_running else "종료")
	_refresh_hire_button()
	if _hire_team_button:
		_hire_team_button.text = "고용 대상\n" + Save.hire_team_label()
	_relic_button.disabled = battle.relics <= 0
	_relic_button.text = "유물 %d" % battle.relics
	_progress.value = float(battle.alive_count()) / battle.max_enemies if battle.loop else float(battle.display_wave()) / maxf(1, battle.wave_count())
	if battle.loop:
		_progress.get_theme_stylebox("fill").bg_color = UI.DANGER if _progress.value >= 0.8 else UI.SUCCESS
	_refresh_tip()
	# 범위/팀은 설정 창에서 보여 주고 여기는 합칠 수 있는 쌍 수만
	var pairs := battle.merge_auto_pairs_count()
	_merge_button.text = "자동 승진 %d" % pairs if pairs > 0 else "자동 승진"
	_merge_button.disabled = false
	if _recipe_button:
		var ready := view.any_awaken_ready()
		_teach_firsts(ready)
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
	if _card.visible and battle.selected:
		_fill_recipe(battle.selected)
		_refresh_cooperation(battle.selected)
		if _sell_armed == null:
			_card_widgets.sell.text = "퇴사  +%d" % Battle.sell_price(battle.selected)
	var partners := battle.cooperation.active.size()
	if _cooperation_button.text != "협업 %d" % partners:
		_cooperation_button.text = "협업 %d" % partners
		UI.recolor_compact(_cooperation_button, UI.SUCCESS if partners else UI.CARD_HI, 6)
	if _policy_button:
		# 이어하기와 새 정책 채택 때만 누적 연수 횟수를 다시 집계한다.
		if _training_policy_count != battle.policy_history.size():
			_training_policy_count = battle.policy_history.size()
			for team in GameData.TEAMS:
				var training := battle.training_level(team)
				_training_labels[team].visible = training > 0
				_training_labels[team].text = "연수 %d회" % training
		var pending := battle.policy_pending_count()
		var caption := "정책 선택 %d" % pending if pending > 0 else "사내 정책 %d" % battle.policy_history.size()
		if _policy_button.text != caption:
			_policy_button.text = caption
			UI.recolor_compact(_policy_button, UI.GOLD if pending > 0 else UI.PRIMARY, 6)
	_refresh_setup_bar()
	var per_team := {}
	for t: Tower in battle.towers:
		per_team[t.team] = int(per_team.get(t.team, 0)) + 1
	for team in GameData.TEAMS:
		_upgrade_labels[team].text = "%s 강화  Lv.%d" % [GameData.team_name(team), battle.team_level[team]]
		_upgrade_costs[team].text = str(battle.upgrade_cost(team))
		_team_counts[team].text = "%s %d명" % [GameData.team_name(team), int(per_team.get(team, 0))]


func _process(delta: float) -> void:
	if _web_timer_id >= 0:
		_advance_web_clock(Time.get_ticks_usec())
	_autosave()
	_update_boss_hp()
	_refresh_orders()
	if not _reward_totals.is_empty():
		_reward_time += delta
		if _reward_time >= 0.23 or battle.finished:
			for tile: Vector2i in _reward_totals:
				_float_text("+%d" % _reward_totals[tile], battle.cell_center(tile), UI.GOLD)
			_reward_totals.clear()
			_reward_time = 0.0
	# 공격 속도 버프 등으로 바뀌는 능력치를 카드에 계속 반영
	if _card.visible and battle.selected:
		_fill_stats(battle.selected)
		_fit_upgrades()


func _autosave() -> void:
	if battle.endless and not _leaving and not battle.finished and Time.get_ticks_msec() >= _next_save_ms:
		if _save_dirty or (battle.wave_running and not battle.setup_frozen()):
			_save_run()


func _refresh_cooperation(t: Tower) -> void:
	var count := battle.cooperation.for_employee(t).size()
	var caption := "협업 %d" % count if count else "협업"
	if _card_widgets.link.text != caption:
		_card_widgets.link.text = caption
		UI.recolor_compact(_card_widgets.link, UI.SUCCESS if count else UI.CARD_HI, 4)


func _on_tower_selected(t: Tower) -> void:
	_sell_armed = null
	_card.visible = t != null
	_hint_card.visible = t == null
	if t == null:
		_upgrades.visible = true
		return
	_card_widgets.portrait.texture = UI.Style.sprite(t.data)
	_card_widgets.name.text = t.name
	var data: Dictionary = t.skill.data
	_card_widgets.detail.text = "%s  /  %.1f초\n%s" % [t.skill.name, t.skill.cooldown, str(data.get("skillDescription", data.get("description", ""))).replace("타워", "직원")]
	_card_widgets.grade.text = "%s팀 / %s" % [GameData.team_name(t.team), GameData.grade_label(t.data)]
	_card_widgets.grade.add_theme_color_override("font_color", GameData.tower_color(t.data).lightened(0.35))
	_card_widgets.sell.text = "퇴사  +%d" % Battle.sell_price(t)
	_card_widgets.sell.disabled = t.locked
	_card_widgets.lock_btn.text = "잠금 해제" if t.locked else "잠금"
	UI.recolor_compact(_card_widgets.lock_btn, UI.GOLD if t.locked else UI.CARD_HI, 6)
	_card_widgets.trade.text = "협상  -%d (%d%%)" % [Battle.trade_cost(t), roundi(Battle.trade_chance(t) * 100)]
	_card_widgets.trade.disabled = not Battle.can_trade(t)
	_refresh_cooperation(t)
	_fill_recipe(t)
	_fill_stats(t)
	_fit_upgrades()


## 긴 화면에서는 선택한 직원 아래에도 팀 강화 버튼을 유지한다.
func _fit_upgrades() -> void:
	if not is_instance_valid(_card) or not is_instance_valid(_hire_button) or not _card.visible:
		return
	var room := size.y - _info_slot.global_position.y - 114.0
	var tall := room >= 555.0
	_card_widgets.detail.visible = tall
	_card_widgets.portrait.custom_minimum_size = Vector2(168, 172) if tall else Vector2(106, 78)
	_upgrades.visible = _card.get_combined_minimum_size().y + 86.0 <= room


## 퇴사는 되돌릴 수 없어서 두 번 눌러야 한다 (화면이 낮으면 바로 아래 직원 고용 버튼과 붙어 있어 잘못 누르기 쉽다)
func _on_sell_pressed() -> void:
	var t := battle.selected
	if t == null or t.locked:
		return
	if _sell_armed == t:
		_sell_armed = null
		battle.sell(t)
		return
	_sell_armed = t
	_sell_token += 1
	var token := _sell_token
	_card_widgets.sell.text = "한 번 더  +%d" % Battle.sell_price(t)
	UI.toast("%s 퇴사 확인 / 코인 +%d" % [t.name, Battle.sell_price(t)], UI.WARN)
	get_tree().create_timer(2.0).timeout.connect(func():
		if token == _sell_token and _sell_armed == t:
			_sell_armed = null
			_card_widgets.sell.text = "퇴사  +%d" % Battle.sell_price(t))


func _fill_stats(t: Tower) -> void:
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
	if view.skip_fx or Save.effect_quality() == Save.FX_OFF:
		return
	if view.crowded and color == UI.GOLD and text.begins_with("+") and text.substr(1).is_valid_int():
		var tile := battle.cell_at(at)
		_reward_totals[tile] = int(_reward_totals.get(tile, 0)) + text.to_int()
		return
	_float_text(text, at, color)


func _float_text(text: String, at: Vector2, color: Color) -> void:
	var l := UI.outlined(text, 30, color, 8)
	_float_layer.add_child(l)
	l.reset_size()
	l.position = at - l.size / 2
	l.position.x = clampf(l.position.x, 4.0, MAP_CELL * 10 - l.size.x - 4.0)
	l.position.y = maxf(l.position.y, MAP_CELL * 0.7)
	var tw := l.create_tween().set_parallel()
	tw.tween_property(l, "position:y", l.position.y - MAP_CELL * 0.7, 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


func _remember_enemy(e: Enemy) -> void:
	_encounters[e.type_id] = e.type
	if e.is_boss():
		_boss = e
		_boss_hp.visible = true
		_refresh_tip()


func _refresh_tip() -> void:
	var start := "야근 시작" if battle.loop else "웨이브 시작"
	_guide.text = "같은 직원을 겹쳐 승진  /  고용과 팀 강화는 길게 눌러 반복"
	if battle.setup_frozen():
		_guide.text = "직원을 끌어 배치를 바꾸고 계속하기를 누르세요"
		if battle.has_boss_room:
			_guide.text = "보스 사거리 안 O / 밖 X   끌면 초록색 추천 자리가 보여요"
	elif battle.towers.is_empty():
		_guide.text = "고용 대상을 고르고 직원을 고용하세요"
	elif battle.can_start_wave():
		_guide.text = "준비가 끝나면 아래의 %s 버튼을 누르세요" % start
	elif battle.can_skip_round():
		_guide.text = "모두 처치했습니다! 다음 라운드를 바로 시작할 수 있어요"
	if _save_failed:
		_guide.text = "이어하기 저장 불가 / 기기 저장 공간과 권한을 확인하세요"
	_guide.add_theme_color_override("font_color", UI.WARN if _save_failed else UI.MUTED)
	if not _notice_timer.is_stopped() and (_boss == null or _boss.dead):
		return
	var msg: String = battle.def.name
	var tint := UI.TEXT
	if _boss != null and not _boss.dead:
		var tip := "집중 공격"
		if _boss.pdef > _boss.mdef:
			tip = "마법 공격 유리"
		elif _boss.pdef < _boss.mdef:
			tip = "물리 공격 유리"
		msg = "보스  /  %s   /   %s" % [_boss.type.name, tip]
		if _boss.type_id == "boss_chairman":
			msg = "의장 %d단계  /  %s" % [_boss.phase, "공격 속도 방해" if _boss.phase == 3 else tip]
		tint = UI.DANGER
	elif battle.loop:
		msg = "적 %d마리 누적 시 종료\n중앙 회의실에서 보스 정보 확인" % battle.max_enemies
		if battle.alive_count() >= battle.max_enemies * 0.8:
			msg = "위험!  적 %d / %d" % [battle.alive_count(), battle.max_enemies]
			tint = UI.DANGER
	elif battle.wave_running:
		msg = "%s    /    처치 %d    /    점수 %d" % [battle.def.name, battle.kills, battle.score]
	else:
		msg = "%s    /    다음 웨이브 %d" % [battle.def.name, mini(battle.wave_index + 1, battle.wave_count())]
	_status.text = msg
	_status.add_theme_color_override("font_color", tint)


func _show_message(text: String, color: Color) -> void:
	if view.skip_fx:
		return
	if _boss != null and not _boss.dead and (text.begins_with("새로운 적:") or text.begins_with("보스 등장")):
		_refresh_tip()
		return
	if text.begins_with("새로운 적:"):
		var title := text.get_slice("\n", 0).trim_prefix("새로운 적: ")
		var desc := text.get_slice("\n", 1)
		if title == "회사 금고":
			desc = "파괴 시 추가 코인 / 놓쳐도 목숨 유지"
		elif desc.length() > 28:
			desc = "도움말에서 적의 특성을 확인하세요"
		text = "%s  /  %s" % [title, desc]
	_status.text = text
	_status.add_theme_color_override("font_color", color)
	_notice_timer.start(3.0 if color == UI.WARN else 1.8)


func _pulse(label: Label, color: Color) -> void:
	label.pivot_offset = label.size / 2
	label.add_theme_color_override("font_color", color)
	var tw := label.create_tween()
	tw.tween_property(label, "scale", Vector2(1.5, 1.5), 0.08)
	tw.tween_property(label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): label.remove_theme_color_override("font_color"))



func _show_wave_banner(index: int) -> void:
	if battle.wave_has_boss(index):
		_show_message("보스 출현  /  %s" % StageDefs.ENEMIES[battle.wave_boss_type(index)].name, UI.DANGER)
	elif not battle.endless and index + 1 == battle.wave_count():
		_show_message("마지막 웨이브", UI.GOLD)
	elif _notice_timer.is_stopped():
		_refresh_tip()


func _show_banner() -> void:
	var prefix := "" if battle.endless else "%02d   /   " % StageDefs.number(stage_id)
	if audit_week:
		prefix = "주간 감사   /   "
	_show_message("%s%s\n직원을 고용해 방어를 준비하세요" % [prefix, battle.def.name], UI.GOLD)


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
	if Save.effect_quality() == Save.FX_OFF:
		_reward_totals.clear()
		_reward_time = 0.0
	_refresh_hud()


func _toggle_mute() -> void:
	Save.toggle_audio_muted()
	_refresh_hud()


func _toggle_pause() -> void:
	if battle.finished or battle.revive_pending:
		return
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
	var text := UI.wrap_label("스테이지를 포기하면 보상을 받을 수 없습니다.", 28, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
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


func _refresh_boss_reach() -> void:
	var total := battle.towers.size()
	var count := battle.boss_reach_count()
	var after := view.boss_move_preview()
	var text := "보스 공격 가능 %d/%d명" % [count, total]
	if after >= 0:
		_setup_label.text = text + "\n이동 후 %d/%d명" % [after, total]
	else:
		_setup_label.text = ("보스전 정비" if battle.resting else "일시정지") + "\n" + text


func _refresh_setup_bar() -> void:
	if _setup_bar == null:
		return
	var frozen := battle.setup_frozen() and not battle.finished
	var icon := UI.play_icon() if frozen else preload("res://assets/ui/pause.svg")
	if _pause_button.icon != icon:
		_pause_button.icon = icon
		_pause_button.tooltip_text = "계속하기" if frozen else "일시정지"
		UI.recolor_compact(_pause_button, UI.SUCCESS if frozen else UI.CARD_HI, 4)
	_setup_bar.visible = frozen
	_order_row.visible = not frozen
	if not frozen:
		return
	if battle.has_boss_room:
		_refresh_boss_reach()
	elif battle.resting:
		_setup_label.text = battle.rest_reason if battle.rest_reason != "" else "정비 시간"
	else:
		_setup_label.text = "일시정지  /  배치 수정 가능"
	var rest_btn := _setup_bar.find_child("RestCoinBtn", true, false) as Button
	if rest_btn:
		rest_btn.visible = battle.resting
		if battle.resting:
			rest_btn.disabled = battle.rest_coin_used or Save.corp_card() < Save.REST_CORP_COST
			if battle.rest_coin_used:
				rest_btn.text = "사용함"
			else:
				rest_btn.text = "운영비 +%d\n카드 %d장 / 보유 %d" % [Save.REST_COIN_BONUS, Save.REST_CORP_COST, Save.corp_card()]


# ------------------------------------------------------------------ 유물 / 부활

func _open_relic_picker() -> void:
	if battle.finished or battle.relics <= 0:
		return
	_clear_guidance()
	var free_check := false
	for c in battle.desk_cells:
		if battle.tower_at_cell(c) == null:
			free_check = true
			break
	if not free_check:
		UI.toast("빈 자리가 없습니다.", UI.DANGER)
		return
	var previous := battle.relic_candidate
	var state := {"id": battle.roll_special_id()}
	if previous != state.id:
		_save_run()
	var v := UI.vbox(12)
	var name_l := UI.label("", 32, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	var img := TextureRect.new()
	img.custom_minimum_size = Vector2(160, 160)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var hint := UI.wrap_label("", 24, UI.MUTED)
	var refresh := func():
		var spec: Dictionary = GameData.SPECIALS[state.id]
		name_l.text = "%s  /  %s팀" % [spec.name, GameData.team_name(GameData.towers[state.id].team)]
		hint.text = "%s  /  %s" % [spec.skill.skillName, spec.skill.description]
		img.texture = load(GameData.asset(GameData.towers[state.id].towerImagePath))
	refresh.call()
	v.add_child(img)
	v.add_child(name_l)
	v.add_child(hint)
	var reroll_btn := UI.button("다시 뽑기 / 법인카드 %d장 (보유 %d)" % [Save.REROLL_CORP_COST, Save.corp_card()], UI.PURPLE, Callable(), 24)
	reroll_btn.custom_minimum_size.y = 72
	reroll_btn.pressed.connect(func():
		if battle.finished or battle.relic_candidate != state.id:
			return
		if not battle.reroll_special():
			UI.toast("법인카드가 부족합니다.", UI.WARN)
			return
		state.id = battle.relic_candidate
		_save_run()
		refresh.call()
		reroll_btn.text = "다시 뽑기 / 법인카드 %d장 (보유 %d)" % [Save.REROLL_CORP_COST, Save.corp_card()]
		UI.toast("특수 직원을 다시 뽑았습니다.", UI.PURPLE))
	v.add_child(reroll_btn)
	reroll_btn.visible = audit_week == 0
	UI.modal("유물 사용", v, [
		["취소", UI.CARD_HI],
		["배치하기", UI.SUCCESS, func():
			if battle.place_special(state.id):
				_save_run()
			else:
				_show_message("배치할 수 없습니다. 빈자리를 확인하세요.", UI.DANGER)],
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
	_clear_guidance()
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


# ------------------------------------------------------------------ 종료

func _on_game_over(won: bool, summary: Dictionary) -> void:
	if not battle.finished or battle.revive_pending or _leaving or _result_started:
		return
	_result_started = true
	_clear_guidance()
	if battle.endless:
		EndlessRun.clear()
	Ads.set_live_battle(false)
	if won:
		Audio.win()
	else:
		Audio.lose()
	await get_tree().create_timer(0.6).timeout
	if _leaving or not is_inside_tree() or not battle.finished:
		return
	var v := UI.vbox(10)
	var text := "모든 웨이브를 막아냈습니다!" if won else "웨이브 %d에서 방어가 끝났습니다" % mini(summary.wave + 1, battle.wave_count())
	if battle.loop:
		text = "적이 %d마리나 쌓였습니다...\n%d라운드를 버텼습니다!" % [battle.max_enemies, summary.wave]
	elif battle.endless:
		text = "웨이브 %d까지 버텼습니다!" % summary.wave
	var medal := UI.icon_texture(UI.symbol("cup" if won else "office"), 94)
	medal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(medal)
	var headline := UI.wrap_label(text, 30, UI.TEXT)
	v.add_child(headline)
	if audit_week:
		if audit_week != Battle.Weekly.index():
			v.add_child(UI.wrap_label("감사 기간이 지나 기록이 반영되지 않았습니다.", 24, UI.WARN))
		else:
			v.add_child(UI.wrap_label("주간 최고 %d점   /   전투 %.2f초" % [Battle.Weekly.best(audit_week), battle.game_time()], 25, UI.GOLD))
			if summary.audit_reward > 0:
				v.add_child(UI.wrap_label("감사 보상 %d골드가 메일함에 도착했습니다." % summary.audit_reward, 23, UI.SUCCESS))
			v.add_child(UI.button("주간 랭킹", UI.GOLD, StageTab.WeeklyView.open_ranking.bind(self, audit_week), 24))
	elif won and not battle.endless:
		v.add_child(UI.star_rating(summary.get("stars", 0), 48.0))
	if battle.endless:
		var record := "최고 기록 경신!" if summary.new_record else "최고 기록: %d라운드" % Save.user.get("round_best", 0)
		v.add_child(UI.label(record, 28, UI.GOLD if summary.new_record else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	if not audit_week:
		Story.append_result(v, stage_id, summary.first_clear)
	var stats := UI.panel(UI.CARD, 16, 18)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	var gold_value: Label
	var rows := [
		["점수", summary.score],
		["처치", summary.kills],
		["승진", summary.merges],
		["고용", summary.hires],
		["피해", summary.damage],
	]
	if not audit_week:
		gold_value = UI.label(ReportView.format_number(summary.gold), 28, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
		gold_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.push_front(["획득 골드", gold_value])
	if int(summary.get("mythics", 0)) > 0:
		rows.append(["신화", summary.mythics])
	for pair in rows:
		grid.add_child(UI.label(pair[0], 26, UI.MUTED))
		if pair[1] is Control:
			grid.add_child(pair[1])
		else:
			var value := UI.label(ReportView.format_number(pair[1]), 28, UI.TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
			value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(value)
	stats.add_child(grid)
	v.add_child(stats)
	if summary.gold > 0:
		UI.celebrate(gold_value)
	if Save.pending_save:
		var retry_save := UI.button("기기 저장 실패 · 다시 저장", UI.WARN, Callable(), 26)
		retry_save.pressed.connect(func():
			if not Save.pending_save or Save.save():
				retry_save.hide())
		v.add_child(retry_save)
	if not won and not battle.endless:
		var tip := "같은 등급의 직원을 합쳐 승진시키고, 길이 꺾이는 곳에 배치해 보세요."
		if int(summary.hires) < 3:
			tip = "전투 초반에는 코인으로 직원을 여러 명 고용해 길목을 지켜 보세요."
		elif StageDefs.number(battle.stage_id) >= 7:
			tip = "고등급 직원이 많은 팀부터 강화하세요. 보스가 남긴 유물로 특수 직원을 고용하고 신화표에서 각성을 확인하세요."
		elif not summary.bosses.is_empty():
			tip = "상세 통계에서 보스의 남은 체력을 확인하고, 방어가 약한 유형의 공격을 늘려 보세요."
		elif int(summary.merges) > 0:
			tip = "승진한 직원에게 공격이 집중되도록 사거리 안에 길이 많이 들어오는 자리를 골라 보세요."
		v.add_child(UI.wrap_label("다음 도전  ·  " + tip, 24, UI.MUTED))
	var mvp := ReportView.mvp_text(summary)
	if not mvp.is_empty():
		v.add_child(UI.wrap_label(mvp, 25, UI.GOLD))
	var actions := UI.hbox(10)
	var report_btn := UI.button("상세 통계", UI.PRIMARY, Callable(), 25)
	report_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(report_btn)
	var seed_btn := UI.button("전투 시드 보기", UI.CARD_HI, func():
		UI.toast("전투 시드  %s" % summary.get("seed", 0)), 22)
	seed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(seed_btn)
	v.add_child(actions)
	if Save.effect_quality() == Save.FX_ON:
		medal.resized.connect(func(): medal.pivot_offset = medal.size / 2)
		medal.scale = Vector2.ONE * 0.35
		medal.create_tween().tween_property(medal, "scale", Vector2.ONE, 0.44).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var double_state := {"used": false}
	if int(summary.gold) > 0:
		var double_btn := UI.button("광고 보고 골드 2배", UI.GOLD, Callable(), 26)
		double_btn.custom_minimum_size.y = 72
		UI.decorate(double_btn, "ad")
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
			gold_value.text = ReportView.format_number(summary.gold)
			double_btn.text = "골드 2배 적용됨"
			UI.toast("골드가 2배가 되었습니다!", UI.GOLD))
		v.add_child(double_btn)
	if summary.first_clear:
		var bonus := "첫 클리어 보상이 메일함에 도착했습니다!"
		if stage_id == 3:
			bonus += "\n무한 야근과 신규 프로젝트가 열렸습니다!"
		elif StageDefs.next_stage(stage_id) != 0:
			bonus += "\n다음 스테이지가 열렸습니다!"
		v.add_child(UI.wrap_label(bonus, 24, UI.SUCCESS))
		v.add_child(UI.button("메일함 열기", UI.CARD_HI, _return_home.bind("mail"), 24))
	if Missions.claimable_count(Save.user) > 0:
		v.add_child(UI.button("미션 보상 확인", UI.CARD_HI, _return_home.bind("missions"), 24))
	var title := "야근 종료" if battle.endless else ("승리!" if won else "패배")
	if audit_week:
		title = "주간 감사 완료" if won else "주간 감사 종료"
	var buttons := [
		["다시 하기", UI.CARD_HI, _retry],
		["메인 화면", UI.PRIMARY, func(): UI.go("res://scenes/main.tscn")],
	]
	if won and not audit_week and Save.is_stage_unlocked(StageDefs.next_stage(stage_id)):
		buttons.append(["다음 단계", UI.SUCCESS, _return_home.bind("next")])
	var scroll := UI.bind_modal_scroll(UI.scroll(v), 560, 940)
	var result := UI.modal(title, scroll, buttons, self, false)
	var fit_height := func():
		scroll.custom_minimum_size.y = minf(scroll.custom_maximum_size.y, v.get_combined_minimum_size().y)
	v.minimum_size_changed.connect(fit_height)
	fit_height.call()
	# 두 스크롤 영역이 같은 터치 입력을 받지 않도록 상세 창을 보는 동안 결과 창을 숨긴다.
	report_btn.pressed.connect(func():
		result.hide()
		await ReportView.open(self, battle, summary)
		if is_instance_valid(result):
			result.show())


func _return_home(target: String) -> void:
	if _leaving:
		return
	_leaving = true
	var next := StageDefs.next_stage(stage_id)
	UI.go("res://scenes/main.tscn", func(scene):
		scene.destination = target
		scene.next_stage = next)


func _retry() -> void:
	if _leaving or not battle.finished:
		return
	_leaving = true
	# 결과 화면에서는 스테이지 번호만 넘긴다. 이어하기 데이터와 입장 광고는 판마다 분리한다.
	var id := battle.stage_id
	if audit_week:
		var week := Battle.Weekly.index()
		if week != audit_week:
			UI.go("res://scenes/main.tscn")
			return
		UI.go("res://scenes/stage.tscn", func(scene):
			scene.stage_id = id
			scene.audit_week = week)
		return
	UI.go("res://scenes/stage.tscn", func(scene): scene.stage_id = id)
