# 테스트용 복사본에서 실행. 무한 야근 전체 책상과 적 120마리, 2배속.
# --fixed-work 인자로 실행하면 모든 기기에서 같은 480프레임을 재생한다.
extends Node

const ENEMY_COUNT := 120
const MEASURE_SEC := 8.0
const STEP := 1.0 / 60.0

var dev
var battle: Battle
var _view: BattleView
var _samples: Array[float] = []
var _battle_us := 0
var _draw_us := 0
var _fx_us := 0
var _calls := 0
var _last := 0
var _fixed := false
var _spawns := RandomNumberGenerator.new()


func run(driver) -> void:
	dev = driver
	if ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스" or not OS.is_debug_build():
		push_error("앱 이름을 변경한 테스트 복사본에서만 실행하세요.")
		get_tree().quit(1)
		return
	_fixed = OS.get_cmdline_user_args().has("--fixed-work")
	_spawns.seed = 42
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	await dev.wait(1.0)
	battle = get_tree().current_scene.battle
	battle.max_enemies = 100000
	battle.rng.seed = 1
	seed(1)
	var ids := GameData.tower_ids.filter(func(id):
		var g := int(GameData.towers[id].towerGrade)
		return g >= 3 and g <= 5 and not GameData.is_special(GameData.towers[id]))
	# 고정 재생은 파티클과 전역 난수를 공유하는 확률 기절 스킬을 제외한다.
	if _fixed:
		ids.erase("tower_hr3")
	for c in battle.desk_cells:
		battle._place(ids.pick_random(), c).spawn_anim = 0.0
	battle.start_wave()
	battle.set_speed(2.0)
	battle.set_process(false)
	_view = get_tree().current_scene.view
	_view.set_process(false)
	_view._dyn.draw.disconnect(_view._draw_dynamic)
	_view._dyn.draw.connect(_draw_frame)
	if _fixed:
		await dev.frames(120)
	else:
		await dev.wait(3.0)
	_last = Time.get_ticks_usec()
	var start := _last
	if _fixed:
		await dev.frames(480)
	else:
		await dev.wait(MEASURE_SEC)
	var finish := Time.get_ticks_usec()
	var elapsed := (finish - start) / 1e6
	# 시작 신호 직후의 불완전한 첫 구간을 마지막 프레임과 합친다.
	if not _samples.is_empty():
		_samples[0] += (finish - _last) * 0.001
	_last = 0
	set_process(false)
	_samples.sort()
	var n := _samples.size()
	dev.say("fixed=%s towers=%d frames=%d fps=%.2f avg=%.2fms p95=%.2fms max=%.2fms" % [
		_fixed, battle.towers.size(), n, n / elapsed, elapsed * 1000 / n, _samples[ceili(n * 0.95) - 1], _samples[-1]])
	dev.say("battle=%.2fms draw=%.2fms fx=%.2fms calls=%d kills=%d damage=%d coins=%d" % [
		_battle_us * 0.001 / n, _draw_us * 0.001 / n, _fx_us * 0.001 / n, _calls / n, battle.kills, battle.session.damage, battle.coins])
	await dev.shot("perf")
	dev.finish()


func _draw_frame() -> void:
	var start := Time.get_ticks_usec()
	_view._draw_dynamic()
	if _last:
		_draw_us += Time.get_ticks_usec() - start


func _process(delta: float) -> void:
	if not battle or battle.finished:
		return
	while battle.enemies.size() < ENEMY_COUNT:
		var id: String = ["printer", "fax", "copier", "server"][_spawns.randi_range(0, 3)]
		battle.enemies.append(Enemy.new(id, 3000.0, battle))
	var dt := STEP if _fixed else delta
	var start := Time.get_ticks_usec()
	battle._process(dt)
	var middle := Time.get_ticks_usec()
	_view._process(dt)
	if _last:
		_battle_us += middle - start
		_fx_us += Time.get_ticks_usec() - middle
		_calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_samples.append((start - _last) / 1000.0)
		_last = start
