## 무한 야근 한 판의 기기 내 저장. 계정 진행도와 분리해 자동 업로드를 일으키지 않는다.
class_name EndlessRun
extends RefCounted

const VERSION := 5
const Channel = preload("res://scripts/autoload/service_channel.gd")
static var PATH := Channel.prefix + "endless.run"
static var WEB_KEY := "CompanyDefense.live.endless" if Channel.live else "CompanyDefense.endless"
const BATTLE_FIELDS := [
	"life", "coins", "relics", "kills", "score", "wave_index", "wave_running", "round_left",
	"resting", "rest_reason", "rest_coin_used", "revive_used", "revive_pending", "_crowd_warned",
	"event_id", "event_label", "hire_blocked", "coin_mult", "team_level", "session", "templates",
	"run_seed", "_time", "_pending", "_since_spawn", "_spawn_delay",
	"relic_candidate", "staff_stats", "boss_history", "partial_stats",
	"policy_history", "policy_options", "policy_rounds", "policy_exit_used",
	"orders", "order_cooldowns", "order_active",
]
const ENEMY_FIELDS := [
	"type_id", "pos", "max_hp", "hp", "spawn_index", "base_defense", "progress", "_path_index", "anchored",
	"stun_left", "slow_left", "slow_factor", "shield", "ability_timer", "hold", "haste_left",
	"haste_factor", "cloak_left", "dash_left", "_since_hit", "boss_spawn_time",
]
const TOWER_FIELDS := [
	"id", "cell", "attack_buff", "speed_buff", "cooldown_reduction", "attack_cooldown",
	"attacking", "attack_elapsed", "attack_duration", "buff_glow", "stun_left", "reposition_cd", "locked",
]


static func _fields(obj: Object, keys: Array) -> Dictionary:
	var values := {}
	for key in keys:
		values[key] = obj.get(key)
	return values


static func _apply(obj: Object, keys: Array, values: Dictionary) -> void:
	for key in keys:
		obj.set(key, values[key])


static func _snapshot(battle: Battle, from_give_up: bool) -> Dictionary:
	var data := _fields(battle, BATTLE_FIELDS)
	data.version = VERSION
	data.owner = Account.uid
	data.service_channel = Channel.tag
	data.stage_id = battle.stage_id
	data.from_give_up = from_give_up
	data.rng_state = battle.rng.state
	data.selected = battle.towers.find(battle.selected)
	data.enemies = []
	data.towers = []
	data.projectiles = []
	data.tasks = []
	# 객체 참조는 이번 저장 안에서만 쓰는 배열 인덱스로 치환한다.
	for e: Enemy in battle.enemies:
		data.enemies.append(_fields(e, ENEMY_FIELDS))
	for t: Tower in battle.towers:
		var row := _fields(t, TOWER_FIELDS)
		row.target = battle.enemies.find(t.target)
		row.skill_elapsed = t.skill._elapsed
		data.towers.append(row)
	for p in battle.projectiles:
		var index := battle.enemies.find(p.target)
		if index >= 0:
			var shot: Dictionary = p.duplicate()
			shot.target = index
			data.projectiles.append(shot)
	for task in battle._tasks:
		var item: Dictionary = task.duplicate()
		item.on_towers = not task.targets.is_empty() and task.targets.front() is Tower
		var pool := battle.towers if item.on_towers else battle.enemies
		item.targets = []
		for target in task.targets:
			var index := pool.find(target)
			if index >= 0:
				item.targets.append(index)
		if not item.targets.is_empty():
			data.tasks.append(item)
	return data


static func restore(battle: Battle, data: Dictionary) -> void:
	_apply(battle, BATTLE_FIELDS, data)
	battle.rng.seed = battle.run_seed
	battle.rng.state = data.rng_state
	for row in data.enemies:
		var e := Enemy.new(row.type_id, row.max_hp, battle)
		_apply(e, ENEMY_FIELDS, row)
		e.set_base_defense(row.base_defense)
		e.hp_trail = e.hp_ratio()
		battle.enemies.append(e)
	battle._update_blocking()
	for row in data.towers:
		var t := battle._place(row.id, row.cell)
		_apply(t, TOWER_FIELDS, row)
		t.spawn_anim = 0.0
		t.skill._elapsed = row.skill_elapsed
		t.target = battle.enemies[row.target] if row.target >= 0 else null
		t.recalculate()
	if data.selected >= 0:
		battle.selected = battle.towers[data.selected]
	for p in data.projectiles:
		var shot: Dictionary = p.duplicate()
		shot.target = battle.enemies[p.target]
		battle.projectiles.append(shot)
	for task in data.tasks:
		var item: Dictionary = task.duplicate()
		var pool := battle.towers if task.on_towers else battle.enemies
		item.targets = task.targets.map(func(i): return pool[i])
		if task.kind == "defense_ratio":
			for enemy: Enemy in item.targets:
				enemy.add_defense_factor(Vector2(task.a, task.b))
		battle._tasks.append(item)
	# 정비는 end_rest()가 다음 라운드를 여므로 수동 일시정지와 겹치지 않게 한다.
	battle.paused = not battle.resting and (battle.wave_running or battle.revive_pending)


static func write(battle: Battle, from_give_up: bool) -> bool:
	if not battle.endless or battle.finished:
		return false
	# 정수 시드와 벡터를 손실 없이 보존하고, 중간에 끊긴 저장은 읽지 않는다.
	var payload := Marshalls.variant_to_base64(_snapshot(battle, from_give_up))
	var text := payload.sha256_text() + payload
	if OS.has_feature("web"):
		# 페이지가 닫히기 전 비동기 파일 동기화를 기다릴 수 없어 동기 저장한다.
		# 웹 브리지가 JS 불리언을 정수로 넘기는 경우에도 쓰기 결과를 구분한다.
		var result = JavaScriptBridge.eval("(function(){try{localStorage.setItem('%s','%s');return 'saved';}catch(e){return 'failed';}})()" % [WEB_KEY, text])
		return str(result) == "saved"
	var file := FileAccess.open(PATH + ".tmp", FileAccess.WRITE)
	if not file:
		return false
	file.store_string(text)
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok and DirAccess.rename_absolute(PATH + ".tmp", PATH) == OK


static func read() -> Dictionary:
	var text := ""
	if OS.has_feature("web"):
		text = JavaScriptBridge.eval("(function(){try{return localStorage.getItem('%s')||'';}catch(e){return '';}})()" % WEB_KEY)
	elif FileAccess.file_exists(PATH):
		text = FileAccess.get_file_as_string(PATH)
	if text.length() <= 64 or text.substr(64).sha256_text() != text.left(64):
		return {}
	var data = Marshalls.base64_to_variant(text.substr(64), false)
	if not data is Dictionary or not Channel.matches(data) or data.get("version") not in [1, 2, 3, 4, VERSION] or data.get("owner") != Account.uid:
		return {}
	var id: int = data.get("stage_id", 0)
	if not StageDefs.STAGES.has(id) or not StageDefs.is_endless(id) or not Save.is_stage_unlocked(id):
		return {}
	for row in data.towers:
		if not GameData.towers.has(row.id) or not data.templates.has(row.id):
			return {}
	for row in data.enemies:
		if not StageDefs.ENEMIES.has(row.type_id):
			return {}
	if data.version == 1:
		# 이미 등장한 적과 대기열은 기존 능력치를 유지한다. 고정 감소분은 기존 타이머가 복구한다.
		for row in data.enemies:
			row.spawn_index = 0
			row.base_defense = Vector2(row.pdef, row.mdef)
		for spawn in data._pending:
			spawn.append(0)
	if data.version < 3:
		# 기존 전투의 누적 피해와 미션 진행도는 그대로 두고 상세 내역만 복귀 시점부터 집계한다.
		data.relic_candidate = ""
		data.staff_stats = {}
		data.boss_history = []
		data.partial_stats = true
		for row in data.towers:
			row.locked = false
		for row in data.enemies:
			row.boss_spawn_time = -1.0
	if data.version < 4:
		# 이전 버전은 지나간 라운드를 다시 추첨하지 않고 다음 10의 배수부터 시작한다.
		data.policy_history = []
		data.policy_options = []
		data.policy_rounds = []
		data.policy_exit_used = false
	if data.version < 5:
		data.orders = Battle.Orders.equipped()
		data.order_cooldowns = {}
		data.order_active = {}
		data.version = VERSION
	if not Battle.Orders.valid(data.orders):
		return {}
	return data


static func clear() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("try{localStorage.removeItem('%s');}catch(e){}" % WEB_KEY)
	elif FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(PATH)
