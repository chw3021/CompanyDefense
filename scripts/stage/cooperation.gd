## 배치에서 파생되는 효과. 같은 협업에 여러 번 참여해도 한 번만 받는다.
extends RefCounted

const DEFS := {
	"startup": {"name": "스타트업", "needs": "1성 3명을 가로·세로·ㄱ자로 붙이세요", "effect": "연결된 3명의 공격 속도 +25%"},
	"project": {"name": "신규 프로젝트", "pair": ["tower_dv4", "tower_sl4"], "effect": "두 팀장과 주변 1칸 직원 공격력 +20%\n(효과 범위에 대각선 포함)"},
	"fair": {"name": "채용 박람회", "pair": ["tower_hr5_1", "tower_hr7"], "effect": "전체 고용 비용 10% 할인"},
	"digital": {"name": "디지털 전환", "pair": ["tower_dv5_1", "tower_dv7"], "effect": "기본 공격의 마법 피해 25% 전파\n대상 주변 1.5칸 내 다른 적 최대 3명"},
	"incentive": {"name": "인센티브 제도", "pair": ["tower_hr4", "tower_sl5_1"], "effect": "적을 처치할 때마다 코인 2개 추가"},
	"board": {"name": "경영진 회의", "needs": "부서별 전설 1명 이상 · 위치 무관", "effect": "전 직원이 보스에게 주는 피해 +20%"},
}

const DIRECTIONS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.UP]
var active := {}
var links := {}
var boosts := {}
var _board_members := {}


func _link(id: String, a: Tower, b: Tower) -> void:
	active[id] = true
	for t in [a, b]:
		if not links.has(t):
			links[t] = {}
		if not links[t].has(id):
			links[t][id] = []
		var other: Tower = a if t == b else b
		if other not in links[t][id]:
			links[t][id].append(other)


func refresh(staff: Array) -> void:
	var desks := {}
	var teams := {}
	active.clear()
	links.clear()
	boosts.clear()
	_board_members.clear()
	for t: Tower in staff:
		desks[t.cell] = t
		if t.grade == GameData.MAX_GRADE and not GameData.SPECIALS.has(t.id):
			teams[t.team] = true
			_board_members[t] = true
	# 경영진 회의는 거리에 관계없이 발동한다. 인접 배치를 나타내는 연결선에는 포함하지 않는다.
	if teams.size() == GameData.TEAMS.size():
		active["board"] = true
	for t: Tower in staff:
		if t.grade == 1:
			_interns(desks, t)
		elif t.grade >= 4:
			for id in DEFS:
				var row: Dictionary = DEFS[id]
				if not row.has("pair") or t.id != row.pair[0]:
					continue
				for delta in DIRECTIONS:
					var near: Tower = desks.get(t.cell + delta)
					if near != null and near.id == row.pair[1]:
						_link(id, t, near)
						if id == "project":
							_project(desks, t, near)
	for t: Tower in staff:
		var speed: bool = links.get(t, {}).has("startup")
		var power := boosts.has(t)
		if t.in_startup != speed or t.in_project != power:
			t.in_startup = speed
			t.in_project = power
			t.recalculate()


func _interns(desks: Dictionary, center: Tower) -> void:
	var neighbors := []
	for delta in DIRECTIONS:
		var t: Tower = desks.get(center.cell + delta)
		if t == null or t.grade != 1 or t.team == center.team:
			continue
		for partner: Tower in neighbors:
			if t.team != partner.team:
				_link("startup", center, t)
				_link("startup", center, partner)
		neighbors.append(t)


func _project(desks: Dictionary, a: Tower, b: Tower) -> void:
	for manager: Tower in [a, b]:
		for x in range(-1, 2):
			for y in range(-1, 2):
				var t: Tower = desks.get(manager.cell + Vector2i(x, y))
				if t:
					boosts[t] = true
					if t != a and t != b:
						_link("project", manager, t)


func for_employee(t: Tower) -> Array:
	var ids: Array = links.get(t, {}).keys()
	if active.has("board") and _board_members.has(t):
		ids.append("board")
	return ids


## 아직 발동하지 않은 조합도 선택한 직원으로 만들 수 있으면 먼저 보여 준다.
func _needs_employee(id: String, employee: Tower) -> bool:
	if id == "startup":
		return employee.grade == 1
	if id == "board":
		return _board_members.has(employee)
	return employee.id in DEFS[id].pair


func _members(id: String) -> PanelContainer:
	var panel := UI.panel(UI.PANEL, 12, 8)
	var row := UI.hbox(6)
	panel.add_child(row)
	var members: Array = DEFS[id].get("pair", [])
	if id == "startup":
		members = GameData.towers_of_grade(1)
	elif id == "board":
		members = GameData.TEAMS
	for key in members:
		if row.get_child_count() > 0:
			row.add_child(UI.label("+", 34, UI.GOLD))
		var slot := UI.vbox(2)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var team: String
		var caption: String
		if id == "board":
			team = key
			caption = GameData.team_name(team) + "팀 전설"
		else:
			var data: Dictionary = GameData.towers[key]
			team = data.team
			caption = data.towerName
			slot.add_child(UI.icon_texture(UI.Style.sprite(data), 68))
		slot.add_child(UI.wrap_label(caption, 30, GameData.TEAM_COLORS[team].lightened(0.55)))
		row.add_child(slot)
	return panel


func open(parent: Node, selected: Tower) -> Control:
	var body := UI.vbox(14)
	body.add_child(UI.wrap_label("배치 조건을 만족하는 동안만 적용됩니다.", 27, UI.TEXT))
	var involved := for_employee(selected)
	var related := []
	var others := []
	for id in DEFS:
		if selected and _needs_employee(id, selected):
			related.append(id)
		else:
			others.append(id)
	for id in related + others:
		var d: Dictionary = DEFS[id]
		var color := UI.SUCCESS if active.has(id) else UI.MUTED
		var box := UI.panel(UI.CARD.lerp(UI.SUCCESS, 0.13) if active.has(id) else UI.CARD, 18, 14)
		var col := UI.vbox(8)
		var header := UI.hbox(8)
		header.add_child(UI.wrap_label(d.name, 32, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		var status := "참여 중" if id in involved else ("적용 중" if active.has(id) else "미충족")
		header.add_child(UI.label(status, 27, color))
		col.add_child(header)
		col.add_child(_members(id))
		col.add_child(UI.wrap_label(d.get("needs", "두 직원을 상하좌우로 붙이세요"), 28, UI.GOLD))
		col.add_child(UI.wrap_label(d.effect, 28, UI.TEXT))
		box.add_child(col)
		body.add_child(box)
	body.add_child(UI.wrap_label("같은 협업 효과는 중복되지 않습니다.", 27))
	return UI.modal("부서 협업   %d / %d" % [active.size(), DEFS.size()], UI.bind_modal_scroll(UI.scroll(body), 560, 860), [["닫기", UI.CARD_HI]], parent)
