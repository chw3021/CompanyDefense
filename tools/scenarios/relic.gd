# 보스 유물 획득, 특수 직원 배치 전후의 선택 유지, 퇴사 확인을 검사한다.
extends Node

var dev


func _shot(name: String) -> void:
	if DisplayServer.get_name() != "headless":
		await dev.shot(name)


func run(p_dev) -> void:
	dev = p_dev
	Save.reset()
	Save.create_user("테스터")
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 1)
	await dev.wait(2.6)
	var screen = get_tree().current_scene
	var battle: Battle = screen.battle
	battle.coins = 3000
	for i in 12:
		battle.hire()
	battle.merge_all(1)
	battle.select(null)
	await dev.wait(0.5)
	await _shot("relic_00_field")

	var boss := Enemy.new("boss", 10.0, battle)
	battle.enemies.append(boss)
	boss.kill()
	await dev.wait(0.3)
	dev.say("relic after boss: %s" % ("OK" if battle.relics == 1 else "FAILED (%d)" % battle.relics))
	await _shot("relic_01_button")

	dev.say("relic button visible: %s" % ("OK" if screen._relic_button.is_visible_in_tree() else "FAILED"))
	var original: Tower = battle.towers.front()
	for selected in [null, original]:
		if selected != null:
			battle.relics += 1
			battle.hud_changed.emit()
		battle.select(selected)
		var before := battle.towers.size()
		screen._relic_button.pressed.emit()
		await dev.wait(0.25)
		dev.press("배치하기")
		await dev.wait(0.3)
		var special: Tower = battle.towers.back()
		var placed := (battle.towers.size() == before + 1
				and GameData.is_special(special.data) and battle.relics == 0)
		dev.say("summon special: %s" % ("OK " + special.name if placed else "FAILED"))
		if selected == null:
			var basic: bool = (battle.selected == null and screen._hint_card.visible
					and not screen._card.visible and screen._upgrades.visible)
			dev.say("keep default panel: %s" % ("OK" if basic else "FAILED"))
			await _shot("relic_02_special")
		else:
			var detail: bool = (battle.selected == original and screen._card.visible
					and not screen._hint_card.visible and screen._card_widgets.name.text == original.name)
			dev.say("keep selected employee: %s" % ("OK" if detail else "FAILED"))
			await _shot("relic_02_selected")

	battle.select(battle.towers.back())
	var count := battle.towers.size()
	dev.press("퇴사")
	await dev.wait(0.2)
	dev.say("sell first tap keeps tower: %s" % ("OK" if battle.towers.size() == count else "FAILED"))
	await _shot("relic_03_sell_armed")
	dev.press("한 번 더")
	await dev.wait(0.2)
	dev.say("sell second tap removes: %s" % ("OK" if battle.towers.size() == count - 1 else "FAILED"))
	dev.finish()
