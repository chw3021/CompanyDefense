# 한 판의 전투 상태와 규칙. 그리기와 UI 는 BattleView / StageScreen 이 맡는다.
class_name Battle
extends Node

signal hud_changed
signal message(text: String, color: Color)
signal floating(text: String, at: Vector2, color: Color)
signal tower_selected(tower: Tower)
signal wave_started(index: int)
signal game_over(won: bool, summary: Dictionary)
# 연출용 신호 (BattleView 가 받는다. 시뮬레이션에서는 아무도 듣지 않는다)
signal enemy_spawned(e: Enemy)
signal enemy_damaged(e: Enemy, amount: float, magic_share: float)
signal enemy_died(e: Enemy)
signal enemy_escaped(e: Enemy)
signal enemy_ability(e: Enemy)  # 정수기 회복, 전화벨
signal enemy_split(parent: Enemy, children: Array)
signal tower_placed(t: Tower, promoted: bool)
signal tower_attacked(t: Tower, target: Enemy, melee: bool)
signal skill_cast(t: Tower)
signal projectile_hit(p: Dictionary)
signal mythic_born(t: Tower)
signal rest_started(reason: String)  # 정비 시작 (UI가 배너/버튼 갱신)
signal rest_ended
signal revive_offered  # 패배 직전 부활 제안 (광고는 라이브 전투 해제 후)

const SPAWN_COST := 100
const HIRE_TEAM_COST := 130  # 팀 지정 고용 할증
const TRADE_CHANCES := [0.8, 0.6, 0.4, 0.25, 0.1]  # 협상 성공 확률 (1~5성)
const MAX_LIFE := 8
const DT_CLAMP := 0.1
const MOVE_COOLDOWN := 2      # 전설(5성)+ 자리 이동 쿨 (웨이브/라운드)
const MOVE_COOLDOWN_LOW := 4  # 4성 이하 자리 이동 쿨 (2웨이브보다 길게)
const REST_EVERY := 10     # 야근: N라운드마다 자동 정비
const EVENT_EVERY := 7     # 야근 랜덤 이벤트 주기(라운드)

var stage_id: int
var def: Dictionary
var cell := 72.0
var map: Array
var path: Array[Vector2] = []
var desk_cells: Array[Vector2i] = []
var boss_cells: Array[Vector2i] = []

var enemies: Array = []    # Array[Enemy]
var roster_version := 0  # 직원 조합이 바뀔 때만 화면의 각성 가능 목록을 갱신한다.
var towers: Array = []     # Array[Tower]
var projectiles: Array = []
var effects: Array = []
var templates := {}        # towerId -> 능력치 템플릿
var team_level := {"hr": 1, "dv": 1, "sl": 1}

var life := MAX_LIFE
var coins := 0
var relics := 0  # 보스를 잡으면 얻는 유물. 하나로 특수 직원 한 명을 뽑는다
var kills := 0
var score := 0
var speed := 1.0
var paused := false
var resting := false  # 자동/보스 정비: 시뮬 정지, 배치는 가능
var finished := false
var won := false
var endless := false  # 무한 모드: 웨이브가 끝나지 않고, 목숨이 다하면 끝
var loop := false     # 고리 맵 서바이벌: 적이 계속 돌고, 라운드는 시간이 지나면 넘어가며, 적이 max_enemies 마리면 끝
var max_enemies := 0
var round_sec := 0.0
var round_left := 0.0      # 다음 라운드까지 남은 시간
var rest_reason := ""      # 정비 안내 문구
var event_id := ""         # 이번 라운드 야근 이벤트
var event_label := ""
var hire_blocked := false  # 이벤트: 책상 부족
var coin_mult := 1.0       # 이벤트: 야근 수당
var target_mode := "auto"  # Save.target_mode 캐시
var run_seed := 0
var rng := RandomNumberGenerator.new()
var _crowd_warned := false
var revive_used := false
var revive_pending := false
var rest_coin_used := false  # 이번 정비에서 법인카드 코인 보너스 사용 여부
var boss_room := Vector2.ZERO  # 보스방 가운데 (고리 맵에 보스방이 있으면)
var has_boss_room := false
var boss_blocking := false  # 보스방 보스가 살아 있음 > 직원은 보스만 공격
var selected: Tower

var wave_index := 0          # 진행 중이거나 다음에 시작할 웨이브
var wave_running := false
var _pending: Array = []     # 아직 안 나온 적 [[type, hp, 방어력 성장 인덱스], ...]
var _spawn_delay := 1.0
var _since_spawn := 0.0
var _tasks: Array = []       # 남은 시간, 효과 종류, 대상과 수치
var _time := 0.0
## 이번 판 기록 (끝날 때 Save.record_session 으로 미션/업적에 반영)
const NEW_SESSION := {"kills": 0, "boss_kills": 0, "merges": 0, "hires": 0, "skills": 0, "max_grade": 1, "mythics": 0, "damage": 0}
var session := NEW_SESSION.duplicate()


func setup(p_stage_id: int, cell_size: float, resuming := false, start_coin_ad := false) -> void:
	stage_id = p_stage_id
	def = StageDefs.STAGES[stage_id]
	endless = StageDefs.is_endless(stage_id)
	loop = def.get("loop", false)
	max_enemies = int(def.get("max_enemies", 0))
	round_sec = float(def.get("round_sec", 0.0))
	cell = cell_size
	map = def.map
	target_mode = Save.target_mode()
	for wp in StageDefs.waypoints(map):
		path.append(cell_center(wp))
	for row in map.size():
		for col in map[row].size():
			if float(map[row][col]) == 0.0:
				desk_cells.append(Vector2i(col, row))
			elif float(map[row][col]) == StageDefs.BOSS_ROOM:
				boss_cells.append(Vector2i(col, row))
	if not boss_cells.is_empty():
		has_boss_room = true
		for c in boss_cells:
			boss_room += cell_center(c) / boss_cells.size()
	speed = Save.game_speed()
	if resuming:
		return  # 이어하기는 저장된 능력치를 쓰고 다음 판의 시드와 시작 보너스를 소비하지 않는다.
	_init_rng()
	var user: Dictionary = Save.user
	coins = int(def.start_coins) + GameData.start_coin_bonus(user)
	if start_coin_ad:
		coins += Save.START_COIN_AD_BONUS
	for tower_id in GameData.tower_ids:
		var level: int = user.get("towers", {}).get(tower_id, 1)
		var team: String = GameData.towers[tower_id].team
		templates[tower_id] = Tower.make_template(tower_id, level, GameData.stat_bonus(user, team))
	# 신화와 특수 직원은 바탕이 된 전설의 레벨을 따른다
	for list in [GameData.MYTHICS, GameData.SPECIALS]:
		for id in list:
			var level: int = user.get("towers", {}).get(GameData.level_source(id), 1)
			templates[id] = Tower.make_template(id, level, GameData.stat_bonus(user, GameData.towers[id].team))


func _init_rng() -> void:
	var pending := Save.pending_run_seed()
	if pending != 0:
		run_seed = pending
		Save.clear_pending_run_seed()
	else:
		run_seed = int(Time.get_unix_time_from_system()) ^ (stage_id * 9973) ^ randi()
	rng.seed = run_seed
	Save.set_last_run_seed(run_seed)


func pick_id(ids: Array) -> String:
	if ids.is_empty():
		return ""
	return str(ids[rng.randi_range(0, ids.size() - 1)])


func hire_cost() -> int:
	return HIRE_TEAM_COST if Save.hire_team() != "" else SPAWN_COST


func cell_center(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * cell, (c.y + 0.5) * cell)


func cell_at(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / cell), floori(p.y / cell))


## 무한 모드는 0
func wave_count() -> int:
	return 0 if endless else def.waves.size()


## index 번째 웨이브 정의 [생성 간격, [[적, 기본 체력, 마리 수], ...]]
func wave_def(index: int) -> Array:
	return StageDefs.endless_wave(index) if endless else def.waves[index]


func display_wave() -> int:
	var shown := wave_index + 1 if wave_running else wave_index
	return shown if endless else mini(wave_count(), shown)


func has_wave(index: int) -> bool:
	return endless or index < wave_count()


func can_start_wave() -> bool:
	return not finished and not wave_running and has_wave(wave_index)


func next_wave_has_boss() -> bool:
	return has_wave(wave_index) and wave_has_boss(wave_index)


func wave_has_boss(index: int) -> bool:
	return wave_boss_type(index) != ""


## 해당 웨이브의 보스 타입 id. 없으면 ""
func wave_boss_type(index: int) -> String:
	if not has_wave(index):
		return ""
	for group in wave_def(index)[1]:
		if StageDefs.ENEMIES[group[0]].boss:
			return str(group[0])
	return ""


## 보스방에 미리 보여줄 다음 보스 타입. 이미 보스가 버티는 중이면 ""
func preview_boss_type() -> String:
	var index := preview_boss_index()
	return wave_boss_type(index) if index >= 0 else ""


func preview_boss_index() -> int:
	if not has_boss_room or finished or has_anchored_boss():
		return -1
	# 지금/앞으로의 웨이브에서 가장 가까운 보스
	var start := wave_index
	if wave_running and not resting:
		for spawn in _pending:
			if StageDefs.ENEMIES[spawn[0]].boss:
				return wave_index
		start += 1  # 이번 라운드의 보스를 이미 처치했다.
	var limit := 40 if endless else maxi(0, wave_count() - start)
	for i in limit:
		var id := wave_boss_type(start + i)
		if id != "":
			return start + i
	return -1


func has_anchored_boss() -> bool:
	for e: Enemy in enemies:
		if not e.dead and e.anchored:
			return true
	return false


# ------------------------------------------------------------------ 루프

func _process(delta: float) -> void:
	advance(minf(delta, DT_CLAMP) * speed)


func advance(dt: float) -> void:
	if paused or resting or finished:
		return
	_time += dt
	_run_tasks(dt)
	_update_wave(dt)
	if finished or setup_frozen():
		return
	for e: Enemy in enemies.duplicate():
		e.update(dt)
		# 같은 틱의 다른 적이 부활 대기 또는 결과 확정 뒤에 추가로 탈출하지 않도록 한다.
		if revive_pending or finished:
			return
	if loop:
		_check_crowd()
		if revive_pending or finished:
			return
	_update_blocking()
	for t: Tower in towers.duplicate():
		t.update(dt)
	_update_projectiles(dt)
	_update_effects(dt)


## 일시정지/정비 중에는 시뮬만 멈추고 배치는 할 수 있다
func setup_frozen() -> bool:
	return paused or resting


func game_time() -> float:
	return _time


func _update_wave(dt: float) -> void:
	if not wave_running:
		return
	if loop:
		var shown := ceili(round_left)
		round_left -= dt
		if round_left <= 0:
			_next_round()
		elif ceili(round_left) != shown:
			hud_changed.emit()  # 남은 시간 표시
	if not _pending.is_empty():
		_since_spawn += dt
		if _since_spawn >= _spawn_delay:
			var spawn: Array = _pending.pop_front()
			var e := Enemy.new(spawn[0], spawn[1], self, spawn[2])
			if has_boss_room and e.is_boss():
				e.anchor(boss_room)
				message.emit("보스 등장! 보스를 잡기 전엔
일반 적을 공격할 수 없어요", UI.DANGER)
			enemies.append(e)
			enemy_spawned.emit(e)
			_since_spawn = 0.0
			if loop:
				hud_changed.emit()  # 적 수 표시
			if e.type.has("desc") and Save.mark_enemy_seen(e.type_id):
				message.emit("새로운 적: %s\n%s" % [e.type.name, e.type.desc], UI.WARN)
	elif enemies.is_empty() and not loop:
		_on_wave_cleared()


func start_wave() -> void:
	if not can_start_wave():
		return
	_pending.clear()
	_queue_wave(wave_index)
	_since_spawn = _spawn_delay  # 첫 적은 바로 나온다
	round_left = round_sec
	wave_running = true
	wave_started.emit(wave_index)
	hud_changed.emit()


## index 번째 웨이브의 적을 대기열에 붙인다. 고리 맵은 라운드 시간의 80% 안에 다 나오도록 간격을 줄인다
func _queue_wave(index: int) -> void:
	var wave: Array = wave_def(index)
	var count := 0
	for group in wave[1]:
		var hp: float = float(group[1]) * StageDefs.ENEMIES[group[0]].hp_mult * float(def.get("hp_scale", 1.0))
		for i in int(group[2]):
			_pending.append([group[0], hp, index if endless else 0])
			count += 1
	_spawn_delay = wave[0]
	if loop and count > 0:
		_spawn_delay = minf(_spawn_delay, round_sec * 0.8 / count)


## 고리 맵: 시간이 다 되면 남은 적과 상관없이 다음 라운드
func _next_round() -> void:
	wave_index += 1
	score += 100
	_clear_round_event()
	var bonus := int((30 + 10 * wave_index) * coin_mult)
	coins += bonus
	_tick_reposition_cds()
	message.emit("라운드 보너스 +%d" % bonus, UI.GOLD)
	# 자동 정비가 열릴 때만 다음 라운드 시작을 end_rest까지 미룬다.
	if _should_auto_rest():
		var boss := wave_has_boss(wave_index)
		_begin_rest("보스 등장 전 정비" if boss else "%d라운드 정비" % REST_EVERY)
		hud_changed.emit()
		return
	_resume_round()


func _should_auto_rest() -> bool:
	# 야근: 보스 라운드(5/10...) + 10라운드마다 정비
	if not loop or not Save.endless_auto_rest():
		return false
	var shown := wave_index + 1
	return shown % REST_EVERY == 0 or wave_has_boss(wave_index)


func _begin_rest(reason: String) -> void:
	resting = true
	rest_reason = reason
	rest_coin_used = false
	rest_started.emit(reason)
	message.emit(reason + "\n배치를 정리한 뒤 정비를 마쳐 주세요", UI.GOLD)
	hud_changed.emit()


func end_rest() -> void:
	if not resting or finished:
		return
	resting = false
	rest_reason = ""
	_resume_round()
	rest_ended.emit()


func _resume_round() -> void:
	_roll_round_event()
	_queue_wave(wave_index)
	round_left = round_sec
	wave_started.emit(wave_index)
	hud_changed.emit()


func _clear_round_event() -> void:
	event_id = ""
	event_label = ""
	hire_blocked = false
	coin_mult = 1.0


## 야근 랜덤 이벤트 (EVENT_EVERY 라운드마다, 보스 라운드는 제외)
func _roll_round_event() -> void:
	_clear_round_event()
	if not loop:
		return
	var shown := wave_index + 1
	if shown < 3 or shown % EVENT_EVERY != 0 or wave_has_boss(wave_index):
		return
	var pick := rng.randi_range(0, 3)
	match pick:
		0:
			event_id = "overtime_pay"
			event_label = "야근 수당 2배"
			coin_mult = 2.0
		1:
			event_id = "power_hour"
			event_label = "전력 질주 (공격 +30%)"
			for t: Tower in towers:
				t.buff_attack(0.3, round_sec)
		2:
			event_id = "desk_shortage"
			event_label = "책상 부족 (이번 라운드 고용 불가)"
			hire_blocked = true
		_:
			event_id = "rush"
			event_label = "업무 폭주 (적 추가)"
			# 추가 적은 일반 웨이브보다 체력을 한 차수 낮게 유지한다.
			var hp := StageDefs.endless_hp(wave_index) / (1.0 + wave_index / StageDefs.endless_hp_k)
			for i in 4:
				_pending.append(["stapler" if i % 2 == 0 else "fax", hp, wave_index])
	message.emit("이벤트: %s" % event_label, UI.WARN)


func _tick_reposition_cds() -> void:
	for t: Tower in towers:
		if t.reposition_cd > 0:
			t.reposition_cd -= 1


func alive_count() -> int:
	return enemies.size()


## 고리 맵: 적이 너무 많아지면 경고, max_enemies 마리면 끝
func _check_crowd() -> void:
	var n := alive_count()
	if n >= max_enemies:
		_offer_or_end_defeat()
	elif n >= max_enemies * 0.8 and not _crowd_warned:
		_crowd_warned = true
		message.emit("적이 너무 많아요! %d/%d" % [n, max_enemies], UI.DANGER)
	elif n < max_enemies * 0.7:
		_crowd_warned = false


func _on_wave_cleared() -> void:
	wave_running = false
	wave_index += 1
	score += 100
	var bonus := 50 + 25 * wave_index
	coins += bonus
	_tick_reposition_cds()
	if not has_wave(wave_index):
		_end(true)
		return
	var text := "웨이브 클리어! +%d" % bonus
	if next_wave_has_boss():
		text += "\n다음 웨이브: 보스 등장! 배치를 정리하세요"
	message.emit(text, UI.GOLD)
	hud_changed.emit()


# ------------------------------------------------------------------ 적

func on_enemy_damaged(e: Enemy, amount: float, magic_share: float) -> void:
	session.damage = int(session.damage) + int(amount)
	enemy_damaged.emit(e, amount, magic_share)


func on_enemy_killed(e: Enemy) -> void:
	enemies.erase(e)
	session.kills += 1
	if e.is_boss():
		session.boss_kills += 1
		relics += 1
		floating.emit("유물 획득!", e.pos + Vector2(0, -cell * 0.6), UI.PURPLE)
	if e.anchored:
		_update_blocking()
	enemy_died.emit(e)
	kills += 1
	coins += int(e.type.reward)
	score += 200 if e.is_boss() else 10
	floating.emit("+%d" % int(e.type.reward), e.pos, UI.GOLD)
	if e.type.has("split"):
		_split(e)
	hud_changed.emit()


## 택배 상자: 부모 자리에서 작은 적들이 조금씩 시차를 두고 출발한다
func _split(parent: Enemy) -> void:
	var rule: Array = parent.type.split
	var children := []
	for i in int(rule[2]):
		var child := Enemy.new(rule[0], parent.max_hp * float(rule[1]), self, parent.spawn_index)
		child.follow(parent, i * 0.3)
		enemies.append(child)
		children.append(child)
	enemy_split.emit(parent, children)


func on_enemy_ability(e: Enemy) -> void:
	enemy_ability.emit(e)


func on_enemy_leaked(e: Enemy) -> void:
	enemies.erase(e)
	enemy_escaped.emit(e)
	# 금고 같은 보너스 적은 놓쳐도 목숨이 줄지 않는다 (보상만 날아간다)
	if e.type.get("bonus", false):
		floating.emit("금고 놓침", path[path.size() - 1], UI.MUTED)
		hud_changed.emit()
		return
	life = 0 if e.is_boss() else life - 1
	floating.emit("보스 탈출!" if e.is_boss() else "-1", path[path.size() - 1], UI.DANGER)
	hud_changed.emit()
	if life <= 0:
		life = 0
		_offer_or_end_defeat()


# ------------------------------------------------------------------ 직원

func tower_at_cell(c: Vector2i) -> Tower:
	for t: Tower in towers:
		if t.cell == c:
			return t
	return null


func _free_desks() -> Array:
	return desk_cells.filter(func(c): return tower_at_cell(c) == null)


func _place(tower_id: String, c: Vector2i) -> Tower:
	var t := Tower.new(tower_id, templates[tower_id], self, c)
	towers.append(t)
	roster_version += 1
	return t


func _remove(t: Tower) -> void:
	towers.erase(t)
	roster_version += 1
	if selected == t:
		select(null)


func hire() -> bool:
	if finished:
		return false
	if hire_blocked:
		message.emit("이벤트 중이라 고용할 수 없습니다", UI.WARN)
		return false
	var cost := hire_cost()
	if coins < cost:
		message.emit("코인이 부족합니다", UI.DANGER)
		return false
	var free := _free_desks_preferred()
	if free.is_empty():
		message.emit("빈 자리가 없습니다", UI.DANGER)
		return false
	var candidates := GameData.towers_of_grade(1)
	var team := Save.hire_team()
	if team != "":
		candidates = candidates.filter(func(id): return GameData.towers[id].team == team)
	if candidates.is_empty():
		message.emit("소환할 수 있는 직원이 없습니다", UI.DANGER)
		return false
	coins -= cost
	tower_placed.emit(_place(pick_id(candidates), free[0]), false)
	session.hires += 1
	hud_changed.emit()
	return true


## 유물로 뽑을 특수 직원 id (배치 전 미리보기/리롤용)
func roll_special_id() -> String:
	return pick_id(GameData.SPECIALS.keys())


## 유물로 특수 직원을 배치하되 하단에 표시 중인 직원 선택은 유지한다.
func place_special(special_id: String) -> bool:
	if finished or relics <= 0:
		return false
	if not GameData.SPECIALS.has(special_id):
		return false
	var free := _free_desks_preferred()
	if free.is_empty():
		message.emit("빈 자리가 없습니다", UI.DANGER)
		return false
	relics -= 1
	var t := _place(special_id, free[0])
	tower_placed.emit(t, true)
	floating.emit("특수 직원!", t.center() + Vector2(0, -cell * 0.5), GameData.SPECIAL_COLOR)
	hud_changed.emit()
	return true


## 유물 하나를 써서 특수 직원을 빈 자리에 뽑는다 (즉시 배치)
func summon_special() -> void:
	place_special(roll_special_id())


## 정비 중 법인카드로 코인 보너스. 정비당 1회
func buy_rest_coin_bonus() -> bool:
	if finished or not resting or rest_coin_used:
		return false
	if not Save.spend_corp_card(Save.REST_CORP_COST):
		message.emit("법인카드가 부족합니다", UI.WARN)
		return false
	rest_coin_used = true
	coins += Save.REST_COIN_BONUS
	floating.emit("+%d" % Save.REST_COIN_BONUS, path[mini(path.size() / 2, path.size() - 1)], UI.GOLD)
	hud_changed.emit()
	message.emit("법인카드로 비상 운영비를 확보했습니다! +%d" % Save.REST_COIN_BONUS, UI.SUCCESS)
	return true


func can_offer_revive() -> bool:
	return not finished and not revive_used and not revive_pending


func _offer_or_end_defeat() -> void:
	if finished or revive_pending:
		return
	if revive_used:
		_end(false)
		return
	revive_pending = true
	paused = true
	hud_changed.emit()
	revive_offered.emit()


## 광고/보상 확인 후 부활. 목숨 회복 또는 고리맵 적 정리 (포기 후 이어하기면 상태 유지)
func accept_revive() -> void:
	if not revive_pending or finished:
		return
	revive_pending = false
	revive_used = true
	if loop and alive_count() >= max_enemies:
		_cull_enemies_to(maxi(1, int(max_enemies * 0.45)))
		_crowd_warned = false
	elif life <= 0:
		life = maxi(3, int(MAX_LIFE / 2))
	paused = false
	message.emit("비상 예산을 투입했습니다! 다시 버텨 보세요.", UI.SUCCESS)
	hud_changed.emit()


func decline_revive() -> void:
	if not revive_pending:
		return
	revive_pending = false
	_end(false)


## 고리 맵 부활: 살아있는 적을 목표 수까지 줄인다 (보스 우선 유지, 처치 보상 없음)
func _cull_enemies_to(keep: int) -> void:
	var list: Array = enemies.duplicate()
	list.sort_custom(func(a, b): return (0 if a.is_boss() else 1) < (0 if b.is_boss() else 1))
	while list.size() > keep:
		var e: Enemy = list.pop_back()
		if e == null or e.dead:
			continue
		e.dead = true
		e.hp = 0
		enemies.erase(e)
		if e.anchored:
			_update_blocking()
		enemy_died.emit(e)


## 선호 자리가 비어 있으면 그쪽을 먼저, 나머지는 랜덤 섞기
func _free_desks_preferred() -> Array:
	var free: Array = _free_desks()
	if free.is_empty():
		return free
	var preferred: Array = []
	var rest: Array = free.duplicate()
	for key in Save.desk_prefs(stage_id):
		var c := Save.parse_desk_cell(str(key))
		if c.x < 0:
			continue
		var idx := rest.find(c)
		if idx >= 0:
			preferred.append(c)
			rest.remove_at(idx)
	rest.shuffle()
	return preferred + rest


## 지금 직원이 앉은 자리를 선호이즈 선호 책상으로 저장
func save_desk_prefs_from_towers() -> void:
	var cells: Array = []
	for t: Tower in towers:
		cells.append(t.cell)
	Save.set_desk_prefs(stage_id, cells)
	var slot := Save.desk_pref_slot() + 1
	if cells.is_empty():
		message.emit("저장할 직원이 없습니다. 직원을 앉힌 뒤 다시 저장하세요", UI.WARN)
	else:
		message.emit("배치 슬롯 %d에 %d칸 저장 / 고용 시 이 빈자리부터 채웁니다" % [slot, cells.size()], UI.GOLD)


func clear_desk_prefs() -> void:
	var slot := Save.desk_pref_slot() + 1
	Save.clear_desk_prefs(stage_id)
	message.emit("배치 슬롯 %d 저장을 지웠습니다" % slot, UI.MUTED)


## 직원을 책상으로 옮긴다. 상대가 있으면 자리 교환 (상대는 등급/쿨 무관, 쿨 미소모).
func reposition(t: Tower, dest: Vector2i) -> bool:
	if finished or t == null or not t.can_reposition():
		return false
	if not dest in desk_cells:
		message.emit("책상으로만 이동할 수 있습니다", UI.DANGER)
		return false
	var other := tower_at_cell(dest)
	if other == t:
		return false
	var from := t.cell
	var cd := move_cooldown_for(t)
	if other != null:
		other.cell = from
		t.cell = dest
		t.reposition_cd = cd
		floating.emit("교체!", t.center() + Vector2(0, -cell * 0.5), UI.GOLD)
		tower_placed.emit(t, false)
		tower_placed.emit(other, false)
	else:
		t.cell = dest
		t.reposition_cd = cd
		floating.emit("이동!", t.center() + Vector2(0, -cell * 0.5), UI.GOLD)
		tower_placed.emit(t, false)
	if selected != null:
		select(null)
	hud_changed.emit()
	return true


## 4성 이하는 긴 쿨, 전설(5성)+ 는 기본 쿨
static func move_cooldown_for(t: Tower) -> int:
	return MOVE_COOLDOWN_LOW if t != null and t.grade <= 4 else MOVE_COOLDOWN


## 필드에 신화 각성 가능한 전설이 있는지
func any_can_awaken() -> bool:
	for t: Tower in towers:
		if can_awaken(t):
			return true
	return false


## dragged 를 target 위에 놓았을 때: 둘을 합쳐 한 등급 높은 무작위 직원으로
func merge(dragged: Tower, target: Tower, select_result := true) -> void:
	if finished or not dragged.can_merge_with(target):
		return
	var upgrades := GameData.towers_of_grade(target.grade + 1)
	if upgrades.is_empty():
		return
	var c := target.cell
	_remove(dragged)
	_remove(target)
	var merged := _place(pick_id(upgrades), c)
	session.merges += 1
	session.max_grade = maxi(session.max_grade, merged.grade)
	tower_placed.emit(merged, true)
	floating.emit("승진!", merged.center() + Vector2(0, -cell * 0.5), GameData.grade_color(merged.grade))
	if select_result:
		select(merged)
	hud_changed.emit()


## grade 등급에서 같은 직원끼리 짝지을 수 있는 쌍 [[a, b], ...]
func merge_pairs(grade: int, team := "") -> Array:
	var by_id := {}
	for t: Tower in towers:
		if t.grade != grade or grade >= GameData.MAX_GRADE:
			continue
		if team != "" and t.team != team:
			continue
		by_id[t.id] = by_id.get(t.id, []) + [t]
	var pairs := []
	for id in by_id:
		var list: Array = by_id[id]
		for i in range(0, list.size() - 1, 2):
			pairs.append([list[i], list[i + 1]])
	return pairs


## 자동 승진: grade 등급의 짝을 모두 합친다. 합친 쌍 수를 돌려준다
func merge_all(grade: int, team := "") -> int:
	if finished:
		return 0
	var pairs := merge_pairs(grade, team)
	for pair in pairs:
		merge(pair[0], pair[1], false)
	if not pairs.is_empty():
		var scope := Save.merge_auto_team_label(team) if team != "" else ""
		var prefix := ("%s " % scope) if scope != "" and scope != "전체" else ""
		message.emit("%s%d성 %d쌍 승진!" % [prefix, grade, pairs.size()], UI.GOLD)
	return pairs.size()


## 1성부터 max_grade 성까지 연쇄 자동 승진 (설정 팀 필터 적용)
func merge_auto() -> int:
	var max_grade := Save.merge_auto_grade()
	var team := Save.merge_auto_team()
	var total := 0
	var guard := 0
	while guard < 20:
		guard += 1
		var gained := 0
		for g in range(1, max_grade + 1):
			gained += merge_all(g, team)
		total += gained
		if gained == 0:
			break
	return total


func merge_auto_pairs_count() -> int:
	var max_grade := Save.merge_auto_grade()
	var team := Save.merge_auto_team()
	var n := 0
	for g in range(1, max_grade + 1):
		n += merge_pairs(g, team).size()
	return n


static func sell_price(t: Tower) -> int:
	return 50 * (1 << (t.grade - 1))


static func trade_cost(t: Tower) -> int:
	return 50 * t.grade


static func trade_chance(t: Tower) -> float:
	return TRADE_CHANCES[clampi(t.grade - 1, 0, TRADE_CHANCES.size() - 1)]


## 신화와 특수 직원은 협상 대상이 아니다
static func can_trade(t: Tower) -> bool:
	return t.grade < GameData.MYTHIC_GRADE and not GameData.is_special(t.data)


func sell(t: Tower) -> void:
	if finished:
		return
	coins += sell_price(t)
	floating.emit("+%d" % sell_price(t), t.center(), UI.GOLD)
	_remove(t)
	hud_changed.emit()


## 협상: 비용을 내고 등급별 확률(trade_chance)로 같은 등급의 다른 직원으로 교체, 실패하면 퇴사
func trade(t: Tower) -> void:
	if finished:
		return
	if not can_trade(t):
		return
	var cost := trade_cost(t)
	if coins < cost:
		message.emit("코인이 부족합니다", UI.DANGER)
		return
	coins -= cost
	var c := t.cell
	_remove(t)
	if randf() < trade_chance(t):
		var candidates := GameData.towers_of_grade(t.grade).filter(func(id): return id != t.id)
		if candidates.is_empty():
			candidates = GameData.towers_of_grade(t.grade)
		var swapped := _place(pick_id(candidates), c)
		tower_placed.emit(swapped, false)
		floating.emit("협상 성공!", swapped.center() + Vector2(0, -cell * 0.5), UI.SUCCESS)
		select(swapped)
	else:
		floating.emit("퇴사...", cell_center(c), UI.DANGER)
	hud_changed.emit()


# ------------------------------------------------------------------ 신화 각성 (조합)

## t(전설)가 각성할 신화 id. 해당 없으면 ""
func mythic_for(t: Tower) -> String:
	return GameData.mythic_of.get(t.id, "") if t != null else ""


## 조합 재료마다 필드에서 쓸 직원 (없으면 null). t 자신은 재료로 쓰지 않는다
func recipe_towers(t: Tower) -> Array:
	var mythic := mythic_for(t)
	if mythic == "":
		return []
	var used := [t]
	var result := []
	for need: String in GameData.MYTHICS[mythic].recipe:
		var found: Tower = null
		for other: Tower in towers:
			if other.id == need and not used.has(other):
				found = other
				break
		if found:
			used.append(found)
		result.append(found)
	return result


func can_awaken(t: Tower) -> bool:
	var parts := recipe_towers(t)
	return not finished and not parts.is_empty() and not parts.has(null) and mythic_unlocked(t)


## 직원 관리에서 해금한 신화만 각성할 수 있다
func mythic_unlocked(t: Tower) -> bool:
	var mythic := mythic_for(t)
	return mythic != "" and GameData.mythic_unlocked(Save.user, mythic)


## 전설 t 와 재료를 써서 t 자리에 신화를 앉힌다
func awaken(t: Tower) -> void:
	if not can_awaken(t):
		return
	var mythic := mythic_for(t)
	var c := t.cell
	for part: Tower in recipe_towers(t):
		_remove(part)
	_remove(t)
	var m := _place(mythic, c)
	session.max_grade = maxi(session.max_grade, m.grade)
	session.mythics = int(session.mythics) + 1
	tower_placed.emit(m, true)
	mythic_born.emit(m)
	floating.emit("신화 각성!", m.center() + Vector2(0, -cell * 0.5), GameData.grade_color(m.grade))
	select(m)
	hud_changed.emit()


func select(t: Tower) -> void:
	selected = t
	tower_selected.emit(t)


# ------------------------------------------------------------------ 팀 업그레이드

func team_multiplier(team: String) -> float:
	return 1.0 + 0.1 * (team_level.get(team, 1) - 1)


func upgrade_cost(team: String) -> int:
	return 50 * team_level[team]


func upgrade_team(team: String) -> bool:
	if finished:
		return false
	var cost := upgrade_cost(team)
	if coins < cost:
		message.emit("코인이 부족합니다", UI.DANGER)
		return false
	coins -= cost
	team_level[team] += 1
	for t: Tower in towers:
		if t.team == team:
			t.recalculate()
	hud_changed.emit()
	if selected:
		tower_selected.emit(selected)
	return true


# ------------------------------------------------------------------ 재화 / 효과

func add_coins(amount: int) -> void:
	coins += amount
	hud_changed.emit()


func floating_text(text: String, at: Vector2, color: Color) -> void:
	floating.emit(text, at, color)


func on_skill_used(t: Tower) -> void:
	session.skills += 1
	skill_cast.emit(t)


## 투사체. sheet 가 null 이면 기본 공격 (team 모양, grade 가 높을수록 크게), 아니면 스킬 스프라이트 시트의 가운데 프레임
func add_projectile(from: Vector2, target: Enemy, physical: float, magic: float, sheet, size: float, lifetime: float, team := "", grade := 1) -> void:
	var life_time := maxf(0.2, lifetime)
	projectiles.append({
		"pos": from, "target": target, "physical": physical, "magic": magic,
		"sheet": sheet, "size": size, "life": life_time, "age": 0.0, "team": team, "grade": grade,
		"speed": maxf(cell * 8.0, from.distance_to(target.pos) / (life_time * 0.8)),
		"dir": (target.pos - from).normalized(),
	})


func _update_projectiles(dt: float) -> void:
	for p in projectiles.duplicate():
		var target: Enemy = p.target
		if target.dead:
			projectiles.erase(p)
			continue
		p.age += dt
		var distance: float = p.pos.distance_to(target.pos)
		var step: float = p.speed * dt
		if distance <= maxf(step, p.size * 0.5) or p.age >= p.life:
			projectile_hit.emit(p)
			target.damage(p.physical, p.magic)
			projectiles.erase(p)
			continue
		p.dir = (target.pos - p.pos).normalized()
		p.pos += p.dir * step


## 스킬 이펙트 애니메이션 (게임 시간 기준으로 재생/삭제)
func add_effect(sheet: String, at: Vector2, size: float, lifetime: float) -> void:
	# 최소화/끄기에서는 시트 애니메이션을 아예 만들지 않는다 (드로우/업데이트 비용이 크다)
	if Save.effect_quality() != Save.FX_ON:
		return
	effects.append({"sheet": sheet, "pos": at, "size": size, "life": lifetime, "age": 0.0})


func _update_effects(dt: float) -> void:
	var keep := 0
	for i in effects.size():
		var fx: Dictionary = effects[i]
		fx.age += dt
		if fx.age < fx.life:
			if keep != i:
				effects[keep] = fx
			keep += 1
	if keep < effects.size():
		effects.resize(keep)


# ------------------------------------------------------------------ 스케줄러 (게임 시간 기준)

## 저장 후에도 효과가 제때 끝나도록 콜백 대신 효과와 대상을 기록한다.
func schedule_effect(kind: String, targets: Array, interval: float, a: float, b := 0.0, times := 1) -> void:
	if times > 0:
		_tasks.append({"left": interval, "interval": interval, "repeats": times,
				"kind": kind, "targets": targets, "a": a, "b": b})


func _run_tasks(dt: float) -> void:
	for task in _tasks.duplicate():
		task.left -= dt
		if task.left <= 0:
			for target in task.targets:
				match task.kind:
					"damage":
						target.damage(task.a, task.b)
					"defense_ratio":
						target.remove_defense_factor(Vector2(task.a, task.b))
					"defense":  # 이전 버전에서 저장된 고정 감소 효과만 만료 처리
						target.set_base_defense(target.base_defense + Vector2(task.a, task.b))
					"attack_buff", "speed_buff", "cooldown_reduction":
						target[task.kind] -= task.a
						target.recalculate()
			task.repeats -= 1
			if task.repeats > 0:
				task.left += task.interval
			else:
				_tasks.erase(task)


# ------------------------------------------------------------------ 종료

const ENDLESS_GOLD_PER_WAVE := 150


func _gold_reward(p_won: bool) -> int:
	if endless:
		return wave_index * ENDLESS_GOLD_PER_WAVE
	var reward := wave_index * 100 * (1 + 0.5 * (stage_id - 1))
	return roundi(reward * 1.5 if p_won else reward)


func _end(p_won: bool) -> void:
	if finished:
		return
	finished = true
	won = p_won
	wave_running = false
	select(null)
	# 게임이 끝나면 남은 이펙트와 투사체를 치운다
	projectiles.clear()
	effects.clear()
	if p_won:
		score += life * 50
	var gold := _gold_reward(p_won)
	var new_record := endless and Save.record_endless_round(wave_index)
	var first_clear := Save.record_stage_result(stage_id, p_won, score, gold)
	session.games = 1
	session.wins = 1 if p_won else 0
	if endless:
		session.round = wave_index
		# 최고 기록이 바뀌었거나 점수가 갱신됐을 수 있으니 랭킹을 올린다
		Account.queue_submit_endless_rank()
	var summary := {"kills": kills, "gold": gold, "score": score, "first_clear": first_clear,
			"wave": wave_index, "new_record": new_record, "seed": run_seed,
			"merges": int(session.merges), "hires": int(session.hires),
			"damage": int(session.damage), "mythics": int(session.mythics)}
	flush_session()
	hud_changed.emit()
	game_over.emit(p_won, summary)


## 이번 판 기록을 미션/업적에 반영하고 비운다 (끝났을 때, 또는 포기하고 나갈 때)
func flush_session() -> void:
	Save.record_session(session)
	session = NEW_SESSION.duplicate()


func set_speed(value: float) -> void:
	speed = value
	Save.set_game_speed(value)


# ------------------------------------------------------------------ 보스방 (고리 맵)

## 보스방에 보스가 버티고 있는 동안에는 보스만 공격할 수 있다 (프레임마다 한 번 계산해 둔다)
func _update_blocking() -> void:
	boss_blocking = false
	if has_boss_room:
		for e: Enemy in enemies:
			if not e.dead and e.anchored:
				boss_blocking = true
				return


func can_target(e: Enemy) -> bool:
	return not e.dead and not e.is_cloaked() and (e.anchored or not boss_blocking)
