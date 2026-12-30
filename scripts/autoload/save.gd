# 플레이어 데이터 저장/로드 (오프라인, user://save.json) 와 진행 규칙 (시간 충전, 메일, 스테이지 결과).
extends Node

signal changed

const PassDefs = preload("res://scripts/autoload/season_pass.gd")
const Channel = preload("res://scripts/autoload/service_channel.gd")
var SAVE_PATH := Channel.prefix + "save.json"
var SETTINGS_PATH := Channel.prefix + "settings.cfg"
const MAX_TIME := 5
const TIME_REFILL_SEC := 30 * 60
const NICKNAME_MAX := 10
const DEFAULT_NAME := "신입사원"
const RICH_GOLD := 99999999  # tools/build.ps1 -Me 로 만든 내 전용 APK (기능 태그 rich_start) 와 슈퍼계정 (Account.SUPER_UIDS) 에만 적용
const TIME_AD_AMOUNT := 2
const TIME_AD_DAILY_MAX := 5
const CORP_AD_AMOUNT := 1
const CORP_AD_DAILY_MAX := 5
## 광고로 보상 받는 행위 공통 쿨타임
const AD_COOLDOWN_SEC := 30 * 60
const START_COIN_AD_BONUS := 120
const REST_COIN_BONUS := 150
const REST_CORP_COST := 1
const REROLL_CORP_COST := 1
const START_CORP_CARDS := 3

var user: Dictionary = {}
var settings := ConfigFile.new()


func _ready() -> void:
	settings.load(SETTINGS_PATH)
	_load()


func has_user() -> bool:
	return not user.is_empty()


var _server_epoch := 0
var _server_tick := 0


## Firebase의 HTTPS 응답 시각을 기준으로 앱 실행 중 기기 시각 변경에 영향받지 않는다.
func sync_clock(header: String) -> void:
	var parts := header.split(" ", false)
	if parts.size() != 6 or parts[5] != "GMT":
		return
	var month := ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"].find(parts[2]) + 1
	if month == 0 or not parts[3].is_valid_int() or not parts[1].is_valid_int():
		return
	var stamp := Time.get_unix_time_from_datetime_string("%s-%02d-%02dT%s" % [parts[3], month, int(parts[1]), parts[4]])
	if stamp > 0:
		_server_epoch = stamp
		_server_tick = Time.get_ticks_msec()


func service_time() -> int:
	if _server_epoch > 0:
		return _server_epoch + int((Time.get_ticks_msec() - _server_tick) / 1000.0)
	return int(Time.get_unix_time_from_system())


func _now() -> int:
	return service_time()


var recovery_notice := ""
var pending_save := false
var _last_good := ""
var _retry_delay := 0.0
var _session_commit := false


func _load() -> void:
	for suffix in ["", ".bak", ".bak2"]:
		var path: String = SAVE_PATH + suffix
		if not FileAccess.file_exists(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		var parsed := parse_user_json(text)
		if parsed.is_empty():
			if suffix.is_empty() and not FileAccess.file_exists(SAVE_PATH + ".damaged"):
				DirAccess.copy_absolute(SAVE_PATH, SAVE_PATH + ".damaged")
			recovery_notice = "기기 기록이 손상되었습니다. 새로 시작하기 전에 계정 관리에서 복구를 확인하세요."
			continue
		user = parsed
		_last_good = text
		_normalize()
		apply_rich_start()
		if not suffix.is_empty():
			recovery_notice = "저장 파일이 손상되어 이전 정상 기록으로 복원했습니다."
			EndlessRun.clear()
			save()
		refresh_time()
		return


func _process(delta: float) -> void:
	if not pending_save:
		return
	_retry_delay -= delta
	if _retry_delay <= 0:
		save()


func _notification(what: int) -> void:
	if pending_save and what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		save()


func _clear_history() -> void:
	for suffix in [".bak", ".bak2", ".bak.tmp", ".bak2.tmp", ".damaged"]:
		DirAccess.remove_absolute(SAVE_PATH + suffix)


## 복구 도중 쓰기가 실패해도 이전 저장본은 그대로 둔다.
static func write_json(path: String, data: Dictionary) -> bool:
	return _write_text(path, JSON.stringify(data))


static func _write_text(path: String, text: String) -> bool:
	var temp := path + ".tmp"
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if not f:
		return false
	f.store_string(text)
	f.flush()
	var ok := f.get_error() == OK
	f.close()
	if ok and DirAccess.rename_absolute(temp, path) == OK:
		return true
	DirAccess.remove_absolute(temp)
	return false


## 기록 교체 시 이전 계정의 백업을 새 프로필로 복원하지 않는다.
func save(replacing := false, retry := true) -> bool:
	if user.is_empty():
		return false
	if _session_commit:
		return true
	var text := JSON.stringify(user)
	if not _write_text(SAVE_PATH, text):
		if not pending_save:
			UI.toast("저장 실패 · 공간을 확인하세요. 자동으로 재시도합니다." if retry else "저장하지 못했습니다. 공간을 확인한 후 다시 시도하세요.", UI.WARN, 4.0)
		pending_save = pending_save or retry
		_retry_delay = 5.0
		return false
	if replacing:
		_clear_history()
		recovery_notice = ""
	elif not _last_good.is_empty() and _last_good != text:
		var backup := SAVE_PATH + ".bak"
		if FileAccess.file_exists(backup):
			var old := FileAccess.get_file_as_string(backup)
			if old != _last_good and not parse_user_json(old).is_empty():
				_write_text(backup + "2", old)
		_write_text(backup, _last_good)
	_last_good = text
	if pending_save:
		UI.toast("기기에 저장했습니다.", UI.SUCCESS)
	pending_save = false
	changed.emit()
	return true


## UI가 참조하는 메일과 미션 객체도 원상 복구한다.
func commit_change(previous: Dictionary) -> bool:
	if save(false, false):
		return true
	for key in ["mails", "daily"]:
		if not previous.has(key) or not user.has(key):
			continue
		var old_rows: Array = previous[key] if key == "mails" else previous[key].get("missions", [])
		var rows: Array = user[key] if key == "mails" else user[key].get("missions", [])
		for i in mini(old_rows.size(), rows.size()):
			if rows[i].get("id") == old_rows[i].get("id"):
				rows[i].clear()
				rows[i].merge(old_rows[i])
				old_rows[i] = rows[i]
	user = previous
	return false


func begin_result() -> void:
	_session_commit = true


func finish_result() -> bool:
	_session_commit = false
	return save()


func create_user(user_name: String, new_hire := false) -> bool:
	var previous := user
	user = {
		"service_channel": Channel.tag,
		"name": user_name,
		"gold": 1000,
		"time": MAX_TIME,
		"corp_card": START_CORP_CARDS,
		"last_refill": _now(),
		"towers": {},
		"hobbies": {},
		"equipment": {},
		"mails": [],
		"max_cleared": 0,
		"round_best": 0,  # 무한 야근 최고 라운드
		"best_scores": {},
		"high_score": 0,
		"games_played": 0,
		"games_won": 0,
	}
	_normalize()
	if new_hire:
		user.onboarding = {"phase": "badge", "step": 0, "issued": _now(), "number": randi_range(100000, 999999)}
	send_mail("입사를 환영합니다!", "컴퍼니 디펜스에 오신 것을 환영합니다.\n입사 축하금을 받아가세요.", 500, 3, false)
	if new_hire:
		user.onboarding.welcome_id = user.mails.front().id
	apply_rich_start()
	if save(true, false):
		return true
	user = previous
	return false


## 내 전용 빌드(-Me) 이거나 슈퍼계정으로 연동된 경우
func is_rich() -> bool:
	if Channel.live:
		return false
	if OS.has_feature("rich_start"):
		return true
	# Save 가 Account 보다 먼저 로드되므로 아직 없을 수 있다 (그때는 Account._ready 가 다시 적용한다)
	var account := get_node_or_null("/root/Account")
	return account != null and account.is_super()


## 켤 때마다 골드를 RICH_GOLD 까지 채우고, 시간을 가득 채우고, 모든 스테이지와 직원 최대 레벨(신화 해금 포함)을 연다
func apply_rich_start() -> void:
	if not is_rich():
		return
	user.gold = maxi(user.gold, RICH_GOLD)
	user.time = MAX_TIME
	user.corp_card = maxi(int(user.get("corp_card", 0)), 99)
	user.max_cleared = maxi(user.max_cleared, StageDefs.CAMPAIGN.size())
	for id in user.towers:
		user.towers[id] = GameData.MAX_TOWER_LEVEL


## 클라우드에서 받은 데이터로 바꾼다
func replace_user(data: Dictionary) -> bool:
	if not Channel.matches(data):
		return false
	var previous := user
	# 로컬 광고 쿨이 더 길면 유지 (구버전 클라우드에 키가 없을 때 쿨 리셋 방지)
	var local_cool_at := int(user.get("last_reward_ad_at", 0)) if not user.is_empty() else 0
	user = data
	_normalize()
	var cloud_cool_at := int(user.get("last_reward_ad_at", 0))
	if local_cool_at > cloud_cool_at:
		user["last_reward_ad_at"] = local_cool_at
	apply_rich_start()
	refresh_time(false)
	if save(true, false):
		return true
	user = previous
	return false


func reset() -> void:
	_clear_history()
	_last_good = ""
	pending_save = false
	recovery_notice = ""
	EndlessRun.clear()
	user = {}
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH + ".tmp"))
	changed.emit()


## 데이터에 새 직원/취미/장비가 추가되었으면 채우고, 사라진 직원은 지운다
func _normalize() -> void:
	user.service_channel = Channel.tag
	for key in ["towers", "hobbies", "equipment", "best_scores", "desk_prefs", "mythic_book"]:
		if not user.has(key) or typeof(user[key]) != TYPE_DICTIONARY:
			user[key] = {}
	for id in user.mythic_book.keys():
		var row = user.mythic_book[id]
		if id not in GameData.MYTHICS or not row is Dictionary or int(row.get("count", 0)) < 1:
			user.mythic_book.erase(id)
			continue
		for field in ["count", "kills", "damage"]:
			row[field] = maxi(0, int(row.get(field, 0)))
	if user.get("mythic_goal", "") not in GameData.MYTHICS:
		user.mythic_goal = ""
	if not has_frame(user.get("frame", "")):
		user.frame = ""
	if not user.has("mails"):
		user["mails"] = []
	for id in GameData.tower_ids:
		if not user.towers.has(id):
			user.towers[id] = 1
	for id in GameData.hobby_ids:
		if not user.hobbies.has(id):
			user.hobbies[id] = 1
	for id in GameData.equipment_ids:
		if not user.equipment.has(id):
			user.equipment[id] = 0
	for id in user.towers.keys():
		if not GameData.towers.has(id):
			user.towers.erase(id)
	# JSON 은 숫자를 float 로 읽으므로 정수로 되돌린다
	for key in ["towers", "hobbies", "equipment", "best_scores"]:
		for id in user[key]:
			user[key][id] = int(user[key][id])
	# 사무용품 레벨당 효과가 1/10 로 줄어든 버전: 기존 레벨을 10배로 옮겨 효과를 유지한다
	if int(user.get("equipment_version", 1)) < 2:
		for id in user.equipment:
			user.equipment[id] = mini(user.equipment[id] * 10, GameData.MAX_EQUIPMENT_LEVEL)
		user["equipment_version"] = 2
	for key in ["gold", "time", "corp_card", "last_refill", "max_cleared", "round_best", "high_score", "games_played", "games_won", "last_reward_ad_at"]:
		user[key] = int(user.get(key, 0))
	if not user.get("stage_stars") is Dictionary:
		# 기존 저장에 남은 목숨은 없으므로 과거에 완료한 세 근무지는 별 하나씩만 인정한다.
		user.stage_stars = {}
		for i in clampi(user.max_cleared, 0, 3):
			user.stage_stars[str(StageDefs.CAMPAIGN[i])] = 1
	for id in user.stage_stars.keys():
		if str(id).to_int() not in StageDefs.CAMPAIGN:
			user.stage_stars.erase(id)
		else:
			user.stage_stars[id] = clampi(int(user.stage_stars[id]), 0, 3)
	# 기존 세이브에 법인카드 시드 지급 (한 번만)
	if int(user.get("corp_card_seeded", 0)) < 1:
		user.corp_card = maxi(int(user.corp_card), START_CORP_CARDS)
		user["corp_card_seeded"] = 1
	if String(user.get("name", "")).strip_edges() == "":
		user["name"] = DEFAULT_NAME
	user["ads_removed"] = bool(user.get("ads_removed", false))
	_normalize_pass()


## 실제 각성만 인사기록부에 남긴다. 해금이나 이어하기의 직원 복원은 제외한다.
func register_awakening(id: String) -> bool:
	if not has_user() or id not in GameData.MYTHICS:
		return false
	if not user.has("mythic_book"):
		user.mythic_book = {}
	var first: bool = not user.mythic_book.has(id)
	if first:
		user.mythic_book[id] = {"count": 0, "kills": 0, "damage": 0}
	user.mythic_book[id].count += 1
	return first


func record_mythic_results(staff: Dictionary) -> void:
	for id in user.get("mythic_book", {}):
		if staff.has(id):
			var entry: Dictionary = user.mythic_book[id]
			entry.kills += int(staff[id].kills)
			entry.damage = maxi(entry.damage, int(staff[id].damage))


func has_frame(team: String) -> bool:
	if team not in GameData.TEAMS:
		return false
	for id in GameData.MYTHICS:
		if GameData.towers[id].team == team and not user.get("mythic_book", {}).has(id):
			return false
	return true


func set_mythic_goal(id: String) -> void:
	if has_user() and (id.is_empty() or id in GameData.MYTHICS):
		user.mythic_goal = id
		save()


# ------------------------------------------------------------------ 재화

func gold() -> int:
	return user.get("gold", 0)


func add_gold(amount: int) -> void:
	if user.is_empty() or amount == 0:
		return
	user.gold = maxi(0, int(user.gold) + amount)
	save()


func buy_level(group: String, id: String, amount: int) -> bool:
	if group not in ["towers", "equipment"] or amount < 0 or gold() < amount or not user[group].has(id):
		return false
	var cap := GameData.MAX_TOWER_LEVEL if group == "towers" else GameData.MAX_EQUIPMENT_LEVEL
	if user[group][id] >= cap:
		return false
	var previous := user.duplicate(true)
	user.gold -= amount
	user[group][id] += 1
	return commit_change(previous)


func spend_gold(amount: int) -> bool:
	if amount < 0 or user.is_empty() or user.gold < amount:
		return false
	var previous := user.duplicate(true)
	user.gold -= amount
	return commit_change(previous)


func corp_card() -> int:
	return int(user.get("corp_card", 0))


func add_corp_card(amount: int) -> void:
	if user.is_empty() or amount == 0:
		return
	user.corp_card = maxi(0, corp_card() + amount)
	save()


func spend_corp_card(amount: int, persist := true) -> bool:
	if amount < 0 or user.is_empty() or corp_card() < amount:
		return false
	var previous := user.duplicate(true) if persist else {}
	user.corp_card -= amount
	return not persist or commit_change(previous)


func add_time(amount: int) -> void:
	if user.is_empty() or amount <= 0:
		return
	user.time = int(user.time) + amount
	save()


func spend_time() -> bool:
	if user.is_empty():
		return false
	if is_rich():  # 내 전용 빌드와 슈퍼계정은 시간이 줄지 않는다
		return true
	refresh_time()
	if user.time < 1:
		return false
	var previous := user.duplicate(true)
	if user.time >= MAX_TIME:
		# 가득 찬 상태에서 쓰면 그때부터 충전 시간을 잰다
		user.last_refill = _now()
	user.time -= 1
	return commit_change(previous)


## 30분마다 시간 1 충전 (최대 MAX_TIME)
func refresh_time(persist := true) -> void:
	if user.is_empty():
		return
	var now := _now()
	if user.time >= MAX_TIME:
		user.last_refill = now
		return
	var elapsed: int = now - user.last_refill
	if elapsed < 0:
		user.last_refill = now  # 기기 시간이 뒤로 돌아간 경우
		return
	var gained := elapsed / TIME_REFILL_SEC
	if gained > 0:
		user.time = mini(MAX_TIME, user.time + gained)
		user.last_refill = now if user.time >= MAX_TIME else user.last_refill + gained * TIME_REFILL_SEC
		if persist:
			save()


func seconds_until_next_time() -> int:
	if user.is_empty() or user.time >= MAX_TIME:
		return 0
	return maxi(0, TIME_REFILL_SEC - (_now() - user.last_refill))


# ------------------------------------------------------------------ 광고 일일 한도 / 시작 코인

func _ads_daily() -> Dictionary:
	var a: Dictionary = user.get("ads_daily", {})
	if str(a.get("date", "")) != Missions.today():
		a = {"date": Missions.today(), "time": 0, "corp": 0}
		user["ads_daily"] = a
	return a


func time_ad_left() -> int:
	if user.is_empty():
		return 0
	return maxi(0, TIME_AD_DAILY_MAX - int(_ads_daily().get("time", 0)))


func corp_ad_left() -> int:
	if user.is_empty():
		return 0
	return maxi(0, CORP_AD_DAILY_MAX - int(_ads_daily().get("corp", 0)))


## 광고 보상 공통 쿨타임 남은 초. 0 이면 시청 가능.
func ad_cooldown_left() -> int:
	if user.is_empty():
		return 0
	var last := int(user.get("last_reward_ad_at", 0))
	if last <= 0:
		return 0
	return maxi(0, AD_COOLDOWN_SEC - (_now() - last))


## 쿨타임 표시용 "분:초"
func format_cooldown(sec: int) -> String:
	var s := maxi(0, sec)
	return "%d:%02d" % [s / 60, s % 60]


func mark_reward_ad() -> void:
	if user.is_empty():
		return
	user["last_reward_ad_at"] = _now()
	save()


## 광고 시청 성공 후 호출. 성공하면 충전된 시간 수, 실패(한도)면 0
func grant_time_from_ad() -> int:
	if user.is_empty() or time_ad_left() <= 0:
		return 0
	_ads_daily()["time"] = int(_ads_daily().get("time", 0)) + 1
	add_time(TIME_AD_AMOUNT)
	return TIME_AD_AMOUNT


## 광고 시청 성공 후 호출. 성공하면 지급된 법인카드 수
func grant_corp_from_ad() -> int:
	if user.is_empty() or corp_ad_left() <= 0:
		return 0
	_ads_daily()["corp"] = int(_ads_daily().get("corp", 0)) + 1
	add_corp_card(CORP_AD_AMOUNT)
	return CORP_AD_AMOUNT


func ads_removed() -> bool:
	return bool(user.get("ads_removed", false))


# ------------------------------------------------------------------ 상점 / 시즌 패스

## 상점 상품. cost_corp > 0 이면 법인카드, ad 면 광고, flag 는 일회성 해금
## accent: gold / purple / blue / danger / success (카드 장식색)
const SHOP_ITEMS := [
	{"id": "gold_s", "name": "월급 보너스 (소)", "desc": "골드 1,000", "cost_corp": 3, "gold": 1000,
			"icon": "res://assets/icons/gold_pack.svg", "accent": "gold"},
	{"id": "gold_m", "name": "월급 보너스 (중)", "desc": "골드 3,500", "cost_corp": 8, "gold": 3500,
			"icon": "res://assets/icons/gold_pack.svg", "accent": "gold"},
	{"id": "gold_l", "name": "성과급 뭉치", "desc": "골드 8,000", "cost_corp": 15, "gold": 8000,
			"icon": "res://assets/icons/coin.svg", "accent": "gold"},
	{"id": "time_pack", "name": "반차 신청", "desc": "시간 +3", "cost_corp": 2, "time": 3,
			"icon": "res://assets/icons/time.svg", "accent": "blue"},
	{"id": "corp_ad", "name": "법인카드 충전", "desc": "광고로 법인카드 +1 (일일 한도)", "ad": true,
			"icon": "res://assets/icons/corp_card.svg", "accent": "purple"},
	{"id": "pass_prem", "name": "프리미엄 출근 패스", "desc": "유료 패스 트랙 해금 + 즉시 보너스", "cost_corp": 15, "unlock_pass": true,
			"icon": "res://assets/icons/pass_premium.svg", "accent": "purple"},
	{"id": "no_banner", "name": "모든 광고 제거", "desc": "배너와 보상형 광고 제거 / 보상 즉시 지급", "cost_corp": 50, "no_ads": true,
			"icon": "res://assets/icons/cancel.svg", "accent": "danger"},
]


func _normalize_pass() -> void:
	if user.is_empty():
		return
	var p: Dictionary = user.get("pass", {})
	if int(p.get("season", 0)) != PassDefs.SEASON_ID:
		p = {
			"season": PassDefs.SEASON_ID,
			"xp": 0,
			"premium": false,
			"claimed_free": [],
			"claimed_prem": [],
		}
	p["season"] = PassDefs.SEASON_ID
	p["xp"] = int(p.get("xp", 0))
	p["premium"] = bool(p.get("premium", false))
	for key in ["claimed_free", "claimed_prem"]:
		var raw: Array = p.get(key, [])
		var cleaned: Array = []
		for v in raw:
			var n := int(v)
			if n >= 1 and n <= PassDefs.MAX_LEVEL and not cleaned.has(n):
				cleaned.append(n)
		p[key] = cleaned
	user["pass"] = p


func pass_data() -> Dictionary:
	_normalize_pass()
	return user["pass"]


func add_pass_xp(amount: int, do_save := true) -> void:
	if user.is_empty() or amount <= 0:
		return
	var p := pass_data()
	var cap := PassDefs.MAX_LEVEL * PassDefs.XP_PER_LEVEL
	p.xp = mini(cap, int(p.xp) + amount)
	user["pass"] = p
	if do_save:
		save()


func unlock_pass_premium() -> bool:
	var p := pass_data()
	if p.premium:
		return false
	var previous := user.duplicate(true)
	if not spend_corp_card(PassDefs.PREMIUM_CORP_COST, false):
		return false
	p.premium = true
	user["pass"] = p
	# 구매 즉시 보너스 (스토어 연동 전: 법인카드 결제 대용)
	user.gold += 1000
	user.time += 2
	return commit_change(previous)


func _claim_has(list: Array, level: int) -> bool:
	return list.has(level) or list.has(float(level))


func is_pass_claimed(level: int, premium: bool) -> bool:
	var p := pass_data()
	return _claim_has(p["claimed_prem" if premium else "claimed_free"], level)


func can_claim_pass(level: int, premium: bool) -> bool:
	var p := pass_data()
	if level < 1 or level > PassDefs.level_from_xp(int(p.xp)):
		return false
	if premium and not p.premium:
		return false
	var key := "claimed_prem" if premium else "claimed_free"
	return not _claim_has(p[key], level)


func claim_all_pass() -> int:
	var previous := user.duplicate(true)
	var count := 0
	for level in range(1, PassDefs.level_from_xp(pass_data().xp) + 1):
		for premium in [false, true]:
			if claim_pass_reward(level, premium, false):
				count += 1
	return count if count > 0 and commit_change(previous) else 0


func claim_pass_reward(level: int, premium: bool, persist := true) -> bool:
	if not can_claim_pass(level, premium):
		return false
	var previous := user.duplicate(true) if persist else {}
	var p := pass_data()
	var key := "claimed_prem" if premium else "claimed_free"
	var claimed: Array = p[key]
	claimed.append(level)
	p[key] = claimed
	user["pass"] = p
	var r := PassDefs.reward(level, premium)
	if int(r.get("gold", 0)) > 0:
		user.gold += int(r.gold)
	if int(r.get("time", 0)) > 0:
		user.time += int(r.time)
	if int(r.get("corp", 0)) > 0:
		user.corp_card = corp_card() + int(r.corp)
	return not persist or commit_change(previous)


## 상점 구매. 성공 메시지 또는 실패 사유
func buy_shop_item(item_id: String) -> String:
	if user.is_empty():
		return "저장 데이터가 없습니다."
	var item := {}
	for it in SHOP_ITEMS:
		if it.id == item_id:
			item = it
			break
	if item.is_empty():
		return "상품을 찾을 수 없습니다."
	if item.get("unlock_pass", false):
		if pass_data().premium:
			return "이미 프리미엄 패스를 보유 중입니다."
		if corp_card() < PassDefs.PREMIUM_CORP_COST:
			return "법인카드가 부족합니다."
		if not unlock_pass_premium():
			return "저장 실패로 구매가 취소되었습니다."
		return "프리미엄 출근 패스를 해금했습니다!"
	var previous := user.duplicate(true)
	if item.get("no_ads", false):
		if ads_removed():
			return "이미 모든 광고 제거를 구매했습니다."
		if not spend_corp_card(int(item.cost_corp), false):
			return "법인카드가 부족합니다."
		user["ads_removed"] = true
		return "모든 광고 제거가 적용되었습니다." if commit_change(previous) else "저장 실패로 구매가 취소되었습니다."
	if item.get("ad", false):
		return "AD"  # UI 가 광고 플로우 처리
	var cost := int(item.get("cost_corp", 0))
	if cost > 0 and not spend_corp_card(cost, false):
		return "법인카드가 부족합니다."
	if int(item.get("gold", 0)) > 0:
		user.gold += int(item.gold)
	if int(item.get("time", 0)) > 0:
		user.time += int(item.time)
	return "구매가 완료되었습니다." if commit_change(previous) else "저장 실패로 구매가 취소되었습니다."


# ------------------------------------------------------------------ 메일

func send_mail(title: String, content: String, gold_reward: int, time_reward: int, persist := true) -> void:
	user.mails.push_front({
		"id": "mail_%d_%d" % [_now(), user.mails.size()],
		"title": title,
		"content": content,
		"gold": gold_reward,
		"time": time_reward,
		"claimed": false,
		"sent_at": _now(),
	})
	if persist:
		save()


static func mail_has_reward(mail: Dictionary) -> bool:
	return int(mail.gold) > 0 or int(mail.time) > 0


func unclaimed_mail_count() -> int:
	if user.is_empty():
		return 0
	return user.mails.filter(func(m): return mail_has_reward(m) and not m.claimed).size()


## 메일 보상 받기. 시간은 최대치를 넘어서 받을 수 있다
func claim_all_mail() -> bool:
	var previous := user.duplicate(true)
	var received := false
	for mail in user.mails:
		if mail_has_reward(mail) and not mail.claimed:
			mail.claimed = true
			user.gold += int(mail.gold)
			user.time += int(mail.time)
			received = true
	return received and commit_change(previous)


func claim_mail(mail: Dictionary) -> bool:
	if mail.claimed or not user.mails.any(func(row): return is_same(row, mail)):
		return false
	var previous := user.duplicate(true)
	mail.claimed = true
	user.gold += int(mail.gold)
	user.time += int(mail.time)
	return commit_change(previous)


## 광고로 메일 보상의 절반을 한 번 더 (이미 받은 메일만)
func claim_mail_ad_bonus(mail: Dictionary) -> bool:
	if not mail.claimed or mail.get("ad_bonus", false) or not user.mails.any(func(row): return is_same(row, mail)):
		return false
	if not mail_has_reward(mail):
		return false
	var previous := user.duplicate(true)
	mail["ad_bonus"] = true
	user.gold += int(mail.gold) / 2
	user.time += int(mail.time) / 2
	return commit_change(previous)


func delete_claimed_mails() -> void:
	user.mails = user.mails.filter(func(m): return mail_has_reward(m) and not m.claimed)
	save()


# ------------------------------------------------------------------ 스테이지 결과

## 결과 반영. 이번에 처음 클리어했으면 true
func record_stage_result(stage_id: int, won: bool, score: int, gold_reward: int, stars := 1) -> bool:
	if user.is_empty():
		return false
	user.games_played += 1
	user.gold += gold_reward
	var key := str(stage_id)
	if score > int(user.best_scores.get(key, -1)):
		user.best_scores[key] = score
	user.high_score = maxi(user.high_score, score)
	var first_clear := false
	if won and stage_id in StageDefs.CAMPAIGN:
		user.games_won += 1
		if user.time < MAX_TIME:
			user.time += 1
		if not user.has("stage_stars"):
			user.stage_stars = {}
		user.stage_stars[key] = maxi(stars_for(stage_id), clampi(stars, 1, 3))
		var n := StageDefs.number(stage_id)
		if n > user.max_cleared:
			user.max_cleared = n
			first_clear = true
			send_mail("스테이지 %d 첫 클리어 보상" % n,
					"%s 첫 클리어를 축하합니다!\n보너스를 받아가세요." % StageDefs.STAGES[stage_id].name,
					300 * n, 2, false)
	add_pass_xp(PassDefs.XP_PLAY + (PassDefs.XP_WIN if won else 0), false)
	save()
	return first_clear


## 무한 모드에서 버틴 웨이브 수 기록. 최고 기록을 넘었으면 true (저장은 record_stage_result 가 한다)
## 처음 만나는 적이면 기록하고 true (적 소개를 한 번만 보여 주려고)
func mark_enemy_seen(type_id: String) -> bool:
	if user.is_empty():
		return false
	var seen: Array = user.get("seen_enemies", [])
	if seen.has(type_id):
		return false
	seen.append(type_id)
	user["seen_enemies"] = seen
	save()
	return true


func record_endless_round(rounds: int) -> bool:
	if user.is_empty() or rounds <= int(user.get("round_best", 0)):
		return false
	user.round_best = rounds
	return true


# ------------------------------------------------------------------ 미션 / 업적 (정의는 Missions)

## 전투 한 판의 기록을 누적 기록과 오늘 미션에 반영
func record_session(session: Dictionary) -> void:
	if user.is_empty():
		return
	Missions.apply_session(user, session)
	save()


## 현재 탭의 기본 보상만 지급한다. 여러 단계를 받아도 저장과 변경 알림은 한 번만 한다.
func claim_all_mission_rewards(daily: bool) -> int:
	if not has_user():
		return 0
	var previous := user.duplicate(true)
	var count := 0
	if daily:
		for m in Missions.daily(user).missions:
			if claim_daily(m, false):
				count += 1
		if claim_daily_bonus(false):
			count += 1
	else:
		for a in Missions.ACHIEVEMENTS:
			while claim_achievement(a, false):
				count += 1
	if count > 0 and not commit_change(previous):
		return 0
	return count


func claim_daily(m: Dictionary, persist := true) -> bool:
	if m.claimed or not Missions.daily_done(m) or not _is_today_mission(m):
		return false
	var previous := user.duplicate(true) if persist else {}
	m.claimed = true
	user.gold += int(Missions.daily_def(m.id).gold)
	return not persist or commit_change(previous)


func _is_today_mission(m: Dictionary) -> bool:
	return Missions.daily(user).missions.any(func(current): return is_same(current, m))


## 일일 미션 광고 추가 보상 (골드 절반, 미션당 1회)
func claim_daily_ad_bonus(m: Dictionary) -> bool:
	if not m.claimed or m.get("ad_bonus", false) or not _is_today_mission(m):
		return false
	var previous := user.duplicate(true)
	m["ad_bonus"] = true
	user.gold += int(Missions.daily_def(m.id).gold) / 2
	return commit_change(previous)


func claim_daily_bonus(persist := true) -> bool:
	var d := Missions.daily(user)
	if d.bonus_claimed or not Missions.daily_all_done(user):
		return false
	var previous := user.duplicate(true) if persist else {}
	d.bonus_claimed = true
	user.gold += Missions.DAILY_BONUS_GOLD
	user.time += Missions.DAILY_BONUS_TIME
	return not persist or commit_change(previous)


func claim_daily_bonus_ad() -> bool:
	var d := Missions.daily(user)
	if not d.bonus_claimed or d.get("bonus_ad", false):
		return false
	var previous := user.duplicate(true)
	d["bonus_ad"] = true
	user.gold += Missions.DAILY_BONUS_GOLD / 2
	user.time += maxi(1, Missions.DAILY_BONUS_TIME / 2) if Missions.DAILY_BONUS_TIME > 0 else 0
	return commit_change(previous)


func claim_achievement(a: Dictionary, persist := true) -> bool:
	if not Missions.achievement_ready(user, a):
		return false
	var previous := user.duplicate(true) if persist else {}
	var tier := Missions.next_tier(user, a)
	var claimed: Dictionary = user.get("achievements", {})
	claimed[a.id] = Missions.claimed_tiers(user, a) + 1
	user["achievements"] = claimed
	user.gold += int(tier[1])
	return not persist or commit_change(previous)


## 업적 광고 추가 보상. key = "업적id:단계"
func claim_achievement_ad_bonus(a: Dictionary, tier_index: int, gold_amount: int) -> bool:
	var key := "%s:%d" % [a.id, tier_index]
	var boosted: Dictionary = user.get("achievement_ad", {})
	if boosted.get(key, false):
		return false
	var previous := user.duplicate(true)
	boosted[key] = true
	user["achievement_ad"] = boosted
	user.gold += gold_amount / 2
	return commit_change(previous)

func achievement_ad_done(a: Dictionary, tier_index: int) -> bool:
	return bool(user.get("achievement_ad", {}).get("%s:%d" % [a.id, tier_index], false))


func is_stage_unlocked(stage_id: int) -> bool:
	if not has_user() or not StageDefs.STAGES.has(stage_id):
		return false
	if stage_id == StageDefs.ENDLESS_ID:
		return user.max_cleared >= 3
	return StageDefs.number(stage_id) <= user.max_cleared + 1


func stars_for(id: int) -> int:
	return int(user.get("stage_stars", {}).get(str(id), 0))


func total_stars() -> int:
	var total := 0
	for id in StageDefs.CAMPAIGN:
		total += stars_for(id)
	return total


func set_user_name(user_name: String) -> void:
	user.name = user_name
	save()


# ------------------------------------------------------------------ 설정

func game_speed() -> float:
	var raw := float(settings.get_value("game", "speed", 1.0))
	if raw >= 2.5:
		return 3.0
	if raw >= 1.5:
		return 2.0
	return 1.0


func set_game_speed(speed: float) -> void:
	var v := 1.0
	if speed >= 2.5:
		v = 3.0
	elif speed >= 1.5:
		v = 2.0
	settings.set_value("game", "speed", v)
	settings.save(SETTINGS_PATH)


func endless_auto_rest() -> bool:
	return bool(settings.get_value("game", "endless_auto_rest", true))


func set_endless_auto_rest(enabled: bool) -> void:
	settings.set_value("game", "endless_auto_rest", enabled)
	settings.save(SETTINGS_PATH)


## 스킬 이펙트 스프라이트 불투명도 (0 = 안 보임, 1 = 원본)
func effect_alpha() -> float:
	return settings.get_value("game", "effect_alpha", 0.75)


func set_effect_alpha(alpha: float) -> void:
	settings.set_value("game", "effect_alpha", clampf(alpha, 0.0, 1.0))
	settings.save(SETTINGS_PATH)


## 이펙트 품질: on(켜기) / min(최소화) / off(끄기)
const FX_ON := "on"
const FX_MIN := "min"
const FX_OFF := "off"
const FX_ORDER := [FX_ON, FX_MIN, FX_OFF]


func effect_quality() -> String:
	var q: String = str(settings.get_value("game", "effect_quality", FX_ON))
	return q if q in FX_ORDER else FX_ON


func set_effect_quality(quality: String) -> void:
	settings.set_value("game", "effect_quality", quality if quality in FX_ORDER else FX_ON)
	settings.save(SETTINGS_PATH)


func cycle_effect_quality() -> String:
	var next: String = FX_ORDER[(FX_ORDER.find(effect_quality()) + 1) % FX_ORDER.size()]
	set_effect_quality(next)
	return next


func effect_quality_label(quality := "") -> String:
	match quality if not quality.is_empty() else effect_quality():
		FX_MIN:
			return "최소화"
		FX_OFF:
			return "끄기"
		_:
			return "켜기"


## 저사양: 이펙트 끄기 + 투사체 히트 연출 생략 + 데미지 숫자 합치기 강화
func apply_low_perf_preset() -> void:
	set_effect_quality(FX_OFF)
	set_lite_projectiles(true)
	set_dmg_batch_sec(0.55)


func lite_projectiles() -> bool:
	return bool(settings.get_value("game", "lite_projectiles", false))


func set_lite_projectiles(on: bool) -> void:
	settings.set_value("game", "lite_projectiles", on)
	settings.save(SETTINGS_PATH)


## 데미지 숫자를 모아서 띄우는 간격 (초). 길수록 글자가 덜 뜬다
func dmg_batch_sec() -> float:
	return float(settings.get_value("game", "dmg_batch_sec", 0.25))


func set_dmg_batch_sec(sec: float) -> void:
	settings.set_value("game", "dmg_batch_sec", clampf(sec, 0.15, 1.0))
	settings.save(SETTINGS_PATH)


func volume_master() -> float:
	return float(settings.get_value("audio", "master", 1.0))


func volume_bgm() -> float:
	return float(settings.get_value("audio", "bgm", 0.8))


func volume_sfx() -> float:
	return float(settings.get_value("audio", "sfx", 1.0))


func set_volume_master(v: float) -> void:
	settings.set_value("audio", "master", clampf(v, 0.0, 1.0))
	settings.save(SETTINGS_PATH)
	Audio.apply_volumes()


func set_volume_bgm(v: float) -> void:
	settings.set_value("audio", "bgm", clampf(v, 0.0, 1.0))
	settings.save(SETTINGS_PATH)
	Audio.apply_volumes()


func set_volume_sfx(v: float) -> void:
	settings.set_value("audio", "sfx", clampf(v, 0.0, 1.0))
	settings.save(SETTINGS_PATH)
	Audio.apply_volumes()


## 직접 설정한 범위가 없으면 1~4성을 합쳐 전설까지 승진한다.
func merge_auto_grade() -> int:
	var max_grade := GameData.MAX_GRADE - 1
	return clampi(int(settings.get_value("game", "merge_auto_grade", max_grade)), 1, max_grade)


func set_merge_auto_grade(grade: int) -> void:
	settings.set_value("game", "merge_auto_grade", clampi(grade, 1, GameData.MAX_GRADE - 1))
	settings.save(SETTINGS_PATH)


## 자동 승진 팀 필터 ("" = 전체)
func merge_auto_team() -> String:
	var team: String = str(settings.get_value("game", "merge_auto_team", ""))
	return team if team in GameData.TEAMS else ""


func set_merge_auto_team(team: String) -> void:
	settings.set_value("game", "merge_auto_team", team if team in GameData.TEAMS else "")
	settings.save(SETTINGS_PATH)


func cycle_merge_auto_grade() -> int:
	var next := merge_auto_grade() % (GameData.MAX_GRADE - 1) + 1
	set_merge_auto_grade(next)
	return next


func cycle_merge_auto_team() -> String:
	var order: Array = [""] + GameData.TEAMS.duplicate()
	var i := order.find(merge_auto_team())
	var next: String = order[(maxi(i, 0) + 1) % order.size()]
	set_merge_auto_team(next)
	return next


func merge_auto_team_label(team: Variant = null) -> String:
	var t: String = merge_auto_team() if team == null else str(team)
	return GameData.team_name(t) if t in GameData.TEAMS else "전체"


## 스테이지별 선호 책상. 슬롯 0~2. 옛 형식(배열)은 슬롯 0으로 읽는다
const DESK_SLOTS := 3


func desk_pref_slot() -> int:
	return clampi(int(settings.get_value("game", "desk_pref_slot", 0)), 0, DESK_SLOTS - 1)


func set_desk_pref_slot(slot: int) -> void:
	settings.set_value("game", "desk_pref_slot", clampi(slot, 0, DESK_SLOTS - 1))
	settings.save(SETTINGS_PATH)


func cycle_desk_pref_slot() -> int:
	var next := (desk_pref_slot() + 1) % DESK_SLOTS
	set_desk_pref_slot(next)
	return next


func desk_prefs(stage_id: int, slot := -1) -> Array:
	var s := desk_pref_slot() if slot < 0 else slot
	var raw = user.get("desk_prefs", {}).get(str(stage_id), null)
	if typeof(raw) == TYPE_ARRAY:
		return raw if s == 0 else []
	if typeof(raw) == TYPE_DICTIONARY:
		var cells = raw.get(str(s), [])
		return cells if typeof(cells) == TYPE_ARRAY else []
	return []


func set_desk_prefs(stage_id: int, cells: Array, slot := -1) -> void:
	if not user.has("desk_prefs") or typeof(user.desk_prefs) != TYPE_DICTIONARY:
		user.desk_prefs = {}
	var key := str(stage_id)
	var bag = user.desk_prefs.get(key, {})
	if typeof(bag) == TYPE_ARRAY:
		bag = {"0": bag}
	elif typeof(bag) != TYPE_DICTIONARY:
		bag = {}
	var encoded: Array = []
	for c in cells:
		if c is Vector2i:
			encoded.append("%d,%d" % [c.x, c.y])
		elif typeof(c) == TYPE_STRING:
			encoded.append(c)
	var s := desk_pref_slot() if slot < 0 else slot
	bag[str(s)] = encoded
	user.desk_prefs[key] = bag
	save()


func clear_desk_prefs(stage_id: int, slot := -1) -> void:
	var key := str(stage_id)
	if not user.get("desk_prefs", {}).has(key):
		return
	var s := desk_pref_slot() if slot < 0 else slot
	var bag = user.desk_prefs[key]
	if typeof(bag) == TYPE_ARRAY:
		if s == 0:
			user.desk_prefs.erase(key)
	elif typeof(bag) == TYPE_DICTIONARY:
		bag.erase(str(s))
		if bag.is_empty():
			user.desk_prefs.erase(key)
		else:
			user.desk_prefs[key] = bag
	save()


func parse_desk_cell(key: String) -> Vector2i:
	var parts := key.split(",")
	if parts.size() != 2:
		return Vector2i(-1, -1)
	return Vector2i(int(parts[0]), int(parts[1]))


func audio_muted() -> bool:
	return bool(settings.get_value("audio", "muted", false))


func set_audio_muted(on: bool) -> void:
	settings.set_value("audio", "muted", on)
	settings.save(SETTINGS_PATH)
	Audio.apply_volumes()


func toggle_audio_muted() -> bool:
	set_audio_muted(not audio_muted())
	return audio_muted()


## 고용 팀 필터 ("" = 랜덤 전체). 지정 시 비용 할증
func hire_team() -> String:
	var team: String = str(settings.get_value("game", "hire_team", ""))
	return team if team in GameData.TEAMS else ""


func set_hire_team(team: String) -> void:
	settings.set_value("game", "hire_team", team if team in GameData.TEAMS else "")
	settings.save(SETTINGS_PATH)


func cycle_hire_team() -> String:
	var order: Array = [""] + GameData.TEAMS.duplicate()
	var i := order.find(hire_team())
	var next: String = order[(maxi(i, 0) + 1) % order.size()]
	set_hire_team(next)
	return next


func hire_team_label(team: Variant = null) -> String:
	var t: String = hire_team() if team == null else str(team)
	return GameData.team_name(t) if t in GameData.TEAMS else "전체"


## 공격 우선순위 오버라이드: auto / nearest / furthest / strongest / weakest / boss
const TARGET_MODES := ["auto", "nearest", "furthest", "strongest", "weakest", "boss"]
const TARGET_LABELS := {
	"auto": "기본", "nearest": "가까운 적", "furthest": "앞선 적",
	"strongest": "체력 높은 적", "weakest": "체력 낮은 적", "boss": "보스 우선",
}
## 인게임 좁은 버튼용 짧은 표시
const TARGET_LABELS_SHORT := {
	"auto": "기본", "nearest": "근접", "furthest": "선두",
	"strongest": "강적", "weakest": "약적", "boss": "보스",
}


func target_mode() -> String:
	var m: String = str(settings.get_value("game", "target_mode", "auto"))
	return m if m in TARGET_MODES else "auto"


func set_target_mode(mode: String) -> void:
	settings.set_value("game", "target_mode", mode if mode in TARGET_MODES else "auto")
	settings.save(SETTINGS_PATH)


func cycle_target_mode() -> String:
	var i := TARGET_MODES.find(target_mode())
	var next: String = TARGET_MODES[(maxi(i, 0) + 1) % TARGET_MODES.size()]
	set_target_mode(next)
	return next


func target_mode_label(mode: Variant = null) -> String:
	var m: String = target_mode() if mode == null else str(mode)
	return TARGET_LABELS.get(m, "기본")


func target_mode_short(mode: Variant = null) -> String:
	var m: String = target_mode() if mode == null else str(mode)
	return TARGET_LABELS_SHORT.get(m, "기본")


## 인게임 HUD 이펙트 버튼용 (좁은 칸)
func effect_quality_short(quality := "") -> String:
	match quality if not quality.is_empty() else effect_quality():
		FX_MIN:
			return "최소"
		FX_OFF:
			return "끔"
		_:
			return "이펙"


func last_run_seed() -> int:
	return int(settings.get_value("game", "last_run_seed", 0))


func set_last_run_seed(seed: int) -> void:
	settings.set_value("game", "last_run_seed", seed)
	settings.save(SETTINGS_PATH)


func pending_run_seed() -> int:
	return int(settings.get_value("game", "pending_run_seed", 0))


func set_pending_run_seed(seed: int) -> void:
	settings.set_value("game", "pending_run_seed", seed)
	settings.save(SETTINGS_PATH)


func clear_pending_run_seed() -> void:
	settings.set_value("game", "pending_run_seed", 0)
	settings.save(SETTINGS_PATH)


## 세이브 JSON 문자열 (민감정보 없이 진행 데이터만)
func export_user_json() -> String:
	return JSON.stringify(user, "\t")


## 클라우드와 클립보드가 같은 검사를 거친다. _normalize()는 저장본을 바꾸므로 검사가 끝난 뒤에만 호출한다.
const MAX_USER_BYTES := 256 * 1024
const MAX_COUNTER := 9_007_199_254_740_991  # JSON의 실수 표현으로 정확하게 전달할 수 있는 정수
const MAX_TIMESTAMP := 253_402_300_799


func _save_number(value: Variant, upper := MAX_COUNTER, lower := 0) -> bool:
	if value is float:
		if not is_finite(value) or floorf(value) != value:
			return false
	elif not value is int:
		return false
	return value >= lower and value <= upper


## 구버전의 사용하지 않는 키도 크기와 깊이를 제한한다. 현재 저장본에는 소수나 음수를 저장하지 않는다.
func _save_tree(value: Variant, budget: Dictionary, depth := 0) -> bool:
	if depth > 6 or budget.left < 0:
		return false
	budget.left -= 4
	if value is Dictionary or value is Array:
		if value.size() > 512:
			return false
		if value is Dictionary:
			for key in value:
				if not (key is String or key is StringName) or str(key).length() > 64:
					return false
				budget.left -= str(key).to_utf8_buffer().size()
				if not _save_tree(value[key], budget, depth + 1):
					return false
		else:
			for item in value:
				if not _save_tree(item, budget, depth + 1):
					return false
	elif value is String:
		if value.length() > 4096:
			return false
		budget.left -= value.to_utf8_buffer().size()
	elif not value is bool and not _save_number(value):
		return false
	return budget.left >= 0


func _valid_mail(mail: Variant) -> bool:
	if not mail is Dictionary or not mail.get("claimed") is bool or not mail.get("ad_bonus", false) is bool:
		return false
	if not mail.get("title") is String or mail.title.length() > 120 or not mail.get("content") is String:
		return false
	return mail.get("id", "") is String and _save_number(mail.get("sent_at", 0), MAX_TIMESTAMP) \
			and _save_number(mail.get("gold"), 1_000_000_000) and _save_number(mail.get("time"), 1_000_000)


func _valid_progress(data: Dictionary) -> bool:
	var state: Dictionary = data.get("onboarding", {})
	if not state.is_empty():
		if state.get("phase") not in ["badge", "training", "reward", "complete"]:
			return false
		if state.phase != "complete" and not state.has_all(["issued", "number"]):
			return false
		if not _save_number(state.get("number", 100000), 999999, 100000) or not _save_number(state.get("issued", 0), MAX_TIMESTAMP):
			return false
		if not _save_number(state.get("step", 0), 8) or not state.get("welcome_id", "") is String:
			return false
	var audit: Dictionary = data.get("audit", {})
	if not audit.is_empty():
		if not _save_number(audit.get("week"), 500000) or not _save_number(audit.get("score"), 1_000_000_000):
			return false
		if not _save_number(audit.get("waves"), 1000) or not audit.get("won") is bool:
			return false
	var ads: Dictionary = data.get("ads_daily", {})
	if not ads.get("date", "") is String or not _save_number(ads.get("time", 0), TIME_AD_DAILY_MAX) or not _save_number(ads.get("corp", 0), CORP_AD_DAILY_MAX):
		return false
	var pass_row: Dictionary = data.get("pass", {})
	if not _save_number(pass_row.get("season", 0)) or not pass_row.get("premium", false) is bool:
		return false
	if not _save_number(pass_row.get("xp", 0), PassDefs.MAX_LEVEL * PassDefs.XP_PER_LEVEL):
		return false
	for key in ["claimed_free", "claimed_prem"]:
		var claims = pass_row.get(key, [])
		if not claims is Array or claims.size() > PassDefs.MAX_LEVEL:
			return false
		for level in claims:
			if not _save_number(level, PassDefs.MAX_LEVEL, 1):
				return false
	return true


func _valid_missions(data: Dictionary) -> bool:
	for entry in Missions.ACHIEVEMENTS:
		# 구버전 누적 통계가 최상위에 있으면 Missions.stat_value()에서 우선 사용한다.
		if not _save_number(data.get(entry.stat, 0)):
			return false
		if not _save_number(data.get("achievements", {}).get(entry.id, 0), entry.tiers.size()):
			return false
	var daily: Dictionary = data.get("daily", {})
	if daily.is_empty():
		return true
	if not daily.get("date") is String or not daily.get("bonus_claimed") is bool or not daily.get("bonus_ad", false) is bool:
		return false
	if not daily.get("missions") is Array or daily.missions.size() != Missions.DAILY_COUNT:
		return false
	for mission in daily.missions:
		if not mission is Dictionary or not mission.get("id") is String or Missions.daily_def(mission.id).is_empty():
			return false
		if not _save_number(mission.get("progress")) or not mission.get("claimed") is bool or not mission.get("ad_bonus", false) is bool:
			return false
	return true


func _valid_desks(desks: Dictionary) -> bool:
	for layout in desks.values():
		# 첫 버전은 슬롯 없이 책상 좌표 배열을 바로 저장했다.
		var slots = {"0": layout} if layout is Array else layout
		if not slots is Dictionary or slots.size() > DESK_SLOTS:
			return false
		for slot in slots:
			if str(slot).length() != 1 or not str(slot).is_valid_int() or int(str(slot)) >= DESK_SLOTS:
				return false
			var cells = slots[slot]
			if not cells is Array or cells.size() > 100:
				return false
			for cell in cells:
				if not cell is String or cell.length() != 3 or cell[1] != "," or not cell[0].is_valid_int() or not cell[2].is_valid_int():
					return false
	return true


func valid_user(data: Variant) -> bool:
	if not data is Dictionary or not Channel.matches(data) or not data.has_all(["name", "gold", "time", "towers"]) or not _save_tree(data, {"left": MAX_USER_BYTES}):
		return false
	if not data.name is String or data.name.strip_edges().is_empty() or data.name.length() > NICKNAME_MAX:
		return false
	for i in data.name.length():
		if data.name.unicode_at(i) < 32:
			return false
	var limits := {"gold": 1_000_000_000_000, "time": 100_000_000, "corp_card": 100_000_000,
			"last_refill": MAX_TIMESTAMP, "last_reward_ad_at": MAX_TIMESTAMP, "max_cleared": StageDefs.CAMPAIGN.size(),
			"equipment_version": 2, "corp_card_seeded": 1, "high_score": MAX_COUNTER, "round_best": 100_000_000}
	for key in limits:
		if not _save_number(data.get(key, 0), limits[key]):
			return false
	if not data.get("ads_removed", false) is bool or not data.get("frame", "") is String or not data.get("mythic_goal", "") is String:
		return false
	for key in ["towers", "equipment", "hobbies", "best_scores", "stage_stars", "desk_prefs", "mythic_book",
			"stats", "achievements", "achievement_ad", "daily", "ads_daily", "pass", "office_style", "story_seen", "onboarding", "audit"]:
		if not data.get(key, {}) is Dictionary:
			return false
	for key in ["mails", "seen_enemies", "executive_skills"]:
		if not data.get(key, []) is Array:
			return false
	for mail in data.get("mails", []):
		if not _valid_mail(mail):
			return false
	for id in data.get("seen_enemies", []) + data.get("executive_skills", []):
		if not id is String or id.length() > 64:
			return false
	if data.has("executive_skills") and not Battle.Orders.valid(data.executive_skills):
		return false
	for key in ["stage_stars", "best_scores", "desk_prefs"]:
		for id in data.get(key, {}):
			var stage := str(id)
			if stage.length() > 3 or not stage.is_valid_int() or not StageDefs.STAGES.has(int(stage)):
				return false
	for key in ["story_seen", "achievement_ad"]:
		for flag in data.get(key, {}).values():
			if not flag is bool:
				return false
	for style in data.get("office_style", {}).values():
		if not style is String or style.length() > 64:
			return false
	for row in data.get("mythic_book", {}).values():
		if not row is Dictionary or not _save_number(row.get("count"), MAX_COUNTER, 1):
			return false
		if not _save_number(row.get("damage", 0)) or not _save_number(row.get("kills", 0)):
			return false
	var levels := {"towers": GameData.MAX_TOWER_LEVEL, "equipment": GameData.MAX_EQUIPMENT_LEVEL,
			"hobbies": 1_000_000, "stage_stars": 3, "best_scores": MAX_COUNTER, "stats": MAX_COUNTER, "achievements": MAX_COUNTER}
	for key in levels:
		for level in data.get(key, {}).values():
			if not _save_number(level, levels[key], 1 if key in ["towers", "hobbies"] else 0):
				return false
	return _valid_progress(data) and _valid_missions(data) and _valid_desks(data.get("desk_prefs", {}))


func parse_user_json(text: Variant) -> Dictionary:
	if not text is String or text.length() > MAX_USER_BYTES or text.to_utf8_buffer().size() > MAX_USER_BYTES:
		return {}
	var json := JSON.new()
	if json.parse(text.strip_edges()) != OK or not valid_user(json.data):
		return {}
	return json.data


func import_user_json(text: String) -> String:
	if Channel.live:
		return "정식 서비스에서는 클라우드 복구만 지원합니다."
	var parsed := parse_user_json(text)
	if parsed.is_empty():
		return "저장 데이터의 형식이나 내용이 올바르지 않습니다."
	if not replace_user(parsed):
		return "복구할 공간이 부족하거나 기록할 수 없습니다."
	EndlessRun.clear()
	return ""

