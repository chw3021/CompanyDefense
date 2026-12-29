## 무한 야근의 사내 정책 선택과 적용 내역. 실제 채택과 전투 재개는 전투 화면에서 처리한다.
extends RefCounted


static func open(parent: Node, battle: Battle, on_pick: Callable = Callable()) -> Control:
	var choosing := on_pick.is_valid() and not battle.policy_options.is_empty()
	var body := UI.vbox(12)
	var picks: Array[Button] = []
	if choosing:
		var heading := "%d라운드 제안" % battle.policy_round()
		if battle.policy_pending_count() > 1:
			heading += "    선택 대기 %d건" % battle.policy_pending_count()
		body.add_child(UI.wrap_label(heading, 26, UI.GOLD))
		body.add_child(UI.wrap_label("한 가지를 채택하세요. 이번 야근이 끝날 때까지 효과가 유지됩니다.", 22))
		for id in battle.policy_options:
			var pick := UI.button("채택", UI.SUCCESS, Callable(), 24)
			pick.name = "Pick_" + id
			pick.custom_minimum_size = Vector2(104, 74)
			UI.recolor_compact(pick, UI.SUCCESS)
			picks.append(pick)
			body.add_child(_card(id, 0, pick))
	else:
		body.add_child(UI.wrap_label("%d라운드마다 사내 정책 하나를 채택합니다.\n효과는 이번 야근이 끝날 때까지 유지됩니다." % Battle.Policies.EVERY, 23))
	append_history(body, battle)

	var content := UI.vbox(14)
	var scroll := UI.bind_modal_scroll(UI.scroll(body), 560, 890)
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
	parent.add_child(UI.wrap_label("%s    %d개" % [title, count], 25, UI.GOLD))
	for policy in battle.policy_history:
		parent.add_child(_card(policy.id, policy.round))


static func _card(id: String, obtained: int, pick: Button = null) -> PanelContainer:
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
		category += "    %d라운드" % obtained
	info.add_child(UI.wrap_label(category, 20, color, HORIZONTAL_ALIGNMENT_LEFT))
	info.add_child(UI.wrap_label(policy.name, 27 if pick else 24, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(info)
	body.add_child(row)
	body.add_child(UI.wrap_label(policy.desc, 23 if pick else 21, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if pick:
		if UI.modal_width() >= 420:
			row.add_child(pick)
		else:
			body.add_child(pick)
	card.add_child(body)
	return card
