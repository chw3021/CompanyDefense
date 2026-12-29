## 신화 해금 레벨과 실제 전투에서의 각성 이력은 별개다.
extends RefCounted

const STORIES := {
	"tower_hr6_1": "승진 후보의 이름보다 함께 일한 동료의 이름을 먼저 묻는다. 성과급 명단에서 조용히 일한 사람이 빠지는 법이 없다.",
	"tower_hr6_2": "휴게실에 베개 하나를 놓으려던 기획이 전사 복지 제도가 됐다. 긴급 워크숍의 첫 순서는 언제나 간식이다.",
	"tower_hr6_3": "명함 한 장 없이 업계 인재들의 이직 시기를 맞힌다. 전화 한 통이면 경쟁사의 계획이 흔들린다.",
	"tower_dv6_1": "입사 첫날 지운 코드가 만 줄이었다. 그날부터 회사 서버는 정시 퇴근을 시작했다.",
	"tower_dv6_2": "회의실 프린터에서 수상한 신호를 처음 찾아냈다. 지금도 퇴근 전에는 모든 연결 기록을 살핀다.",
	"tower_dv6_3": "처음 만든 인공지능은 구내식당 대기 시간을 예측했다. 이제는 사무실의 가장 큰 위협을 다섯 개씩 찾아낸다.",
	"tower_sl6_1": "첫 계약서에 서명한 탁자를 지금도 집무실에 둔다. 적대적인 제안조차 새 사업으로 바꾼다.",
	"tower_sl6_2": "비행기 안에서 세 나라의 계약을 한꺼번에 성사시켰다. 책상에는 언제나 시계 세 개가 놓여 있다.",
	"tower_sl6_3": "사업 계획서보다 창업자의 실패 일지를 먼저 읽는다. 직원들이 포기하려는 순간 가장 과감하게 투자한다.",
}


static func open(parent: Node) -> Control:
	var list := UI.vbox(14)
	var count: int = Save.user.mythic_book.size()
	list.add_child(UI.wrap_label("첫 각성으로 등록   %d / 9명" % count, 29, UI.GOLD))
	list.add_child(UI.wrap_label("부서별 3명 등록 시 프로필 테두리\n9명 전원 등록 시 별빛 사무실", 22))
	var tiles := {}
	for team in GameData.TEAMS:
		var header := UI.hbox(10)
		var name := UI.label("%s팀" % GameData.team_name(team), 26, GameData.TEAM_COLORS[team].lightened(0.4))
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(name)
		list.add_child(header)
		var row := UI.hbox(8)
		var found := 0
		for id in GameData.MYTHICS:
			var d: Dictionary = GameData.towers[id]
			if d.team != team:
				continue
			var seen: bool = Save.user.mythic_book.has(id)
			found += int(seen)
			var card := UI.card_button(UI.CARD, _details.bind(parent, id))
			var tile: Button = card[0]
			tile.name = "Record_" + id
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var body: VBoxContainer = card[1]
			var portrait := UI.icon_texture(UI.Style.sprite(d), 106)
			if not seen:
				portrait.self_modulate = Color("101e39")
			body.add_child(portrait)
			body.add_child(UI.wrap_label(d.towerName, 22, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
			var status := UI.label("", 20, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
			body.add_child(status)
			tiles[id] = status
			for child in body.get_children():
				child.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(tile)
		header.add_child(UI.label("테두리 획득" if found == 3 else "%d / 3명" % found, 22, UI.GOLD if found == 3 else UI.MUTED))
		list.add_child(row)
	var refresh := func():
		for id in tiles:
			var seen: bool = Save.user.mythic_book.has(id)
			var pinned: bool = Save.user.mythic_goal == id
			tiles[id].text = "각성 목표" if pinned else ("등록 완료" if seen else "미등록")
			tiles[id].add_theme_color_override("font_color", UI.GOLD if pinned else (UI.SUCCESS if seen else UI.MUTED))
	refresh.call()
	var screen := UI.modal("신화 인사기록부", UI.bind_modal_scroll(UI.scroll(list), 560, 940), [["닫기", UI.CARD_HI]], parent)
	Save.changed.connect(refresh)
	screen.tree_exiting.connect(func(): Save.changed.disconnect(refresh))
	return screen


static func _details(parent: Node, id: String) -> void:
	var m: Dictionary = GameData.MYTHICS[id]
	var entry: Dictionary = Save.user.mythic_book.get(id, {})
	var col := UI.vbox(14)
	var portrait := UI.icon_texture(UI.Style.sprite(GameData.towers[id]), 160)
	if entry.is_empty():
		portrait.self_modulate = Color("101e39")
	col.add_child(portrait)
	if not entry.is_empty():
		col.add_child(UI.wrap_label("각성 %d회    /    누적 처치 %d명\n한 판 최고 피해 %d" % [entry.count, entry.kills, entry.damage], 25, UI.GOLD))
		col.add_child(UI.wrap_label(STORIES[id], 24, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	else:
		col.add_child(UI.wrap_label("첫 각성 후 전투 기록과 이야기가 공개됩니다.", 23, UI.MUTED))
	col.add_child(UI.wrap_label(m.skill.skillName, 25, UI.SUCCESS))
	col.add_child(UI.wrap_label(m.skill.description, 22))
	var parts := UI.hbox(6)
	for need in [m.base] + m.recipe:
		var t: Dictionary = GameData.towers[need]
		var chip := UI.panel(UI.CARD, 12, 6)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := UI.vbox(6)
		v.add_child(UI.icon_texture(UI.Style.sprite(t), 78))
		v.add_child(UI.wrap_label(t.towerName, 21, UI.TEXT))
		chip.add_child(v)
		parts.add_child(chip)
	col.add_child(parts)
	if not GameData.mythic_unlocked(Save.user, id):
		col.add_child(UI.wrap_label(GameData.mythic_lock_text(Save.user, id), 22, UI.WARN))
	col.add_child(UI.wrap_label("목표로 지정하면 전투 중 세 직원의 책상에 금색 표식이 생깁니다.", 22))
	var pinned: bool = Save.user.mythic_goal == id
	UI.modal(m.name, col, [
		["닫기", UI.CARD_HI],
		["목표 해제" if pinned else "목표 지정", UI.GOLD, Save.set_mythic_goal.bind("" if pinned else id)],
	], parent)
