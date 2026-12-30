## 새 근무지. 좌표는 (열, 행), 0부터 센다. 경로와 책상 마스크를 같은 자료에서 만든다.
extends RefCounted

const OFFICES := {
	5: {
		"name": "신규 프로젝트", "difficulty": "도전", "start_coins": 950, "hp_scale": 1.02,
		"brief": "두 입구에서 적이 번갈아 나옵니다. 합류 지점과 아래쪽 복도를 지켜 주세요.",
		"routes": [
			[Vector2i(0,0), Vector2i(0,3), Vector2i(4,3), Vector2i(4,5), Vector2i(8,5), Vector2i(8,8), Vector2i(1,8), Vector2i(1,9)],
			[Vector2i(9,0), Vector2i(9,3), Vector2i(4,3), Vector2i(4,5), Vector2i(8,5), Vector2i(8,8), Vector2i(1,8), Vector2i(1,9)],
		],
		"waves": [
			[0.85, 70, {"printer": 12, "fax": 2}],
			[0.72, 85, {"fax": 8, "chair": 4, "printer": 6}],
			[0.8, 108, {"parcel": 6, "printer": 8, "stapler": 2}],
			[0.7, 130, {"server": 6, "laptop": 4, "water": 2, "fax": 6}],
			[0.9, 165, {"printer": 8, "boss_sl": 1}],
			[0.56, 200, {"vacuum": 8, "chair": 6, "fax": 10, "safe": 1}],
			[0.72, 235, {"copier": 7, "coffee": 3, "phone": 2, "printer": 6}],
			[0.55, 290, {"projector": 5, "laptop": 6, "shredder": 7, "water": 3}],
			[0.55, 325, {"parcel": 6, "server": 6, "coffee": 3, "chair": 9}],
			[0.8, 420, {"copier": 4, "water": 2, "fax": 8, "boss_dv": 1}],
		],
	},
	6: {
		"name": "서버실 침입", "difficulty": "도전", "start_coins": 1050, "hp_scale": 1.08,
		"brief": "서버실 보안으로 모든 일반 적의 물리 방어력이 65 늘어납니다. 마법 공격을 준비하세요.",
		"armor": 65.0,
		"routes": [[Vector2i(0,1), Vector2i(7,1), Vector2i(7,4), Vector2i(2,4), Vector2i(2,8), Vector2i(9,8)]],
		"waves": [
			[0.85, 82, {"printer": 10, "laptop": 3}],
			[0.78, 99, {"copier": 4, "printer": 6, "shredder": 3}],
			[0.68, 115, {"laptop": 8, "fax": 8, "stapler": 2}],
			[0.85, 138, {"copier": 5, "water": 3, "plant": 4, "safe": 1}],
			[0.85, 165, {"printer": 6, "phone": 3, "boss_armor": 1}],
			[0.6, 208, {"projector": 4, "laptop": 6, "vacuum": 8, "coffee": 2}],
			[0.55, 244, {"fax": 14, "chair": 8, "shredder": 4}],
			[0.7, 303, {"parcel": 6, "laptop": 7, "plant": 5, "water": 2}],
			[0.6, 380, {"copier": 6, "server": 5, "coffee": 2, "phone": 4, "safe": 1}],
			[0.48, 446, {"laptop": 8, "chair": 10, "water": 3, "vacuum": 6}],
			[0.9, 560, {"shredder": 6, "copier": 4, "boss_dv": 1}],
		],
	},
	7: {
		"name": "구조조정 시즌", "difficulty": "극한", "start_coins": 1150, "hp_scale": 1.30,
		"brief": "사용할 수 있는 책상은 14개입니다. 승진으로 자리를 확보하고 팀 강화를 활용하세요.",
		"seats": [Vector2i(1,1), Vector2i(2,1), Vector2i(6,1), Vector2i(7,1),
			Vector2i(1,4), Vector2i(2,4), Vector2i(4,4), Vector2i(5,4), Vector2i(7,4), Vector2i(8,4),
			Vector2i(2,7), Vector2i(3,7), Vector2i(5,7), Vector2i(6,7)],
		"routes": [[Vector2i(0,0), Vector2i(8,0), Vector2i(8,3), Vector2i(0,3), Vector2i(0,6), Vector2i(8,6), Vector2i(8,9)]],
		"waves": [
			[0.7, 105, {"printer": 10, "fax": 6}],
			[0.65, 135, {"parcel": 5, "server": 6, "chair": 4}],
			[0.7, 176, {"copier": 5, "stapler": 4, "water": 2, "safe": 1}],
			[0.64, 232, {"fax": 8, "coffee": 3, "vacuum": 6}],
			[0.9, 290, {"server": 4, "printer": 5, "boss_hr": 1}],
			[0.55, 342, {"laptop": 6, "chair": 8, "plant": 4, "water": 2}],
			[0.48, 405, {"phone": 3, "projector": 6, "shredder": 8, "safe": 1}],
			[0.65, 508, {"copier": 6, "stapler": 3, "server": 6, "coffee": 2}],
			[0.56, 600, {"plant": 5, "parcel": 6, "phone": 2, "fax": 8}],
			[0.52, 705, {"server": 8, "water": 3, "laptop": 6, "vacuum": 6}],
			[0.8, 860, {"copier": 6, "printer": 4, "boss_sl": 1}],
		],
	},
	8: {
		"name": "인수합병", "difficulty": "극한", "start_coins": 1250, "hp_scale": 1.15,
		"brief": "양쪽 입구에서 적이 동시에 출발합니다.\n두 출구를 모두 방어하세요.",
		"parallel": true,
		"routes": [
			[Vector2i(0,0), Vector2i(0,2), Vector2i(4,2), Vector2i(4,5), Vector2i(0,5), Vector2i(0,8), Vector2i(4,8), Vector2i(4,9)],
			[Vector2i(9,9), Vector2i(9,7), Vector2i(5,7), Vector2i(5,4), Vector2i(9,4), Vector2i(9,1), Vector2i(5,1), Vector2i(5,0)],
		],
		"waves": [
			[1.6, 80, {"printer": 12, "fax": 6}],
			[1.38, 99, {"vacuum": 6, "laptop": 6, "chair": 6}],
			[1.32, 135, {"server": 4, "copier": 4, "parcel": 6, "safe": 2}],
			[1.2, 183, {"fax": 10, "projector": 6, "coffee": 4}],
			[1.65, 255, {"printer": 6, "boss_armor": 1, "boss_ward": 1}],
			[1.18, 316, {"plant": 4, "shredder": 8, "stapler": 4, "water": 4}],
			[1.05, 406, {"laptop": 6, "parcel": 8, "chair": 8, "safe": 2}],
			[1.25, 520, {"copier": 6, "server": 6, "phone": 4, "fax": 8}],
			[1.0, 620, {"vacuum": 10, "projector": 8, "coffee": 4, "laptop": 6}],
			[1.0, 755, {"plant": 6, "parcel": 8, "shredder": 8, "water": 4}],
			[1.02, 868, {"copier": 8, "server": 8, "fax": 8, "chair": 6}],
			[1.38, 920, {"printer": 8, "water": 2, "boss_dv": 1, "boss_sl": 1}],
		],
	},
	9: {
		"name": "최종 이사회", "difficulty": "최종", "start_coins": 1350, "hp_scale": 1.55,
		"boss_hp_scale": 1.25,  # 12웨이브 의장의 기존 체력을 기준으로 이 근무지 보스 전체를 조정한다.
		"brief": "이사회 의장은 체력에 따라 물리 방어, 마법 방어, 전 직원 공격 속도 방해 순서로 전략을 바꿉니다.",
		"routes": [[Vector2i(0,9), Vector2i(0,1), Vector2i(8,1), Vector2i(8,8), Vector2i(3,8), Vector2i(3,4), Vector2i(5,4), Vector2i(5,6)]],
		"waves": [
			[0.7, 118, {"printer": 12, "parcel": 6}],
			[0.6, 171, {"fax": 10, "chair": 6, "laptop": 6}],
			[0.7, 252, {"copier": 6, "water": 2, "boss_armor": 1}],
			[0.65, 294, {"server": 7, "projector": 5, "boss_ward": 1}],
			[0.54, 370, {"shredder": 6, "coffee": 4, "vacuum": 8, "safe": 2}],
			[0.58, 440, {"printer": 8, "phone": 4, "boss_hr": 1}],
			[0.53, 564, {"plant": 5, "parcel": 8, "water": 3, "fax": 10}],
			[0.6, 688, {"server": 6, "laptop": 6, "boss_dv": 1}],
			[0.5, 820, {"copier": 8, "coffee": 4, "boss_sl": 1}],
			[0.45, 955, {"stapler": 4, "shredder": 8, "projector": 6, "chair": 12}],
			[0.6, 1140, {"phone": 4, "water": 3, "server": 6, "boss_chaos": 1}],
			[0.56, 2200, {"laptop": 6, "fax": 8, "boss_chairman": 1}],
		],
	},
}


static func build(id: int) -> Dictionary:
	var stage: Dictionary = OFFICES[id].duplicate(true)
	var grid := []
	for y in 10:
		var row := []
		for x in 10:
			row.append(0 if not stage.has("seats") or Vector2i(x, y) in stage.seats else -1)
		grid.append(row)
	for route in stage.routes:
		var p: Vector2i = route.front()
		for end: Vector2i in route:
			var step := (end - p).sign()
			assert(step.x == 0 or step.y == 0)
			grid[p.y][p.x] = 1.0
			while p != end:
				p += step
				grid[p.y][p.x] = 1.0
	stage.map = grid
	var waves := []
	for row in stage.waves:
		var enemies := []
		for type in row[2]:
			enemies.append([type, row[1], row[2][type]])
		waves.append([row[0], enemies])
	stage.waves = waves
	return stage
