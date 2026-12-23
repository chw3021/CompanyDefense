# 테스트 프로젝트에서 알림 최초 배치, 동시 탈출, 부활과 패배 창의 중복 방지를 확인한다.
extends Node


func count_label(scene: Node, text: String) -> int:
	var count := 0
	for label in scene.find_children("*", "Label", true, false):
		if label.text == text and label.is_visible_in_tree():
			count += 1
	return count


func run(dev) -> void:
	if ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스" or not OS.is_debug_build():
		push_error("앱 이름을 변경한 테스트 복사본에서만 실행하세요.")
		get_tree().quit(1)
		return
	Save.reset()
	Save.create_user("테스터")
	Save.user.ads_removed = true
	await UI.go("res://scenes/stage.tscn")
	var scene = get_tree().current_scene
	var b: Battle = scene.battle
	b.set_process(false)
	await dev.frames(3)
	UI.toast("이어하기 저장 실패. 기기의 저장 공간과 권한을 확인해 주세요.", UI.WARN)
	var toast: Control = UI._toast_layer.get_child(-1)
	for i in 5:
		await dev.frames(1)
		var rect := toast.get_global_rect()
		assert(rect.position.y > 80 and absf(rect.get_center().x - scene.size.x / 2) < 2.0)
		assert(rect.size.x > 250 and rect.end.x <= scene.size.x)
		if i == 0 and DisplayServer.get_name() != "headless":
			await dev.shot("toast_first")
	await dev.wait(1.9)
	b.start_wave()
	b._pending.clear()
	var boss := Enemy.new("boss", 100.0, b)
	b.enemies.append(boss)
	b.enemy_spawned.emit(boss)
	boss.hp = 40.0
	await dev.frames(3)
	assert(scene._boss_hp.visible and is_equal_approx(scene._boss_hp.value, 0.4))
	boss.damage(999.0, 999.0)
	await dev.frames(3)
	assert(not scene._boss_hp.visible)
	b.life = 1
	for i in 2:
		var e := Enemy.new("printer", 100.0, b)
		e._path_index = b.path.size() - 1
		e.pos = b.path[-1]
		b.enemies.append(e)
	b.advance(0.1)
	assert(b.revive_pending and not b.finished and b.life == 0 and b.enemies.size() == 1)
	await dev.wait(0.8)
	assert(count_label(scene, "비상 예산 투입") == 1 and count_label(scene, "패배") == 0)
	if DisplayServer.get_name() != "headless":
		await dev.shot("revive")
	assert(dev.press("광고 보고 이어하기"))
	await dev.wait(0.45)
	assert(b.revive_used and not b.revive_pending and b.life > 0)
	assert(count_label(scene, "패배") == 0 and count_label(scene, "비상 예산 투입") == 0)
	b.life = 1
	b.advance(0.1)
	assert(b.finished and not b.won)
	b._end(false)
	await dev.wait(1.1)
	assert(count_label(scene, "패배") == 1 and Save.user.games_played == 1)
	if DisplayServer.get_name() != "headless":
		await dev.shot("defeat")
	dev.say("battle_alerts PASS")
	dev.finish()
