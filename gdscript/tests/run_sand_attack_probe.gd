# {
#   責務: [run_sand_attack_probe: すなかけ（sand_attack）の命中低下・完全回避なし・有限期間・耐性参照・ダメージ0を実Godotで検証します]
#   フィールド: [
#     failures: 失敗した検証項目の説明配列（PackedStringArray）
#   ]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
const StatusEffects = preload("res://engine/status_effect_contract.gd")
const BalanceAnalysis = preload("res://application/balance_analysis.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検証本体を遅延予約します]
#   処理: [1: _runをcall_deferredで起動します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全条件を検査してBase64 JSON結果を標準出力へ出します]
#   処理: [1: 付与/無ダメージ/耐性/命中差/期限切れ/外れた時の資源/分析経路を検査し終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	_check_sand_attack_and_resistance()
	_check_blind_accuracy_and_expiry()
	_check_blind_rejects_bad_roll()
	_check_blind_miss_and_hit()
	_check_blind_breath_per_target()
	_check_blind_miss_side_effects()
	_check_balance_analysis_route()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件が偽のとき失敗一覧へ追加します]
#   処理: [1: 偽ならfailuresへ追記します]
#   引数: [
#     condition: 期待条件（bool）
#     message: 失敗メッセージ（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_record: 指定種族の保存個体レコードを作ります]
#   処理: [1: monster/ai辞書を組み立てます]
#   引数: [
#     id: 個体ID（String）
#     species: 種族ID（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: 個体レコード（Dictionary）]
# }
func _record(id: String, species: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": species,
			"name": id,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null,
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_check_sand_attack_and_resistance: すなかけの直接ダメージ0と状態耐性immuneの反映を確認します]
#   処理: [1: probe_blind_casterでnormal敵へ付与しHP不変を確認 2: immune敵へは付与されないことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_sand_attack_and_resistance() -> void:
	var repo = Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var app = SessionApplication.new(repo)
	var allies := [_record("a1", "probe_sand_caster", 20)]
	var enemies := [_record("e1", "slime", 10), _record("e2", "probe_blind_immune", 10)]
	var order := [
		{"side": "allies", "id": "a1"},
		{"side": "enemies", "id": "e1"},
		{"side": "enemies", "id": "e2"},
	]
	var empty := {"allies": {"a1": []}, "enemies": {"e1": [], "e2": []}}
	var started: Dictionary = app.start_with_statuses(allies, enemies, order, empty)
	_check(started["ok"], "Session開始に成功する: " + str(started))
	var before_hp := int(app.snapshot()["teams"]["enemies"][0]["hp"])
	var ticket: Dictionary = app.next_actor()["pending"]["ticket"]
	var res: Dictionary = app.resolve_status_skill(
		{"ticket": ticket, "skill_id": "sand_attack", "target": {"side": "enemies", "id": "e1"}, "status_roll": 0.1}
	)
	_check(res["ok"] and res["executed"], "sand_attackが実行できる: " + str(res))
	var after_hp := int(app.snapshot()["teams"]["enemies"][0]["hp"])
	_check(after_hp == before_hp, "sand_attackは直接HPダメージを与えない")
	var effects: Array = app.status({"side": "enemies", "id": "e1"})["snapshot"]["status_effects"]
	_check(effects.size() == 1 and effects[0]["id"] == "blind", "e1にblindが付与される: " + str(effects))
	_check(int(effects[0]["duration"]) == 3, "blindの初期継続ターンが3である")
	_check(is_equal_approx(app.accuracy_multiplier({"side": "enemies", "id": "e1"}), 0.75), "blindの命中倍率が0.75になる")
	var preview: Dictionary = app.preview_status(
		{"side": "allies", "id": "a1"}, "sand_attack", {"side": "enemies", "id": "e2"}
	)
	_check(preview["ok"] and is_equal_approx(float(preview["apply_chance"]), 0.0), "immune耐性では付与率0になる: " + str(preview))


# {
#   責務: [_check_blind_accuracy_and_expiry: 暗闇の命中判定と3ラウンド後の自動解除を確認します]
#   処理: [1: accuracy_multiplierの値を比較 2: 3ラウンドの終了処理でblindが解除されることを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_blind_accuracy_and_expiry() -> void:
	_check(is_equal_approx(StatusEffects.accuracy_multiplier([]), 1.0), "通常時の命中倍率は1.0")
	_check(
		is_equal_approx(
			StatusEffects.accuracy_multiplier([{"id": "blind", "accuracy_multiplier": 0.75, "duration": 3}]), 0.75
		),
		"blind時の命中倍率は0.75"
	)
	var repo = Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var app = SessionApplication.new(repo)
	var allies := [_record("a1", "probe_sand_caster", 20)]
	var enemies := [_record("e1", "slime", 10)]
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var initial := {
		"allies": {"a1": []},
		"enemies": {"e1": [{"id": "blind", "display_name": "暗闇", "duration": 3, "accuracy_multiplier": 0.75}]},
	}
	_check(app.start_with_statuses(allies, enemies, order, initial)["ok"], "blind付き開始に成功する")
	for round_idx in range(3):
		if round_idx > 0:
			_check(app.begin_round(order)["ok"], "次ラウンド開始: %d" % round_idx)
		# ダメージなしで手番だけを消費し、終了時処理まで進めます。
		for _step in range(2):
			var next: Dictionary = app.next_actor()
			var t: Dictionary = next["pending"]["ticket"]
			var m: Dictionary = app.resolve_basic_defend({"ticket": t, "skill_id": "defend"})
			_check(m["ok"] and m["executed"], "手番消費に成功")
		var end_tick: Dictionary = app.apply_end_turn_status({"side": "enemies", "id": "e1"})
		_check(end_tick["ok"], "終了時処理に成功: " + str(end_tick))
		if round_idx < 2:
			_check(is_equal_approx(app.accuracy_multiplier({"side": "enemies", "id": "e1"}), 0.75), "期限前は0.75のまま")
		else:
			_check(end_tick["expired_statuses"] == ["暗闇"], "3ラウンド目で暗闇が解ける: " + str(end_tick))
	_check(is_equal_approx(app.accuracy_multiplier({"side": "enemies", "id": "e1"}), 1.0), "解除後の命中倍率は1.0へ戻る")


# {
#   責務: [_blind_battle: 味方の攻撃役1体と敵2体の戦闘を開始し、味方の手番まで用意します]
#   処理: [1: 指定に応じて味方へ暗闇を付けて状態付き戦闘を開始します]
#   引数: [blind: 味方を暗闇にするか（bool）]
#   戻り値: [result: 開始済みのSession application（RefCounted）]
# }
func _blind_battle(blind: bool) -> RefCounted:
	var app = SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}, {"side": "enemies", "id": "e2"}]
	var effects: Array = [{"id": "blind", "display_name": "暗闇", "duration": 3, "accuracy_multiplier": 0.75}]
	var initial := {"allies": {"a1": effects if blind else []}, "enemies": {"e1": [], "e2": []}}
	var started: Dictionary = app.start_with_statuses(
		[_record("a1", "probe_blind_striker", 20)], [_record("e1", "slime", 10), _record("e2", "slime", 10)], order, initial
	)
	_check(started["ok"], "命中検証の戦闘開始に成功する: " + str(started))
	return app


# {
#   責務: [_request: 味方の現在の予約で、攻撃の種類ごとの要求を作ります]
#   処理: [1: ブレスは対象なし、それ以外はe1を対象にし、判定値は付けません]
#   引数: [
#     app: 開始済みのSession application（RefCounted）
#     skill_id: attack・heavy_strike・fire_breathのいずれか（String）
#   ]
#   戻り値: [result: 要求（Dictionary）]
# }
func _request(app: RefCounted, skill_id: String) -> Dictionary:
	var request := {"ticket": app.next_actor()["pending"]["ticket"], "skill_id": skill_id, "variance": 1.0}
	if skill_id != "fire_breath":
		request["target"] = {"side": "enemies", "id": "e1"}
		request["critical_roll"] = 0.5
	return request


# {
#   責務: [_send: 要求を攻撃の種類に合うSession入口へ渡します]
#   処理: [1: スキルidで入口を選んで一回呼びます]
#   引数: [
#     app: 開始済みのSession application（RefCounted）
#     request: 要求（Dictionary）
#   ]
#   戻り値: [result: 入口の結果（Dictionary）]
# }
func _send(app: RefCounted, request: Dictionary) -> Dictionary:
	match request["skill_id"]:
		"attack":
			return app.resolve_normal_attack(request)
		"heavy_strike":
			return app.resolve_physical_skill(request)
	return app.resolve_breath_skill(request)


# {
#   責務: [_check_blind_rejects_bad_roll: 暗闇で判定値が欠落・範囲外の要求は、何も変えずに拒否することを確認します]
#   処理: [1: 攻撃の種類ごとに不正な値を渡し、理由とSession・状態が変わらないことを比較します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_blind_rejects_bad_roll() -> void:
	for skill_id: String in ["attack", "heavy_strike", "fire_breath"]:
		var app := _blind_battle(true)
		var request := _request(app, skill_id)
		var key := "accuracy_rolls" if skill_id == "fire_breath" else "accuracy_roll"
		var bad: Array = [null, -0.1, 1.0, "0.1"]
		var before: Dictionary = app.snapshot()
		var statuses: Dictionary = app.statuses()
		for value: Variant in bad:
			var broken := request.duplicate()
			# nullはキー自体の欠落を表します。
			if value != null:
				broken[key] = [value, value] if skill_id == "fire_breath" else value
			var result := _send(app, broken)
			_check(
				not result["ok"] and result["reason"] == "invalid_accuracy_roll",
				"%sは不正な判定値%sを拒否する: %s" % [skill_id, str(value), str(result)]
			)
		_check(app.snapshot() == before and app.statuses() == statuses, "%sの拒否は何も変えない" % skill_id)
		# 暗闇でなければ判定値がなくても実行できます。
		var clear := _blind_battle(false)
		var plain := _send(clear, _request(clear, skill_id))
		_check(plain["ok"] and plain["executed"] and not plain.get("missed", false), "%sは暗闇でなければ値なしで当たる" % skill_id)


# {
#   責務: [_check_blind_miss_and_hit: 外れはMPだけを払って手番を終え、当たりは従来どおり効果が出ることを確認します]
#   処理: [1: 判定値が倍率以上と未満の場合のMP・敵HP・状態・手番を比較します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_blind_miss_and_hit() -> void:
	for skill_id: String in ["attack", "heavy_strike"]:
		for roll: float in [0.75, 0.1]:
			var app := _blind_battle(true)
			var request := _request(app, skill_id)
			request["accuracy_roll"] = roll
			var before: Dictionary = app.snapshot()["teams"]
			var statuses: Dictionary = app.statuses()
			var result := _send(app, request)
			_check(result["ok"] and result["executed"], "%sが実行される: %s" % [skill_id, str(result)])
			var after: Dictionary = app.snapshot()["teams"]
			var cost := 0 if skill_id == "attack" else 5
			_check(int(before["allies"][0]["mp"]) - int(after["allies"][0]["mp"]) == cost, "%sはMPを%d払う" % [skill_id, cost])
			var missed := roll >= 0.75
			_check(result.get("missed", false) == missed, "%sの外れ判定が正しい: %f" % [skill_id, roll])
			if missed:
				_check(after["enemies"] == before["enemies"] and app.statuses() == statuses, "%sの外れは相手を変えない" % skill_id)
			else:
				_check(int(after["enemies"][0]["hp"]) < int(before["enemies"][0]["hp"]), "%sの命中は相手のHPを減らす" % skill_id)
			_check(app.next_actor()["pending"]["ticket"]["actor"]["id"] == "e1", "%sの後は次の手番へ進む" % skill_id)


# {
#   責務: [_check_blind_breath_per_target: ブレスは相手ごとに命中を判定することを確認します]
#   処理: [1: 片方だけ外す場合と全員を外す場合の、HP・MP・外れの印を比較します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_blind_breath_per_target() -> void:
	for rolls: Array in [[0.9, 0.1], [0.9, 0.9]]:
		var app := _blind_battle(true)
		var request := _request(app, "fire_breath")
		request["accuracy_rolls"] = rolls
		var before: Dictionary = app.snapshot()["teams"]
		var result := _send(app, request)
		_check(result["ok"] and result["executed"], "ブレスが実行される: " + str(result))
		var after: Dictionary = app.snapshot()["teams"]
		_check(int(before["allies"][0]["mp"]) - int(after["allies"][0]["mp"]) == 6, "ブレスはMPを一回分払う")
		_check(after["enemies"][0] == before["enemies"][0], "外れた1体目は変わらない")
		var second_hit := int(after["enemies"][1]["hp"]) < int(before["enemies"][1]["hp"])
		_check(second_hit == (rolls[1] < 0.75), "2体目は自分の判定値で決まる: " + str(rolls))
		_check(result.get("missed", false) == (rolls[1] >= 0.75), "全員外れた時だけ行動全体が外れになる: " + str(rolls))


# {
#   責務: [_check_blind_miss_side_effects: 外れた時は状態付与・反動・MP吸収が起きず、MPだけを払うことを確認します]
#   処理: [1: 付与付き物理・自傷魔法・吸MPを当たりと外れで実行し、相手と自分の変化を比較します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_blind_miss_side_effects() -> void:
	var costs := {"paralysis_needle": 3, "metal_burst": 18, "possess": 5}
	for skill_id: String in costs:
		for roll: float in [0.9, 0.1]:
			var app := _blind_battle(true)
			var ticket: Dictionary = app.next_actor()["pending"]["ticket"]
			var request := {"ticket": ticket, "skill_id": skill_id, "target": {"side": "enemies", "id": "e1"}}
			request["variance"] = 1.0
			request["accuracy_roll"] = roll
			var before: Dictionary = app.snapshot()["teams"]
			var statuses: Dictionary = app.statuses()
			var result: Dictionary
			match skill_id:
				"paralysis_needle":
					request["critical_roll"] = 0.5
					request["status_roll"] = 0.0
					result = app.resolve_status_physical_skill(request)
				"metal_burst":
					result = app.resolve_self_damage_magic_skill(request)
				"possess":
					result = app.resolve_drain_mp_skill(request)
			_check(result["ok"] and result["executed"], "%sが実行される: %s" % [skill_id, str(result)])
			var after: Dictionary = app.snapshot()["teams"]
			var mp_used := int(before["allies"][0]["mp"]) - int(after["allies"][0]["mp"])
			if roll >= 0.75:
				_check(result.get("missed", false) and mp_used == costs[skill_id], "%sの外れはMPだけを払う" % skill_id)
				_check(after["enemies"] == before["enemies"] and app.statuses() == statuses, "%sの外れは相手を変えない" % skill_id)
				_check(after["allies"][0]["hp"] == before["allies"][0]["hp"], "%sの外れは反動を受けない" % skill_id)
				continue
			# 当たりの効果を確かめ、外れ側の比較が空振りでないことを示します。
			match skill_id:
				"paralysis_needle":
					_check(app.statuses() != statuses, "命中したしびれ針は状態を付ける")
				"metal_burst":
					_check(int(after["allies"][0]["hp"]) < int(before["allies"][0]["hp"]), "命中した自傷魔法は反動を受ける")
				"possess":
					_check(int(after["enemies"][0]["mp"]) < int(before["enemies"][0]["mp"]), "命中した吸MPは相手のMPを奪う")


# {
#   責務: [_check_balance_analysis_route: 分析の行動経路でも暗闇で外れ、暗闇でない時は乱数を余分に引かないことを確認します]
#   処理: [
#     1: 最初の乱数が外れになるseedを探し、分析の_resolveで暗闇の通常攻撃と物理を実行します
#     2: 暗闇でない場合の乱数の消費が、揺らぎと会心の2回だけであることを比較します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_balance_analysis_route() -> void:
	var analysis = BalanceAnalysis.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	_check(analysis.prepare_measure()["ok"], "分析の定義読込に成功する")
	var rng := RandomNumberGenerator.new()
	var miss_seed := 0
	for candidate in range(1, 1000):
		rng.seed = candidate
		if rng.randf() >= 0.75:
			miss_seed = candidate
			break
	var foe := {"side": "enemies", "id": "e1"}
	for skill_id: String in ["attack", "heavy_strike"]:
		var app := _blind_battle(true)
		var before: Dictionary = app.snapshot()["teams"]["enemies"][0]
		rng.seed = miss_seed
		var ticket: Dictionary = app.next_actor()["pending"]["ticket"]
		var result: Dictionary = analysis._resolve(app, rng, ticket, skill_id, foe)
		_check(result["ok"] and result.get("missed", false), "分析経路の%sも暗闇で外れる: %s" % [skill_id, str(result)])
		_check(app.snapshot()["teams"]["enemies"][0] == before, "分析経路の%sの外れは相手を変えない" % skill_id)
		var clear := _blind_battle(false)
		var expected := RandomNumberGenerator.new()
		expected.seed = miss_seed
		expected.randf()
		expected.randf()
		rng.seed = miss_seed
		ticket = clear.next_actor()["pending"]["ticket"]
		result = analysis._resolve(clear, rng, ticket, skill_id, foe)
		_check(result["ok"] and not result.get("missed", false), "分析経路の%sは暗闇でなければ当たる" % skill_id)
		_check(rng.state == expected.state, "分析経路の%sは暗闇でなければ乱数を余分に引かない" % skill_id)
