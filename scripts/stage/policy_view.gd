## 무한 야근의 사내 정책 선택과 적용 내역. 실제 채택과 전투 재개는 전투 화면에서 처리한다.
extends RefCounted

const DURATION := "이번 야근이 끝날 때까지 적용"


static func open(parent: Node, battle: Battle, on_pick: Callable = Callable()) -> Control:
	var choosing := on_pick.is_valid() and not battle.policy_options.is_empty()
	var body := UI.vbox(12)
	var picks: Array[Button] = []
	if choosing:
		var heading := "%d라운드 제안 · 1개 선택" % battle.policy_round()
		if battle.policy_pending_count() > 1:
			heading += "  (대기 %d건)" % battle.policy_pending_count()
		body.add_child(UI.wrap_label(heading, 28, UI.TEXT))
		for id in battle.policy_options:
			var pick := UI.button("채택", UI.SUCCESS, Callable(), 27)
			pick.name = "Pick_" + id
			pick.custom_minimum_size = Vector2(104, 74)
			UI.recolor_compact(pick, UI.SUCCESS)
			picks.append(pick)
			var level := battle.training_level(id.trim_prefix("train_")) if id in Battle.Policies.TRAINING else 0
			body.add_child(_card(id, 0, pick, level))
	else:
		body.add_child(UI.wrap_label("%d라운드마다 정책을 하나씩 선택합니다." % Battle.Policies.EVERY, 26))
	append_history(body, battle)

	var content := UI.vbox(14)
	# 제안과 채택 내역을 스크롤해도 적용 기간은 계속 보인다.
	var banner := UI.panel(UI.BG, 14, 12)
	var duration := UI.vbox(4)
	duration.add_child(UI.wrap_label(DURATION, 32, UI.GOLD))
	duration.add_child(UI.wrap_label("새 정책을 골라도 기존 효과는 유지됩니다.", 26, UI.TEXT))
	banner.add_child(duration)
	content.add_child(banner)
	var scroll := UI.bind_modal_scroll(UI.scroll(body), 560, 820)
	content.add_child(scroll)
	var close := UI.button("나중에 선택" if choosing else "닫기", UI.CARD_HI, Callable(), 27)
	close.custom_minimum_size.y = 76
	content.add_child(close)
	var popup := UI.modal("사내 정책", content, [], parent, false)
	var fit := func():
		scroll.custom_minimum_size.y = minf(scroll.custom_maximum_size.y, body.get_combined_minimum_size().y)
	body.minimum_size_changed.connect(fit)
	fit.call()

	# 채택 콜백 안에서 다음 정책이 준비되더라도 닫히는 창의 두 번째 입력은 무시한다.
	var lock := func(busy: bool):
		close.disabled = busy
		for button in picks:
			button.disabled = busy
	close.pressed.connect(func():
		if not close.disabled:
			lock.call(true)
			UI.close_modal(popup))
	for i in picks.size():
		var id: String = battle.policy_options[i]
		picks[i].pressed.connect(func():
			if close.disabled or not on_pick.is_valid():
				return
			lock.call(true)
			if on_pick.call(id):
				UI.close_modal(popup)
			else:
				lock.call(false))
	return popup


static func append_history(parent: VBoxContainer, battle: Battle) -> void:
	var count := battle.policy_history.size()
	var title := "채택한 사내 정책" if battle.finished else "적용 중인 사내 정책"
	parent.add_child(UI.wrap_label("%s    %d개" % [title, count], 28, UI.GOLD))
	if battle.policy_history.any(func(p): return p.id in Battle.Policies.TRAINING):
		parent.add_child(_training_summary(battle))
	for policy in battle.policy_history:
		parent.add_child(_card(policy.id, policy.round))


static func _training_summary(battle: Battle) -> HBoxContainer:
	var row := UI.hbox(8)
	for team in GameData.TEAMS:
		var level := battle.training_level(team)
		var color: Color = GameData.TEAM_COLORS[team]
		var card := UI.panel(UI.CARD, 14, 8)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var col := UI.vbox(3)
		col.add_child(UI.wrap_label(GameData.team_name(team) + "팀 연수", 25, color.lightened(0.5)))
		col.add_child(UI.wrap_label("Lv.%d" % level, 30, UI.TEXT))
		col.add_child(UI.wrap_label("공격력 +%d%%" % (level * 10), 24, UI.MUTED))
		card.add_child(col)
		row.add_child(card)
	return row


static func _card(id: String, obtained: int, pick: Button = null, level := 0) -> PanelContainer:
	var policy: Dictionary = Battle.Policies.DEFS[id]
	var colors := {"채용": UI.SUCCESS, "지원": UI.PURPLE, "전투": UI.WARN, "재정": UI.GOLD}
	var color: Color = colors.get(policy.category, UI.MUTED)
	var card := UI.panel(UI.CARD, 16, 14)
	var body := UI.vbox(8)
	var row := UI.hbox(12)
	row.add_child(UI.icon_texture(UI.symbol(policy.icon), 54 if pick else 44))
	var info := UI.vbox(2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var category: String = policy.category
	if obtained > 0:
		category += "    %d라운드 제안" % obtained
	elif id in Battle.Policies.TRAINING:
		category = "Lv.%d → Lv.%d" % [level, level + 1]
		color = UI.GOLD
	info.add_child(UI.wrap_label(category, 26 if pick else 23, color, HORIZONTAL_ALIGNMENT_LEFT))
	info.add_child(UI.wrap_label(policy.name, 30 if pick else 28, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(info)
	body.add_child(row)
	body.add_child(UI.wrap_label(policy.desc, 26, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	if pick:
		if UI.modal_width() >= 420:
			row.add_child(pick)
		else:
			body.add_child(pick)
	card.add_child(body)
	return card
