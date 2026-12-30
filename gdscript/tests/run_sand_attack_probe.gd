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
#   処理: [1: 付与/無ダメージ/耐性/命中差/期限切れを検査し終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	_check_sand_attack_and_resistance()
	_check_blind_accuracy_and_expiry()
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
		for _step in range(2):
			var next: Dictionary = app.next_actor()
			var t: Dictionary = next["pending"]["ticket"]
			var m: Dictionary = app.miss_turn(t)
			_check(m["ok"] and m["executed"], "手番消費に成功")
		var end_tick: Dictionary = app.apply_end_turn_status({"side": "enemies", "id": "e1"})
		_check(end_tick["ok"], "終了時処理に成功: " + str(end_tick))
		if round_idx < 2:
			_check(is_equal_approx(app.accuracy_multiplier({"side": "enemies", "id": "e1"}), 0.75), "期限前は0.75のまま")
		else:
			_check(end_tick["expired_statuses"] == ["暗闇"], "3ラウンド目で暗闇が解ける: " + str(end_tick))
	_check(is_equal_approx(app.accuracy_multiplier({"side": "enemies", "id": "e1"}), 1.0), "解除後の命中倍率は1.0へ戻る")
