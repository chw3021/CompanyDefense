# 각 적의 실제 방어, 보호막, 단계 전환에 같은 총 화력을 적용한다. 이동과 군중제어는 별도 전투에서 측정한다.
extends Node


func run(dev) -> void:
	if ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		get_tree().quit(1)
		return
	Save.reset()
	Save.create_user("측정")
	var battle := Battle.new()
	battle.setup(4, 72.0)
	var rows := []
	for id in StageDefs.ENEMIES:
		var kind: Dictionary = StageDefs.ENEMIES[id]
		if not kind.boss:
			continue
		for share in [0.0, 0.5, 1.0]:
			var previous := 0
			for wave in [10, 20, 40]:
				var hp: float = StageDefs.endless_hp(wave - 1) * kind.hp_mult * wave / 10.0
				var target := Enemy.new(id, hp, battle, wave - 1)
				var hits := 0
				while not target.dead and hits < 100000:
					target.damage(100 * (1.0 - share), 100 * share)
					hits += 1
				assert(target.dead and hits > previous)
				previous = hits
				rows.append({"id":id, "wave":wave, "magic":share, "seconds":hits / 10.0})
	var file := FileAccess.open(dev.out_dir.path_join("matrix.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(rows, "  "))
	file.close()
	battle.free()
	dev.say("boss_matrix PASS")
	dev.finish()
