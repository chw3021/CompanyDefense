## 종료한 전투의 직원별 기여도, 보스 기록, 최종 배치.
extends RefCounted


static func _rank(staff: Dictionary, metric: String) -> Array:
	var ids := staff.keys()
	ids.sort_custom(func(a, b):
		if staff[a][metric] == staff[b][metric]:
			return a < b
		return staff[a][metric] > staff[b][metric])
	return ids


static func _damage_total(staff: Dictionary) -> int:
	var total := 0
	for row in staff.values():
		total += int(row.damage)
	return total


static func mvp_text(summary: Dictionary) -> String:
	var staff: Dictionary = summary.staff
	var total := _damage_total(staff)
	if total == 0:
		return ""
	var id: String = _rank(staff, "damage").front()
	var title := "이어하기 후 MVP" if summary.partial_stats else "피해 MVP"
	return "%s    %s    %.1f%%" % [title, GameData.towers[id].towerName, 100.0 * staff[id].damage / total]


static func open(parent: Node, battle: Battle, summary: Dictionary) -> void:
	var content := UI.vbox(12)
	var body := UI.vbox(12)
	var scroll := UI.scroll(body)
	var columns := 4 if UI.modal_width() >= 520 else 2
	var tab_height := 74 if columns == 4 else 156
	var room := parent.get_viewport().get_visible_rect().size.y - 292.0 - tab_height
	UI.bind_modal_scroll(scroll, 560, clampf(room, 180.0, 820.0))
	# 열어 본 탭만 생성한다. 배치 화면에서 선택한 직원은 탭 이동 후에도 유지한다.
	var pages := {}
	var select := func(index: int):
		if not pages.has(index):
			var page := UI.vbox(12)
			pages[index] = page
			body.add_child(page)
			if summary.partial_stats and index != 3:
				page.add_child(UI.wrap_label("이전 버전에서 이어한 전투입니다. 상세 통계는 이어하기 이후부터 집계했습니다.", 21, UI.WARN))
			match index:
				0: _staff(page, summary, battle.endless)
				1: _support(page, summary.staff)
				2: _bosses(page, summary, battle.endless)
				3: _layout(page, battle)
		for key in pages:
			pages[key].visible = key == index
		scroll.scroll_vertical = 0
	content.add_child(UI.choices(["직원", "지원", "보스", "최종 배치"], 0, select, columns))
	content.add_child(scroll)
	select.call(0)
	var popup := UI.modal("전투 상세 통계", content, [["닫기", UI.CARD_HI]], parent)
	await popup.tree_exited


static func format_number(amount: int) -> String:
	var text := str(amount)
	for index in range(text.length() - 3, 0, -3):
		text = text.insert(index, ",")
	return text


static func _compare(value: int, previous: int, unit: String) -> String:
	if previous < 0:
		return "%s%s    첫 기록" % [format_number(value), unit]
	var difference := value - previous
	var diff := "동일" if difference == 0 else ("+" if difference > 0 else "-") + format_number(absi(difference))
	return "%s%s    이전 최고 %s%s  (%s)" % [format_number(value), unit, format_number(previous), unit, diff]


static func _staff(page: VBoxContainer, summary: Dictionary, endless: bool) -> void:
	if endless:
		page.add_child(UI.wrap_label(_compare(summary.wave, summary.previous_round, "라운드"), 24, UI.GOLD))
	page.add_child(UI.wrap_label(_compare(summary.score, summary.previous_score, "점"), 24, UI.GOLD))
	var staff: Dictionary = summary.staff
	var total := _damage_total(staff)
	if staff.is_empty():
		page.add_child(UI.wrap_label("기록된 직원 활동이 없습니다.", 24))
		return
	page.add_child(UI.wrap_label("같은 직원은 합산합니다. 보호막 피해를 포함하고 타격마다 소수점을 버립니다. 즉시 처치는 처치 수에만 반영합니다.", 20, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	for id in _rank(staff, "damage"):
		var row: Dictionary = staff[id]
		var tower: Dictionary = GameData.towers[id]
		var color: Color = GameData.TEAM_COLORS[tower.team]
		var ratio := float(row.damage) / maxi(1, total)
		var card := UI.panel(UI.CARD, 16, 12)
		var line := UI.hbox(12)
		line.add_child(UI.icon_texture(UI.Style.sprite(tower), 58))
		var info := UI.vbox(6)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var head := UI.hbox(8)
		head.add_child(UI.wrap_label(tower.towerName, 25, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		head.add_child(UI.label("%.1f%%" % (ratio * 100.0), 25, UI.GOLD))
		info.add_child(head)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size.y = 12
		bar.step = 0.0
		bar.value = ratio * 100.0
		bar.add_theme_stylebox_override("fill", UI.box(color, 6, 0))
		info.add_child(bar)
		info.add_child(UI.wrap_label("피해 %s    보스 피해 %s" % [format_number(row.damage), format_number(row.boss_damage)], 21, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		info.add_child(UI.wrap_label("처치 %s    스킬 %s회" % [format_number(row.kills), format_number(row.skills)], 20, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		line.add_child(info)
		card.add_child(line)
		page.add_child(card)


static func _support(page: VBoxContainer, staff: Dictionary) -> void:
	page.add_child(UI.wrap_label("코인은 직원 스킬로 얻은 금액입니다. 공격 속도 증가와 방어력 감소는 효과가 적용된 대상마다 1회씩 집계합니다.", 21, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	for spec in [["coins", "스킬로 획득한 코인", "코인"], ["speed_buffs", "아군 공격 속도 증가", "회"], ["defense_debuffs", "적 방어력 감소", "회"]]:
		var card := UI.panel(UI.CARD, 16, 14)
		var list := UI.vbox(8)
		list.add_child(UI.label(spec[1], 25, UI.GOLD))
		for id in _rank(staff, spec[0]):
			var amount: int = staff[id][spec[0]]
			if amount <= 0:
				break
			var tower: Dictionary = GameData.towers[id]
			var line := UI.hbox(10)
			line.add_child(UI.icon_texture(UI.Style.sprite(tower), 48))
			line.add_child(UI.wrap_label(tower.towerName, 23, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
			line.add_child(UI.label(format_number(amount) + spec[2], 23, UI.SUCCESS))
			list.add_child(line)
		if list.get_child_count() == 1:
			list.add_child(UI.label("기록 없음", 21, UI.MUTED))
		card.add_child(list)
		page.add_child(card)


static func _bosses(page: VBoxContainer, summary: Dictionary, endless: bool) -> void:
	if summary.bosses.is_empty():
		page.add_child(UI.wrap_label("기록된 보스가 없습니다.", 24))
		return
	var ids := _rank(summary.staff, "boss_damage")
	if not ids.is_empty():
		var id: String = ids.front()
		var damage: int = summary.staff[id].boss_damage
		if damage > 0:
			page.add_child(UI.wrap_label("보스 피해 1위    %s    %s" % [GameData.towers[id].towerName, format_number(damage)], 24, UI.GOLD))
	page.add_child(UI.wrap_label("최근 보스부터 표시합니다. 시간은 등장 후 경과한 전투 시간입니다.", 21))
	for i in range(summary.bosses.size() - 1, -1, -1):
		var boss: Dictionary = summary.bosses[i]
		var card := UI.panel(UI.CARD, 16, 14)
		var info := UI.vbox(8)
		var row := UI.hbox(8)
		var wave := "%d라운드" % boss.wave if endless else "%d웨이브" % boss.wave
		if boss.wave == 0:
			wave = "라운드 미상"
		row.add_child(UI.wrap_label("%s    %s" % [wave, StageDefs.ENEMIES[boss.id].name], 25, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		row.add_child(UI.label(boss.status, 24, UI.SUCCESS if boss.status == "처치" else UI.WARN))
		info.add_child(row)
		var elapsed := "%.1f초" % boss.seconds if boss.seconds >= 0 else "시간 미상"
		var remain := 100.0 * float(boss.hp) / maxf(1.0, boss.max_hp)
		info.add_child(UI.wrap_label("%s    남은 체력 %s / %s  (%.1f%%)" % [elapsed, format_number(ceili(boss.hp)), format_number(ceili(boss.max_hp)), remain], 21, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		card.add_child(info)
		page.add_child(card)


static func _layout(page: VBoxContainer, battle: Battle) -> void:
	var title := "%s    최종 배치 %d명" % [battle.def.name, battle.towers.size()]
	if battle.has_boss_room:
		title += "    보스 공격 가능 %d명" % battle.boss_reach_count()
	page.add_child(UI.wrap_label(title, 25, UI.GOLD))
	var detail := UI.wrap_label("직원을 누르면 이름과 등급을 확인할 수 있습니다." if not battle.towers.is_empty() else "배치된 직원이 없습니다.", 22, UI.TEXT)
	page.add_child(detail)
	var grid := GridContainer.new()
	grid.columns = battle.map[0].size()
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	grid.resized.connect(func(): grid.custom_minimum_size.y = grid.size.x * battle.map.size() / grid.columns)
	var group := ButtonGroup.new()
	for y in battle.map.size():
		for x in grid.columns:
			var cell := Vector2i(x, y)
			var tower := battle.tower_at_cell(cell)
			var tile: Control
			if tower == null:
				var terrain: float = battle.map[y][x]
				var empty := ColorRect.new()
				empty.color = UI.CARD_HI if terrain == 0 else UI.BG
				if terrain == StageDefs.BOSS_ROOM:
					empty.color = UI.DANGER.darkened(0.4)
				tile = empty
			else:
				var color: Color = GameData.TEAM_COLORS[tower.team]
				var button := UI.button("", color, func():
					var description := "%d행 %d열    %s팀    %s    %s" % [cell.y + 1, cell.x + 1, GameData.team_name(tower.team), tower.name, GameData.grade_label(tower.data)]
					if battle.has_boss_room:
						description += "    보스 공격 가능" if tower.reaches_boss_from(cell) else "    사거리 밖"
					detail.text = description)
				button.toggle_mode = true
				button.button_group = group
				button.icon = UI.Style.sprite(tower.data)
				button.expand_icon = true
				button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				for state in ["normal", "hover", "pressed", "hover_pressed"]:
					var style := UI.box(color.darkened(0.35), 8, 2)
					style.set_border_width_all(3)
					style.border_color = UI.TEXT if "pressed" in state else GameData.tower_color(tower.data)
					button.add_theme_stylebox_override(state, style)
				tile = button
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
			grid.add_child(tile)
	page.add_child(grid)
	page.add_child(UI.wrap_label("바탕색은 부서, 테두리는 등급을 나타냅니다.", 21))
	if battle.endless:
		preload("res://scripts/stage/policy_view.gd").append_history(page, battle)
