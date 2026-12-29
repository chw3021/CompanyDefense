## 전투에 가져갈 두 가지 지시와 실제 발동 조건.
extends RefCounted

const DEFAULT := ["meeting", "overtime"]
const DEFS := {
	"meeting": {"name": "긴급 회의", "icon": "clock", "cooldown": 45, "duration": 3, "desc": "3초간 보스를 포함한 모든 적의 이동과 특수 행동을 정지합니다."},
	"overtime": {"name": "야근 지시", "icon": "coffee", "cooldown": 60, "duration": 8, "desc": "8초간 전 직원의 공격 속도가 2배가 됩니다.\n도중에 합류한 직원에게도 적용됩니다."},
	"hire": {"name": "긴급 채용", "icon": "hire", "cooldown": 100, "duration": 0, "desc": "빈 책상 3개에 무작위 직원 3명을 무료로 고용합니다.\n고용 제한 중에는 사용할 수 없습니다."},
	"outage": {"name": "전산망 차단", "icon": "keyboard", "cooldown": 40, "duration": 10, "desc": "적의 보호막을 없애고 10초간 보호막과 회복을 막습니다."},
	"bonus": {"name": "특별 성과급", "icon": "gift", "cooldown": 70, "duration": 0, "desc": "모든 직원의 스킬 재사용 대기시간을 즉시 초기화합니다."},
	"delegate": {"name": "업무 분담", "icon": "staff", "cooldown": 45, "duration": 10, "desc": "보스가 있을 때 10초간 일반 적을 먼저 공격합니다.\n무한 야근의 보스 집중 제한도 풀립니다."},
}


static func valid(ids: Variant) -> bool:
	return ids is Array and ids.size() == 2 and ids[0] != ids[1] and ids[0] in DEFS and ids[1] in DEFS


static func equipped() -> Array:
	var ids = Save.user.get("executive_skills", [])
	return ids.duplicate() if valid(ids) else DEFAULT.duplicate()


static func unavailable(b: Battle, id: String) -> String:
	if b.finished or b.setup_frozen() or b.revive_pending or not b.wave_running:
		return "전투 진행 중에 사용할 수 있습니다."
	if id not in b.orders or b.order_cooldowns.has(id):
		return "아직 사용할 수 없습니다."
	match id:
		"meeting", "outage":
			if b.enemies.is_empty():
				return "적이 등장하면 사용할 수 있습니다."
		"overtime":
			if b.towers.is_empty():
				return "직원을 먼저 고용하세요."
		"bonus":
			if not b.towers.any(func(t: Tower): return t.skill.ready_ratio() < 1.0):
				return "재사용 대기 중인 직원 스킬이 없습니다."
		"hire":
			if b.hire_blocked:
				return "고용 제한 중에는 사용할 수 없습니다."
			if b.desk_cells.size() - b.towers.size() < 3:
				return "빈 책상이 3개 필요합니다."
		"delegate":
			if not b.enemies.any(func(e: Enemy): return e.is_boss() and not e.dead):
				return "보스가 등장하면 사용할 수 있습니다."
	return ""


static func activate(b: Battle, id: String) -> bool:
	var reason := unavailable(b, id)
	if reason != "":
		b.message.emit(reason, UI.WARN)
		return false
	var order: Dictionary = DEFS[id]
	b.order_cooldowns[id] = float(order.cooldown)
	if order.duration > 0:
		b.order_active[id] = float(order.duration)
	match id:
		"hire":
			var desks := b._free_desks_preferred()
			for i in 3:
				b.recruit(desks[i], "")
		"outage":
			for enemy: Enemy in b.enemies:
				enemy.shield = 0.0
		"bonus":
			for t: Tower in b.towers:
				t.skill._elapsed = t.skill.cooldown
		"overtime", "delegate":
			_refresh(b, id)
	b.message.emit("%s 발동!" % order.name, UI.GOLD)
	b.hud_changed.emit()
	return true


static func _refresh(b: Battle, id: String) -> void:
	if id == "overtime":
		for t: Tower in b.towers:
			t.recalculate()
	elif id == "delegate":
		b._update_blocking()
		for t: Tower in b.towers:
			t.target = null


## 라운드 준비/정비 시간을 기다려 지시를 재충전할 수 없게 한다.
static func advance(b: Battle, dt: float) -> void:
	for timers: Dictionary in [b.order_active, b.order_cooldowns]:
		for id in timers.keys():
			timers[id] -= dt
			if timers[id] <= 0.00001:
				timers.erase(id)
				if is_same(timers, b.order_active):
					_refresh(b, id)


static func loadout_button(parent: Node) -> Button:
	var b := UI.button("", UI.CARD_HI, Callable(), 24)
	b.custom_minimum_size.y = 74
	UI.decorate(b, "energy", 36)
	var update := func():
		var ids := equipped()
		b.text = "대표 스킬   %s  /  %s    변경" % [DEFS[ids[0]].name, DEFS[ids[1]].name]
	update.call()
	b.pressed.connect(func(): _configure(parent, update))
	return b


static func _configure(parent: Node, update: Callable) -> void:
	var ids := equipped()
	var list := UI.vbox(10)
	var hint := UI.wrap_label("", 23, UI.GOLD)
	list.add_child(hint)
	var picks := {}
	var apply := UI.button("선택 완료", UI.SUCCESS, Callable(), 26)
	var refresh := func():
		hint.text = "전투에 가져갈 스킬 2개를 선택하세요.   %d / 2" % ids.size()
		apply.disabled = ids.size() != 2
		for key in picks:
			picks[key].text = "%d번 해제" % (ids.find(key) + 1) if key in ids else "선택"
			UI.recolor_compact(picks[key], UI.SUCCESS if key in ids else UI.CARD_HI, 6)
	for key in DEFS:
		var d: Dictionary = DEFS[key]
		var card := UI.panel(UI.CARD, 16, 12)
		var col := UI.vbox(2)
		var row := UI.hbox(10)
		row.add_child(UI.icon_texture(UI.symbol(d.icon), 46))
		var name := UI.label(d.name, 27)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name)
		row.add_child(UI.label("대기 %d초" % d.cooldown, 21, UI.MUTED))
		var pick := UI.button("", UI.CARD_HI, func():
			if key in ids:
				ids.erase(key)
			elif ids.size() < 2:
				ids.append(key)
			else:
				UI.toast("교체할 스킬을 먼저 해제하세요.", UI.WARN)
			refresh.call(), 22)
		pick.name = "Equip_" + key
		pick.custom_minimum_size = Vector2(108, 58)
		picks[key] = pick
		row.add_child(pick)
		col.add_child(row)
		col.add_child(UI.wrap_label(d.desc, 21, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		card.add_child(col)
		list.add_child(card)
	var body := UI.vbox(12)
	body.add_child(UI.bind_modal_scroll(UI.scroll(list), 560, 890))
	var actions := UI.hbox(10)
	var close := UI.button("취소", UI.CARD_HI, Callable(), 26)
	for button in [close, apply]:
		button.custom_minimum_size.y = 74
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(button)
	body.add_child(actions)
	var modal := UI.modal("대표이사 스킬", body, [], parent)
	close.pressed.connect(UI.close_modal.bind(modal))
	apply.pressed.connect(func():
		if valid(ids) and not apply.disabled:
			apply.disabled = true
			Save.user.executive_skills = ids.duplicate()
			Save.save()
			update.call()
			UI.close_modal(modal))
	refresh.call()
