## 월요일 00:00(한국 시간)을 경계로 같은 근무지, 성장 상태, 전투 시드를 공유한다.
extends RefCounted

const START := 4 * 86400 - 9 * 3600
const WEEK := 604800
const LEVEL := 8
const HOBBY := 5
const EQUIPMENT := 35
const COINS := 1300
const MAPS := [5, 6, 7, 8, 9]
const TRIAL_REWARD := 500
const CLEAR_REWARD := 1500


static func index(unix: int = -1) -> int:
	if unix < 0:
		unix = int(Time.get_unix_time_from_system())
	return floori(float(unix - START) / WEEK)


static func period(week: int) -> String:
	var local := START + WEEK * week + 9 * 3600
	var first := Time.get_date_dict_from_unix_time(local)
	var last := Time.get_date_dict_from_unix_time(local + 6 * 86400)
	return "%02d.%02d ~ %02d.%02d" % [first.month, first.day, last.month, last.day]


static func stage(week: int) -> int:
	return MAPS[week % MAPS.size()]


static func run_seed(week: int) -> int:
	return 302101 + week * 9973


static func profile() -> Dictionary:
	var data := {"towers": {}, "hobbies": {}, "equipment": {}}
	for id in GameData.tower_ids:
		data.towers[id] = LEVEL
	for id in GameData.hobby_ids:
		data.hobbies[id] = HOBBY
	for id in GameData.equipment_ids:
		data.equipment[id] = EQUIPMENT
	return data


## 완료 웨이브가 최우선이다. 승리 시 목숨과 전투 시간, 패배 시 처치 수로 동점을 나눈다.
static func score(waves: int, won: bool, life: int, seconds: float, kills: int) -> int:
	var base := waves * 1000000
	if won:
		return base + life * 100000 + maxi(0, 99999 - roundi(seconds * 100))
	return base + mini(99999, kills)


static func best(week: int) -> int:
	var row = Save.user.get("audit", {})
	return int(row.get("score", 0)) if row is Dictionary and int(row.get("week", 0)) == week else 0


## 새 주가 시작된 후에 종료된 도전은 다음 주 기록이나 보상을 덮어쓰지 않는다.
static func record(week: int, points: int, waves: int, won: bool) -> int:
	if not Save.has_user() or week != index():
		return 0
	var previous = Save.user.get("audit", {})
	if not previous is Dictionary or int(previous.get("week", 0)) != week:
		previous = {}
	var reached := maxi(waves, int(previous.get("waves", 0)))
	var cleared := won or bool(previous.get("won", false))
	var reward := 0
	if reached >= 3 and int(previous.get("waves", 0)) < 3:
		reward += TRIAL_REWARD
	if won and not previous.get("won", false):
		reward += CLEAR_REWARD
	Save.user.audit = {"week": week, "score": maxi(points, best(week)), "waves": reached, "won": cleared}
	if reward > 0:
		Save.send_mail("주간 특별 감사 보상", "%s 감사 기록을 달성했습니다. 이번 주 보상을 확인하세요." % period(week), reward, 0)
	else:
		Save.save()
	return reward


static func rankings(data: Variant, uid: String) -> Array:
	var rows := []
	if not data is Dictionary:
		return rows
	for id in data:
		var row = data[id]
		if not row is Dictionary or not (row.get("score") is int or row.get("score") is float):
			continue
		var points := int(row.score)
		if points <= 0 or points > 12899999:
			continue
		rows.append({"name": str(row.get("name", Save.DEFAULT_NAME)).left(Save.NICKNAME_MAX),
			"score": points, "me": id == uid, "updated": int(row.get("updated", 0))})
	rows.sort_custom(func(a, b):
		return a.updated < b.updated if a.score == b.score else a.score > b.score)
	var rank := 0
	for i in rows.size():
		if i == 0 or rows[i].score != rows[i - 1].score:
			rank = i + 1
		rows[i].rank = rank
	return rows
