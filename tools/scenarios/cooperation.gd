extends Node

var dev


func _shot(label: String) -> void:
	await dev.wait(0.35)
	if DisplayServer.get_name() != "headless":
		await dev.shot(label)


func _check_guide(first: String) -> ScrollContainer:
	var modal: Control = get_tree().get_nodes_in_group("ui_modal").back()
	var scroll: ScrollContainer = modal.find_children("*", "ScrollContainer", true, false).front()
	var labels := scroll.find_children("*", "Label", true, false)
	var texts := labels.map(func(l): return l.text)
	var titles := Battle.Cooperation.DEFS.values().map(func(d): return d.name)
	assert(texts.filter(func(t): return t in titles).front() == first)
	for tower_id in GameData.towers_of_grade(1):
		assert(GameData.towers[tower_id].towerName in texts)
	for d in Battle.Cooperation.DEFS.values():
		for tower_id in d.get("pair", []):
			assert(GameData.towers[tower_id].towerName in texts)
	for label: Label in labels:
		assert(label.get_theme_font_size("font_size") >= 26)
		assert(label.get_global_rect().end.x <= scroll.get_global_rect().end.x + 1)
	return scroll


func run(driver) -> void:
	if not OS.has_feature("editor") or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 바꾼 별도 테스트 프로젝트에서만 실행하세요.")
		get_tree().quit(1)
		return
	dev = driver
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.set_process(false)
	var a := b._place("tower_hr1", Vector2i(2, 2))
	var middle := b._place("tower_dv1", Vector2i(3, 2))
	var c := b._place("tower_sl1", Vector2i(4, 3))
	assert(b.cooperation.active.is_empty())
	assert(b.reposition(c, Vector2i(4, 2)))
	assert(a.in_startup and middle.in_startup and c.in_startup)
	assert(is_equal_approx(a.attack_speed, a.base_speed * 1.25))
	var dm := b._place("tower_dv4", Vector2i(2, 3))
	b._place("tower_sl4", Vector2i(3, 3))
	assert(a.in_project and is_equal_approx(a.magic, a.base_magic * 1.2))
	var extra := b._place("tower_dv4", Vector2i(4, 3))
	assert(is_equal_approx(a.magic, a.base_magic * 1.2))
	b._place("tower_hr4", Vector2i(7, 5))
	b._place("tower_sl5_1", Vector2i(7, 6))
	b._place("tower_hr5_1", Vector2i(3, 6))
	b._place("tower_hr7", Vector2i(3, 7))
	assert(b.hire_cost("") == 90 and b.hire_cost("hr") == 117)
	var cto := b._place("tower_dv5_1", Vector2i(6, 2))
	b._place("tower_dv7", Vector2i(7, 2))
	assert(b.cooperation.active.size() == 6)
	# 경영진 회의에 참여해도 먼 곳의 전설 직원까지 연결하지 않는다.
	assert("board" in b.cooperation.for_employee(cto))
	assert("board" not in b.cooperation.links[cto])
	assert(b.cooperation.links[cto].digital.size() == 1)
	assert(b.cooperation.for_employee(a).has("startup") and "board" not in b.cooperation.for_employee(a))
	var boss := Enemy.new("boss", 500.0, b)
	b.enemies.append(boss)
	boss.set_base_defense(Vector2.ZERO)
	boss.damage(100, 0, a.id)
	assert(is_equal_approx(boss.hp, 380.0))
	var normal := Enemy.new("printer", 500.0, b)
	normal.set_base_defense(Vector2.ZERO)
	b.enemies.append(normal)
	normal.damage(0, 100, cto.id, true)
	assert(is_equal_approx(boss.hp, 350.0) and is_equal_approx(normal.hp, 400.0))
	var coins := b.coins
	normal.kill(a.id)
	assert(b.coins - coins == 10)
	b.enemies.clear()
	b.select(dm)
	stage._refresh_hud()
	await dev.wait(2.5)
	await _shot("links")
	b.start_wave()
	stage._open_cooperation()
	assert(b.paused)
	await _shot("teams")
	var scroll := _check_guide("신규 프로젝트")
	scroll.scroll_vertical = 100000
	await _shot("teams_bottom")
	assert(dev.press("닫기"))
	await dev.wait(0.35)
	assert(not b.paused)
	assert(EndlessRun.write(b, false))
	var clone := Battle.new()
	clone.setup(4, 72.0, true)
	EndlessRun.restore(clone, EndlessRun.read())
	assert(clone.cooperation.active.size() == 6 and clone.towers[0].in_startup)
	clone.free()
	b._remove(middle)
	assert(not a.in_startup and is_equal_approx(a.attack_speed, a.base_speed))
	b._remove(dm)
	assert(a.in_project)
	b._remove(extra)
	assert(not a.in_project and is_equal_approx(a.magic, a.base_magic))
	b._remove(cto)
	assert(not b.cooperation.active.has("board") and not b.cooperation.active.has("digital"))
	assert(b.cooperation.for_employee(cto).is_empty())
	b.select(b.tower_at_cell(Vector2i(7, 2)))
	stage._open_cooperation()
	await _shot("missing_partner")
	_check_guide("디지털 전환")
	assert(dev.press("닫기"))
	await dev.wait(0.35)
	b.select(null)
	stage._refresh_hud()
	await _shot("hud")
	stage._open_cooperation()
	await _shot("all_teams")
	_check_guide("스타트업")
	dev.finish()
