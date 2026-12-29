## 미리보기와 장착 상태를 분리한다. 잠긴 보상은 저장하지 않는다.
extends VBoxContainer

const Style = preload("res://scripts/screens/office_style.gd")
const PARTS := ["floor", "desk", "wall", "room"]

var _draft := {}
var _preview := {}
var _section := 0
var _part := "floor"
var _team := ""
var _role := 0
var _art: TextureRect
var _sample: Control
var _categories: VBoxContainer
var _options: GridContainer
var _caption: Label
var _apply: Button
var _modal: Control


static func open(parent: Node) -> void:
	var look := new()
	look._modal = UI.modal("사무실 꾸미기", look, [], parent)


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	_draft = Style.equipped()
	_preview = _draft.duplicate()
	add_child(UI.choices(["사무실", "직원 스킨", "테두리"], 0, _switch))
	var display := Control.new()
	display.custom_minimum_size.y = 272
	display.clip_contents = true
	add_child(display)
	_art = UI.office(3, 0)
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	display.add_child(_art)
	_sample = Control.new()
	_sample.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sample.draw.connect(_draw_preview)
	_sample.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_role = (_role + 1) % Style.ROLES.size()
			_sample.queue_redraw())
	display.add_child(_sample)
	_caption = UI.wrap_label("", 22, UI.TEXT)
	_caption.custom_minimum_size.y = 56
	add_child(_caption)
	_categories = UI.vbox()
	add_child(_categories)
	_options = GridContainer.new()
	_options.columns = 2
	_options.add_theme_constant_override("h_separation", 10)
	_options.add_theme_constant_override("v_separation", 10)
	add_child(_options)
	var controls := UI.hbox(8)
	var cancel := UI.button("취소", UI.CARD_HI, func(): UI.close_modal(_modal), 24)
	var reset := UI.button("기본값", UI.CARD_HI, _reset, 24)
	_apply = UI.button("적용", UI.SUCCESS, _save, 26)
	for button in [cancel, reset, _apply]:
		button.custom_minimum_size.y = 76
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		controls.add_child(button)
	add_child(controls)
	_switch(0)


func _reset() -> void:
	for key in _draft:
		_draft[key] = Style.BASE
	_refresh()


func _save() -> void:
	if _apply.disabled or not Style.apply(_draft):
		return
	_apply.disabled = true
	UI.close_modal(_modal)
	UI.toast("사무실과 직원 외형을 저장했습니다.", UI.SUCCESS)


func _clear(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _switch(section: int) -> void:
	_section = section
	_clear(_categories)
	if section == 0:
		_categories.add_child(UI.choices(["바닥", "책상", "벽지", "회의실"], PARTS.find(_part), func(i):
			_part = PARTS[i]
			_refresh()))
	elif section == 1:
		var teams := [""] + GameData.TEAMS
		_categories.add_child(UI.choices(["전체", "인사팀", "개발팀", "영업팀"], teams.find(_team), func(i):
			_team = teams[i]
			_refresh()))
	_refresh()


func _keys() -> Array:
	if _section == 2:
		return ["frame"]
	if _section == 1:
		return GameData.TEAMS if _team.is_empty() else [_team]
	return [_part]


func _choose(id: String) -> void:
	var keys := _keys()
	var locked := Style.lock_reason(keys[0], id)
	if locked.is_empty():
		for part in keys:
			_draft[part] = id
	_refresh(id)


func _refresh(preview_id := "") -> void:
	_preview = _draft.duplicate()
	var keys := _keys()
	var tab := Style.category(keys[0])
	var reason := ""
	if not preview_id.is_empty():
		reason = Style.lock_reason(tab, preview_id)
		for part in keys:
			_preview[part] = preview_id
	_apply.disabled = not reason.is_empty()
	_apply.text = "적용" if reason.is_empty() else "미리보기"
	_clear(_options)
	for id in Style.CATALOG[tab]:
		var d: Dictionary = Style.CATALOG[tab][id]
		var lock := Style.lock_reason(tab, id)
		var selected := keys.all(func(k): return _preview[k] == id)
		var title: String = d.name
		var state := "선택 중" if selected else "보유"
		if not lock.is_empty():
			state = lock
		var color := (UI.GOLD if lock.is_empty() else UI.PURPLE) if selected else UI.CARD_HI
		var option := UI.button(title + "\n" + state, color, _choose.bind(id), 23)
		option.name = "Look_" + id
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.custom_minimum_size = Vector2(0, 82)
		UI.recolor_compact(option, color, 5)
		if not lock.is_empty():
			UI.decorate(option, "lock", 28)
		_options.add_child(option)
	var hint := "보유한 별 %d / 24      등록한 신화 %d / 9명" % [Save.total_stars(), Save.user.mythic_book.size()]
	if reason:
		hint += "\n%s 달성 시 사용할 수 있습니다." % reason
	elif _section == 1:
		hint += "\n미리보기를 눌러 다른 직원의 복장을 확인하세요."
	elif _section == 2:
		hint += "\n부서별 신화 3명을 등록하면 테두리가 열립니다."
	else:
		hint += "\n벽지는 로비에, 회의실은 무한 야근에 적용됩니다."
	_caption.text = hint
	var wall: Dictionary = Style.CATALOG.wall[_preview.wall]
	var tile := _art.texture as AtlasTexture
	var region := tile.region
	region.position.y = wall.art * tile.atlas.get_height() / 4.0 + 3
	tile.region = region
	_art.self_modulate = Color(wall.colors[2])
	_sample.queue_redraw()


func _draw_preview() -> void:
	var w := _sample.size.x
	var h := _sample.size.y
	var palette := Style.palette("floor", _preview.floor, ["303d66", "6874ae", "9b99fa"])
	var desk := Style.palette("desk", _preview.desk)
	var edge := 94.0
	_sample.draw_rect(Rect2(0, 0, w, edge), Color(UI.BG, 0.22))
	_sample.draw_rect(Rect2(0, edge, w, h - edge), Color(palette[0]))
	for i in 8:
		_sample.draw_rect(Rect2(i * w / 8, edge, w / 8, h - edge), Color(UI.BG, 0.12 if i % 2 else 0.0))
	_sample.draw_rect(Rect2(0, edge, w, 6), Color(palette[2]))
	_sample.draw_rect(Rect2(0, h - 27, w, 19), Color(palette[1]))
	_sample.draw_rect(Rect2(0, h - 8, w, 8), Color(palette[2]))
	if _preview.floor == "stellar" or _preview.wall == "stellar":
		for i in 60:
			_sample.draw_circle(Vector2(fmod(i * 51.0, w), (i * 43) % 258), 1.4 + i % 3, Color("c3cfff"))
	if _section == 2:
		var color: Color = GameData.TEAM_COLORS.get(_preview.frame, UI.PRIMARY)
		var center := _sample.size * 0.5
		_sample.draw_circle(center, 105, color)
		_sample.draw_circle(center, 97, UI.CARD)
		if _preview.frame != Style.BASE:
			_sample.draw_arc(center, 101, PI, TAU, 48, UI.GOLD, 6, true)
			for dx in [-1, 1]:
				_sample.draw_circle(center + Vector2(dx * 101, 0), 9, UI.GOLD)
		var team: String = "hr" if _preview.frame == Style.BASE else _preview.frame
		var data: Dictionary = GameData.towers["tower_" + team + Style.ROLES[_role]]
		_sample.draw_texture_rect(Style.sprite(data, _preview[team]), Rect2(center - Vector2.ONE * 84, Vector2.ONE * 168), false)
		return
	var slots := 4 if _section == 0 else 3
	for i in 3:
		var team: String = GameData.TEAMS[i]
		var pos := Vector2(w * (i + 0.5) / slots, 177)
		var team_color: Color = GameData.TEAM_COLORS[team]
		var rim := Color(desk[0]) if desk else team_color.darkened(0.5)
		var top := Color(desk[1]) if desk else team_color.lightened(0.28)
		var box := Rect2(pos - Vector2(57, 49), Vector2(114, 110))
		_sample.draw_style_box(UI.box(rim, 16), box)
		_sample.draw_style_box(UI.box(top, 14), box.grow(-6))
		_sample.draw_circle(pos + Vector2(0, 37), 15, team_color)
		var data: Dictionary = GameData.towers["tower_" + team + Style.ROLES[_role]]
		var size := 150 if slots == 4 else 180
		var r := Rect2(pos + Vector2(-size / 2, 47 - size), Vector2.ONE * size)
		_sample.draw_texture_rect(Style.sprite(data, _preview[team]), r, false)
	if _section == 0:
		var room := Style.palette("room", _preview.room)
		var box := Rect2(w * 0.875 - 57, 119, 114, 114)
		for i in 3:
			_sample.draw_style_box(UI.box(Color(room[[2, 0, 1][i]]), 18 - i * 4), box.grow(-[0, 4, 12][i]))
		_sample.draw_texture_rect(UI.symbol("office"), box.grow(-30), false)
