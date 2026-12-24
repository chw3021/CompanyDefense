# 이동 직후 같은 위치의 자동 승진 버튼을 눌러도 퇴사가 되지 않는지 확인한다.
extends Node


func drag(start: Vector2, end: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = start
	get_viewport().push_input(down, true)
	await get_tree().process_frame
	var move := InputEventMouseMotion.new()
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	move.position = end
	move.relative = end - start
	get_viewport().push_input(move, true)
	await get_tree().process_frame
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = end
	get_viewport().push_input(up, true)
	await get_tree().process_frame


func run(dev) -> void:
	if ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스" or not OS.is_debug_build():
		push_error("앱 이름을 변경한 테스트 복사본에서만 실행하세요.")
		get_tree().quit(1)
		return
	Save.reset()
	Save.create_user("테스터")
	Save.set_effect_quality(Save.FX_ON)
	Save.set_merge_auto_grade(1)
	Save.set_merge_auto_team("")
	await UI.go("res://scenes/stage.tscn")
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.set_process(false)
	var cells := b.desk_cells
	var mover := b._place("tower_dv1", cells[0])
	b._place("tower_hr1", cells[1])
	b._place("tower_hr1", cells[2])
	var other := b._place("tower_sl1", cells[3])
	b.hud_changed.emit()
	await dev.frames(4)
	var xform: Transform2D = stage.view.get_global_transform_with_canvas()
	var promote: Vector2 = stage._merge_button.get_global_rect().get_center()
	await dev.tap(xform * mover.center())
	assert(b.selected == mover and stage._card.visible)
	stage._on_sell_pressed()
	assert(stage._sell_armed == mover)
	await drag(xform * mover.center(), xform * b.cell_center(cells[4]))
	assert(mover.cell == cells[4] and mover.reposition_cd > 0)
	assert(b.selected == null and stage._sell_armed == null and not stage._card.visible)
	assert(stage._merge_button.is_visible_in_tree())
	await dev.tap(promote)
	assert(b.session.merges == 1 and mover in b.towers and b.towers.size() == 3)
	await drag(xform * other.center(), xform * mover.center())
	assert(other.cell == cells[4] and mover.cell == cells[3] and b.selected == null)
	await drag(xform * other.center(), xform * b.cell_center(cells[5]))
	assert(other.cell == cells[4] and b.selected == null)
	var twin := b._place(mover.id, cells[5])
	await drag(xform * twin.center(), xform * mover.center())
	assert(b.session.merges == 2 and b.selected == null and stage._hint_card.visible)

	# 성과 압박은 강화 대상에게 적용되고, 옮긴 뒤에도 예전 칸에 시트가 남지 않는다.
	var caster := b._place("tower_hr5_1", cells[6])
	var strongest := b._place("tower_dv6_1", cells[7])
	strongest.base_magic = 10000
	strongest.recalculate()
	var before := strongest.magic
	assert(caster.skill._apply(caster))
	assert(strongest.magic > before and strongest.cooldown_reduction > 0)
	assert(b.effects.is_empty())
	b.select(strongest)
	assert(b.reposition(strongest, cells[8]))
	assert(b.selected == null and strongest.cooldown_reduction > 0)
	b._run_tasks(caster.skill.duration)
	assert(is_equal_approx(strongest.magic, before) and is_zero_approx(strongest.cooldown_reduction))
	dev.say("placement PASS")
	dev.finish()
