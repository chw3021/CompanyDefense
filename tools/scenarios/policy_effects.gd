# 격리된 프로젝트에서 사내 정책이 실제 전투 계산에 반영되는지 검사한다.
extends Node


func _battle(ids: Array, stage := 4) -> Battle:
	var b := Battle.new()
	b.setup(stage, 72.0)
	b.rng.seed = 3021
	for id in ids:
		b.policy_history.append({"id": id, "round": 10})
	if b.endless:
		b.wave_index = 10  # 11라운드에서 시작해 다음 정책 선택과 보스 정비를 피한다.
		b.wave_running = true
	return b


func _check_economy() -> void:
	var b := _battle(["budget", "bounty", "exit"])
	b.coins = 80
	assert(b.hire_cost() == 80 and b.hire() and b.coins == 0)
	Save.set_hire_team("dv")
	b.coins = 103
	assert(b.hire_cost() == 104 and not b.hire() and b.coins == 103)
	b.coins += 1
	assert(b.hire() and b.coins == 0 and b.towers[1].team == "dv")
	Save.set_hire_team("")
	var first: Tower = b.towers[0]
	var second: Tower = b.towers[1]
	first.locked = true
	b.sell(first)
	assert(b.coins == 0 and b.towers.has(first))
	first.locked = false
	# 두 직원을 미리 조회하는 것만으로 첫 환급 혜택을 쓰면 안 된다.
	assert(Battle.sell_price(first) == 100 and Battle.sell_price(second) == 100)
	b.sell(first)
	assert(b.coins == 100 and Battle.sell_price(second) == 50)
	b.sell(second)
	assert(b.coins == 150)
	b._next_round()
	assert(b.coins == 150 + 119)  # (30 + 11 × 10) × 85%
	var third := b._place("tower_hr2", b.desk_cells[0])
	assert(Battle.sell_price(third) == 200)
	b.sell(third)
	assert(b.coins == 150 + 119 + 200)
	for kind in ["printer", "boss", "boss_armor"]:
		var e := Enemy.new(kind, 10, b)
		b.enemies.append(e)
		var before := b.coins
		var reward := int(e.type.reward) + (500 if e.is_boss() else 0)
		e.kill()
		assert(b.coins == before + reward)
	assert(b.relics == 2)
	b.free()


func _check_stats() -> void:
	var b := _battle(["short_week", "focus"])
	var developer := b._place("tower_dv2", b.desk_cells[0])
	var sales := b._place("tower_sl1", b.desk_cells[1])
	var skill_range := developer.skill.range_px
	assert(is_equal_approx(developer.magic, developer.base_magic * 1.35))
	assert(is_equal_approx(sales.attack_speed, sales.base_speed * 0.9))
	b.policy_history.append({"id": "dev_invest", "round": 20})
	b.policy_history.append({"id": "remote", "round": 30})
	var hr := b._place("tower_hr1", b.desk_cells[2])
	for t: Tower in b.towers:
		for i in 3:
			t.recalculate()
		assert(is_equal_approx(t.attack_speed, t.base_speed * 0.9))
		assert(is_equal_approx(t.skill.cooldown, t.skill.base_cooldown * 0.85))
		assert(is_equal_approx(t.range_px, (float(t.data.towerAttackRange) + 1.0) * b.cell))
	assert(is_equal_approx(developer.physical, developer.base_physical * 1.35))
	assert(is_equal_approx(developer.magic, developer.base_magic * 1.35 * 1.5))
	assert(is_equal_approx(sales.physical, sales.base_physical * 1.35 * 0.85))
	assert(is_equal_approx(sales.magic, sales.base_magic * 1.35 * 0.85))
	assert(is_equal_approx(hr.physical, hr.base_physical * 1.35))
	assert(developer.skill.range_px == skill_range)
	# 사거리 3칸인 영업 직원은 4칸까지 닿아도 투사체 없이 직접 타격해야 한다.
	var e := Enemy.new("printer", 1000, b)
	e.pos = sales.center() + Vector2.RIGHT * b.cell * 3.5
	b.enemies.append(e)
	sales.target = e
	sales._resolve_attack()
	assert(e.hp < e.max_hp and b.projectiles.is_empty())
	developer.target = e
	developer._resolve_attack()
	assert(b.projectiles.size() == 1)
	var magic := developer.magic
	developer.buff_attack(0.5, 1.0)
	assert(is_equal_approx(developer.magic, magic * 1.5))
	b._run_tasks(1.0)
	assert(is_equal_approx(developer.magic, magic))
	b.free()


func _check_dinner() -> void:
	var b := _battle(["dinner"])
	var hr := b._place("tower_hr6_3", b.desk_cells[0])
	var ally := b._place("tower_sl1", b.desk_cells[1])
	var e := Enemy.new("printer", 1000, b)
	b.enemies.append(e)
	var defense := e.pdef
	hr.skill._elapsed = hr.skill.cooldown
	hr.skill.use(hr)
	assert(ally.speed_buff > 0 and e.pdef < defense)
	# 같은 스킬의 적 약화는 6초, 아군 강화만 9초 동안 지속된다.
	b._run_tasks(6.0)
	assert(ally.speed_buff > 0 and is_equal_approx(e.pdef, defense))
	b._run_tasks(2.99)
	assert(ally.speed_buff > 0)
	b._run_tasks(0.02)
	assert(is_zero_approx(ally.speed_buff) and b._tasks.is_empty())
	b.free()


func _check_referral() -> void:
	var b := _battle(["referral"])
	Save.set_hire_team("sl")
	b.coins = 2000 * 130
	var promoted := 0
	for i in 2000:
		assert(b.hire())
		var t: Tower = b.towers.front()
		assert(t.team == "sl" and t.grade in [1, 2])
		if t.grade == 2:
			promoted += 1
		b._remove(t)
	assert(b.coins == 0 and b.session.hires == 2000 and b.session.max_grade == 2)
	assert(promoted >= 150 and promoted <= 250, "2성 고용 %d/2000" % promoted)
	Save.set_hire_team("")
	b.free()


func _check_venture() -> void:
	var b := _battle(["venture"])
	var kept := 0
	for i in 1000:
		var base := b._place("tower_dv5_1", b.desk_cells[0])
		var hr := b._place("tower_hr5_1", b.desk_cells[1])
		var sales := b._place("tower_sl5_2", b.desk_cells[2])
		b.awaken(base)
		assert(b.selected.id == "tower_dv6_1" and not b.towers.has(base))
		assert(b.towers.size() in [1, 2])
		if b.towers.size() == 2:
			assert(b.towers.has(hr) != b.towers.has(sales))
			kept += 1
		for t: Tower in b.towers.duplicate():
			b._remove(t)
	assert(b.session.mythics == 1000)
	assert(kept >= 250 and kept <= 350, "신화 재료 보존 %d/1000" % kept)
	b.free()


func _check_training() -> void:
	# 일반 정책이 거의 소진된 뒤 연수를 두 번 받아도 직접 구매한 팀 강화 비용은 그대로다.
	var b := _battle(["budget", "bounty", "remote", "referral", "exit", "venture", "focus", "dinner"])
	var employee := b._place("tower_dv1", b.desk_cells[0])
	var cost := b.upgrade_cost("dv")
	b.policy_history.append({"id": "train_dv", "round": 90})
	b.policy_history.append({"id": "train_dv", "round": 100})
	employee.recalculate()
	assert(is_equal_approx(employee.magic, employee.base_magic * 1.2))
	assert(b.team_multiplier("hr") == 1.0 and b.upgrade_cost("dv") == cost)
	assert(b.upgrade_team("dv") and b.team_level.dv == 2)
	assert(is_equal_approx(employee.magic, employee.base_magic * 1.3))
	b.free()


func _check_normal_stage() -> void:
	var b := _battle(["budget", "short_week", "exit", "bounty", "remote", "focus"], 1)
	var t := b._place("tower_sl1", b.desk_cells[0])
	assert(not b.has_policy("budget") and b.hire_cost() == 100)
	assert(t.physical == t.base_physical and t.attack_speed == t.base_speed)
	assert(t.skill.cooldown == t.skill.base_cooldown and t.range_px == 3.0 * b.cell)
	assert(Battle.sell_price(t) == 50)
	var before := b.coins
	var boss := Enemy.new("boss", 100, b)
	b.enemies.append(boss)
	boss.kill()
	assert(b.coins == before + int(boss.type.reward))
	b.free()


func run(dev) -> void:
	if not OS.is_debug_build() or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 변경한 테스트 복사본에서만 실행하세요.")
		get_tree().quit(1)
		return
	Save.reset()
	Save.create_user("테스터")
	Save.set_hire_team("")
	for id in GameData.tower_ids:
		Save.user.towers[id] = GameData.MYTHIC_UNLOCK_LEVEL
	_check_economy()
	_check_stats()
	_check_dinner()
	_check_referral()
	_check_venture()
	_check_training()
	_check_normal_stage()
	dev.say("policy_effects PASS")
	dev.finish()
