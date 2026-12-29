## 무한 야근 한 판에서만 적용할 사내 정책.
extends RefCounted

const EVERY := 10
const CHOICES := 3
const HIRE_MULT := 0.8
const BONUS_MULT := 0.85
const SHORT_ATTACK := 1.35
const SHORT_SPEED := 0.90
const BOUNTY := 500
const REMOTE_RANGE := 1.0
const DEV_MAGIC := 1.5
const SALES_ATTACK := 0.85
const REFERRAL_CHANCE := 0.1
const VENTURE_CHANCE := 0.3
const FOCUS_COOLDOWN := 0.85
const DINNER_DURATION := 1.5
const TRAINING := ["train_hr", "train_dv", "train_sl"]

const DEFS := {
	"budget": {"name": "포괄임금제", "category": "채용", "icon": "contract",
		"desc": "고용 비용이 20% 줄고 라운드 보너스가 15% 줄어듭니다."},
	"short_week": {"name": "주 4일제", "category": "전투", "icon": "clock",
		"desc": "전 직원 공격력 35% 증가, 공격 속도 10% 감소"},
	"bounty": {"name": "성과급 지급", "category": "재정", "icon": "coin",
		"desc": "보스를 처치할 때마다 코인 500개를 추가로 받습니다."},
	"remote": {"name": "재택근무", "category": "전투", "icon": "office",
		"desc": "모든 직원의 기본 공격 사거리가 1칸 늘어납니다."},
	"dev_invest": {"name": "개발팀 집중 투자", "category": "전투", "icon": "keyboard",
		"desc": "개발팀 마법 공격력 50% 증가, 영업팀 공격력 15% 감소"},
	"referral": {"name": "낙하산 인사", "category": "채용", "icon": "hire",
		"desc": "고용 시 10% 확률로 2성 직원이 합류합니다. 팀 지정도 가능합니다."},
	"exit": {"name": "구조조정", "category": "재정", "icon": "leave",
		"desc": "매 라운드 첫 퇴사 환급금이 2배가 됩니다."},
	"focus": {"name": "집중 근무 시간", "category": "전투", "icon": "energy",
		"desc": "모든 직원의 스킬 재사용 대기시간이 15% 줄어듭니다."},
	"venture": {"name": "사내 벤처", "category": "채용", "icon": "promote",
		"desc": "신화 각성 시 30% 확률로 재료 한 명이 남습니다."},
	"dinner": {"name": "회식비 지원", "category": "지원", "icon": "coffee",
		"desc": "인사팀의 아군 강화 효과가 50% 더 오래 지속됩니다."},
	"train_hr": {"name": "인사팀 연수", "category": "지원", "icon": "staff",
		"desc": "인사팀 강화 1단계만큼 공격력이 추가로 오릅니다. 중복 채택할 수 있습니다."},
	"train_dv": {"name": "개발팀 연수", "category": "지원", "icon": "keyboard",
		"desc": "개발팀 강화 1단계만큼 공격력이 추가로 오릅니다. 중복 채택할 수 있습니다."},
	"train_sl": {"name": "영업팀 연수", "category": "지원", "icon": "case",
		"desc": "영업팀 강화 1단계만큼 공격력이 추가로 오릅니다. 중복 채택할 수 있습니다."},
}


## 별도 난수를 써서 후보 공개 시점이 고용, 승진, 라운드 이벤트 추첨을 바꾸지 않게 한다.
static func draw(run_seed: int, round_number: int, history: Array, can_awaken: bool) -> Array:
	var pool := DEFS.keys()
	for id in TRAINING:
		pool.erase(id)
	for item in history:
		pool.erase(item.id)
	if not can_awaken:
		pool.erase("venture")
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed ^ (round_number * 1000003)
	var options := []
	# 기본 정책이 모자랄 때만 팀 연수로 빈 선택지를 채운다.
	while options.size() < CHOICES:
		if pool.is_empty():
			pool = TRAINING.duplicate()
		var choices := pool
		if options.size() == 2 and DEFS[options[0]].category == DEFS[options[1]].category:
			var other := pool.filter(func(id): return DEFS[id].category != DEFS[options[0]].category)
			if not other.is_empty():
				choices = other
		var picked: String = choices[rng.randi_range(0, choices.size() - 1)]
		options.append(picked)
		pool.erase(picked)
	return options
