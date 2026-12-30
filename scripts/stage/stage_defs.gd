# 스테이지 정의: 맵, 웨이브, 적 종류.
# 맵 값 규칙: 0 = 책상(직원 배치 칸), 1.0 = 통로, 1.1 / 1.2 / 1.3 ... = 경유지 순서, 9.0 = 보스방 (고리 맵).
# 1.1 이 입구이고 0.1 씩 증가하는 값을 끝까지 따라간다 (마지막 경유지가 출구).
# 모든 맵은 위쪽 줄부터 적는다 (map[row][col], row 0 = 화면 맨 위).
class_name StageDefs

const Expansion = preload("res://scripts/stage/expansion.gd")
## 저장 키 4는 항상 무한 야근이다. 화면 번호와 완료 진도는 일반 스테이지만 센다.
const CAMPAIGN := [1, 2, 3, 5, 6, 7, 8, 9]
const ENDLESS_ID := 4
const COUNT := 9
const BASE_START_COINS := 300
const BOSS_ROOM := 9.0  # 맵에서 보스방 칸 값
const BOSS_HP_MULT := 12.0
const BOSS_DEFENSE_PER_ROUND := 1.3

## 적 종류. hp_mult 는 웨이브 기본 체력에 곱해지고 speed 는 초당 칸 수
const ENEMIES := {
	"boss_chairman": {"name": "이사회 의장", "hp_mult": BOSS_HP_MULT, "speed": 0.95, "pdef": 105, "mdef": 15, "scale": 1.9, "tint": Color("ffcf56"), "reward": 300, "boss": true,
			"interval": 4.0, "jam": 2.5, "jam_amount": 0.45, "radius": 99.0, "cc_immune": true,
			"desc": "체력이 2/3가 되면 마법 방어로 전환하고, 1/3이 되면 전 직원의 공격 속도를 주기적으로 낮춥니다."},
	"printer": {"name": "프린터", "hp_mult": 1.0, "speed": 2.0, "pdef": 5, "mdef": 5, "scale": 1.0, "tint": Color(1, 1, 1), "reward": 8, "boss": false},
	"fax": {"name": "팩스", "hp_mult": 0.6, "speed": 3.5, "pdef": 0, "mdef": 10, "scale": 0.8, "tint": Color(0.55, 0.85, 1), "reward": 6, "boss": false},
	"copier": {"name": "복합기", "hp_mult": 2.5, "speed": 1.3, "pdef": 40, "mdef": 5, "scale": 1.25, "tint": Color(0.75, 0.6, 0.95), "reward": 15, "boss": false},
	"server": {"name": "서버", "hp_mult": 1.6, "speed": 1.8, "pdef": 5, "mdef": 45, "scale": 1.1, "tint": Color(0.55, 1, 0.55), "reward": 12, "boss": false},
	# 같은 웨이브에서는 체력을 통일하고 물리와 마법을 절반씩 맞을 때의 피해 감소율을 비슷하게 맞춘다.
	"boss": {"name": "부장님 프린터", "hp_mult": BOSS_HP_MULT, "speed": 1.0, "pdef": 26, "mdef": 26, "scale": 1.6, "tint": Color(1, 0.45, 0.45), "reward": 100, "boss": true,
			"desc": "보스방에 자리를 잡고 버팁니다. 보스가 살아 있는 동안 직원은 보스만 공격할 수 있습니다."},
	"boss_armor": {"name": "철벽 상무님", "hp_mult": BOSS_HP_MULT, "speed": 0.9, "pdef": 44, "mdef": 12, "scale": 1.7, "tint": Color(0.75, 0.78, 0.9), "reward": 110, "boss": true,
			"desc": "물리 방어력이 높아 마법 공격이 유리합니다."},
	"boss_ward": {"name": "방화벽 이사님", "hp_mult": BOSS_HP_MULT, "speed": 0.9, "pdef": 12, "mdef": 44, "scale": 1.7, "tint": Color(0.45, 0.85, 1.0), "reward": 110, "boss": true,
			"desc": "마법 방어력이 높아 물리 공격이 유리합니다."},
	"boss_hr": {"name": "인사팀장 프린터", "hp_mult": BOSS_HP_MULT, "speed": 1.0, "pdef": 26, "mdef": 26, "scale": 1.55, "tint": Color(1.0, 0.7, 0.35), "reward": 105, "boss": true,
			"interval": 3.5, "radius": 99.0, "jam": 2.1, "jam_team": "hr", "jam_amount": 0.3,
			"desc": "인사(HR) 팀 전원의 공격 속도를 주기적으로 낮춥니다."},
	"boss_dv": {"name": "개발팀장 서버", "hp_mult": BOSS_HP_MULT, "speed": 1.0, "pdef": 15, "mdef": 40, "scale": 1.55, "tint": Color(0.45, 1.0, 0.55), "reward": 105, "boss": true,
			"interval": 3.5, "radius": 99.0, "jam": 2.1, "jam_team": "dv", "jam_amount": 0.3,
			"desc": "개발(DV) 팀 전원의 공격 속도를 주기적으로 낮춥니다."},
	"boss_sl": {"name": "영업팀장 복합기", "hp_mult": BOSS_HP_MULT, "speed": 1.0, "pdef": 40, "mdef": 15, "scale": 1.55, "tint": Color(1.0, 0.55, 0.75), "reward": 105, "boss": true,
			"interval": 3.5, "radius": 99.0, "jam": 2.1, "jam_team": "sl", "jam_amount": 0.3,
			"desc": "영업(SL) 팀 전원의 공격 속도를 주기적으로 낮춥니다."},
	"boss_chaos": {"name": "야근 총괄 임원", "hp_mult": BOSS_HP_MULT, "speed": 0.85, "pdef": 26, "mdef": 26, "scale": 1.75, "tint": Color(0.85, 0.4, 1.0), "reward": 130, "boss": true,
			"interval": 4.5, "radius": 99.0, "jam": 2.2, "jam_amount": 0.2, "cc_immune": true,
			"desc": "기절과 감속에 면역이고, 전 직원의 공격 속도를 주기적으로 떨어뜨립니다."},
	# 특수 능력이 있는 적. desc 는 처음 만났을 때 한 번 보여 준다
	# split: 죽으면 [적, 부모 최대 체력 대비 비율, 마리 수]로 나뉜다
	"parcel": {"name": "택배 상자", "hp_mult": 1.0, "speed": 1.8, "pdef": 10, "mdef": 0, "scale": 1.1, "tint": Color(0.85, 0.62, 0.38), "reward": 8, "boss": false,
			"split": ["parcel_mini", 0.25, 3], "desc": "부수면 작은 상자 3개로 나뉩니다"},
	"parcel_mini": {"name": "작은 상자", "hp_mult": 0.3, "speed": 2.6, "pdef": 5, "mdef": 0, "scale": 0.65, "tint": Color(0.9, 0.7, 0.45), "reward": 2, "boss": false},
	# heal: interval 초마다 radius 칸 안의 적을 자기 최대 체력 x heal 만큼 회복
	"water": {"name": "정수기", "hp_mult": 1.4, "speed": 1.6, "pdef": 10, "mdef": 20, "scale": 1.15, "tint": Color(0.5, 0.8, 1), "reward": 14, "boss": false,
			"interval": 3.0, "radius": 1.6, "heal": 0.18, "desc": "주변 적의 체력을 회복시킵니다. 먼저 노리세요!"},
	"vacuum": {"name": "로봇청소기", "hp_mult": 0.9, "speed": 2.8, "pdef": 15, "mdef": 15, "scale": 1.05, "tint": Color(0.45, 0.47, 0.55), "reward": 10, "boss": false,
			"cc_immune": true, "desc": "빠르고, 기절과 감속에 걸리지 않습니다"},
	# shield: 최대 체력 대비 보호막. shield_delay 초 동안 안 맞으면 초당 shield_regen 비율씩 다시 찬다
	"laptop": {"name": "노트북", "hp_mult": 0.9, "speed": 2.0, "pdef": 0, "mdef": 0, "scale": 1.1, "tint": Color(0.6, 0.9, 1), "reward": 12, "boss": false,
			"shield": 0.6, "shield_delay": 2.5, "shield_regen": 0.3, "desc": "보호막이 있고, 한동안 안 맞으면 다시 채웁니다"},
	# ring: interval 초마다 radius 칸 안의 직원을 ring 초 동안 기절 (통화 중)
	"phone": {"name": "전화기", "hp_mult": 1.3, "speed": 1.7, "pdef": 15, "mdef": 10, "scale": 1.1, "tint": Color(1, 0.55, 0.45), "reward": 12, "boss": false,
			"interval": 5.0, "radius": 1.5, "ring": 1.5, "desc": "벨이 울리면 근처 직원이 통화하느라 잠시 멈춥니다"},
	# jam: 근처 직원 공격 속도를 잠시 낮춘다
	"stapler": {"name": "스테이플러", "hp_mult": 1.1, "speed": 2.1, "pdef": 20, "mdef": 10, "scale": 1.0, "tint": Color(0.75, 0.35, 0.35), "reward": 11, "boss": false,
			"interval": 4.0, "radius": 1.4, "jam": 2.0, "desc": "근처 직원의 손맛을 방해해 공격 속도를 잠시 떨어뜨립니다"},
	# haste: interval 초마다 radius 칸 안의 적을 haste_time 초 동안 haste 만큼 빠르게
	"coffee": {"name": "커피머신", "hp_mult": 1.2, "speed": 1.7, "pdef": 10, "mdef": 15, "scale": 1.1, "tint": Color(0.55, 0.35, 0.2), "reward": 12, "boss": false,
			"interval": 4.0, "radius": 1.6, "haste": 0.6, "haste_time": 2.0, "desc": "커피를 뿌려 주변 적을 잠시 빠르게 만듭니다. 먼저 노리세요!"},
	# dodge: 맞을 때 이 확률로 피해를 통째로 피한다
	"shredder": {"name": "문서 세단기", "hp_mult": 1.0, "speed": 2.0, "pdef": 15, "mdef": 15, "scale": 1.0, "tint": Color(0.6, 0.62, 0.68), "reward": 11, "boss": false,
			"dodge": 0.3, "desc": "공격을 30% 확률로 피합니다. 여러 번 때리는 직원이 유리합니다"},
	# cloak: interval 초마다 cloak 초 동안 투명해져 공격받지 않는다
	"projector": {"name": "빔프로젝터", "hp_mult": 1.1, "speed": 2.2, "pdef": 10, "mdef": 10, "scale": 1.05, "tint": Color(0.95, 0.95, 1), "reward": 12, "boss": false,
			"interval": 5.0, "cloak": 1.8, "desc": "주기적으로 화면을 끄고 투명해져 잠시 공격받지 않습니다"},
	# dash: interval 초마다 dash 초 동안 dash_speed 배로 굴러간다
	"chair": {"name": "사무용 의자", "hp_mult": 0.9, "speed": 1.6, "pdef": 20, "mdef": 5, "scale": 1.0, "tint": Color(0.25, 0.27, 0.35), "reward": 10, "boss": false,
			"interval": 3.5, "dash": 0.6, "dash_speed": 4.0, "desc": "평소엔 느리지만 갑자기 바퀴를 굴려 확 돌진합니다"},
	# regen: 초당 최대 체력 x regen 만큼 스스로 회복
	"plant": {"name": "사무실 화분", "hp_mult": 1.5, "speed": 1.5, "pdef": 5, "mdef": 25, "scale": 1.05, "tint": Color(0.45, 0.8, 0.4), "reward": 13, "boss": false,
			"regen": 0.04, "desc": "물을 머금고 체력이 계속 차오릅니다. 화력을 모아 한 번에!"},
	# bonus: 큰 보상을 주는 단단한 적. 놓쳐도 목숨은 줄지 않는다
	"safe": {"name": "회사 금고", "hp_mult": 4.0, "speed": 1.1, "pdef": 45, "mdef": 45, "scale": 1.2, "tint": Color(0.4, 0.42, 0.48), "reward": 80, "boss": false,
			"bonus": true, "desc": "단단하지만 부수면 코인을 왕창 줍니다. 놓쳐도 목숨은 줄지 않아요"},
}

static var STAGES := {
	1: {
		"name": "입사 첫 주",
		"difficulty": "쉬움",
		"start_coins": 300,
		"hp_scale": 1.6,  # 이 스테이지 모든 적 체력 배율 (밸런스 조정용)
		"tint": Color(1, 1, 1),
		"map": [
			[1.1, 0, 0, 2.2, 0, 0, 1.5, 1.0, 1.0, 1.4],
			[1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0, 1.0],
			[1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0, 1.0],
			[1.2, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.3],
			[0, 0, 0, 1.0, 0, 0, 1.0, 0, 0, 0],
			[0, 0, 0, 1.0, 0, 0, 1.0, 0, 0, 0],
			[1.9, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.8],
			[1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0, 1.0],
			[1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0, 1.0],
			[2.0, 1.0, 1.0, 2.1, 0, 0, 1.6, 1.0, 1.0, 1.7],
		],
		# [생성 간격(초), [[적, 기본 체력, 마리 수], ...]]
		"waves": [
			[1.0, [["printer", 30, 8]]],
			[0.9, [["printer", 40, 10]]],
			[0.8, [["printer", 50, 8], ["fax", 50, 6]]],
			[0.8, [["printer", 65, 7], ["parcel", 65, 3], ["copier", 65, 3]]],
			[0.7, [["fax", 80, 8], ["server", 80, 6], ["copier", 80, 3], ["safe", 80, 1]]],
			[1.5, [["printer", 90, 6], ["boss", 90, 1]]],
		],
	},
	2: {
		"name": "분기 마감",
		"difficulty": "보통",
		"start_coins": 500,
		"hp_scale": 1.5,  # 이 스테이지 모든 적 체력 배율 (밸런스 조정용)
		"tint": Color(1, 0.9, 0.75),
		"map": [
			[1.1, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.2, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 1.0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 1.0, 0],
			[0, 1.4, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.3, 0],
			[0, 1.0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 1.0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 1.5, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.6, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 1.0, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 1.0, 0],
			[1.8, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.7, 0],
		],
		"waves": [
			[1.0, [["printer", 45, 10]]],
			[0.7, [["fax", 55, 12]]],
			[0.9, [["printer", 65, 8], ["copier", 65, 4]]],
			[0.8, [["server", 70, 6], ["chair", 70, 3], ["laptop", 70, 2]]],
			[0.7, [["fax", 85, 10], ["copier", 85, 5]]],
			[0.8, [["server", 95, 4], ["plant", 95, 2], ["water", 95, 2], ["copier", 95, 6]]],
			[0.6, [["printer", 110, 9], ["parcel", 110, 3], ["fax", 110, 8], ["safe", 110, 1]]],
			[1.0, [["copier", 125, 6], ["server", 125, 6], ["boss_armor", 125, 1]]],
		],
	},
	3: {
		"name": "연말 감사",
		"difficulty": "어려움",
		"start_coins": 800,
		"hp_scale": 1.4,  # 이 스테이지 모든 적 체력 배율 (밸런스 조정용)
		"tint": Color(0.72, 0.75, 0.95),
		"map": [
			[0, 1.1, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 1.0, 0, 0, 1.4, 1.0, 1.0, 1.5, 0, 0],
			[0, 1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0],
			[0, 1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0],
			[0, 1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0],
			[0, 1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0],
			[0, 1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0],
			[0, 1.0, 0, 0, 1.0, 0, 0, 1.0, 0, 0],
			[0, 1.2, 1.0, 1.0, 1.3, 0, 0, 1.0, 0, 0],
			[0, 0, 0, 0, 0, 0, 0, 1.6, 0, 0],
		],
		"waves": [
			[1.0, [["printer", 55, 10]]],
			[0.7, [["fax", 65, 10], ["vacuum", 65, 4]]],
			[0.8, [["printer", 80, 7], ["shredder", 80, 3], ["copier", 80, 2], ["server", 80, 2]]],
			[0.8, [["printer", 90, 8], ["copier", 90, 3], ["server", 90, 3]]],
			[0.8, [["fax", 105, 10], ["boss_ward", 105, 1]]],
			[0.8, [["server", 120, 4], ["coffee", 120, 2], ["phone", 120, 2], ["copier", 120, 4]]],
			[0.45, [["fax", 135, 12], ["vacuum", 135, 4], ["chair", 135, 4]]],
			[0.9, [["copier", 150, 7], ["projector", 150, 3]]],
			[0.6, [["printer", 170, 6], ["laptop", 170, 2], ["plant", 170, 2], ["server", 170, 6], ["water", 170, 2], ["fax", 170, 8], ["safe", 170, 1]]],
			[1.2, [["copier", 190, 6], ["server", 190, 6], ["boss_hr", 200, 1]]],
		],
	},
	# 무한 모드 (서바이벌): 적이 출구 없이 고리를 계속 돌고, 라운드는 시간이 지나면 저절로 넘어간다.
	# 살아 있는 적이 max_enemies 마리가 되면 끝 (endless_wave 가 라운드마다 적을 만든다)
	4: {
		"name": "무한 야근",
		"difficulty": "무한",
		"start_coins": 600,
		"hp_scale": 1.0,  # 이 스테이지 모든 적 체력 배율 (밸런스 조정용)
		"tint": Color(0.8, 0.68, 0.95),
		"endless": true,
		"loop": true,
		"max_enemies": 100,
		"round_sec": 20.0,
		# 사무실 한가운데를 도는 고리. 책상은 고리 안쪽과 바깥쪽, 가운데 4칸은 보스방.
		# 보스는 보스방에 서서 버티고, 보스가 살아 있는 동안 직원은 보스만 공격할 수 있다
		"map": [
			[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
			[0, 1.1, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.2, 0],
			[0, 1.0, 0, 0, 0, 0, 0, 0, 1.0, 0],
			[0, 1.0, 0, 0, 0, 0, 0, 0, 1.0, 0],
			[0, 1.0, 0, 0, 9.0, 9.0, 0, 0, 1.0, 0],
			[0, 1.0, 0, 0, 9.0, 9.0, 0, 0, 1.0, 0],
			[0, 1.0, 0, 0, 0, 0, 0, 0, 1.0, 0],
			[0, 1.0, 0, 0, 0, 0, 0, 0, 1.0, 0],
			[0, 1.4, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.3, 0],
			[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
		],
		"waves": [],
	},
}

## 무한 모드 난이도: 체력 = 기본 x (1 + 라운드/k)^p. 마리 수와 생성 속도도 늘어난다
## 기하급수(매 라운드 x1.22)였을 때는 강화로 전력이 2배가 돼도 3~4라운드밖에 못 버텨 강화 보람이 없었다.
## 다항식이면 전력이 2배일 때 버티는 라운드가 약 2^(1/p) 배로 늘어난다
const ENDLESS_BASE_HP := 40.0
static var endless_hp_power := 2.84  # 방어력 성장분만큼 체력 증가를 완화한다.
static var endless_hp_k := 10.0
## LATE_ROUND가 끝난 뒤부터 라운드마다 체력에 late_growth를 한 번 더 곱한다.
## 신화 + 맵 전체 피해로 화력이 다항식 체력을 따라잡아 판이 끝나지 않던 것을 막는다 (그 전 라운드는 영향 없음)
const LATE_ROUND := 40
static var late_growth := 1.055
const ENDLESS_MAX_COUNT := 36


static func _static_init() -> void:
	for id in Expansion.OFFICES:
		STAGES[id] = Expansion.build(id)


static func number(id: int) -> int:
	return CAMPAIGN.find(id) + 1


static func next_stage(id: int) -> int:
	var n := number(id)
	return CAMPAIGN[n] if n > 0 and n < CAMPAIGN.size() else 0


static func endless_hp(index: int) -> float:
	var growth := pow(1.0 + index / endless_hp_k, endless_hp_power)
	return ENDLESS_BASE_HP * growth * pow(late_growth, maxi(0, index + 1 - LATE_ROUND))


## 일반 스테이지와 첫 라운드는 index=0. 기본 방어력 차이를 유지하며 양쪽을 함께 성장시킨다.
static func defenses(enemy: Dictionary, index: int) -> Vector2:
	var base := Vector2(enemy.pdef, enemy.mdef)
	if enemy.boss:
		# 보스의 약점은 유지하되 후반에 보스별 방어력 격차가 벌어지지 않게 한다.
		return base + Vector2.ONE * (BOSS_DEFENSE_PER_ROUND * index)
	return base + (Vector2.ONE * 0.65 + base * 0.0075) * index


static func is_endless(stage_id: int) -> bool:
	return STAGES[stage_id].get("endless", false)


## 적 특수 효과 설명 (desc 우선, 없으면 능력 키로 요약)
static func enemy_special_text(def: Dictionary) -> String:
	var desc := str(def.get("desc", "")).strip_edges()
	if desc != "":
		return desc
	var parts: Array[String] = []
	if def.get("split", null) != null:
		parts.append("처치 시 작은 적으로 분열합니다")
	if def.get("heal", 0.0) > 0.0:
		parts.append("주변 적을 주기적으로 회복시킵니다")
	if def.get("cc_immune", false):
		parts.append("기절과 감속에 면역입니다")
	if def.get("shield", 0.0) > 0.0:
		parts.append("보호막이 있고 한동안 안 맞으면 다시 찹니다")
	if def.get("ring", 0.0) > 0.0:
		parts.append("주기적으로 근처 직원을 잠시 기절시킵니다")
	if def.get("jam", 0.0) > 0.0:
		var jt := str(def.get("jam_team", ""))
		match jt:
			"hr": parts.append("인사(HR) 팀의 공격 속도를 잠시 낮춥니다")
			"dv": parts.append("개발(DV) 팀의 공격 속도를 잠시 낮춥니다")
			"sl": parts.append("영업(SL) 팀의 공격 속도를 잠시 낮춥니다")
			_: parts.append("근처 직원의 공격 속도를 잠시 낮춥니다")
	if def.get("boss", false):
		parts.append("보스방에 자리를 잡고 버팁니다")
	return "특수 효과가 없습니다." if parts.is_empty() else " / ".join(parts)


## 무한 모드 보스 로테이션 (10라운드마다 다른 보스)
const ENDLESS_BOSSES: Array[String] = ["boss", "boss_armor", "boss_ward", "boss_hr", "boss_dv", "boss_sl", "boss_chaos"]


static func endless_boss_id(wave_number: int) -> String:
	# wave_number 는 1부터 (w). 10의 배수마다 다음 보스
	var i := maxi(0, (wave_number / 10) - 1)
	return ENDLESS_BOSSES[i % ENDLESS_BOSSES.size()]




## 무한 모드의 index 번째 웨이브 (0부터). 형식은 STAGES 의 waves 와 같다
## 10의 배수 = 보스 웨이브, 5의 배수 = 중간 보스, 나머지는 4가지 테마를 돌아가며
## 특수 적은 6웨이브부터 섞여 나온다
static func endless_wave(index: int) -> Array:
	var w := index + 1
	var hp := endless_hp(index)
	var count := mini(8 + int(index * 0.7), ENDLESS_MAX_COUNT)
	var interval := maxf(0.35, 1.0 - index * 0.02)
	var special := w > 5
	if w % 10 == 0:
		var bid := endless_boss_id(w)
		return [maxf(interval, 0.8), [["printer", hp, count / 2], ["phone", hp, w / 10], [bid, hp, 1]]]
	if w % 5 == 0:
		var guard := "water" if special else "server"
		var mid: String = ENDLESS_BOSSES[(w / 5) % ENDLESS_BOSSES.size()]
		return [interval, [["copier", hp, count / 4], [guard, hp, maxi(1, count / 4)], [mid, hp, 1]]]
	# 신종(의자, 세단기, 화분, 커피머신, 빔프로젝터)은 8라운드부터, 금고는 12라운드부터 섞는다
	var fresh := w > 7
	match w % 4:
		1:  # 프린터 물량 (+ 택배 상자, 금고)
			if special:
				var g1 := [["printer", hp, count / 2], ["parcel", hp, count / 3]]
				if w > 11:
					g1.append(["safe", hp, 1])
				return [interval, g1]
			return [interval, [["printer", hp, count]]]
		2:  # 빠른 떼 (+ 로봇청소기, 돌진 의자)
			if fresh:
				return [interval * 0.6, [["fax", hp, count * 2 / 3], ["vacuum", hp, count / 4], ["chair", hp, count / 4]]]
			if special:
				return [interval * 0.6, [["fax", hp, count], ["vacuum", hp, count / 3]]]
			return [interval * 0.6, [["fax", hp, roundi(count * 1.4)]]]
		3:  # 단단한 기계 (물리/마법 방어, 보호막, 회피, 회복)
			if fresh:
				return [interval, [["laptop", hp, count / 4], ["shredder", hp, count / 4], ["plant", hp, maxi(1, count / 4)], ["copier", hp, maxi(1, count / 4)]]]
			var third := "laptop" if special else "printer"
			return [interval, [[third, hp, count / 3], ["copier", hp, maxi(1, count / 3)], ["server", hp, maxi(1, count / 3)]]]
	if fresh:  # 지원형 혼합 부대 (커피 가속, 투명)
		return [interval * 0.8, [["printer", hp, count / 4], ["coffee", hp, count / 6], ["projector", hp, count / 5], ["stapler", hp, count / 6], ["phone", hp, count / 6]]]
	if special:  # 지원형이 섞인 혼합 부대
		return [interval * 0.8, [["printer", hp, count / 4], ["phone", hp, count / 6], ["stapler", hp, count / 6], ["laptop", hp, count / 4]]]
	return [interval * 0.8, [["printer", hp, count / 4], ["fax", hp, count / 4], ["copier", hp, count / 4], ["server", hp, count / 4]]]


static func description(stage_id: int) -> String:
	var s: Dictionary = STAGES[stage_id]
	if is_endless(stage_id):
		return "%s / 적 %d마리 버티기" % [s.difficulty, s.get("max_enemies", 100)]
	return "%s / 웨이브 %d" % [s.difficulty, s.waves.size()]


## 경유지 칸 목록 (Vector2i(열, 행)), 입구부터 출구까지
static func waypoints(map: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var i := 0
	while true:
		var value := 1.1 + i * 0.1
		var found := false
		for row in map.size():
			for col in map[row].size():
				if absf(float(map[row][col]) - value) < 0.001:
					result.append(Vector2i(col, row))
					found = true
					break
			if found:
				break
		if not found:
			break
		i += 1
	return result
