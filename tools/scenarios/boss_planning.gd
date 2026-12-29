# 격리된 프로필에서 보스 배치 미리보기, 직원 잠금과 신화 각성 확인을 검사한다.
extends Node


func _mouse(view: BattleView, point: Vector2, pressed: bool) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = pressed
	click.position = point
	view.handle_input(click)


func _hover(view: BattleView, point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = point
	view.handle_input(motion)


func run(dev) -> void:
	if not OS.is_debug_build() or (ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스" and Save.has_user()):
		push_error("비어 있는 테스트 프로필에서 실행하세요.")
		get_tree().quit(1)
		return
	Save.reset()
	Save.create_user("테스터")
	Save.set_merge_auto_grade(1)
	Save.set_merge_auto_team("")
	for id in GameData.tower_ids:
		Save.user.towers[id] = GameData.MYTHIC_UNLOCK_LEVEL
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	var view: BattleView = stage.view
	b.set_process(false)
	var outer := Vector2i(0, 4)
	var corner := Vector2i(2, 2)
	var inner := Vector2i(3, 3)
	var src := b._place("tower_dv1", outer)
	var sales := b._place("tower_sl1", corner)
	var twin := b._place(src.id, inner)
	assert(not src.reaches_boss_from(outer) and src.reaches_boss_from(corner))
	assert(not sales.reaches_boss_from(corner) and sales.reaches_boss_from(inner))
	assert(b.boss_reach_count() == 1)
	b._begin_rest("보스 등장 전 정비")
	await dev.frames(3)
	if DisplayServer.get_name() != "headless":
		await dev.wait(2.6)
		await dev.shot("boss_setup")
	assert("1/3명" in stage._setup_label.text)
	_mouse(view, src.center(), true)
	_hover(view, twin.center())
	assert(view.boss_move_preview() == -1)  # 승진은 예측하지 않는다.
	_hover(view, b.cell_center(Vector2i(2, 3)))
	assert(view.boss_move_preview() == 2 and "이동 후 2/3명" in stage._setup_label.text)
	_hover(view, sales.center())
	assert(view.boss_move_preview() == 2)
	if DisplayServer.get_name() != "headless":
		await dev.shot("boss_reach")
	_mouse(view, sales.center(), false)
	assert(src.cell == corner and sales.cell == outer and b.boss_reach_count() == 2)
	assert(view.boss_move_preview() == -1 and "이동 후" not in stage._setup_label.text)
	assert(b.boss_reach_delta(sales, inner, twin) == 0)  # 교환 상대가 사거리 밖으로 간다.

	b.select(twin)
	stage._on_sell_pressed()
	assert(stage._sell_armed == twin)
	stage._card_widgets.lock_btn.pressed.emit()
	assert(twin.locked and stage._sell_armed == null)
	assert(stage._card_widgets.sell.disabled and stage._card_widgets.trade.disabled)
	assert(not src.can_merge_with(twin) and not twin.can_merge_with(src))
	var coins := b.coins
	b.merge(src, twin)
	b.sell(twin)
	b.trade(twin)
	assert(b.merge_auto_pairs_count() == 0 and b.merge_auto() == 0)
	assert(b.towers.size() == 3 and b.coins == coins and twin in b.towers)
	assert(b.reposition(twin, Vector2i(2, 4)) and twin.locked)
	b._place(src.id, Vector2i(2, 5))
	assert(b.merge_auto() == 1 and twin in b.towers)
	var data := EndlessRun._snapshot(b, false)
	var resumed := Battle.new()
	resumed.setup(4, b.cell, true)
	EndlessRun.restore(resumed, data)
	assert(resumed.tower_at_cell(twin.cell).locked and resumed.boss_reach_count() == b.boss_reach_count())
	resumed.free()

	var cto := b._place("tower_dv5_1", Vector2i(3, 2))
	var hr := b._place("tower_hr5_1", Vector2i(4, 2))
	b._place("tower_sl5_2", Vector2i(5, 2))
	b.toggle_lock(hr)
	var spare := b._place(hr.id, Vector2i(6, 2))
	assert(spare in b.recipe_towers(cto) and hr not in b.recipe_towers(cto))
	b.sell(spare)
	b.toggle_lock(cto)
	b.select(cto)
	b.awaken(cto)
	assert(cto in b.towers and hr in b.towers)
	await dev.frames(3)
	if DisplayServer.get_name() != "headless":
		await dev.wait(1.5)
		await dev.shot("employee_lock")
	stage._card_widgets.awaken.pressed.emit()
	assert(dev.press("취소"))
	await dev.frames(2)
	assert(cto in b.towers and hr in b.towers)
	stage._card_widgets.awaken.pressed.emit()
	assert(dev.press("각성하기"))
	assert(cto not in b.towers and hr not in b.towers)
	assert(b.selected.id == "tower_dv6_1" and b.selected.locked)
	assert(b.selected.reaches_boss_from(outer))  # 신화 개발팀은 사거리 5칸.
	stage._card_widgets.lock_btn.pressed.emit()
	assert(not b.selected.locked and not stage._card_widgets.sell.disabled)
	dev.say("boss_planning PASS")
	dev.finish()
