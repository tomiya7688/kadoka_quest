# {
#   責務: [speed_skill_action_benchmark: 八行動ごとの新規Sessionで、速度強化スキルの検証・MP消費・対象選択・速度付与・終端経過を測定します]
#   フィールド: [
#     _snapshots: 同ID構成の両陣営各四体の満資源（Dictionary）
#     _teams: 行動処理の開始情報。全員がpioraを習得済みです（Dictionary）
#     _skills: 正規スキル一覧（Dictionary）
#     _statuses: 全員の空の初期状態（Dictionary）
#     _order: 速度差で固定される行動順（Array）
#     _session: 現在バッチの実Session（RefCounted）
#     _action: 現在バッチの速度強化行動（RefCounted）
#     _position: 現在の八行動バッチで完了した件数（int）
#     _completed: 全項目を確認した累積件数（int）
#     _last: 最後の実行結果（Dictionary）
#     _expected: 固定仕様だけから追跡する現在バッチの期待速度（Dictionary）
#   ]
# }
extends RefCounted
const Session = preload("res://engine/battle_session.gd")
const SpeedAction = preload("res://engine/speed_skill_action.gd")
var _snapshots := {"allies": [], "enemies": []}
var _teams := {"allies": [], "enemies": []}
var _skills: Dictionary = {}
var _statuses := {"allies": {}, "enemies": {}}
var _order: Array = []
var _session: RefCounted
var _action: RefCounted
var _position := 8
var _completed := 0
var _last: Dictionary = {}
var _expected: Dictionary = {}


# {
#   責務: [_init: 速度差で行動順が固定される両陣営各四体と正規スキル一覧を用意します]
#   処理: [1: 味方は速度80〜50、敵は40〜10の満資源を作り、全員にpioraを習得させます]
#   引数: []
#   戻り値: [result: なし（void）。保存先を読み書きしません]
# }
func _init() -> void:
	_skills = JSON.parse_string(FileAccess.get_file_as_string("res://../data/skills/skills.json"))
	for side in ["allies", "enemies"]:
		for index in 4:
			var id := "member_" + str(index)
			var speed := (8 - index if side == "allies" else 4 - index) * 10
			var snapshot := {
				"identity": {"id": id, "species_id": "slime", "name": id},
				"stats":
				{"hp": 100, "mp": 100, "attack": 10, "defense": 10, "magic": 10, "speed": speed},
				"hp": 100,
				"mp": 100,
				"alive": true,
				"fled": false
			}
			_snapshots[side].append(snapshot)
			_teams[side].append({"snapshot": snapshot, "skill_ids": ["piora"], "equipment": {}})
			_statuses[side][id] = []
			_order.append({"side": side, "id": id})


# {
#   責務: [measure: 初期構築込みの一行動段階を反復し、全正常行動数と中央値を返します]
#   処理: [1: 完全八行動条件を確認し、事前実行と複数サンプルで実行を測定します]
#   引数: [payload: iterations/samples/warmup。反復数と事前実行数は八の倍数です（Dictionary）]
#   戻り値: [result: 時間/全正常数/最終状態、または反復条件の拒否（Dictionary）]
# }
func measure(payload: Dictionary) -> Dictionary:
	var iterations := maxi(1, int(payload.get("iterations", 20000)))
	var samples := maxi(1, int(payload.get("samples", 7)))
	var warmup := maxi(0, int(payload.get("warmup", 2000)))
	if iterations % 8 != 0 or warmup % 8 != 0:
		return {"ok": false, "reason": "complete_rounds_required"}
	var before := JSON.stringify([_snapshots, _teams, _order])
	for index in warmup:
		_stage()
	var timings: Array = []
	for sample in samples:
		var started := Time.get_ticks_usec()
		for index in iterations:
			_stage()
		timings.append(float(Time.get_ticks_usec() - started) / iterations)
	timings.sort()
	return {
		"microseconds": timings[timings.size() / 2],
		"iterations": iterations,
		"samples": samples,
		"warmup": warmup,
		"actors": 8,
		"completed": _completed,
		"last": _last,
		"numeric": _session.snapshot(),
		"speeds": _session.speeds(),
		"input_preserved": before == JSON.stringify([_snapshots, _teams, _order])
	}


# {
#   責務: [_stage: 一行動を実行し、固定仕様の結果・速度・MPと八行動目の終端経過を確認します]
#   処理: [
#     1: 八行動ごとに新規Sessionと行動処理を構築します
#     2: 行動者本人が最小倍率の対象になる固定条件で、抽選値4の実行結果を独立期待値へ照合します
#     3: 末尾では全員の期間が一つ進んだ速度を照合し、全確認に成功した行動だけを累積します
#   ]
#   引数: []
#   戻り値: [result: なし（void）。確認できた段階だけをcompletedに数えます]
# }
func _stage() -> void:
	if _position == 8:
		_session = Session.new()
		assert(
			(
				_session
				. start_with_statuses(_snapshots["allies"], _snapshots["enemies"], _statuses)["ok"]
			)
		)
		_action = SpeedAction.new(_session)
		assert(_action.start(_teams, _skills)["ok"])
		assert(_session.begin_round(_order)["ok"])
		_expected = {"teams": {"allies": {}, "enemies": {}}, "scope": "battle_speed_only"}
		for side in ["allies", "enemies"]:
			for index in 4:
				_expected["teams"][side]["member_" + str(index)] = {
					"speed_multiplier": 1.0, "remaining_turns": 0, "baseline_multiplier": 1.0
				}
		_position = 0
	var ticket: Dictionary = _session.next_actor()["pending"]["ticket"]
	var actor: Dictionary = ticket["actor"]
	var result: Dictionary = _action.resolve(
		{"ticket": ticket, "skill_id": "piora", "duration_roll": 4}
	)
	# 期待は固定順と固定倍率だけから作り、製品の速度snapshotから逆算しません。
	var applied := {"speed_multiplier": 1.5, "remaining_turns": 4, "baseline_multiplier": 1.0}
	_expected["teams"][actor["side"]][actor["id"]] = applied.duplicate()
	var verified: bool = (
		result.get("ok") == true
		and result.get("executed") == true
		and result["target"] == actor
		and result["duration"] == 4
		and result["spent_mp"] == 5
		and result["speed"] == applied
	)
	if _position == 7:
		for side in ["allies", "enemies"]:
			for id in _expected["teams"][side]:
				_expected["teams"][side][id]["remaining_turns"] = 3
	verified = (
		verified
		and _expected == _session.speeds()
		and (
			(
				_session
				. snapshot()["teams"][actor["side"] if actor["side"] == "allies" else "enemies"][int(
					actor["id"].substr(7)
				)]["mp"]
			)
			== 95
		)
	)
	_last = result
	if verified:
		_completed += 1
	_position += 1
