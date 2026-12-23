# 직원 탭: 일반/특수/신화 카드, 레벨 업(일반만), 해금 현황
extends VBoxContainer

var main
var _grid: GridContainer
var _filter := ""
var _filter_buttons := {}
var _sort := 0
var _sort_button: Button
var _summary: Label


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	var header := UI.heading("직원 도감")
	_summary = UI.label("", 24, UI.MUTED)
	header.add_child(_summary)
	_sort_button = UI.button("기본순", UI.CARD_HI, _sort_next, 24)
	_sort_button.custom_minimum_size = Vector2(160, 72)
	header.add_child(_sort_button)
	add_child(header)
	var filters := UI.hbox(8)
	filters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for pair in [["", "전체"], ["hr", "인사"], ["dv", "개발"], ["sl", "영업"]]:
		var b := UI.button(pair[1], UI.CARD, _set_filter.bind(pair[0]), 24)
		b.custom_minimum_size = Vector2(0, 60)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		_filter_buttons[pair[0]] = b
		filters.add_child(b)
	add_child(filters)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	add_child(UI.scroll(_grid))
	_set_filter("")


## 팀별로 일반 > 특수 > 신화 순. 같은 부서가 붙도록 팀 단위로 묶는다.
func _catalog(team_filter: String) -> Array[String]:
	var out: Array[String] = []
	for team in GameData.TEAMS:
		if team_filter != "" and team != team_filter:
			continue
		for id in GameData.tower_ids:
			if str(GameData.towers[id].team) == team:
				out.append(str(id))
		for id in GameData.SPECIALS.keys():
			if GameData.towers.has(id) and str(GameData.towers[id].team) == team:
				out.append(str(id))
		for id in GameData.MYTHICS.keys():
			if GameData.towers.has(id) and str(GameData.towers[id].team) == team:
				out.append(str(id))
	return out


func _sort_next() -> void:
	_sort = (_sort + 1) % 4
	_sort_button.text = ["기본순", "레벨순", "등급순", "강화 가능순"][_sort]
	_set_filter(_filter)


func _can_level(id: String) -> bool:
	if not GameData.tower_ids.has(id):
		return false
	var level: int = Save.user.towers[id]
	return level < GameData.MAX_TOWER_LEVEL and Save.gold() >= GameData.tower_upgrade_cost(GameData.towers[id], level)


func _rank(id: String) -> int:
	match _sort:
		1: return int(Save.user.towers[GameData.level_source(id)])
		2: return int(GameData.towers[id].towerGrade)
		3: return int(_can_level(id))
	return 0


func _set_filter(team: String) -> void:
	if team != _filter:
		_grid.get_parent().scroll_vertical = 0
	_filter = team
	# 고른 필터는 그 팀 색 (전체는 노랑)
	for key in _filter_buttons:
		var on_color: Color = UI.GOLD if key == "" else GameData.TEAM_COLORS[key]
		UI.recolor(_filter_buttons[key], on_color if key == team else UI.CARD)
	for child in _grid.get_children():
		child.queue_free()
	var ids := _catalog(team)
	if _sort > 0:
		ids.sort_custom(func(a, b): return _rank(a) > _rank(b) if _rank(a) != _rank(b) else a < b)
	var unlocked := ids.filter(func(id): return not GameData.MYTHICS.has(id) or GameData.mythic_unlocked(Save.user, id))
	_summary.text = "해금  %d / %d" % [unlocked.size(), ids.size()]
	for id in ids:
		_grid.add_child(_card(id))


## 등급 색 카드 안에 밝은 창을 두고 SD 캐릭터를 세운다. 아래에 등급 리본과 레벨.
func _card(id: String) -> Control:
	var t: Dictionary = GameData.towers[id]
	var locked := GameData.MYTHICS.has(id) and not GameData.mythic_unlocked(Save.user, id)
	var grade_color := GameData.tower_color(t)
	var parts := UI.card_button(UI.CARD.lerp(grade_color, 0.22) if not locked else UI.PANEL, _open.bind(id))
	var b: Button = parts[0]
	var v: VBoxContainer = parts[1]
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var frame := UI.panel(Color(GameData.TEAM_COLORS[t.team]).lerp(Color.WHITE, 0.72), 16, 6)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var portrait := UI.icon(GameData.asset(t.towerSpritePath), 140)
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	frame.add_child(portrait)
	var border := UI.box(Color(GameData.TEAM_COLORS[t.team]).lerp(Color.WHITE, 0.75), 17, 6)
	border.border_color = grade_color
	border.set_border_width_all(5)
	frame.add_theme_stylebox_override("panel", border)
	if locked:
		portrait.modulate = Color(0.1, 0.12, 0.25, 0.85)
		var p := GameData.mythic_progress(Save.user, id)
		var lock := UI.outlined("잠김\n%d/%d명" % [p[0], p[1]], 26, UI.TEXT, 6)
		lock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		frame.add_child(lock)
	v.add_child(frame)
	var name_label := UI.label(t.towerName, 24, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	name_label.clip_text = true
	v.add_child(name_label)
	var info := UI.hbox(6)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 등급 리본: 진한 외곽선 두른 등급 색 알약
	var ribbon := UI.outlined(GameData.grade_label(t), 20, UI.TEXT, 4)
	var rb := UI.box(grade_color, 12, 0)
	rb.border_color = UI.OUTLINE
	rb.set_border_width_all(2)
	rb.content_margin_left = 10
	rb.content_margin_right = 10
	ribbon.add_theme_stylebox_override("normal", rb)
	info.add_child(ribbon)
	if locked:
		info.add_child(UI.icon_texture(UI.symbol("lock"), 26))
	else:
		info.add_child(UI.label("Lv.%d" % Save.user.towers[GameData.level_source(id)], 22, UI.GOLD))
	if _can_level(id):
			info.add_child(UI.icon_texture(UI.symbol("promote"), 26))
	v.add_child(info)
	return b


static func stats_text(id: String, level: int) -> String:
	var t: Dictionary = GameData.towers[id]
	var bonus := GameData.stat_bonus(Save.user, t.team)
	var level_mult := 1.0 + float(t.towerAttackMult) * (level - 1)
	return "물리 공격력 %.1f / 마법 공격력 %.1f\n공격 속도 %.2f / 사거리 %d칸" % [
		float(t.towerPhysicalAttack) * level_mult * bonus.physical,
		float(t.towerMagicAttack) * level_mult * bonus.magic,
		float(t.towerAttackSpeed) * bonus.speed,
		int(t.towerAttackRange)]


func _open(id: String) -> void:
	var t: Dictionary = GameData.towers[id]
	var skill: Dictionary = GameData.skill_for_tower(t)
	var v := UI.vbox(14)

	var top := UI.hbox(20)
	var frame := UI.panel(Color(GameData.TEAM_COLORS[t.team]).lerp(Color.WHITE, 0.72), 18, 8)
	var portrait := UI.icon(GameData.asset(t.towerSpritePath), 200)
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	frame.add_child(portrait)
	# SD 캐릭터를 누르면 원래 일러스트를 크게 본다
	frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	frame.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_zoom(load(GameData.asset(t.towerImagePath))))
	top.add_child(frame)
	var info := UI.vbox(8)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_child(UI.wrap_label("%s팀 / %s" % [GameData.team_name(t.team), GameData.grade_label(t)], 26,
			GameData.tower_color(t).lightened(0.4), HORIZONTAL_ALIGNMENT_LEFT))
	var level_label := UI.label("", 30)
	info.add_child(level_label)
	var stats := UI.wrap_label("", 22, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	info.add_child(stats)
	top.add_child(info)
	v.add_child(top)

	var skill_box := UI.panel(UI.CARD, 16, 16)
	var sv := UI.vbox(8)
	skill_box.add_child(sv)
	var skill_head := UI.hbox(10)
	skill_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 스킬 아이콘은 PNG만 쓴다 (웹에서 SVG/특수기호가 깨져 보일 수 있음)
	var skill_img: String = str(skill.get("skillImagePath", ""))
	if skill_img != "" and skill_img.ends_with(".png") and ResourceLoader.exists(GameData.asset(skill_img)):
		var skill_icon := UI.icon(GameData.asset(skill_img), 52)
		skill_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		skill_head.add_child(skill_icon)
	var skill_title := UI.label("스킬  /  " + str(skill.get("skillName", "")), 28, UI.GOLD)
	skill_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_title.clip_text = true
	skill_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	skill_head.add_child(skill_title)
	sv.add_child(skill_head)
	# 신화/특수 스킬은 description 키를 쓴다
	var description: String = skill.get("skillDescription", skill.get("description", ""))
	sv.add_child(UI.wrap_label("%s\n(쿨타임 %d초)" % [description, int(skill.get("cooldown", 0))], 24, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(skill_box)

	if GameData.MYTHICS.has(id):
		_fill_mythic(id, v, level_label, stats)
		UI.modal(t.towerName, UI.bind_modal_scroll(UI.scroll(v)), [["닫기", UI.CARD_HI]], main)
		return
	if GameData.SPECIALS.has(id):
		_fill_special(id, v, level_label, stats)
		UI.modal(t.towerName, UI.bind_modal_scroll(UI.scroll(v)), [["닫기", UI.CARD_HI]], main)
		return

	var next_stats := UI.wrap_label("", 23, UI.SUCCESS)
	v.add_child(next_stats)
	var level_up := UI.hold_button("", UI.SUCCESS, Callable(), 26)
	level_up.custom_minimum_size.y = 84
	level_up.clip_text = true
	UI.recolor_compact(level_up, UI.SUCCESS, 10)
	v.add_child(level_up)
	var expense := UI.wrap_label("", 22, UI.GOLD)
	v.add_child(expense)
	var spending := {"gold": 0}
	v.add_child(UI.wrap_label("초상화를 눌러 확대  /  레벨 업을 길게 눌러 연속 강화", 21))
	var refresh := func():
		var level: int = Save.user.towers[id]
		var maxed := level >= GameData.MAX_TOWER_LEVEL
		level_label.text = "레벨 %d%s" % [level, " (최대)" if maxed else ""]
		stats.text = stats_text(id, level)
		next_stats.text = "" if maxed else "다음 레벨  /  " + stats_text(id, level + 1).get_slice("\n", 0)
		expense.text = "보유 골드 %d" % Save.gold() if spending.gold == 0 else "강화 지출 %d  /  남은 골드 %d" % [spending.gold, Save.gold()]
		level_up.disabled = maxed
		level_up.text = "최대 레벨" if maxed else "레벨 업 (%d 골드)" % GameData.tower_upgrade_cost(t, level)
	level_up.action = func() -> bool:
		var level: int = Save.user.towers[id]
		if level >= GameData.MAX_TOWER_LEVEL:
			return false
		var cost := GameData.tower_upgrade_cost(t, level)
		if not Save.spend_gold(cost):
			UI.toast("골드가 부족합니다", UI.DANGER)
			return false
		spending.gold += cost
		Save.user.towers[id] = level + 1
		UI.celebrate(portrait)
		Save.save()
		refresh.call()
		_set_filter(_filter)
		return true
	refresh.call()
	UI.modal(t.towerName, UI.bind_modal_scroll(UI.scroll(v)), [["닫기", UI.CARD_HI]], main)


## 신화 상세: 레벨은 바탕 직원을 따르고 레벨 업 대신 조합식과 해금 조건을 보여 준다
func _fill_mythic(id: String, v: VBoxContainer, level_label: Label, stats: Label) -> void:
	var m: Dictionary = GameData.MYTHICS[id]
	var source := GameData.level_source(id)
	var level: int = Save.user.towers[source]
	level_label.text = "레벨 %d" % level
	stats.text = stats_text(id, level) + "\n(%s의 레벨을 따릅니다)" % GameData.towers[source].towerName
	var box := UI.panel(UI.CARD, 16, 16)
	var bv := UI.vbox(8)
	box.add_child(bv)
	var names: Array = ([m.base] + m.recipe).map(func(n): return GameData.towers[n].towerName)
	bv.add_child(UI.label("조합식", 28, GameData.grade_color(GameData.MYTHIC_GRADE)))
	bv.add_child(UI.wrap_label(" + ".join(names), 24, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	bv.add_child(UI.wrap_label("전투에서 %s을(를) 누르고 '신화 각성'을 누르면 각성합니다." % names[0], 22, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if GameData.mythic_unlocked(Save.user, id):
		bv.add_child(UI.label("해금 완료", 26, UI.SUCCESS))
	else:
		bv.add_child(UI.label("잠김", 26, UI.DANGER))
		bv.add_child(UI.wrap_label(GameData.mythic_lock_text(Save.user, id) + "\n해금 전에는 전투에서 각성할 수 없습니다.", 22, UI.DANGER, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(box)


## 특수 상세: 레벨은 바탕 전설을 따르고, 유물로만 뽑힌다는 안내 (레벨 업 없음)
func _fill_special(id: String, v: VBoxContainer, level_label: Label, stats: Label) -> void:
	var s: Dictionary = GameData.SPECIALS[id]
	var source: String = s.base
	var level: int = Save.user.towers[GameData.level_source(id)]
	level_label.text = "레벨 %d" % level
	stats.text = stats_text(id, level) + "\n(%s의 레벨을 따릅니다)" % GameData.towers[source].towerName
	var box := UI.panel(UI.CARD, 16, 16)
	var bv := UI.vbox(8)
	box.add_child(bv)
	bv.add_child(UI.label("특수 직원", 28, GameData.SPECIAL_COLOR))
	bv.add_child(UI.wrap_label("보스 유물로만 고용할 수 있습니다. 레벨 업은 %s에서 하세요." % GameData.towers[source].towerName, 22, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(box)


func _zoom(texture: Texture2D) -> void:
	var big := UI.icon_texture(texture, 0)
	var sz := UI.modal_scroll_size(480, 560)
	big.custom_minimum_size = sz
	big.custom_maximum_size = sz
	big.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	big.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	big.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	UI.modal("", big, [["닫기", UI.CARD_HI]], main)
