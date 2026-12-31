# 전투 화면 그리기와 맵 터치 입력 (직원 선택, 끌어다 놓아 승진).
# 바닥/책상은 이 노드가 한 번만 그리고, 움직이는 것은 자식 레이어가 매 프레임 그린다.
class_name BattleView
extends Node2D

signal boss_preview_pressed(type_id: String)  # 보스방 실루엣 클릭
signal boss_move_preview_changed

const FRAME := 128
const EFFECT_FPS := 20.0
const EFFECT_MAX_FRAMES := 25
const CHAIR_COLORS := [Color("ffcf56"), Color("65eaff"), Color("ff7294")]

# 층별 카펫, 이동 통로, 통로 테두리의 색상
const FLOORS := [
	["90b8cf", "e0f6ff", "51b8d7"],
	["75b4a8", "dcf9e7", "39b3a0"],
	["ba8a73", "ffe1b4", "ffaf62"],
	["303d66", "6874ae", "9b99fa"],
	["677eba", "e2eaff", "89b9ff"],
	["214764", "92d9ed", "46c6cd"],
	["986855", "ffe1bf", "ffac61"],
	["4c647a", "c8f4e6", "7dd1c1"],
	["53385e", "eccddb", "edb660"],
]
const BOOST_ICON := preload("res://assets/ui/boost.svg")
const LOCK_ICON := preload("res://assets/ui/lock.svg")
const RECOMMENDED := Color("56ffaf")
const FLOW := Color(0.14, 0.29, 0.45, 0.38)

var battle: Battle
var skip_fx := false  # 웹에서 밀린 전투를 처리할 때 연출을 쌓지 않는다.
var map_size: float
var ci: CanvasItem   # 지금 그리고 있는 레이어

var crowded := false
var _last_roster := -1
var _awaken_ready := {}
var _visible_effects := {}  # 같은 칸에 겹친 동일 스킬 시트는 한 장만 표시한다.
var _damage_cells := {}
var _damage_clock := 0.0
var _dyn: Node2D
var _font: Font
var _enemy_tex: Texture2D
var _bolt_tex: Texture2D
var _textures := {}       # path -> Texture2D
var _frame_counts := {}   # sheet path -> 프레임 수
var _boxes := {}          # 스타일박스 캐시: 색 -> {반지름 * 64 + 테두리 -> StyleBoxTexture}
var _shapes := {}         # 미리 만든 흰색 도형 이미지 (원, 둥근 박스, 발판 고리, 별)
var _path_cells := {}     # Vector2i -> true
var _look := {}
var _uniforms := {}
var _desks := []
var _second_lane := {}
var _effect_alpha := 0.75  # 스킬 이펙트 불투명도 (설정값)
var _fx_quality := Save.FX_ON  # on / min / off (런타임에 바꿀 수 있다)

# 연출 (게임 시간 기준으로 움직이고, 일시정지하면 멈춘다)
var _fx: Array = []       # 파티클/고리/글자 {kind, pos, vel, age, life, size, color, rot, spin, text}
var _dmg := {}            # Enemy -> [모인 피해, 마법 비율 합, 타이머] 데미지 숫자를 0.25초씩 모아서 띄운다
var _shake := 0.0
var _red_flash := 0.0

var _press_tower: Tower
var _dense := false
var _dragging := false
var _drag_pos := Vector2.ZERO
var _press_pos := Vector2.ZERO
var _hover_target: Tower
var _hover_desk := Vector2i(-1, -1)  # 이동/교체 후보 자리
var _drag_occupied := {}


func setup(p_battle: Battle) -> void:
	battle = p_battle
	_look = UI.Style.equipped()
	_desks = UI.Style.palette("desk", _look.desk)
	if battle.def.get("parallel", false):
		var route: Array = battle.routes[1]
		var point := battle.cell_at(route.front())
		_second_lane[point] = true
		for waypoint: Vector2 in route:
			var end := battle.cell_at(waypoint)
			var step := (end - point).sign()
			while point != end:
				point += step
				_second_lane[point] = true
	map_size = battle.cell * 10
	_font = UI.theme.default_font
	_enemy_tex = load("res://assets/enemy/printer.png")
	_bolt_tex = load("res://assets/tower/projectile.png")
	apply_effect_settings()
	for row in battle.map.size():
		for col in battle.map[row].size():
			var v := float(battle.map[row][col])
			if v >= 1.0 and v != StageDefs.BOSS_ROOM:
				_path_cells[Vector2i(col, row)] = true
	_dyn = Node2D.new()
	add_child(_dyn)
	_dyn.draw.connect(_draw_dynamic)
	battle.enemy_spawned.connect(_on_enemy_spawned)
	battle.enemy_damaged.connect(_on_enemy_damaged)
	battle.enemy_died.connect(_on_enemy_died)
	battle.enemy_escaped.connect(_on_enemy_escaped)
	battle.enemy_ability.connect(_on_enemy_ability)
	battle.enemy_split.connect(_on_enemy_split)
	battle.tower_placed.connect(_on_tower_placed)
	battle.tower_selected.connect(func(_t: Tower): _last_roster = -1)
	battle.tower_attacked.connect(_on_tower_attacked)
	battle.skill_cast.connect(_on_skill_cast)
	battle.projectile_hit.connect(_on_projectile_hit)
	battle.mythic_born.connect(_on_mythic_born)
	queue_redraw()


# 인원이 경계값을 오갈 때 매 프레임 표현이 바뀌지 않도록 진입과 해제 기준을 다르게 둔다.
func _process(delta: float) -> void:
	var count := battle.enemies.size() + battle.towers.size()
	crowded = count >= (68 if crowded else 86)
	# 대규모 전투에서만 장식 효과를 줄인다. 설정과 전투 시뮬레이션은 유지한다.
	var dense := count >= (110 if _dense else 145)
	if dense != _dense:
		_dense = dense
		apply_effect_settings()
	var dt := 0.0 if battle.setup_frozen() else delta * battle.speed
	_update_fx(dt)
	_dyn.queue_redraw()


func tex(path: String) -> Texture2D:
	if not _textures.has(path):
		_textures[path] = load(path)
	return _textures[path]


func _frame_count(sheet: String) -> int:
	if not _frame_counts.has(sheet):
		var t := tex(sheet)
		_frame_counts[sheet] = maxi(1, int(t.get_width() / FRAME) * int(t.get_height() / FRAME))
	return _frame_counts[sheet]


func _frame_rect(index: int, sheet_tex: Texture2D) -> Rect2:
	if sheet_tex.get_width() < FRAME:
		return Rect2(Vector2.ZERO, sheet_tex.get_size())
	var cols := int(sheet_tex.get_width() / FRAME)
	return Rect2((index % cols) * FRAME, (index / cols) * FRAME, FRAME, FRAME)


# ------------------------------------------------------------------ 도형 도우미
# 원, 둥근 박스, 발판 고리, 별은 처음 한 번 흰색 이미지로 만들어 두고 색을 곱해 그린다.
# 이 렌더러(Compatibility)는 draw_circle / draw_polyline / draw_colored_polygon / StyleBoxFlat 을
# 부를 때마다 정점 버퍼를 새로 만들어 한 번에 약 20us 가 걸리지만, 이미지는 0.5us 라
# 직원과 적이 많을 때 프레임이 크게 떨어지던 것을 막는다 (tools/scenarios/perf.gd 로 잰다).

## 흰색 이미지를 만든다. alpha_at(픽셀 중심 좌표) 가 각 픽셀의 불투명도
func _white_texture(w: int, h: int, alpha_at: Callable) -> Texture2D:
	return ImageTexture.create_from_image(_white_image(w, h, alpha_at))


func _white_image(w: int, h: int, alpha_at: Callable) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, Color(1, 1, 1, alpha_at.call(Vector2(x + 0.5, y + 0.5))))
	return img


func _disc_texture() -> Texture2D:
	if not _shapes.has("disc"):
		const SIZE := 128
		_shapes["disc"] = _white_texture(SIZE, SIZE, func(p: Vector2) -> float:
			return clampf(SIZE / 2.0 - p.distance_to(Vector2(SIZE, SIZE) / 2), 0.0, 1.0))
	return _shapes["disc"]


## 둥근 사각형 (border > 0 이면 테두리만). 나인패치로 늘려 그리므로 반지름/테두리마다 하나
func _box_texture(radius: int, border: int) -> Texture2D:
	var key := "box%d|%d" % [radius, border]
	if not _shapes.has(key):
		var m := maxi(radius, border)
		var size := m * 2 + 2
		_shapes[key] = _white_texture(size, size, func(p: Vector2) -> float:
			# 둥근 사각형까지의 부호 있는 거리 (안쪽이 음수)
			var q := (p - Vector2(size, size) / 2).abs() - Vector2.ONE * (size / 2.0 - radius)
			var sd := Vector2(maxf(q.x, 0), maxf(q.y, 0)).length() + minf(maxf(q.x, q.y), 0.0) - radius
			var a := clampf(0.5 - sd, 0.0, 1.0)
			return a * clampf(sd + border + 0.5, 0.0, 1.0) if border > 0 else a)
	return _shapes[key]


func _box(color: Color, radius: int, border := 0) -> StyleBox:
	# 서서히 사라지는 연출이 프레임마다 새 박스를 만들지 않도록 색을 단계로 끊는다
	color = Color(snappedf(color.r, 0.025), snappedf(color.g, 0.025), snappedf(color.b, 0.025), snappedf(color.a, 0.05))
	# 프레임마다 수백 번 불리므로 문자열 키 대신 색과 정수를 키로 쓴다
	if not _boxes.has(color):
		_boxes[color] = {}
	var by_color: Dictionary = _boxes[color]
	var key := radius * 64 + border
	if not by_color.has(key):
		var sb := StyleBoxTexture.new()
		sb.texture = _box_texture(radius, border)
		var m := maxi(radius, border)
		sb.texture_margin_left = m
		sb.texture_margin_right = m
		sb.texture_margin_top = m
		sb.texture_margin_bottom = m
		sb.modulate_color = color
		by_color[key] = sb
	return by_color[key]


func _rounded(r: Rect2, color: Color, radius := 10) -> void:
	ci.draw_style_box(_box(color, radius), r)


func _outline(r: Rect2, color: Color, radius := 10, width := 3) -> void:
	ci.draw_style_box(_box(color, radius, width), r)


## draw_circle 대신 쓰는 원 (인자가 같다)
func _disc(center: Vector2, radius: float, color: Color) -> void:
	ci.draw_texture_rect(_disc_texture(), Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2), false, color)


func _ellipse(center: Vector2, radius: float, squash: float, color: Color) -> void:
	ci.draw_texture_rect(_disc_texture(), Rect2(center.x - radius, center.y - radius * squash, radius * 2, radius * 2 * squash), false, color)


func _text(at: Vector2, text: String, size: int, color := Color.WHITE) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := at + Vector2(-w / 2, size * 0.35)
	ci.draw_string_outline(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 7, Color(UI.OUTLINE, 0.9 * color.a))
	ci.draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


# ------------------------------------------------------------------ 정적 레이어 (바닥, 통로, 책상)

func _draw() -> void:
	ci = self
	var c := battle.cell
	var palette: Array = UI.Style.palette("floor", _look.floor, FLOORS[battle.stage_id - 1])
	var floor_a := Color(palette[0])
	var lane := Color(palette[1])
	var trim_color := Color(palette[2])
	var floor_b := floor_a.darkened(0.06)
	for row in 10:
		for col in 10:
			draw_rect(Rect2(col * c, row * c, c, c), floor_a if (row + col) % 2 == 0 else floor_b)
			if _look.floor == "stellar":
				_star(Vector2(col * c + 6, row * c + 5), 4 + (row + col) % 4, Color("a4aff6"))
			elif _look.floor == "sand":
				draw_line(Vector2(col, row) * c, Vector2(col + 1, row) * c, floor_a.darkened(0.24), 2)
			if battle.map[row][col] < 0:
				var at := battle.cell_center(Vector2i(col, row))
				var stroke := Color(UI.OUTLINE, 0.30)
				var d := Vector2.ONE * c * 0.11
				ci.draw_line(at - d, at + d, stroke, 4)
				d.y *= -1
				ci.draw_line(at - d, at + d, stroke, 4)
	# 통로: 진한 외곽선을 먼저 크게 깔고, 노란 테두리 띠, 크림색 카펫 순서로 덮는다
	for cell: Vector2i in _path_cells:
		draw_rect(Rect2(cell.x * c, cell.y * c, c, c).grow(5), UI.OUTLINE)
	for cell: Vector2i in _path_cells:
		draw_rect(Rect2(cell.x * c, cell.y * c, c, c).grow(1), trim_color)
	var trim := c * 0.1
	for cell: Vector2i in _path_cells:
		var r := Rect2(cell.x * c, cell.y * c, c, c)
		# 통로끼리 이어지는 쪽은 띠 없이 붙인다
		var left := 0.0 if _path_cells.has(cell + Vector2i.LEFT) else trim
		var right := 0.0 if _path_cells.has(cell + Vector2i.RIGHT) else trim
		var up := 0.0 if _path_cells.has(cell + Vector2i.UP) else trim
		var down := 0.0 if _path_cells.has(cell + Vector2i.DOWN) else trim
		var carpet := lane.lerp(Color("ffd793"), 0.70) if _second_lane.has(cell) else lane
		draw_rect(Rect2(r.position.x + left, r.position.y + up, c - left - right, c - up - down), carpet)
	# 빈자리는 바닥에 살짝 들어간 홈으로만 표시한다. 직원의 불투명한 발판이 홈을 덮는다.
	for cell: Vector2i in battle.desk_cells:
		var at := battle.cell_center(cell)
		var slot := Rect2(at - Vector2.ONE * c * 0.40, Vector2.ONE * c * 0.80)
		if not _desks.is_empty():
			_rounded(slot, Color(_desks[0]), 9)
			_rounded(slot.grow(-4), Color(_desks[2]).darkened(0.22), 7)
			_rounded(Rect2(slot.position + Vector2(5, 5), Vector2(slot.size.x - 10, slot.size.y * 0.58)), Color(_desks[1]).darkened(0.15), 6)
			_rounded(Rect2(at + Vector2(-9, c * 0.18), Vector2(18, 5)), Color(_desks[0]), 2)
			continue
		_rounded(Rect2(slot.position + Vector2(0, 2), slot.size), floor_a.lightened(0.14), 10)
		_rounded(slot, floor_a.darkened(0.26), 10)
		_rounded(Rect2(slot.position + Vector2(2, 4), slot.size - Vector2(4, 6)), floor_a.darkened(0.12), 8)
		_disc(at, c * 0.055, floor_a.lightened(0.22))
	# 보스방: 붉은 카펫을 깐 회의실
	if battle.has_boss_room:
		var room := Rect2(battle.boss_cells[0].x * c, battle.boss_cells[0].y * c, 0, 0)
		for cell: Vector2i in battle.boss_cells:
			room = room.merge(Rect2(cell.x * c, cell.y * c, c, c))
		room = room.grow(-c * 0.06)
		var carpet := UI.Style.palette("room", _look.room)
		_rounded(room, Color(carpet[0]), 14)
		_rounded(room.grow(-c * 0.12), Color(carpet[1]), 10)
		_outline(room, Color(Color(carpet[2]), 0.9), 14, 3)
		if _look.room != "default":
			for side in [-1, 1]:
				_star(room.get_center() + Vector2(c * 0.67 * side, -c * 0.67), 10, Color(carpet[2]))
		_text(room.get_center() + Vector2(0, c * 0.62), "회의실", int(c * 0.30), Color(carpet[2]).lightened(0.46))


# ------------------------------------------------------------------ 동적 레이어

# 전투 중 직원 레벨은 고정이다. 배치 인원이 바뀔 때만 조합표를 다시 검사한다.
func any_awaken_ready() -> bool:
	if _last_roster != battle.roster_version:
		_last_roster = battle.roster_version
		_awaken_ready.clear()
		for t: Tower in battle.towers:
			if GameData.mythic_of.has(t.id) and battle.can_awaken(t):
				_awaken_ready[t] = true
	return not battle.finished and not _awaken_ready.is_empty()


func _draw_dynamic() -> void:
	ci = _dyn
	any_awaken_ready()
	_draw_flow()
	_draw_boss_preview()
	if _dragging and _press_tower:
		_draw_range(_press_tower)
	elif battle.selected:
		_draw_range(battle.selected)
	for t: Tower in battle.towers:
		_draw_tower(t)
	if battle.selected and not _dragging and not battle.finished:
		_draw_cooperation(battle.selected)
	for e: Enemy in battle.enemies:
		_draw_enemy(e)
	for p in battle.projectiles:
		_draw_projectile(p)
	_visible_effects.clear()
	for fx: Dictionary in battle.effects:
		if crowded and fx.size <= battle.cell:
			var tile := battle.cell_at(fx.pos)
			if not _visible_effects.has(fx.sheet):
				_visible_effects[fx.sheet] = {}
			var cells: Dictionary = _visible_effects[fx.sheet]
			if cells.has(tile):
				continue
			cells[tile] = true
		_draw_effect(fx)
	# 등급 별, 체력바, 합칠 대상 표시는 스킬 이펙트에 가려지지 않도록 이펙트 위에 그린다
	for t: Tower in battle.towers:
		_draw_tower_hud(t)
	if _dragging and _press_tower:
		_draw_merge_targets(_press_tower)
	elif battle.selected:
		_draw_merge_targets(battle.selected)
	for e: Enemy in battle.enemies:
		_draw_enemy_hud(e)
	_draw_fx()
	if _red_flash > 0:
		ci.draw_rect(Rect2(0, 0, map_size, map_size), Color(UI.DANGER, 0.28 * _red_flash))
	if _dragging and _press_tower:
		_draw_drag()


## 옆자리 협업만 표시한다. 각성이 가능한 직원은 재료와 혼동하지 않도록 테두리만 표시한다.
func _draw_cooperation(t: Tower) -> void:
	var partners: Dictionary = battle.cooperation.links.get(t, {})
	var color := Color("55ffcc")
	for id in partners:
		for other: Tower in partners[id]:
			if not _awaken_ready.has(t):
				var edge := t.center().direction_to(other.center()) * battle.cell * 0.29
				ci.draw_line(t.center() + edge, other.center() - edge, Color(UI.BG, 0.88), 10)
				ci.draw_line(t.center() + edge, other.center() - edge, color, 5)
				_disc(other.center() - edge, 5, color)
			_outline(Rect2(other.center() - Vector2.ONE * battle.cell * 0.5, Vector2.ONE * battle.cell).grow(-3), color, 12, 4)


## 통로 위를 흐르는 작은 화살표로 적의 진행 방향을 보여 준다
func _draw_flow() -> void:
	for path in battle.routes:
		_draw_route(path)


func _draw_route(path: Array) -> void:
	var spacing := battle.cell * 1.45
	var offset := fmod(Time.get_ticks_msec() / 1000.0 * battle.cell * 0.8, spacing)
	var s := battle.cell * 0.14
	# 고리 맵은 마지막 경유지에서 처음으로 돌아가는 구간까지 그린다
	var segments := path.size() if battle.loop else path.size() - 1
	for i in segments:
		var a: Vector2 = path[i]
		var b: Vector2 = path[(i + 1) % path.size()]
		var length := a.distance_to(b)
		var dir := (b - a) / length
		var side := Vector2(-dir.y, dir.x)
		var d := offset
		while d < length:
			var p := a + dir * d
			ci.draw_colored_polygon(PackedVector2Array([p + dir * s, p - dir * s * 0.6 + side * s, p - dir * s * 0.6 - side * s]), FLOW)
			d += spacing
	_draw_marker(path[0], UI.SUCCESS, "입구")
	if not battle.loop and (path == battle.path or path.back() != battle.path.back()):
		_draw_marker(path[path.size() - 1], UI.DANGER, "출구")


func _draw_marker(at: Vector2, color: Color, text: String) -> void:
	var c := battle.cell
	var door := Rect2(at - Vector2(31, 31), Vector2(62, 62))
	_rounded(door, UI.BG, 8)
	_rounded(door.grow(-4), color.darkened(0.28), 6)
	ci.draw_line(at - Vector2(0, 26), at + Vector2(0, 26), UI.BG, 2)
	_rounded(Rect2(at - Vector2(13, 24), Vector2(26, 5)), color.lightened(0.45), 2)
	_text(at, text, int(c * 0.28))


func _draw_merge_targets(src: Tower) -> void:
	var c := battle.cell
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 120.0)
	var moving := _dragging and src.can_reposition()
	var planning := moving and battle.has_boss_room and battle.setup_frozen()
	_drag_occupied.clear()
	for t: Tower in battle.towers:
		if moving:
			_drag_occupied[t.cell] = true
		if src.can_merge_with(t):
			var r := Rect2(t.cell.x * c, t.cell.y * c, c, c).grow(-1)
			_outline(r, Color(UI.GOLD, 0.6 + 0.4 * pulse), 12, 5)
		elif moving and t != src:
			var swap := Rect2(Vector2(t.cell) * c, Vector2.ONE * c).grow(-2)
			if planning and battle.boss_reach_delta(src, t.cell, t) > 0:
				_outline(swap, RECOMMENDED, 11, 6)
			else:
				_outline(swap, Color(Color("c89bff"), 0.75 + 0.25 * pulse), 11, 4)
	if not moving:
		return
	# 드래그 중에만 빈자리에 +를 표시한다. 칸마다 직원 전체를 다시 찾지 않는다.
	var mint := Color(Color("99ffde"), 0.80 + 0.20 * pulse)
	for cell: Vector2i in battle.desk_cells:
		if _drag_occupied.has(cell):
			continue
		var at := battle.cell_center(cell)
		var slot := Rect2(at - Vector2.ONE * c * 0.40, Vector2.ONE * c * 0.80)
		var better := planning and battle.boss_reach_delta(src, cell, null) > 0
		var color := RECOMMENDED if better else (Color(1, 1, 1, 0.55) if planning else mint)
		if better:
			_rounded(slot, Color(RECOMMENDED, 0.25), 10)
		_outline(slot, color, 10, 6 if better else 3)
		ci.draw_rect(Rect2(at - Vector2(10, 2), Vector2(20, 4)), color)
		ci.draw_rect(Rect2(at - Vector2(2, 10), Vector2(4, 20)), color)


func _draw_range(t: Tower) -> void:
	var color: Color = GameData.TEAM_COLORS[t.team]
	var at := t.center()
	if battle.has_boss_room and battle.setup_frozen() and _hover_desk.x >= 0:
		at = battle.cell_center(_hover_desk)
		color = RECOMMENDED if t.reaches_boss_from(_hover_desk) else UI.DANGER
	_disc(at, t.range_px, Color(color, 0.12))
	ci.draw_arc(at, t.range_px, 0, TAU, 64, Color(color, 0.8), 3, true)


func _employee(t: Tower) -> Texture2D:
	if not _uniforms.has(t.id):
		_uniforms[t.id] = UI.Style.sprite(t.data, _look[t.team])
	return _uniforms[t.id]


func _draw_tower(t: Tower) -> void:
	var c := battle.cell
	var base := Vector2(t.cell.x * c, t.cell.y * c)
	var center_x := base.x + c / 2
	var sprite := _employee(t)
	var team_color: Color = GameData.TEAM_COLORS[t.team]
	var grade_color := GameData.tower_color(t.data)
	var alpha := 0.35 if (_dragging and _press_tower == t) else 1.0
	# 부서색 받침은 칸에 고정하고 등급 고리와 별은 직원의 동작을 따라간다.
	var seat := Rect2(base, Vector2.ONE * c).grow(-c * 0.055)
	if _dense and battle.selected != t:
		_rounded(seat, Color(team_color, alpha), 10)
	else:
		_rounded(seat, Color(team_color.darkened(0.50), alpha), 11)
		_rounded(Rect2(seat.position + Vector2(2, 2), seat.size - Vector2(4, 8)), Color(team_color.lightened(0.28), alpha), 9)
		if not _desks.is_empty():
			_outline(seat, Color(Color(_desks[1]), alpha), 10, 5)
	var shade := 0.55 if t.stun_left > 0 else 1.0  # 통화 중이면 어둡게
	var progress := t.attack_progress()
	var lunge := _lunge(t)
	# 발판: 부서색 원판에 등급색 테두리. 등급이 높을수록 두껍고, 4등급부터는 바깥에 반짝이는 고리
	var foot := Vector2(center_x, base.y + c * 0.7) + lunge
	var ring := c * 0.34
	if not _dense or battle.selected == t:
		_ellipse(foot + Vector2(0, c * 0.03), ring + 3, FOOT_SQUASH, Color(0, 0, 0, 0.35 * alpha))
		_ellipse(foot, ring + 2, FOOT_SQUASH, Color(team_color.darkened(0.45), alpha))
		_ellipse_ring(foot, ring + 1, Color(0.08, 0.06, 0.12, alpha), 5 + t.grade)
	if t.grade >= GameData.MYTHIC_GRADE and not crowded:
		# 신화: 무지갯빛이 빙글빙글 도는 테두리와 은은한 후광
		var spin := Time.get_ticks_msec() / 600.0
		_ellipse(foot, ring + 12, FOOT_SQUASH, Color(1, 0.85, 0.95, 0.12 + 0.08 * sin(spin * 3.0)))
		for i in 12:
			var a := spin + i * TAU / 12
			_ellipse_ring(foot, ring + 1, Color(Color.from_hsv(fmod(i / 12.0 + spin * 0.2, 1.0), 0.7, 1.0), alpha), 6, a, a + TAU / 12 + 0.02, 4)
	else:
		_ellipse_ring(foot, ring + 1, Color(grade_color, alpha), 2 + t.grade * 0.6)
	if t.grade >= 4 and not crowded:
		var shine := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 220.0 + t.cell.x)
		_ellipse_ring(foot, ring + 4 + t.grade, Color(grade_color.lightened(0.3), (0.35 + 0.4 * shine) * alpha), 2.5)
	if t.buff_glow > 0:
		_ellipse_ring(foot, ring + 5, Color(UI.GOLD, 0.7), 3)
	# 직원: 발판 위에 선 SD 캐릭터. 배치 직후에는 통통 튀어나온다
	var size := c * 0.8 * (1.0 + 0.25 * t.spawn_anim)
	ci.draw_texture_rect(sprite, Rect2(foot.x - size / 2, foot.y + c * 0.06 - size, size, size), false, Color(shade, shade, shade, alpha))
	# 공격 모션은 오른쪽 위에 팀마다 다른 모양으로
	if progress >= 0 and (not crowded or battle.selected == t):
		_draw_attack_motion(t, Vector2(base.x + c * 0.8, base.y + c * 0.12), progress)


## 공격하는 동안 대상 쪽으로 살짝 몸을 내민다
func _lunge(t: Tower) -> Vector2:
	var progress := t.attack_progress()
	if progress >= 0 and t.target != null and not t.target.dead:
		return (t.target.pos - t.center()).normalized() * battle.cell * 0.07 * sin(progress * PI)
	return Vector2.ZERO


## 직원 위 표시 (통화 중, 등급 별, 선택 테두리)
func _draw_tower_hud(t: Tower) -> void:
	var c := battle.cell
	var base := Vector2(t.cell.x * c, t.cell.y * c)
	var center_x := base.x + c / 2
	var grade_color := GameData.tower_color(t.data)
	var alpha := 0.35 if (_dragging and _press_tower == t) else 1.0
	var lunge := _lunge(t)
	if t.stun_left > 0:
		_rounded(Rect2(center_x - c * 0.36, base.y + c * 0.04, c * 0.72, c * 0.24), Color(0, 0, 0, 0.65), 8)
		_text(Vector2(center_x, base.y + c * 0.16), "통화 중", 17, UI.WARN)
	# 등급 별: 발 아래 어두운 띠 위에 등급 수만큼
	var star_r := c * 0.075
	var gap := star_r * 2.1
	var row := Vector2(center_x, base.y + c * 0.86) + lunge
	var band_w := gap * t.grade + star_r * 0.6
	_rounded(Rect2(row - Vector2(band_w / 2, star_r * 1.35), Vector2(band_w, star_r * 2.7)), Color(0.08, 0.06, 0.12, 0.85 * alpha), int(star_r * 1.3))
	var stars := _star_strip(t.grade)
	var strip_size := stars.get_size() * (star_r / 15.0)
	ci.draw_texture_rect(stars, Rect2(row - strip_size * 0.5, strip_size), false, Color(grade_color.lightened(0.15), alpha))
	if battle.selected == t or (_dragging and _press_tower == t):
		_outline(Rect2(base, Vector2(c, c)).grow(-2), UI.TEXT, 12, 3)
	# 성과 압박은 쿨타임 감소가 실제로 적용된 직원의 현재 칸에만 표시한다.
	if t.cooldown_reduction > 0.0 and _fx_quality != Save.FX_OFF:
		ci.draw_texture_rect(BOOST_ICON, Rect2(base + Vector2(1, 1), Vector2.ONE * c * 0.34), false, Color(1, 1, 1, alpha))
	if t.locked:
		var lock_at := base + Vector2(c * 0.80, c * 0.52)
		_disc(lock_at, 13, UI.BG)
		ci.draw_texture_rect(LOCK_ICON, Rect2(lock_at - Vector2.ONE * 11, Vector2.ONE * 22), false)
	var goal: String = Save.user.get("mythic_goal", "")
	if goal != "" and not battle.finished:
		var recipe: Dictionary = GameData.MYTHICS[goal]
		if t.id == recipe.base or t.id in recipe.recipe:
			var mark := base + Vector2(c * 0.15, c * 0.16)
			_disc(mark, 11, UI.BG)
			_disc(mark, 8, UI.GOLD)
			_disc(mark, 5, UI.BG)
			_disc(mark, 2.5, UI.GOLD)
	if battle.has_boss_room and battle.setup_frozen() and not battle.finished:
		var badge := base + Vector2(c * 0.20, c * 0.52)
		var reaches := t.reaches_boss_from(t.cell)
		_disc(badge, 13, UI.BG)
		_text(badge, "O" if reaches else "X", 19, RECOMMENDED if reaches else Color("ff9084"))
	# 신화 각성 가능하면 머리 위 ! 표시
	if not battle.finished and _awaken_ready.has(t):
		var pulse := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 200.0 + t.cell.x)
		var bang := Rect2(center_x + c * 0.18, base.y - c * 0.02, c * 0.28, c * 0.28)
		_rounded(bang, Color(UI.GOLD, 0.85 + 0.15 * pulse), 10)
		_outline(bang.grow(1), Color(1, 1, 1, 0.55 + 0.35 * pulse), 10, 2)
		_text(bang.get_center(), "!", 20, Color(0.15, 0.1, 0.05))


## 별 띠는 등급별로 한 번만 만든다.
func _star_strip(grade: int) -> Texture2D:
	const SIZE := 32  # 별 이미지 한 변 (꼭짓점이 가장자리에서 1px 안쪽)
	if not _shapes.has("star_source"):
		var outer := SIZE / 2.0 - 1
		var points := PackedVector2Array()
		for i in 10:
			points.append(Vector2(SIZE, SIZE) / 2 + Vector2.from_angle(-PI / 2 + i * PI / 5) * (outer if i % 2 == 0 else outer * 0.45))
		# 픽셀마다 4x4 지점을 찍어 가장자리를 부드럽게
		_shapes["star_source"] = _white_image(SIZE, SIZE, func(p: Vector2) -> float:
			var hits := 0
			for sy in 4:
				for sx in 4:
					if Geometry2D.is_point_in_polygon(p + Vector2(sx - 1.5, sy - 1.5) / 4.0, points):
						hits += 1
			return hits / 16.0)
	if not _shapes.has(grade):
		var source: Image = _shapes["star_source"]
		var strip := Image.create_empty(SIZE * grade, SIZE, false, source.get_format())
		for i in grade:
			strip.blit_rect(source, Rect2i(0, 0, SIZE, SIZE), Vector2i(i * SIZE, 0))
		_shapes[grade] = ImageTexture.create_from_image(strip)
	return _shapes[grade]


func _star(at: Vector2, r: float, color: Color) -> void:
	var half := r * 32.0 / 30.0
	ci.draw_texture_rect(_star_strip(1), Rect2(at - Vector2(half, half), Vector2(half, half) * 2), false, color)


const FOOT_SQUASH := 0.38  # 발판 원을 위아래로 눌러 바닥에 놓인 것처럼 보이게


## 발판 테두리: 눌린 원의 둘레 (from~to 라디안 구간)를 일정한 굵기로 긋는다
func _ellipse_ring(center: Vector2, radius: float, color: Color, width: float, from := 0.0, to := TAU, segments := 32) -> void:
	if from == 0.0 and to == TAU:
		# 한 바퀴 고리는 반지름/굵기마다 이미지로 만들어 둔다
		var key := Vector2(snappedf(radius, 0.5), snappedf(width, 0.5))
		if not _shapes.has(key):
			var r: float = key.x
			var half_w: float = key.y / 2
			var w := ceili((r + half_w + 1.5) * 2)
			var h := ceili((r * FOOT_SQUASH + half_w + 1.5) * 2)
			var s2 := FOOT_SQUASH * FOOT_SQUASH
			_shapes[key] = _white_texture(w, h, func(p: Vector2) -> float:
				# 눌린 원 둘레까지의 거리 (기울기로 나눈 근사)
				var d := p - Vector2(w, h) / 2
				var g := sqrt(d.x * d.x + d.y * d.y / s2)
				if g < 0.001:
					return 0.0
				var grad := Vector2(d.x / g, d.y / (s2 * g)).length()
				return clampf(half_w - absf(g - r) / grad + 0.5, 0.0, 1.0))
		var tex: Texture2D = _shapes[key]
		ci.draw_texture_rect(tex, Rect2(center - tex.get_size() / 2, tex.get_size()), false, color)
		return
	# 신화의 도는 조각은 매번 계산한다
	var points := PackedVector2Array()
	for i in segments + 1:
		var a := lerpf(from, to, float(i) / segments)
		points.append(center + Vector2(cos(a) * radius, sin(a) * radius * FOOT_SQUASH))
	ci.draw_polyline(points, color, width, true)


## 개발팀: 코드 기호가 튀어나옴, 인사팀: 도장을 쾅, 영업팀: 서류가방 휘두르기
func _draw_attack_motion(t: Tower, at: Vector2, progress: float) -> void:
	var c := battle.cell
	var k := sin(progress * PI)  # 0 > 1 > 0
	var color: Color = GameData.TEAM_COLORS[t.team].lightened(0.35)
	var grow := 1.0 + 0.1 * (t.grade - 1)
	match t.team:
		"dv":
			_text(at + Vector2(0, -c * 0.12 * k), "</>", int(18 * grow * (0.7 + 0.3 * k)), Color(color, k))
		"hr":
			var drop := c * 0.14 * (1.0 - k)
			var disc := at + Vector2(0, -drop)
			_rounded(Rect2(disc + Vector2(-c * 0.05, -c * 0.2), Vector2(c * 0.1, c * 0.14)), Color(0.45, 0.3, 0.2, k), 4)
			_ellipse(disc, c * 0.11 * grow, 0.45, Color(0.85, 0.15, 0.15, k))
			if progress > 0.4:
				_ellipse(at + Vector2(0, c * 0.04), c * 0.14 * grow * k, 0.4, Color(0.9, 0.2, 0.2, 0.35 * k))
		_:
			var a := lerpf(-PI * 0.9, -PI * 0.1, progress)
			var hand := at + Vector2(-c * 0.15, c * 0.1)
			var tip := hand + Vector2(cos(a), sin(a)) * c * 0.28
			ci.draw_arc(hand, c * 0.28, -PI * 0.9, a, 12, Color(color, 0.5 * k), 4, true)
			_rounded(Rect2(tip - Vector2(c * 0.09, c * 0.07) * grow, Vector2(c * 0.18, c * 0.14) * grow), Color(0.55, 0.32, 0.18, k), 3)


func _draw_enemy(e: Enemy) -> void:
	var s := e.size
	var p := e.pos + Vector2(0, e.bob_offset())
	if not crowded or e.is_boss():
		_ellipse(e.pos + Vector2(0, s * 0.42), s * 0.56, 0.36, Color(0.03, 0.08, 0.16, 0.52))
	var mod := Color.WHITE
	if e.slow_left > 0:
		mod = mod.lerp(Color(0.5, 0.7, 1.0), 0.6)
	if e.stun_left > 0:
		mod = mod.darkened(0.4)
	if e.hit_flash > 0:
		mod = mod.lerp(Color(2, 2, 2), 0.5)
	# 보스방 보스가 버티는 동안 공격할 수 없는 적은 흐리게
	if battle.boss_blocking and not e.anchored:
		mod = Color(mod.darkened(0.3), 0.45)
	# 투명해진 빔프로젝터는 아른거리는 잔상만
	if e.is_cloaked():
		mod = Color(mod, 0.22 + 0.08 * sin(Time.get_ticks_msec() / 90.0))
	# 전화기는 벨이 울리기 직전에 부르르 떤다
	if e.type.has("ring") and e.ability_timer < 0.8 and e.stun_left <= 0:
		p.x += sin(Time.get_ticks_msec() / 18.0) * s * 0.05
	# 커피로 빨라졌거나 의자가 돌진 중이면 뒤로 바람 줄
	if e.haste_left > 0 or e.dash_left > 0:
		var col := Color(0.6, 0.38, 0.2, 0.55) if e.dash_left <= 0 else Color(1, 1, 1, 0.75)
		for i in 3:
			var y := p.y - s * 0.25 + i * s * 0.22
			var streak := s * (0.35 + 0.15 * sin(Time.get_ticks_msec() / 70.0 + i))
			ci.draw_line(Vector2(p.x - s * 0.55, y), Vector2(p.x - s * 0.55 - streak, y), col, 3, true)
	var h := s * _enemy_tex.get_height() / _enemy_tex.get_width()
	# 맞으면 납작하게 눌렸다가 돌아온다
	var squash := e.hit_flash / 0.12
	var sw := s * (1.0 + 0.12 * squash)
	var sh := h * (1.0 - 0.12 * squash)
	_draw_enemy_body(e.type_id, Rect2(p.x - sw / 2, p.y + h / 2 - sh, sw, sh), mod, e)


## 적 위 표시 (기절 별, 보스 고리, 약점, 체력바, 보호막)
func _draw_enemy_hud(e: Enemy) -> void:
	var s := e.size
	var p := e.pos + Vector2(0, e.bob_offset())
	var h := s * _enemy_tex.get_height() / _enemy_tex.get_width()
	if e.stun_left > 0:
		var t := Time.get_ticks_msec() / 200.0
		for i in 3:
			var a := t + i * TAU / 3
			_disc(p + Vector2(cos(a) * s * 0.35, -s * 0.55 + sin(a) * s * 0.1), s * 0.07, UI.GOLD)
	var ring_center := e.pos if e.anchored else p
	if e.type_id == "boss_chairman":
		for i in 3:
			var start := -PI / 2.0 + i * TAU / 3.0
			ci.draw_arc(ring_center, s * Enemy.BOSS_RING_FACTOR, start + 0.06, start + TAU / 3.0 - 0.06, 16,
					CHAIR_COLORS[i] if i + 1 == e.phase else Color(UI.OUTLINE, 0.45), 4, true)
	elif e.is_boss():
		ci.draw_arc(ring_center, s * Enemy.BOSS_RING_FACTOR, 0, TAU, 40, Color(UI.DANGER, 0.7), 3, true)
	# 체력바
	var bar_w := maxf(s * 0.9, battle.cell * 0.5)
	var bar := Rect2(clampf(p.x - bar_w / 2, 2, map_size - bar_w - 2), maxf(3, p.y - h / 2 - 12), bar_w, 8)
	var hp := e.hp_ratio()
	if crowded and not e.is_boss() and e.shield <= 0 and absf(e.pdef - e.mdef) < WEAK_GAP:
		if _dense and hp >= 1.0:
			return
		ci.draw_rect(bar.grow(1), Color(0, 0, 0, 0.7))
		ci.draw_rect(Rect2(bar.position, Vector2(bar_w * hp, 8)), UI.SUCCESS if hp > 0.5 else UI.DANGER)
		return
	_rounded(bar.grow(1), Color(0, 0, 0, 0.7), 4)
	# 물리/마법 방어 차이가 크면 체력바 왼쪽에 잘 들어가는 피해 종류를 데미지 숫자와 같은 색으로 표시
	var gap := e.pdef - e.mdef
	if absf(gap) >= WEAK_GAP:
		var weak_magic := gap > 0
		var at := Vector2(bar.position.x - 12, bar.get_center().y)
		_disc(at, 11, Color(0, 0, 0, 0.7))
		_disc(at, 9, DMG_MAGIC if weak_magic else DMG_PHYSICAL)
		var letter := "마" if weak_magic else "물"
		var lw := _font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		ci.draw_string(_font, at + Vector2(-lw / 2, 5), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.08, 0.1, 0.15))
	if e.hp_trail > hp:
		_rounded(Rect2(bar.position, Vector2(bar.size.x * e.hp_trail, bar.size.y)), Color(1, 1, 1, 0.75), 3)
	if hp > 0:
		var fill := UI.WARN if e.is_boss() else (UI.SUCCESS if hp > 0.5 else UI.DANGER)
		_rounded(Rect2(bar.position, Vector2(bar.size.x * hp, bar.size.y)), fill, 3)
	if e.type_id == "boss_chairman":
		for threshold in [1, 2]:
			ci.draw_rect(Rect2(bar.position + Vector2(bar_w * threshold / 3.0 - 1, 0), Vector2(2, 8)), UI.OUTLINE)
	# 보호막은 체력바 바로 위에 하늘색 띠로
	if e.shield > 0:
		var sbar := Rect2(bar.position - Vector2(0, 6), Vector2(bar.size.x * e.shield_ratio(), 4))
		_rounded(sbar.grow(1), Color(0, 0, 0, 0.6), 3)
		_rounded(sbar, SHIELD, 2)


const SHIELD := Color("7fdcff")
const WEAK_GAP := 20.0  # 물리/마법 방어 차이가 이 이상이면 약점 표시
## 그림이 있는 적 (프린터 계열). 나머지는 도형으로 그린다
const SPRITE_ENEMIES := ["printer", "fax", "copier", "server", "boss"]


func _uses_enemy_sprite(type_id: String) -> bool:
	return type_id in SPRITE_ENEMIES or type_id.begins_with("boss_")


## 다음 보스 실루엣 (보스방이 비어 있을 때만)
func _draw_boss_preview() -> void:
	var type_id := battle.preview_boss_type()
	if type_id == "":
		return
	var def: Dictionary = StageDefs.ENEMIES[type_id]
	var s := battle.cell * Enemy.SIZE_FACTOR * float(def.scale)
	var h := s * _enemy_tex.get_height() / _enemy_tex.get_width()
	var p := battle.boss_room
	var pulse := 0.45 + 0.08 * sin(Time.get_ticks_msec() / 420.0)
	var r := Rect2(p.x - s / 2, p.y + h / 2 - h, s, h)
	_ellipse(p + Vector2(0, s * 0.42), s * 0.45, 0.3, Color(0, 0, 0, 0.35))
	# 검은 실루엣 + 빨간 외곽으로 '다음 보스' 힌트
	_draw_enemy_body(type_id, r, Color(0, 0, 0, pulse))
	ci.draw_arc(p, s * Enemy.BOSS_RING_FACTOR, 0, TAU, 36, Color(UI.DANGER, 0.35 + pulse * 0.4), 2.5, true)
	_text(p + Vector2(0, h * 0.55), "다음 보스", int(battle.cell * 0.22), Color(1, 0.75, 0.75, 0.85))


## 의장 전용 왕관과 바이저. 보석의 색으로도 현재 단계를 구분한다.
func _draw_chairman(r: Rect2, gem: Color) -> void:
	var w := r.size.x
	var origin := r.position + r.size * Vector2(0.52, 0.04)
	var crown := PackedVector2Array()
	for point in [Vector2(-0.26, 0.02), Vector2(-0.1, 0.14), Vector2(0, -0.03),
			Vector2(0.1, 0.14), Vector2(0.26, 0.02), Vector2(0.2, 0.29), Vector2(-0.2, 0.29)]:
		crown.append(origin + w * point)
	ci.draw_colored_polygon(crown, UI.GOLD)
	crown.append(crown[0])
	ci.draw_polyline(crown, UI.OUTLINE, w * 0.034, true)
	for i in [0, 2, 4]:
		_disc(crown[i], w * 0.045, UI.OUTLINE)
		_disc(crown[i], w * 0.026, Color("fff1aa"))
	var center := origin + Vector2(0, w * 0.195)
	_disc(center, w * 0.07, UI.OUTLINE)
	_disc(center, w * 0.045, gem)
	var eyes := r.position + r.size * Vector2(0.415, 0.49)
	_rounded(Rect2(eyes - w * Vector2(0.265, 0.09), w * Vector2(0.53, 0.18)), UI.OUTLINE, 6)
	for side in [-1, 1]:
		ci.draw_line(eyes + w * Vector2(side * 0.19, -0.033), eyes + w * Vector2(side * 0.04, 0.031), gem, w * 0.052, true)


## r 은 몸통이 들어갈 칸 (아래쪽이 바닥). e 가 null 이면 잔상처럼 몸통만 그린다
func _draw_enemy_body(type_id: String, r: Rect2, mod: Color, e: Enemy = null) -> void:
	if _uses_enemy_sprite(type_id):
		var shade: Color = StageDefs.ENEMIES[type_id].tint
		if type_id == "boss_chairman" and e != null:
			shade = CHAIR_COLORS[e.phase - 1]
		ci.draw_texture_rect(_enemy_tex, r, false, shade * mod)
		if type_id == "boss_chairman" and e != null:
			_draw_chairman(r, shade)
		return
	var w := r.size.x
	var hh := r.size.y
	var cx := r.get_center().x
	var foot := r.end.y
	var now := Time.get_ticks_msec()
	match type_id:
		"parcel", "parcel_mini":
			var box := Rect2(r.position.x + w * 0.08, foot - hh * 0.78, w * 0.84, hh * 0.78)
			_rounded(box, Color("b07a45") * mod, 5)
			_rounded(Rect2(box.position, Vector2(box.size.x, box.size.y * 0.24)), Color("c9915a") * mod, 5)
			ci.draw_rect(Rect2(cx - w * 0.07, box.position.y, w * 0.14, box.size.y), Color("e8d3a8") * mod)
			ci.draw_rect(Rect2(box.position.x + box.size.x * 0.62, box.end.y - box.size.y * 0.36, box.size.x * 0.26, box.size.y * 0.2), Color(1, 1, 1, 0.9) * mod)
			_outline(box, Color(0.3, 0.18, 0.08, 0.8) * mod, 5, 2)
		"water":
			# 위: 물통, 아래: 본체와 꼭지 두 개
			var bottle := Rect2(cx - w * 0.26, r.position.y + hh * 0.02, w * 0.52, hh * 0.42)
			_rounded(bottle, Color(0.65, 0.85, 1, 0.75) * mod, 10)
			var level := 0.35 + 0.1 * sin(now / 300.0)
			_rounded(Rect2(bottle.position.x, bottle.position.y + bottle.size.y * level, bottle.size.x, bottle.size.y * (1.0 - level)), Color(0.3, 0.6, 1, 0.85) * mod, 10)
			ci.draw_rect(Rect2(cx - w * 0.1, bottle.end.y, w * 0.2, hh * 0.05), Color(0.55, 0.75, 0.95) * mod)
			var body := Rect2(cx - w * 0.38, foot - hh * 0.52, w * 0.76, hh * 0.52)
			_rounded(body, Color(0.93, 0.95, 0.98) * mod, 6)
			_rounded(Rect2(body.position.x + w * 0.12, body.position.y + hh * 0.08, w * 0.12, hh * 0.1), Color(0.3, 0.55, 1) * mod, 3)
			_rounded(Rect2(body.end.x - w * 0.24, body.position.y + hh * 0.08, w * 0.12, hh * 0.1), Color(1, 0.35, 0.3) * mod, 3)
			_rounded(Rect2(body.position.x + w * 0.1, body.end.y - hh * 0.16, body.size.x - w * 0.2, hh * 0.08), Color(0.35, 0.38, 0.45) * mod, 3)
			_outline(body, Color(0.4, 0.45, 0.55, 0.8) * mod, 6, 2)
			if e != null and e.ability_flash > 0:
				_disc(r.get_center(), w * 0.65, Color(UI.SUCCESS, 0.25 * e.ability_flash / 0.6))
		"vacuum":
			var center := Vector2(cx, foot - hh * 0.3)
			_ellipse(center + Vector2(0, hh * 0.08), w * 0.5, 0.42, Color(0.18, 0.19, 0.23) * mod)
			_ellipse(center, w * 0.5, 0.42, Color(0.38, 0.4, 0.47) * mod)
			_ellipse(center + Vector2(0, -hh * 0.02), w * 0.36, 0.42, Color(0.55, 0.58, 0.66) * mod)
			var blink := 1.0 if (now / 250) % 2 == 0 else 0.35
			_disc(center + Vector2(0, -hh * 0.05), w * 0.06, Color(0.3, 1, 0.9, blink) * mod)
			# 앞쪽 솔이 빙글빙글 돈다
			var brush := center + Vector2(-w * 0.38, hh * 0.1)
			for i in 3:
				var a := now / 60.0 + i * TAU / 3
				ci.draw_line(brush, brush + Vector2(cos(a), sin(a) * 0.45) * w * 0.2, Color(0.9, 0.9, 0.95) * mod, 2, true)
		"laptop":
			var screen := Rect2(cx - w * 0.36, r.position.y + hh * 0.08, w * 0.72, hh * 0.56)
			_rounded(screen, Color(0.2, 0.22, 0.27) * mod, 5)
			var inner := screen.grow(-w * 0.05)
			_rounded(inner, Color(0.25, 0.55, 0.9) * mod, 3)
			for i in 3:  # 화면 속 엑셀 줄
				var y := inner.position.y + inner.size.y * (0.25 + i * 0.25)
				ci.draw_line(Vector2(inner.position.x + 4, y), Vector2(inner.end.x - 4 - i * 6, y), Color(1, 1, 1, 0.55) * mod, 2)
			ci.draw_colored_polygon(PackedVector2Array([
				Vector2(screen.position.x, screen.end.y), Vector2(screen.end.x, screen.end.y),
				Vector2(cx + w * 0.48, foot - hh * 0.06), Vector2(cx - w * 0.48, foot - hh * 0.06)]), Color(0.75, 0.78, 0.83) * mod)
			ci.draw_rect(Rect2(cx - w * 0.48, foot - hh * 0.08, w * 0.96, hh * 0.08), Color(0.55, 0.58, 0.64) * mod)
			if e != null and e.shield > 0:
				var a := e.shield_ratio()
				var radius := w * 0.68 * (0.92 + 0.08 * sin(now / 200.0))
				_disc(r.get_center(), radius, Color(SHIELD, 0.16 * a))
				ci.draw_arc(r.get_center(), radius, 0, TAU, 32, Color(SHIELD, 0.7 * a), 2.5, true)
		"phone":
			var ringing := e != null and e.ability_flash > 0
			ci.draw_colored_polygon(PackedVector2Array([
				Vector2(cx - w * 0.3, foot - hh * 0.62), Vector2(cx + w * 0.3, foot - hh * 0.62),
				Vector2(cx + w * 0.44, foot), Vector2(cx - w * 0.44, foot)]), Color(0.82, 0.3, 0.26) * mod)
			for row in 3:
				for col in 3:
					var k := Vector2(cx + (col - 1) * w * 0.15, foot - hh * (0.42 - row * 0.12))
					ci.draw_rect(Rect2(k - Vector2(w, hh) * 0.045, Vector2(w, hh) * 0.09), Color(1, 0.92, 0.85) * mod)
			# 수화기: 울리면 들썩인다
			var lift := hh * 0.12 * absf(sin(now / 40.0)) if ringing else 0.0
			var hs := Rect2(cx - w * 0.46, foot - hh * 0.82 - lift, w * 0.92, hh * 0.18)
			var handset := Color(0.62, 0.2, 0.18) * mod
			_rounded(hs, handset, 8)
			_rounded(Rect2(hs.position.x, hs.position.y - hh * 0.04, w * 0.24, hh * 0.24), handset, 8)
			_rounded(Rect2(hs.end.x - w * 0.24, hs.position.y - hh * 0.04, w * 0.24, hh * 0.24), handset, 8)
			if ringing:
				var t := 1.0 - e.ability_flash / 0.6
				for side in [-1.0, 1.0]:
					var from := -PI / 4 if side > 0 else PI * 0.75
					for i in 2:
						ci.draw_arc(r.get_center() + Vector2(side * w * 0.3, -hh * 0.2), w * (0.35 + i * 0.18 + t * 0.2),
								from, from + PI / 2, 8, Color(UI.WARN, 1.0 - t), 3, true)
		"stapler":
			var body := Rect2(cx - w * 0.38, foot - hh * 0.72, w * 0.76, hh * 0.55)
			_rounded(body, Color(0.7, 0.28, 0.28) * mod, 6)
			_rounded(Rect2(cx - w * 0.34, foot - hh * 0.88, w * 0.68, hh * 0.22), Color(0.55, 0.2, 0.2) * mod, 5)
			ci.draw_rect(Rect2(cx - w * 0.08, foot - hh * 0.55, w * 0.16, hh * 0.28), Color(0.85, 0.85, 0.9) * mod)
			if e != null and e.ability_flash > 0:
				_disc(r.get_center(), w * 0.55, Color(1, 0.4, 0.35, 0.3 * e.ability_flash / 0.6))
		"coffee":
			# 갈색 본체 + 검은 머리 + 컵 + 김
			var body := Rect2(cx - w * 0.36, foot - hh * 0.8, w * 0.72, hh * 0.8)
			_rounded(body.grow(2), INK * mod, 8)
			_rounded(body, Color("8a5a3a") * mod, 7)
			_rounded(Rect2(body.position, Vector2(body.size.x, hh * 0.24)), Color("3a2a22") * mod, 7)
			_rounded(Rect2(cx - w * 0.2, foot - hh * 0.46, w * 0.4, hh * 0.24), Color("2a1d17") * mod, 4)
			var cup := Rect2(cx - w * 0.11, foot - hh * 0.36, w * 0.22, hh * 0.2)
			_rounded(cup, Color(1, 1, 1) * mod, 4)
			_disc(Vector2(body.end.x - w * 0.12, body.position.y + hh * 0.12), w * 0.05, Color(1, 0.35, 0.3) * mod)
			for i in 2:
				var t := fmod(now / 700.0 + i * 0.5, 1.0)
				_disc(Vector2(cx + sin(t * TAU + i) * w * 0.06, cup.position.y - hh * (0.1 + t * 0.35)), w * (0.06 + t * 0.05), Color(1, 1, 1, 0.6 * (1.0 - t)) * mod)
			if e != null and e.ability_flash > 0:
				_disc(r.get_center(), w * 0.7, Color(0.6, 0.38, 0.2, 0.25 * e.ability_flash / 0.6))
		"shredder":
			# 회색 통 + 위 칼날 틈 + 아래로 삐져나온 종이 조각
			var body := Rect2(cx - w * 0.38, foot - hh * 0.72, w * 0.76, hh * 0.72)
			_rounded(body.grow(2), INK * mod, 7)
			_rounded(body, Color("9aa0ab") * mod, 6)
			var lid := Rect2(cx - w * 0.42, foot - hh * 0.86, w * 0.84, hh * 0.18)
			_rounded(lid.grow(2), INK * mod, 6)
			_rounded(lid, Color("5d6370") * mod, 5)
			ci.draw_rect(Rect2(cx - w * 0.28, lid.position.y + lid.size.y * 0.4, w * 0.56, hh * 0.04), Color(0.1, 0.1, 0.12) * mod)
			for i in 4:
				var x := cx - w * 0.24 + i * w * 0.16
				var wob := sin(now / 150.0 + i) * hh * 0.03
				ci.draw_rect(Rect2(x, foot - hh * 0.5 + wob, w * 0.07, hh * 0.3), Color(1, 1, 1, 0.95) * mod)
			_disc(Vector2(body.end.x - w * 0.12, body.position.y + hh * 0.12), w * 0.045, Color(0.3, 1, 0.5) * mod)
		"projector":
			# 하얀 상자 + 큰 렌즈 + 앞으로 퍼지는 빛
			var body := Rect2(cx - w * 0.42, foot - hh * 0.5, w * 0.84, hh * 0.42)
			if e == null or not e.is_cloaked():
				var lens_at := Vector2(body.position.x + w * 0.2, body.get_center().y)
				ci.draw_colored_polygon(PackedVector2Array([lens_at, lens_at + Vector2(-w * 0.55, -hh * 0.35), lens_at + Vector2(-w * 0.55, hh * 0.35)]),
						Color(1, 1, 0.75, 0.25) * mod)
			_rounded(body.grow(2), INK * mod, 8)
			_rounded(body, Color(0.95, 0.96, 1) * mod, 7)
			_disc(Vector2(body.position.x + w * 0.24, body.get_center().y), w * 0.16, INK * mod)
			_disc(Vector2(body.position.x + w * 0.24, body.get_center().y), w * 0.12, Color(0.35, 0.6, 1) * mod)
			_disc(Vector2(body.position.x + w * 0.2, body.get_center().y - hh * 0.04), w * 0.04, Color(1, 1, 1, 0.9) * mod)
			for i in 3:
				ci.draw_rect(Rect2(body.end.x - w * 0.34 + i * w * 0.09, body.position.y + hh * 0.1, w * 0.05, hh * 0.2), Color(0.6, 0.62, 0.7) * mod)
			ci.draw_rect(Rect2(cx - w * 0.3, body.end.y, w * 0.08, hh * 0.08), INK * mod)
			ci.draw_rect(Rect2(cx + w * 0.22, body.end.y, w * 0.08, hh * 0.08), INK * mod)
		"chair":
			# 등받이 + 방석 + 기둥 + 빙글 도는 바퀴
			var back := Rect2(cx - w * 0.3, foot - hh * 0.98, w * 0.6, hh * 0.46)
			_rounded(back.grow(2), INK * mod, 12)
			_rounded(back, Color("3b4256") * mod, 11)
			_rounded(Rect2(back.position + Vector2(w * 0.08, hh * 0.06), Vector2(back.size.x - w * 0.16, hh * 0.08)), Color(1, 1, 1, 0.2) * mod, 4)
			var seat := Rect2(cx - w * 0.38, foot - hh * 0.5, w * 0.76, hh * 0.16)
			_rounded(seat.grow(2), INK * mod, 8)
			_rounded(seat, Color("4a5268") * mod, 7)
			ci.draw_rect(Rect2(cx - w * 0.05, seat.end.y, w * 0.1, hh * 0.18), Color(0.55, 0.58, 0.65) * mod)
			var spin := now / (40.0 if (e != null and e.dash_left > 0) else 160.0)
			for i in 3:
				var a := spin + i * TAU / 3
				var wheel := Vector2(cx + cos(a) * w * 0.3, foot - hh * 0.08 + sin(a) * hh * 0.04)
				_disc(wheel, w * 0.08, INK * mod)
				_disc(wheel, w * 0.05, Color(0.4, 0.42, 0.5) * mod)
		"plant":
			# 주황 화분 + 동글한 잎 + 회복할 때 반짝이는 초록 십자
			var pot := Rect2(cx - w * 0.3, foot - hh * 0.4, w * 0.6, hh * 0.4)
			_rounded(pot.grow(2), INK * mod, 7)
			_rounded(pot, Color("e07a45") * mod, 6)
			_rounded(Rect2(pot.position.x - w * 0.04, pot.position.y, pot.size.x + w * 0.08, hh * 0.1), Color("f09a62") * mod, 4)
			var sway := sin(now / 400.0) * w * 0.03
			for leaf in [[Vector2(-0.2, -0.55), 0.17], [Vector2(0.2, -0.6), 0.17], [Vector2(0, -0.78), 0.2], [Vector2(-0.08, -0.45), 0.14], [Vector2(0.12, -0.42), 0.13]]:
				var at := Vector2(cx + leaf[0].x * w + sway, foot + leaf[0].y * hh)
				_disc(at, w * leaf[1] + 2, INK * mod)
			for leaf in [[Vector2(-0.2, -0.55), 0.17], [Vector2(0.2, -0.6), 0.17], [Vector2(0, -0.78), 0.2], [Vector2(-0.08, -0.45), 0.14], [Vector2(0.12, -0.42), 0.13]]:
				var at := Vector2(cx + leaf[0].x * w + sway, foot + leaf[0].y * hh)
				_disc(at, w * leaf[1], Color("4fc45a") * mod)
				_disc(at - Vector2(w * 0.04, w * 0.04), w * leaf[1] * 0.35, Color(1, 1, 1, 0.3) * mod)
			if e != null and e.hp < e.max_hp:
				var t := fmod(now / 600.0, 1.0)
				var plus := Vector2(cx + w * 0.3, foot - hh * (0.7 + t * 0.3))
				var c := Color(0.4, 1, 0.5, 1.0 - t)
				ci.draw_rect(Rect2(plus - Vector2(w * 0.08, w * 0.025), Vector2(w * 0.16, w * 0.05)), c)
				ci.draw_rect(Rect2(plus - Vector2(w * 0.025, w * 0.08), Vector2(w * 0.05, w * 0.16)), c)
		"safe":
			# 두꺼운 금고 + 금색 다이얼 + 반짝이는 코인
			var body := Rect2(cx - w * 0.42, foot - hh * 0.86, w * 0.84, hh * 0.86)
			_rounded(body.grow(3), INK * mod, 9)
			_rounded(body, Color("5b6070") * mod, 8)
			_rounded(body.grow(-w * 0.08), Color("6e7486") * mod, 6)
			var dial := Vector2(cx, body.get_center().y)
			_disc(dial, w * 0.2, INK * mod)
			_disc(dial, w * 0.17, Color("ffd23f") * mod)
			var a := now / 500.0
			ci.draw_line(dial, dial + Vector2(cos(a), sin(a)) * w * 0.14, INK * mod, 3, true)
			ci.draw_rect(Rect2(body.end.x - w * 0.16, dial.y - hh * 0.12, w * 0.06, hh * 0.24), Color("ffd23f") * mod)
			var tw := 0.5 + 0.5 * sin(now / 200.0)
			_star(Vector2(body.position.x + w * 0.12, body.position.y + hh * 0.08), w * 0.1 * tw, Color(1, 0.95, 0.6, tw) * mod)


const INK := Color("141a3d")  # 적 그림 외곽선 (UI.OUTLINE 과 같은 색)


func _draw_projectile(p: Dictionary) -> void:
	var s: float = p.size
	var r := Rect2(p.pos - Vector2(s, s) / 2, Vector2(s, s))
	if crowded:
		if p.sheet != null:
			var texture := tex(p.sheet)
			ci.draw_texture_rect_region(texture, r, _frame_rect(_frame_count(p.sheet) / 2, texture))
		elif p.team == "sl":
			ci.draw_texture_rect(_bolt_tex, r, false)
		else:
			_disc(p.pos, s * 0.35, Color("8ceeff") if p.team == "dv" else Color("ff6868"))
		return
	# 날아온 방향으로 꼬리를 그린다
	var dir: Vector2 = p.dir
	var side := Vector2(-dir.y, dir.x) * s * 0.22
	var tail: Vector2 = p.pos - dir * s * 1.6
	var trail_color := Color(0.7, 0.85, 1, 0.5)
	if p.sheet == null:
		trail_color = {"dv": Color(0.4, 0.85, 1, 0.45), "hr": Color(1, 0.5, 0.5, 0.45)}.get(p.team, Color(1, 0.95, 0.7, 0.55))
	ci.draw_colored_polygon(PackedVector2Array([p.pos + side, p.pos - side, tail]),
			trail_color)
	if p.sheet == null:
		var grow: float = 1.0 + 0.15 * (p.grade - 1)
		match p.team:
			"dv":  # 빛나는 코드 조각과 뒤에 흩날리는 픽셀
				for i in 3:
					var q: Vector2 = p.pos - dir * s * (0.5 + i * 0.45) + side * sin(p.age * 30.0 + i) * 0.8
					var qs := s * 0.22 * (1.0 - i * 0.25)
					ci.draw_rect(Rect2(q - Vector2(qs, qs) / 2, Vector2(qs, qs)), Color(0.45, 1, 0.85, 0.8 - i * 0.22))
				_disc(p.pos, s * 0.42 * grow, Color(0.3, 0.75, 1, 0.35))
				_disc(p.pos, s * 0.22 * grow, Color(0.85, 0.97, 1))
			"hr":  # 빙글빙글 도는 결재 도장
				_disc(p.pos, s * 0.36 * grow, Color(0.85, 0.15, 0.15))
				ci.draw_arc(p.pos, s * 0.25 * grow, p.age * 14.0, p.age * 14.0 + PI * 1.5, 10, Color(1, 0.85, 0.85), 2.5, true)
			_:
				ci.draw_texture_rect(_bolt_tex, r, false)
	else:
		var sheet := tex(p.sheet)
		ci.draw_texture_rect_region(sheet, r, _frame_rect(_frame_count(p.sheet) / 2, sheet))


func _draw_effect(fx: Dictionary) -> void:
	var sheet := tex(fx.sheet)
	var count := mini(EFFECT_MAX_FRAMES, _frame_count(fx.sheet))
	var index := int(fx.age * EFFECT_FPS) % count
	var s: float = fx.size
	var alpha := clampf((fx.life - fx.age) / 0.2, 0.0, 1.0)  # 끝날 때 살짝 사라지게
	ci.draw_texture_rect_region(sheet, Rect2(fx.pos - Vector2(s, s) / 2, Vector2(s, s)), _frame_rect(index, sheet), Color(1, 1, 1, alpha * _effect_alpha))


# ------------------------------------------------------------------ 연출 (파티클, 데미지 숫자, 화면 흔들림)

const MAX_FX := 400
const MAX_FX_MIN := 80
# 최소화에서 건너뛰는 무거운 장식 파티클 (데미지 글자/슬래시/빔 등은 유지)
const FX_MIN_SKIP := {
	"flash": true, "glyph": true, "paper": true, "coin": true, "heart": true,
	"card": true, "pixel": true, "ray": true, "zone": true, "ghost": true,
}
const DMG_PHYSICAL := Color("ffcf7a")
const DMG_MAGIC := Color("8fc8ff")


## 설정 변경 시 호출 (메인/인게임). 끄기로 바꾸면 이미 떠 있는 이펙트도 즉시 비운다.
func apply_effect_settings() -> void:
	_effect_alpha = Save.effect_alpha()
	_fx_quality = Save.effect_quality()
	if _dense and _fx_quality == Save.FX_ON:
		_fx_quality = Save.FX_MIN
	if _fx_quality == Save.FX_OFF:
		_fx.clear()
		_dmg.clear()
		_damage_cells.clear()
		_damage_clock = 0.0
		_shake = 0.0
		_red_flash = 0.0
		position = Vector2.ZERO
		if battle:
			battle.effects.clear()
	elif _fx_quality == Save.FX_MIN and _fx.size() > MAX_FX_MIN:
		_fx = _fx.slice(_fx.size() - MAX_FX_MIN)


func _fx_cap() -> int:
	if _fx_quality == Save.FX_MIN:
		return MAX_FX_MIN
	return 120 if crowded else MAX_FX


func _add_fx(kind: String, pos: Vector2, life: float, size: float, color: Color, vel := Vector2.ZERO, rot := 0.0, spin := 0.0, text := "") -> Dictionary:
	if _fx_quality == Save.FX_OFF:
		return {}
	if crowded and kind == "ring" and size < battle.cell:
		return {}
	if (_fx_quality == Save.FX_MIN or (crowded and kind != "zone")) and FX_MIN_SKIP.has(kind):
		return {}
	var cap := _fx_cap()
	if _fx.size() >= cap:
		if _fx.size() > cap:
			_fx = _fx.slice(1 - cap)
		else:
			_fx.pop_front()
	var fx := {"kind": kind, "pos": pos, "vel": vel, "age": 0.0, "life": life, "size": size,
			"color": color, "rot": rot, "spin": spin, "text": text}
	_fx.append(fx)
	return fx


func _burst(kind: String, at: Vector2, count: int, speed: float, life: float, size: float, color: Color) -> void:
	if _fx_quality == Save.FX_OFF:
		return
	if crowded and FX_MIN_SKIP.has(kind):
		return
	if _fx_quality == Save.FX_MIN or crowded:
		count = maxi(1, int(ceil(float(count) / 3.0)))
	for i in count:
		var a := randf() * TAU
		var v := Vector2(cos(a), sin(a)) * speed * randf_range(0.4, 1.0)
		_add_fx(kind, at, life * randf_range(0.7, 1.0), size * randf_range(0.7, 1.2), color, v, randf() * TAU, randf_range(-12, 12))


func _shake_screen(amount: float) -> void:
	if _fx_quality != Save.FX_ON:
		return
	_shake = maxf(_shake, amount)


func _on_enemy_spawned(e: Enemy) -> void:
	if skip_fx:
		return
	if e.is_boss():
		Audio.boss()
		_shake_screen(0.8)
		_red_flash = 0.6
		_add_fx("ring", e.pos, 0.8, battle.cell * 1.6, UI.DANGER)


func _on_enemy_damaged(e: Enemy, amount: float, magic_share: float) -> void:
	if skip_fx or _fx_quality == Save.FX_OFF:
		return
	if crowded and not e.is_boss():
		var tile := battle.cell_at(e.pos)
		var sums: Vector2 = _damage_cells.get(tile, Vector2.ZERO)
		_damage_cells[tile] = sums + Vector2(amount, amount * magic_share)
		return
	var entry: Array = _dmg.get(e, [0.0, 0.0, 0.0])
	entry[0] += amount
	entry[1] += amount * magic_share
	_dmg[e] = entry


func _on_enemy_died(e: Enemy) -> void:
	if skip_fx:
		return
	_flush_damage(e)
	var c := battle.cell
	# 사무기기가 터지며 종이가 흩날린다
	_burst("paper", e.pos, 10 if e.is_boss() else 6, c * 3.2, 0.9, c * 0.19, Color(0.96, 0.98, 1.0))
	_burst("spark", e.pos, 8, c * 2.4, 0.35, c * 0.09, e.type.tint.lerp(UI.GOLD, 0.5))
	_add_fx("ring", e.pos, 0.35, e.size * 0.9, Color(1, 1, 1, 0.9))
	_add_fx("ghost", e.pos, 0.22, e.size, Color.WHITE, Vector2.ZERO, 0.0, 0.0, e.type_id)
	if e.is_boss():
		_shake_screen(1.0)
		_burst("spark", e.pos, 24, c * 4.5, 0.7, c * 0.14, UI.GOLD)
	elif e.type.get("bonus", false):
		# 금고가 열리며 코인이 쏟아진다
		_burst("coin", e.pos, 14, c * 3.5, 0.9, c * 0.16, UI.GOLD)
		_burst("spark", e.pos, 16, c * 3.5, 0.6, c * 0.12, UI.GOLD)


func _on_enemy_escaped(e: Enemy) -> void:
	if skip_fx:
		return
	_dmg.erase(e)
	if e.type.get("bonus", false):
		return  # 금고는 놓쳐도 목숨이 줄지 않으니 경고 연출 없이
	_shake_screen(1.0 if e.is_boss() else 0.55)
	_red_flash = 1.0
	_add_fx("ring", e.pos, 0.5, battle.cell * 1.2, UI.DANGER)


func _on_enemy_ability(e: Enemy) -> void:
	if skip_fx:
		return
	var c := battle.cell
	var radius: float = e.type.get("radius", 0.0) * c
	if e.type.has("haste"):
		_add_fx("ring", e.pos, 0.6, radius, Color(0.75, 0.5, 0.3))
		_add_fx("text", e.pos + Vector2(0, -e.size * 0.8), 0.8, 22, Color("ffcf9a"), Vector2(0, -c * 0.5), 0, 0, "카페인!")
	elif e.type.has("cloak"):
		_burst("spark", e.pos, 6, c * 1.6, 0.4, c * 0.08, Color(1, 1, 0.8))
		_add_fx("text", e.pos + Vector2(0, -e.size * 0.8), 0.7, 20, UI.MUTED, Vector2(0, -c * 0.4), 0, 0, "화면 꺼짐")
	elif e.type.has("heal"):
		_add_fx("ring", e.pos, 0.6, radius, UI.SUCCESS)
		for other: Enemy in battle.enemies:
			if other.pos.distance_to(e.pos) <= radius:
				_add_fx("text", other.pos + Vector2(0, -other.size * 0.5), 0.6, 24, UI.SUCCESS, Vector2(0, -c * 0.8), 0, 0, "+")
	elif e.type.has("ring"):
		_add_fx("ring", e.pos, 0.5, radius, UI.WARN)
		_add_fx("text", e.pos + Vector2(0, -e.size * 0.8), 0.8, 22, UI.WARN, Vector2(0, -c * 0.5), 0, 0, "따르릉!")
		for t: Tower in battle.towers:
			if t.stun_left > 0 and t.center().distance_to(e.pos) <= radius:
				_add_fx("ring", t.center(), 0.35, c * 0.7, UI.WARN)


func _on_enemy_split(parent: Enemy, _children: Array) -> void:
	if skip_fx:
		return
	# 상자가 터지며 골판지 조각이 흩어진다
	_burst("paper", parent.pos, 6, battle.cell * 2.6, 0.7, battle.cell * 0.16, Color("c9915a"))


func _on_tower_placed(t: Tower, promoted: bool) -> void:
	var c := battle.cell
	var at := t.center() + Vector2(0, c * 0.3)
	if promoted:
		Audio.promote()
		var color := GameData.grade_color(t.grade)
		for i in 12:
			_add_fx("ray", t.center(), 0.55, c * randf_range(0.9, 1.4), color, Vector2.ZERO, i * TAU / 12 + randf() * 0.2)
		_add_fx("ring", t.center(), 0.6, c * 1.3, color)
		_add_fx("ring", t.center(), 0.4, c * 0.8, Color.WHITE)
		_burst("spark", t.center(), 16, c * 3.0, 0.6, c * 0.1, color.lightened(0.3))
		_shake_screen(0.3)
	else:
		# 책상에 착지하며 먼지가 인다
		_add_fx("ring", at, 0.35, c * 0.55, GameData.TEAM_COLORS[t.team])
		_add_fx("paper", t.center(), 0.5, c * 0.24, Color.WHITE, Vector2(c * 0.3, -c), 0, 3)
		for i in 6:
			var dir := Vector2(randf_range(-1, 1), randf_range(-0.35, -0.05)).normalized()
			_add_fx("spark", at, 0.4, c * 0.08, Color(0.85, 0.78, 0.65, 0.8), dir * c * 1.6)


## 근접(영업팀): 금빛 휘두르기와 흩날리는 명함. 등급이 높을수록 크고 화려하게
func _on_tower_attacked(t: Tower, target: Enemy, melee: bool) -> void:
	if skip_fx:
		return
	if melee:
		Audio.hit()
		Audio.impact()
	else:
		Audio.projectile()
	if not melee:
		return
	var c := battle.cell
	var grow := 1.0 + 0.12 * (t.grade - 1)
	var dir := (target.pos - t.center()).angle()
	_add_fx("slash", target.pos, 0.2, c * 0.42 * grow, Color(1, 0.85, 0.4), Vector2.ZERO, dir)
	for i in 1 + t.grade / 2:
		var a := dir + randf_range(-1.0, 1.0)
		_add_fx("card", target.pos, 0.5, c * 0.16, Color.WHITE, Vector2(cos(a), sin(a) - 0.6) * c * 2.2, randf() * TAU, randf_range(-10, 10))
	if t.grade >= 4:
		_add_fx("ring", target.pos, 0.25, c * 0.5, Color(1, 0.85, 0.4, 0.8))


## 원거리 기본 공격이 맞았을 때 (개발팀: 픽셀이 튐, 인사팀: 도장 자국)
func _on_projectile_hit(p: Dictionary) -> void:
	if skip_fx:
		return
	Audio.impact()
	if p.sheet != null:
		return
	# 저사양/최소화/투사체가 많으면 히트 이펙트만 생략 (탄 자체는 유지)
	if crowded or _fx_quality != Save.FX_ON or Save.lite_projectiles() or battle.projectiles.size() > 24:
		return
	var c := battle.cell
	var at: Vector2 = p.target.pos
	match p.team:
		"dv":
			for i in 2 + p.grade:
				var a := randf() * TAU
				_add_fx("pixel", at, 0.35, c * 0.08, [Color(0.45, 1, 0.85), Color(0.4, 0.75, 1)].pick_random(),
						Vector2(cos(a), sin(a)) * c * randf_range(1.2, 2.4), randf() * TAU, randf_range(-8, 8))
			if p.grade >= 4:
				_add_fx("ring", at, 0.25, c * 0.45, Color(0.4, 0.85, 1, 0.8))
		"hr":
			_add_fx("stamp", at + Vector2(randf_range(-0.1, 0.1), randf_range(-0.1, 0.1)) * c, 0.45, c * (0.2 + 0.03 * p.grade),
					Color(0.9, 0.15, 0.15), Vector2.ZERO, randf_range(-0.4, 0.4), 0, "인")


# ------------------------------------------------------------------ 스킬 연출 (스킬마다 다르게)

# 광역 연출만 칸마다 묶는다. 피해 판정과 보스, 체력 순위로 고르는 대상은 개별 처리한다.
func _enemies_near(at: Vector2, radius: float, group := true) -> Array:
	var targets := []
	var seen := {}
	for e: Enemy in battle.enemies:
		if e.dead or not e.within_range(at, radius):
			continue
		if crowded and group and not e.is_boss():
			var tile := battle.cell_at(e.pos)
			if seen.has(tile):
				continue
			seen[tile] = true
		targets.append(e)
	return targets


func _on_skill_cast(t: Tower) -> void:
	if skip_fx:
		return
	var c := battle.cell
	var color: Color = GameData.TEAM_COLORS[t.team]
	var sk: Skill = t.skill
	var at := t.center()
	var target: Enemy = t.target if t.target != null and not t.target.dead else null
	_add_fx("ring", at, 0.4, c * 0.8, color.lightened(0.2))
	if t.grade >= 3:
		_add_fx("text", at + Vector2(0, -c * 0.55), 0.9, 22, color.lightened(0.45), Vector2(0, -c * 0.6), 0, 0, sk.name)
	match sk.id:
		"dv1":  # 디버깅: 엔터 쾅
			_add_fx("text", at + Vector2(0, c * 0.05), 0.6, 20, Color(0.6, 0.9, 1), Vector2(0, -c * 0.6), 0, 0, "Enter!")
		"dv2":  # 코드 실행: 초록 터미널 광선이 대상마다 뻗는다
			for e: Enemy in _enemies_near(at, sk.range_px):
				_add_fx("ray", at, 0.35, at.distance_to(e.pos), Color(0.4, 1, 0.5), Vector2.ZERO, (e.pos - at).angle())
			_add_fx("text", at + Vector2(0, c * 0.05), 0.6, 18, Color(0.4, 1, 0.5), Vector2(0, -c * 0.6), 0, 0, "> run")
		"dv3":  # 서버 안정화: 바닥에 파란 장판
			_add_fx("zone", at, maxf(0.6, sk.duration), sk.range_px, Color(0.3, 0.7, 1))
		"dv4":  # 알고리즘 창조: 선두 적을 레이저로 추적
			var leader: Enemy = null
			for e: Enemy in battle.enemies:
				if not e.dead and (leader == null or e.progress > leader.progress):
					leader = e
			if leader:
				var fx := _add_fx("beam", at, maxf(0.6, sk.duration), c * 0.1, Color(0.75, 0.4, 1))
				fx.to = leader
				_add_fx("cross", leader.pos, 0.6, c * 0.5, Color(0.75, 0.4, 1))
		"dv5_1":  # 코드 해석: 맵 전체에 0과 1이 쏟아진다
			_add_fx("flash", Vector2.ZERO, 0.4, 0, Color(0.3, 0.6, 1, 0.25))
			for i in 28:
				_add_fx("glyph", Vector2(randf() * map_size, randf_range(-0.3, 0.6) * map_size), 0.9, 22,
						Color(0.4, 0.9, 1), Vector2(0, c * randf_range(5, 8)), 0, 0, ["0", "1"].pick_random())
		"dv5_2":  # 해킹 방어: 모든 적을 조준
			_add_fx("flash", Vector2.ZERO, 0.4, 0, Color(1, 0.3, 0.3, 0.18))
			for e: Enemy in _enemies_near(at, INF):
				_add_fx("cross", e.pos, 0.7, c * 0.45, Color(1, 0.35, 0.35))
		"hr1":  # 커피 수혈: 직원들 머리 위로 김이 모락모락
			for ally: Tower in battle.towers:
				if ally.center().distance_to(at) <= sk.range_px:
					for i in 4:
						_add_fx("spark", ally.center() + Vector2(randf_range(-0.2, 0.2) * c, -c * 0.3), 0.9, c * 0.07,
								Color(0.95, 0.9, 0.85, 0.8), Vector2(randf_range(-0.2, 0.2), -1.0) * c * 1.5)
			_add_fx("text", at + Vector2(0, c * 0.05), 0.8, 20, Color(0.85, 0.6, 0.35), Vector2(0, -c * 0.5), 0, 0, "커피!")
		"hr2":  # 사무 지원: 적 방어력이 깎이는 보라 화살표
			for e: Enemy in _enemies_near(at, sk.range_px):
				_add_fx("arrow", e.pos + Vector2(0, -e.size * 0.5), 0.7, c * 0.2, Color(0.75, 0.45, 1), Vector2(0, c * 0.8))
		"hr3":  # 가십: 대상에게 말풍선
			if target:
				_add_fx("bubble", Vector2(target.pos.x, maxf(c * 0.35, target.pos.y - target.size * 0.9)), 1.0, 16, Color.WHITE, Vector2.ZERO, 0, 0, "소곤소곤")
		"hr4":  # 휴식 시간: 적 머리 위로 Zzz
			_add_fx("zone", at, 0.6, sk.range_px, Color(0.6, 0.6, 1))
			for e: Enemy in _enemies_near(at, sk.range_px):
				_add_fx("text", e.pos + Vector2(0, -e.size * 0.6), maxf(0.8, sk.duration), 20, Color(0.75, 0.85, 1), Vector2(c * 0.2, -c * 0.4), 0, 0, "Zzz")
		"hr5_2":  # 복지 캠페인: 모든 직원에게서 하트가 피어난다
			_add_fx("flash", Vector2.ZERO, 0.5, 0, Color(1, 0.5, 0.7, 0.15))
			for ally: Tower in battle.towers:
				_add_fx("heart", ally.center() + Vector2(0, -c * 0.3), 1.0, c * 0.16, Color(1, 0.45, 0.6), Vector2(randf_range(-0.3, 0.3), -1.0) * c)
		"sl1":  # 콜드 콜: 강한 한 방
			if target:
				_add_fx("slash", target.pos, 0.3, c * 0.7, Color(1, 0.6, 0.2), Vector2.ZERO, (target.pos - at).angle())
				_add_fx("ring", target.pos, 0.35, c * 0.8, Color(1, 0.6, 0.2))
				_add_fx("text", target.pos + Vector2(0, -c * 0.4), 0.6, 28, Color(1, 0.6, 0.2), Vector2(0, -c), 0, 0, "쾅!")
				_shake_screen(0.3)
		"sl2":  # 가격 협상: 적마다 할인 가격표
			var label := "-%d%%" % roundi(sk.mult * 100)
			for e: Enemy in _enemies_near(at, sk.range_px):
				_add_fx("tag", e.pos + Vector2(0, -e.size * 0.7), 0.9, 15, Color(0.55, 0.8, 1), Vector2(0, -c * 0.4), randf_range(-0.3, 0.3), 0, label)
		"sl3":  # 판매 할당량: 동전 분수
			for i in 10:
				_add_fx("coin", at + Vector2(0, -c * 0.2), 0.9, c * 0.13, UI.GOLD, Vector2(randf_range(-1, 1), randf_range(-2.6, -1.6)) * c * 1.5, 0, randf_range(4, 10))
		"sl4":  # 프레젠테이션: 큰 충격파
			_add_fx("ring", at, 0.5, sk.range_px, Color(1, 0.8, 0.35))
			_add_fx("ring", at, 0.7, sk.range_px * 1.15, Color(1, 1, 1, 0.6))
			for i in 12:
				_add_fx("ray", at, 0.45, sk.range_px, Color(1, 0.85, 0.5), Vector2.ZERO, i * TAU / 12)
			_shake_screen(0.35)
		"sl5_1":  # 대형 계약: 대상에 계약 도장
			if target:
				_add_fx("stamp", target.pos, 0.9, c * 0.42, Color(0.9, 0.1, 0.1), Vector2.ZERO, -0.25, 0, "계약")
				_shake_screen(0.3)
		"sl5_2":  # VIP 접대: 금빛 꽃가루와 하트
			_add_fx("ring", at, 0.6, sk.range_px, UI.GOLD)
			for i in 14:
				var a := randf() * TAU
				_add_fx("card", at, 0.9, c * 0.12, [UI.GOLD, Color(1, 0.5, 0.7), Color(0.5, 0.85, 1)].pick_random(),
						Vector2(cos(a), sin(a) - 0.8) * c * 3.0, randf() * TAU, randf_range(-12, 12))
			for e: Enemy in _enemies_near(at, sk.range_px):
				_add_fx("heart", e.pos + Vector2(0, -e.size * 0.5), 0.8, c * 0.12, Color(1, 0.5, 0.7), Vector2(0, -c * 0.8))
		# ---- 신화: 맵 전체가 반응하는 큰 연출
		"dv6_1":  # 전체 리팩토링: 화면을 가로지르는 코드 폭풍
			_add_fx("flash", Vector2.ZERO, 0.5, 0, Color(0.4, 0.8, 1, 0.35))
			for i in 40:
				_add_fx("glyph", Vector2(randf() * map_size, randf_range(-0.4, 0.8) * map_size), 1.0, 24,
						[Color(0.4, 0.9, 1), Color(0.5, 1, 0.6)].pick_random(), Vector2(0, c * randf_range(6, 10)), 0, 0, ["{ }", "</>", "0", "1", ";"].pick_random())
			for e: Enemy in _enemies_near(at, INF):
				_add_fx("cross", e.pos, 0.6, c * 0.5, Color(0.4, 0.9, 1))
			_shake_screen(0.6)
		"dv6_2":  # 방화벽 구축: 맵 가장자리를 두른 방화벽
			_add_fx("flash", Vector2.ZERO, 0.6, 0, Color(1, 0.4, 0.2, 0.25))
			_add_fx("zone", Vector2(map_size, map_size) / 2, maxf(0.8, sk.duration), map_size * 0.7, Color(1, 0.45, 0.2))
			for e: Enemy in _enemies_near(at, INF):
				_add_fx("spark", e.pos, 0.8, c * 0.12, Color(1, 0.55, 0.2), Vector2(0, -c * 1.2))
		"hr6_1":  # 성과급 지급: 돈다발이 쏟아진다
			for i in 18:
				_add_fx("card", at, 1.0, c * 0.16, Color(0.55, 0.85, 0.5), Vector2(randf_range(-1, 1), randf_range(-3, -1.5)) * c * 1.6, randf() * TAU, randf_range(-8, 8))
			_add_fx("text", at + Vector2(0, c * 0.05), 1.0, 26, UI.GOLD, Vector2(0, -c * 0.5), 0, 0, "성과급!")
		"hr6_2":  # 전사 워크숍: 모든 직원에게서 하트, 모든 적에게 Zzz
			_add_fx("flash", Vector2.ZERO, 0.6, 0, Color(1, 0.55, 0.75, 0.25))
			for ally: Tower in battle.towers:
				_add_fx("heart", ally.center() + Vector2(0, -c * 0.3), 1.0, c * 0.15, Color(1, 0.45, 0.6), Vector2(0, -c))
			for e: Enemy in _enemies_near(at, INF):
				_add_fx("text", e.pos + Vector2(0, -e.size * 0.6), 1.2, 18, Color(0.75, 0.85, 1), Vector2(c * 0.2, -c * 0.4), 0, 0, "Zzz")
		"sl6_1":  # 인수합병: 모든 적 위에 계약 도장
			_add_fx("flash", Vector2.ZERO, 0.4, 0, Color(1, 0.85, 0.3, 0.25))
			for e: Enemy in _enemies_near(at, INF):
				_add_fx("stamp", e.pos, 0.8, c * 0.3, Color(0.9, 0.1, 0.1), Vector2.ZERO, randf_range(-0.4, 0.4), 0, "인수")
			_shake_screen(0.5)
		"sl6_2":  # 해외 수주: 지구를 도는 비행기처럼 금빛 고리 셋
			for i in 3:
				_add_fx("ring", at, 0.5 + i * 0.2, sk.range_px * (0.7 + i * 0.25), Color(1, 0.8, 0.3))
			for i in 16:
				_add_fx("coin", at + Vector2(0, -c * 0.2), 1.0, c * 0.13, UI.GOLD, Vector2(randf_range(-1.2, 1.2), randf_range(-3, -1.8)) * c * 1.5, 0, randf_range(4, 10))
			_shake_screen(0.4)
		"dv6_3":  # 특이점: 화면이 하얗게 번쩍이고 가장 강한 적 다섯에게 광선
			_add_fx("flash", Vector2.ZERO, 0.6, 0, Color(0.7, 0.95, 1, 0.4))
			var strong: Array = _enemies_near(at, INF, false)
			strong.sort_custom(func(a: Enemy, b: Enemy): return a.hp > b.hp)
			for e: Enemy in strong.slice(0, 5):
				_add_fx("ray", at, 0.5, at.distance_to(e.pos), Color(0.5, 1, 1), Vector2.ZERO, (e.pos - at).angle())
				_add_fx("ring", e.pos, 0.6, c * 0.6, Color(0.5, 1, 1))
				_add_fx("glyph", e.pos + Vector2(0, -e.size * 0.6), 0.9, 22, Color(0.7, 1, 1), Vector2(0, -c * 0.6), 0, 0, "AI")
			_add_fx("text", at + Vector2(0, c * 0.05), 1.0, 26, Color(0.7, 1, 1), Vector2(0, -c * 0.5), 0, 0, "특이점!")
			_shake_screen(0.6)
		"hr6_3":  # 인재 쟁탈전: 맵 전체 보라 장판, 아군마다 명함이 솟는다
			_add_fx("flash", Vector2.ZERO, 0.5, 0, Color(0.85, 0.3, 0.6, 0.3))
			_add_fx("zone", Vector2(map_size, map_size) / 2, 0.8, map_size * 0.7, Color(0.85, 0.3, 0.6))
			for ally: Tower in battle.towers:
				_add_fx("card", ally.center(), 0.8, c * 0.14, Color.WHITE, Vector2(0, -c * 1.2), randf() * TAU, randf_range(-8, 8))
			for e: Enemy in _enemies_near(at, INF):
				_add_fx("spark", e.pos, 0.7, c * 0.12, Color(1, 0.5, 0.8), Vector2(0, -c))
			_add_fx("text", at + Vector2(0, c * 0.05), 1.0, 26, Color(1, 0.7, 0.85), Vector2(0, -c * 0.5), 0, 0, "인재 쟁탈전!")
		"sl6_3":  # 유니콘 투자: 금빛 번쩍임, 모든 적 위로 동전
			_add_fx("flash", Vector2.ZERO, 0.5, 0, Color(1, 0.85, 0.3, 0.3))
			for e: Enemy in _enemies_near(at, INF):
				_add_fx("coin", e.pos, 0.9, c * 0.13, UI.GOLD, Vector2(randf_range(-0.6, 0.6), randf_range(-2.4, -1.4)) * c * 1.5, 0, randf_range(4, 10))
			for i in 3:
				_add_fx("ring", at, 0.5 + i * 0.2, map_size * (0.25 + i * 0.2), UI.GOLD)
			_add_fx("text", at + Vector2(0, c * 0.05), 1.0, 26, UI.GOLD, Vector2(0, -c * 0.5), 0, 0, "유니콘!")
			_shake_screen(0.5)
		# ---- 특수 (보스 유물)
		"dv7":  # 딥러닝: 체력이 가장 많은 적 3명에게 하늘색 광선과 조준선
			var strong: Array = _enemies_near(at, INF, false)
			strong.sort_custom(func(a: Enemy, b: Enemy): return a.hp > b.hp)
			for e: Enemy in strong.slice(0, 3):
				_add_fx("ray", at, 0.35, at.distance_to(e.pos), Color(0.4, 0.95, 1), Vector2.ZERO, (e.pos - at).angle())
				_add_fx("cross", e.pos, 0.6, c * 0.45, Color(0.4, 0.95, 1))
			_add_fx("text", at + Vector2(0, c * 0.05), 0.7, 20, Color(0.6, 1, 1), Vector2(0, -c * 0.6), 0, 0, "AI!")
		"hr7":  # 스카우트 제의: 보라 장판과 적마다 명함
			_add_fx("zone", at, 0.6, sk.range_px, Color(0.85, 0.3, 0.6))
			for e: Enemy in _enemies_near(at, sk.range_px):
				_add_fx("card", e.pos, 0.6, c * 0.14, Color.WHITE, Vector2(0, -c * 1.2), randf() * TAU, randf_range(-8, 8))
			_add_fx("text", at + Vector2(0, c * 0.05), 0.8, 20, Color(1, 0.7, 0.85), Vector2(0, -c * 0.5), 0, 0, "스카우트!")
		"sl7":  # 투자 유치: 금빛 충격파와 동전
			_add_fx("ring", at, 0.5, sk.range_px, UI.GOLD)
			for i in 10:
				_add_fx("coin", at + Vector2(0, -c * 0.2), 0.9, c * 0.13, UI.GOLD, Vector2(randf_range(-1, 1), randf_range(-2.6, -1.6)) * c * 1.5, 0, randf_range(4, 10))
			_shake_screen(0.3)


## 신화 각성: 무지개 광선, 화면 번쩍, 큰 글자
func _on_mythic_born(t: Tower) -> void:
	var c := battle.cell
	_add_fx("flash", Vector2.ZERO, 0.8, 0, Color(1, 1, 1, 0.5))
	for i in 24:
		_add_fx("ray", t.center(), 1.0, c * randf_range(2.0, 3.5), Color.from_hsv(i / 24.0, 0.6, 1.0), Vector2.ZERO, i * TAU / 24)
	for i in 3:
		_add_fx("ring", t.center(), 0.8 + i * 0.25, c * (1.5 + i), Color.from_hsv(i / 3.0, 0.5, 1.0))
	_add_fx("text", Vector2(map_size / 2, map_size * 0.42), 1.8, 44, Color(1, 0.85, 0.95), Vector2(0, -c * 0.2), 0, 0, "신화 각성!")
	_add_fx("text", Vector2(map_size / 2, map_size * 0.52), 1.8, 32, UI.GOLD, Vector2(0, -c * 0.2), 0, 0, t.name)
	_shake_screen(1.0)


func _flush_damage(e: Enemy) -> void:
	var entry = _dmg.get(e)
	_dmg.erase(e)
	if entry == null or entry[0] < 1.0:
		return
	var amount: float = entry[0]
	var color := DMG_MAGIC if entry[1] > amount * 0.5 else DMG_PHYSICAL
	# 최대 체력 대비 큰 한 방일수록 글자가 크다
	var size := int(lerpf(18, 32, clampf(amount / e.max_hp * 2.5, 0.0, 1.0)))
	var at := e.pos + Vector2(randf_range(-0.2, 0.2) * battle.cell, -e.size * 0.6)
	_add_fx("text", at, 0.65, size, color, Vector2(randf_range(-0.3, 0.3), -1.3) * battle.cell, 0, 0, str(roundi(amount)))


func _update_fx(dt: float) -> void:
	if dt <= 0:
		return
	var batch := Save.dmg_batch_sec()
	if not _damage_cells.is_empty():
		_damage_clock += dt
		if _damage_clock >= maxf(0.25, batch):
			for tile: Vector2i in _damage_cells:
				var total: Vector2 = _damage_cells[tile]
				var color := DMG_MAGIC if total.y > total.x * 0.5 else DMG_PHYSICAL
				var at := battle.cell_center(tile) - Vector2(0, battle.cell * 0.24)
				_add_fx("text", at, 0.52, 23, color, Vector2(0, -battle.cell * 0.6), 0, 0, str(roundi(total.x)))
			_damage_clock = 0.0
			_damage_cells.clear()
	for e in _dmg.keys():
		var entry: Array = _dmg[e]
		entry[2] += dt
		if entry[2] >= batch:
			_flush_damage(e)
	for e: Enemy in battle.enemies:
		e.hp_trail = move_toward(e.hp_trail, e.hp_ratio(), dt * 0.9) if e.hit_flash <= 0 else e.hp_trail
	var keep := 0
	var drag := pow(0.08, dt)
	for i in _fx.size():
		var fx: Dictionary = _fx[i]
		fx.age += dt
		if fx.age >= fx.life:
			continue
		if keep != i:
			_fx[keep] = fx
		keep += 1
		fx.pos += fx.vel * dt
		fx.rot += fx.spin * dt
		match fx.kind:
			"paper", "card":
				fx.vel = fx.vel * pow(0.12, dt) + Vector2(0, battle.cell * 4.0 * dt)
				fx.spin *= pow(0.4, dt)
			"coin":
				fx.vel += Vector2(0, battle.cell * 9.0 * dt)
			"spark", "text", "pixel", "arrow", "heart", "tag", "bubble":
				fx.vel *= drag
	if keep < _fx.size():
		_fx.resize(keep)
	if _fx_quality != Save.FX_ON:
		_shake = 0.0
		_red_flash = 0.0
		position = Vector2.ZERO
	else:
		_shake = maxf(0.0, _shake - dt * 2.5)
		_red_flash = maxf(0.0, _red_flash - dt * 2.0)
		position = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * _shake * battle.cell * 0.12


func _draw_fx() -> void:
	for fx in _fx:
		var t: float = fx.age / fx.life
		var color: Color = fx.color
		var s: float = fx.size
		match fx.kind:
			"spark":
				_disc(fx.pos, s * (1.0 - t), Color(color, color.a * (1.0 - t * 0.5)))
			"paper":
				ci.draw_set_transform(fx.pos, fx.rot, Vector2(1, absf(cos(fx.rot * 1.7)) * 0.7 + 0.3))
				ci.draw_rect(Rect2(-s / 2, -s * 0.65, s, s * 1.3), Color(color, 1.0 - t * t))
				ci.draw_rect(Rect2(-s / 2, -s * 0.65, s, s * 1.3), Color(0.25, 0.3, 0.4, 0.85 * (1.0 - t * t)), false, 2.0)
				ci.draw_set_transform(Vector2.ZERO)
			"ring":
				var r := lerpf(s * 0.25, s, 1.0 - pow(1.0 - t, 3))
				ci.draw_arc(fx.pos, r, 0, TAU, 40, Color(color, color.a * (1.0 - t)), lerpf(8, 2, t), true)
			"ray":
				var dir := Vector2(cos(fx.rot), sin(fx.rot))
				var from: Vector2 = fx.pos + dir * s * 0.3 * t
				var to: Vector2 = fx.pos + dir * s * (0.35 + 0.65 * (1.0 - pow(1.0 - t, 2)))
				ci.draw_line(from, to, Color(color, 1.0 - t), lerpf(7, 1, t), true)
			"slash":
				var a: float = fx.rot
				var span := PI * 0.8
				var start := a - span / 2 + span * 0.3 * t
				ci.draw_arc(fx.pos, s, start, start + span * (0.4 + 0.6 * minf(1.0, t * 3)), 16,
						Color(color, 1.0 - t), lerpf(9, 3, t), true)
			"ghost":
				var gs := s * (1.0 + 0.6 * t)
				var gh := gs * _enemy_tex.get_height() / _enemy_tex.get_width()
				_draw_enemy_body(fx.text, Rect2(fx.pos - Vector2(gs, gh) / 2, Vector2(gs, gh)), Color(1.5, 1.5, 1.5, 0.8 * (1.0 - t)))
			"text", "glyph":
				var pop := 1.0 + 0.35 * maxf(0.0, 1.0 - t * 6)  # 나타날 때 살짝 커졌다가 줄어든다
				var c := Color(color, 1.0 - maxf(0.0, t - 0.55) / 0.45)
				_text(fx.pos, fx.text, int(s * pop), c)
			"pixel":
				ci.draw_set_transform(fx.pos, fx.rot)
				ci.draw_rect(Rect2(-s / 2, -s / 2, s, s), Color(color, 1.0 - t))
				ci.draw_set_transform(Vector2.ZERO)
			"card":  # 명함/꽃가루: 가로로 긴 종이에 색 띠
				ci.draw_set_transform(fx.pos, fx.rot, Vector2(1, absf(cos(fx.rot * 1.3)) * 0.7 + 0.3))
				ci.draw_rect(Rect2(-s * 0.7, -s * 0.42, s * 1.4, s * 0.84), Color(color, 1.0 - t * t))
				ci.draw_rect(Rect2(-s * 0.7, -s * 0.42, s * 0.3, s * 0.84), Color(UI.GOLD.darkened(0.2), 1.0 - t * t))
				ci.draw_set_transform(Vector2.ZERO)
			"coin":
				var squash := absf(cos(fx.age * fx.spin))
				ci.draw_set_transform(fx.pos, 0, Vector2(maxf(0.15, squash), 1))
				_disc(Vector2.ZERO, s, Color(color.darkened(0.25), 1.0 - t * t))
				_disc(Vector2.ZERO, s * 0.72, Color(color, 1.0 - t * t))
				ci.draw_set_transform(Vector2.ZERO)
			"stamp":  # 크게 찍혔다가 자리를 잡는 빨간 도장
				var k := 1.0 + 0.8 * maxf(0.0, 1.0 - t * 6)
				var a := 1.0 - maxf(0.0, t - 0.5) / 0.5
				ci.draw_set_transform(fx.pos, fx.rot)
				ci.draw_arc(Vector2.ZERO, s * k, 0, TAU, 28, Color(color, a), maxf(2.0, s * 0.14), true)
				ci.draw_set_transform(Vector2.ZERO)
				_text(fx.pos, fx.text, int(s * k * (0.9 if fx.text.length() == 1 else 0.6)), Color(color, a))
			"zone":  # 바닥 장판: 숨 쉬듯 밝아졌다 어두워진다
				var a := minf(1.0, minf(fx.age * 5.0, (fx.life - fx.age) * 3.0))
				var pulse := 0.75 + 0.25 * sin(fx.age * 9.0)
				_disc(fx.pos, s, Color(color, 0.16 * a * pulse))
				ci.draw_arc(fx.pos, s, 0, TAU, 48, Color(color, 0.6 * a), 3, true)
				ci.draw_arc(fx.pos, s * fmod(fx.age * 0.8, 1.0), 0, TAU, 48, Color(color, 0.4 * a), 2, true)
			"beam":
				var to = fx.get("to")
				if to != null and not to.dead:
					fx.end = to.pos
				var end: Vector2 = fx.get("end", fx.pos)
				var a := minf(1.0, (fx.life - fx.age) * 3.0)
				var wobble := s * (0.8 + 0.4 * sin(fx.age * 40.0))
				ci.draw_line(fx.pos, end, Color(color, 0.35 * a), wobble * 2.2, true)
				ci.draw_line(fx.pos, end, Color(1, 1, 1, 0.9 * a), wobble * 0.6, true)
				_disc(end, wobble * 1.4, Color(color, 0.6 * a))
			"cross":  # 조준선: 돌면서 좁혀진다
				var r := s * (1.4 - 0.6 * minf(1.0, t * 3))
				var a := 1.0 - t * t
				ci.draw_arc(fx.pos, r, 0, TAU, 28, Color(color, a), 2.5, true)
				for i in 4:
					var d := Vector2.from_angle(fx.age * 4.0 + i * PI / 2)
					ci.draw_line(fx.pos + d * r * 0.55, fx.pos + d * r * 1.25, Color(color, a), 2.5, true)
			"flash":
				ci.draw_rect(Rect2(0, 0, map_size, map_size), Color(color, color.a * (1.0 - t)))
			"arrow":
				var a := 1.0 - t
				ci.draw_colored_polygon(PackedVector2Array([fx.pos + Vector2(-s, -s * 0.2), fx.pos + Vector2(s, -s * 0.2), fx.pos + Vector2(0, s)]), Color(color, a))
				ci.draw_rect(Rect2(fx.pos + Vector2(-s * 0.35, -s), Vector2(s * 0.7, s * 0.85)), Color(color, a))
			"heart":
				var a := 1.0 - t * t
				var hs := s * (1.0 + 0.3 * maxf(0.0, 1.0 - t * 5))
				_disc(fx.pos + Vector2(-hs * 0.5, 0), hs * 0.55, Color(color, a))
				_disc(fx.pos + Vector2(hs * 0.5, 0), hs * 0.55, Color(color, a))
				ci.draw_colored_polygon(PackedVector2Array([fx.pos + Vector2(-hs * 1.02, hs * 0.15), fx.pos + Vector2(hs * 1.02, hs * 0.15), fx.pos + Vector2(0, hs * 1.2)]), Color(color, a))
			"bubble", "tag":  # 말풍선 / 가격표
				var a := 1.0 - maxf(0.0, t - 0.6) / 0.4
				var w := _font.get_string_size(fx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(s)).x + s
				var box := Rect2(fx.pos - Vector2(w / 2, s * 0.8), Vector2(w, s * 1.6))
				ci.draw_set_transform(fx.pos, fx.rot)
				box.position -= fx.pos
				if fx.kind == "bubble":
					ci.draw_colored_polygon(PackedVector2Array([Vector2(-s * 0.3, s * 0.7), Vector2(s * 0.3, s * 0.7), Vector2(-s * 0.4, s * 1.4)]), Color(1, 1, 1, a))
				ci.draw_style_box(_box(Color(1, 1, 1, a) if fx.kind == "bubble" else Color(color, a), 8), box)
				ci.draw_set_transform(Vector2.ZERO)
				var ink := Color(0.25, 0.25, 0.35, a) if fx.kind == "bubble" else Color(0.1, 0.2, 0.35, a)
				var tw := _font.get_string_size(fx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(s)).x
				ci.draw_string(_font, fx.pos + Vector2(-tw / 2, s * 0.35), fx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(s), ink)


func _draw_drag() -> void:
	var sprite := _employee(_press_tower)
	var size := battle.cell * 1.1
	var ring := UI.GOLD if _hover_target != null or _hover_desk.x >= 0 else Color(1, 1, 1, 0.6)
	if _hover_desk.x >= 0:
		var desk := Rect2(Vector2(_hover_desk) * battle.cell, Vector2(battle.cell, battle.cell)).grow(-4)
		_outline(desk, UI.GOLD, 12, 3)
	_disc(_drag_pos, battle.cell * 0.55, Color(ring, 0.18))
	ci.draw_arc(_drag_pos, battle.cell * 0.55, 0, TAU, 40, ring, 3, true)
	ci.draw_texture_rect(sprite, Rect2(_drag_pos.x - size / 2, _drag_pos.y - size * 0.75, size, size), false, Color(1, 1, 1, 0.9))


# ------------------------------------------------------------------ 입력

## 승진 대상이나 통로 위에서는 이동 후 인원수를 예측하지 않는다.
func boss_move_preview() -> int:
	if not _dragging or _press_tower == null or _hover_desk.x < 0:
		return -1
	var other := battle.tower_at_cell(_hover_desk)
	return battle.boss_reach_count() + battle.boss_reach_delta(_press_tower, _hover_desk, other)


func cancel_drag() -> void:
	var had_preview := _hover_desk.x >= 0
	_press_tower = null
	_dragging = false
	_hover_target = null
	_hover_desk = Vector2i(-1, -1)
	if had_preview and battle.has_boss_room and battle.setup_frozen():
		boss_move_preview_changed.emit()


## 맵 영역(Control)의 gui_input 에 연결된다. 화면 Control 이 터치를 먼저 가져가므로
## _unhandled_input 으로는 받을 수 없다. 이 노드는 맵 영역의 (0, 0) 에 있어서 좌표가 같다.
## 일시정지/정비 중에도 배치/승진/이동은 받는다 (시뮬만 멈춤).
func handle_input(event: InputEvent) -> void:
	if battle.finished:
		return
	if not (event is InputEventMouseButton or event is InputEventMouseMotion):
		return
	var local: Vector2 = event.position
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.canceled or (not event.pressed and not Rect2(0, 0, map_size, map_size).has_point(local)):
			cancel_drag()
			return
		if event.pressed:
			if not Rect2(0, 0, map_size, map_size).has_point(local):
				return
			_press_pos = local
			_press_tower = battle.tower_at_cell(battle.cell_at(local))
			_dragging = false
			_hover_target = null
			_hover_desk = Vector2i(-1, -1)
			if _press_tower == null:
				battle.select(null)
				var preview := battle.preview_boss_type()
				if preview != "" and battle.cell_at(local) in battle.boss_cells:
					boss_preview_pressed.emit(preview)
			get_viewport().set_input_as_handled()
		elif _press_tower != null:
			if _dragging:
				var dest := battle.cell_at(local)
				var other := battle.tower_at_cell(dest)
				if _press_tower.can_merge_with(other):
					battle.merge(_press_tower, other, false)
				elif dest in battle.desk_cells and _press_tower.can_reposition() \
						and (other == null or other != _press_tower):
					battle.reposition(_press_tower, dest)
				elif dest in battle.desk_cells and _press_tower.can_ever_reposition() \
						and _press_tower.reposition_cd > 0 and (other == null or not _press_tower.can_merge_with(other)):
					battle.message.emit("이동 쿨타임: %d웨이브 남음" % _press_tower.reposition_cd, UI.WARN)
			else:
				battle.select(null if battle.selected == _press_tower else _press_tower)
			cancel_drag()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _press_tower != null:
		_drag_pos = local
		# 모바일에서 탭과 드래그를 구분하려고 임계값을 조금 크게 둔다
		if not _dragging and local.distance_to(_press_pos) > battle.cell * 0.32:
			_dragging = true
			# 드래그는 사거리만 표시한다. 퇴사와 자동 승진이 같은 위치에서 바뀌지 않게 한다.
			if battle.selected != null:
				battle.select(null)
		if _dragging:
			var dest := battle.cell_at(local)
			var other := battle.tower_at_cell(dest)
			var previous := _hover_desk
			_hover_target = other if _press_tower.can_merge_with(other) else null
			_hover_desk = dest if _hover_target == null and _press_tower.can_reposition() \
					and dest in battle.desk_cells and other != _press_tower else Vector2i(-1, -1)
			if previous != _hover_desk and battle.has_boss_room and battle.setup_frozen():
				boss_move_preview_changed.emit()
		get_viewport().set_input_as_handled()


## 자동 테스트용: 직원을 끌어다 다른 직원 위에 놓은 것과 같다
func simulate_drag(from: Tower, to: Tower) -> void:
	if from.can_merge_with(to):
		battle.merge(from, to, false)
