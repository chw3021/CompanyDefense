extends Node

var dev


func _shot(label: String) -> void:
	await dev.wait(0.35)
	if DisplayServer.get_name() != "headless":
		await dev.shot(label)


func run(driver) -> void:
	if not OS.has_feature("editor") or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 바꾼 별도 테스트 프로젝트에서만 실행하세요.")
		get_tree().quit(1)
		return
	dev = driver
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	_mechanics()
	_check_previous_version()
	await UI.go("res://scenes/main.tscn")
	var home = get_tree().current_scene
	home._content.get_child(-1)._open_stage(4)
	await _shot("start")
	assert(dev.press("대표 스킬"))
	await _shot("loadout")
	assert(dev.press("1번 해제"))
	assert(dev.find_button(home, "선택 완료").disabled)
	var equip: Button = home.find_child("Equip_hire", true, false)
	equip.pressed.emit()
	assert(dev.press("선택 완료"))
	assert(Battle.Orders.equipped() == ["overtime", "hire"])
	await dev.wait(0.4)
	assert(dev.press("바로 시작"))
	await dev.wait(2.5)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.set_process(false)
	assert(b.orders == ["overtime", "hire"])
	assert(stage._order_buttons.hire.disabled)
	b.start_wave()
	b.advance(0.1)
	await dev.frames(3)
	assert(dev.press("긴급 채용"))
	assert(b.towers.size() == 3 and b.session.hires == 3)
	assert(dev.press("야근 지시"))
	assert(b.order_active.has("overtime") and stage._order_buttons.overtime.disabled)
	for i in 10:
		b.advance(0.1)
	await _shot("cast")
	var data := EndlessRun.read()
	assert(data.order_active.overtime == 8 and data.order_cooldowns.hire == 100)
	var copy := Battle.new()
	copy.setup(4, 72.0, true)
	EndlessRun.restore(copy, data)
	assert(copy.orders == b.orders)
	assert(copy.towers.size() == 3 and copy.towers.front().attack_speed >= copy.towers.front().base_speed * 2)
	copy.advance(2.5)
	assert(copy.order_active.overtime == 8)
	copy.paused = false
	for i in 80:
		copy.advance(0.1)
	assert(not copy.order_active.has("overtime"))
	assert(is_equal_approx(copy.order_cooldowns.hire, 92.0))
	copy.free()
	assert(not Battle.Orders.activate(b, "hire"))
	assert(b.towers.size() == 3)
	await dev.tap(stage._pause_button.get_global_rect().get_center())
	await dev.wait(0.2)
	assert(not stage._order_row.visible and stage._setup_bar.visible)
	await _shot("pause")
	dev.finish()


func _check_previous_version() -> void:
	var b := Battle.new()
	b.setup(4, 72.0)
	b.wave_index = 8
	b._next_round()
	assert(b.policy_options.size() == 3)
	assert(b.choose_policy(b.policy_options.front(), 10))
	b.wave_index = 18
	b._next_round()
	var data := EndlessRun._snapshot(b, false)
	data.version = 4
	for key in ["orders", "order_cooldowns", "order_active"]:
		data.erase(key)
	var payload := Marshalls.variant_to_base64(data)
	var file := FileAccess.open(EndlessRun.PATH, FileAccess.WRITE)
	file.store_string(payload.sha256_text() + payload)
	file.close()
	var old := EndlessRun.read()
	assert(old.version == EndlessRun.VERSION and old.orders == Battle.Orders.DEFAULT)
	assert(old.order_cooldowns.is_empty() and old.order_active.is_empty())
	assert(old.policy_history == b.policy_history and old.policy_options == b.policy_options)
	assert(old.policy_rounds == [20] and old.policy_history.size() == 1)
	b.free()
	EndlessRun.clear()


func _mechanics() -> void:
	var b := Battle.new()
	b.setup(4, 72.0)
	var base := b._place("tower_dv1", Vector2i(3, 4))
	var chaos := Enemy.new("boss_chaos", 999999, b)
	chaos.anchor(b.boss_room)
	b.enemies.append(chaos)
	var laptop := Enemy.new("laptop", 1000, b)
	b.enemies.append(laptop)
	laptop.pos = base.center()
	b._update_blocking()
	assert(b.boss_blocking and base._find_target() == chaos)
	assert(not Battle.Orders.activate(b, "meeting"))
	b.start_wave()
	assert(Battle.Orders.activate(b, "meeting"))
	var timer := chaos.ability_timer
	b.advance(0.1)
	assert(chaos.ability_timer == timer and laptop.pos == base.center())
	assert(not Battle.Orders.activate(b, "meeting"))
	b.resting = true
	b.advance(4.0)
	assert(is_equal_approx(b.order_active.meeting, 2.9))
	b.resting = false
	Battle.Orders.advance(b, 2.9)
	assert(b.order_active.is_empty())
	b.orders = ["outage", "delegate"]
	b.target_mode = "boss"
	assert(Battle.Orders.activate(b, "delegate"))
	assert(not b.boss_blocking and base._find_target() == laptop)
	assert(laptop.shield > 0 and Battle.Orders.activate(b, "outage"))
	assert(laptop.shield == 0 and Enemy.new("laptop", 15, b).shield == 0)
	var plant := Enemy.new("plant", 1000, b)
	var water := Enemy.new("water", 1000, b)
	b.enemies.append(plant)
	b.enemies.append(water)
	plant.hp = 10
	water.ability_timer = 0
	water.update(0.05)
	plant.update(0.1)
	laptop.update(3.5)
	assert(plant.hp == 10 and laptop.shield == 0)
	Battle.Orders.advance(b, 10.0)
	assert(b.boss_blocking and base._find_target() == chaos)
	plant.update(0.1)
	laptop.update(0.1)
	assert(plant.hp > 10 and laptop.shield > 0)
	b.orders = ["bonus", "hire"]
	b.hire_blocked = true
	assert(not Battle.Orders.activate(b, "hire") and not b.order_cooldowns.has("hire"))
	b.hire_blocked = false
	base.skill._elapsed = 0
	assert(Battle.Orders.activate(b, "bonus") and base.skill.ready_ratio() == 1)
	var paid := b.coins
	assert(Battle.Orders.activate(b, "hire"))
	assert(b.coins == paid and b.towers.size() == 4)
	b.free()
	b = Battle.new()
	b.setup(7, 72.0)
	b.orders = ["hire", "bonus"]
	for i in 12:
		b._place("tower_dv1", b.desk_cells[i])
	b.start_wave()
	assert(not Battle.Orders.activate(b, "hire"))
	assert(b.towers.size() == 12 and not b.order_cooldowns.has("hire"))
	b.free()
