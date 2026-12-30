# {
#   責務: [run_battle_dialogue_probe: 戦闘セリフ条件契約のGDScript評価器を実Godotで検証する]
#   フィールド: [failures: 失敗した期待動作の説明一覧]
# }
extends SceneTree

const Contract = preload("res://engine/battle_dialogue_contract.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約する]
#   処理: [1: _runを遅延実行する]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_check: 条件が偽なら失敗一覧に説明を記録する]
#   処理: [1: conditionがfalseならmessageを追加する]
#   引数: [
#     condition: 検証条件（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_run: 全テストケースを実行し結果をBase64 JSONで出力する]
#   処理: [1: 未設定・一致・不一致・数値境界・優先度・検証関数を検査し終了コードを返す]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	# 未設定・null・空配列
	var use_fire := {"event": "use_skill", "skill_id": "fireball"}
	_check(Contract.evaluate_battle_dialogues(null, use_fire).is_empty(), "null種族は空配列")
	_check(Contract.evaluate_battle_dialogues({"id": "slime"}, use_fire).is_empty(), "未設定種族は空配列")
	_check(Contract.evaluate_battle_dialogues({"id": "slime", "battle_dialogues": null}, use_fire).is_empty(), "null定義は空配列")
	_check(Contract.evaluate_battle_dialogues({"id": "slime", "battle_dialogues": []}, use_fire).is_empty(), "空定義は空配列")
	_check(Contract.select_battle_dialogue({"id": "slime"}, use_fire) == null, "未設定種族のselectはnull")

	# スキル使用・被弾・属性・種族条件のAND判定
	var species := {
		"id": "slime",
		"battle_dialogues":
		[
			{"id": "cast_fire", "event": "use_skill", "skill_id": "fireball", "text": "もえろ！"},
			{
				"id": "hit_fire_big",
				"when": {"event": "take_hit", "element": "fire", "min_damage": 20, "species_id": "slime"},
				"text": "あついっ！",
			},
			{"id": "start", "event": "battle_start", "text": "ぷるぷる！"},
			{"id": "win", "event": "victory", "text": "やったー！"},
		],
	}
	var matched_skill: Array = Contract.evaluate_battle_dialogues(species, use_fire)
	_check(matched_skill.size() == 1 and matched_skill[0]["id"] == "cast_fire", "use_skill一致")
	_check(Contract.evaluate_battle_dialogues(species, {"event": "use_skill", "skill_id": "splash"}).is_empty(), "別スキルは不一致")
	var hit_match: Array = Contract.evaluate_battle_dialogues(
		species, {"event": "take_hit", "element": "fire", "damage": 20, "species_id": "slime"}
	)
	_check(hit_match.size() == 1 and hit_match[0]["id"] == "hit_fire_big", "take_hit境界一致")
	_check(
		(
			Contract
			. evaluate_battle_dialogues(species, {"event": "take_hit", "element": "fire", "damage": 19, "species_id": "slime"})
			. is_empty()
		),
		"min_damage未満は不一致"
	)
	_check(
		(
			Contract
			. evaluate_battle_dialogues(species, {"event": "take_hit", "element": "ice", "damage": 30, "species_id": "slime"})
			. is_empty()
		),
		"属性違いは不一致"
	)
	_check(Contract.select_battle_dialogue(species, {"event": "battle_start"})["text"] == "ぷるぷる！", "battle_start一致")
	_check(Contract.select_battle_dialogue(species, {"event": "victory"})["text"] == "やったー！", "victory一致")

	# 数値閾値・割合・欠損・bool非数値
	var entry := {
		"event": "take_hit",
		"min_damage": 5,
		"max_damage": 15,
		"min_damage_ratio": 0.25,
		"max_hp_ratio": 0.5,
		"text": "まだまだ！",
	}
	_check(
		Contract.matches_condition(entry, {"event": "take_hit", "damage": 5, "damage_ratio": 0.25, "actor_hp_ratio": 0.5}),
		"下限上限境界一致"
	)
	_check(
		not Contract.matches_condition(entry, {"event": "take_hit", "damage": 16, "damage_ratio": 0.5, "actor_hp_ratio": 0.1}),
		"max_damage超過は不一致"
	)
	_check(
		not Contract.matches_condition(
			entry, {"event": "take_hit", "damage": 10, "damage_ratio": 0.24, "actor_hp_ratio": 0.1}
		),
		"min_damage_ratio未満は不一致"
	)
	_check(
		not Contract.matches_condition(
			entry, {"event": "take_hit", "damage": 10, "damage_ratio": 0.3, "actor_hp_ratio": 0.51}
		),
		"max_hp_ratio超過は不一致"
	)
	_check(not Contract.matches_condition(entry, {"event": "take_hit", "damage": 10}), "割合欠損は不一致")
	_check(not Contract.matches_condition({"min_damage": 1, "text": "ng"}, {"damage": true}), "boolは数値扱いしない")

	# priority降順の安定ソート
	var priority_species := {
		"id": "kadoka",
		"battle_dialogues":
		[
			{"id": "low", "event": "take_hit", "priority": 1, "text": "いてっ"},
			{"id": "high_a", "event": "take_hit", "priority": 10, "text": "痛すぎる！"},
			{"id": "high_b", "event": "take_hit", "priority": 10, "text": "効いたな！"},
			{"id": "empty_text", "event": "take_hit", "text": "   "},
		],
	}
	var sorted_items: Array = Contract.evaluate_battle_dialogues(priority_species, {"event": "take_hit"})
	_check(
		(
			sorted_items.size() == 3
			and sorted_items[0]["id"] == "high_a"
			and sorted_items[1]["id"] == "high_b"
			and sorted_items[2]["id"] == "low"
		),
		"priority降順かつ安定ソート"
	)

	# 検証関数
	_check(Contract.validate_battle_dialogues_data(null).is_empty(), "null検証は空")
	_check(
		(
			Contract
			. validate_battle_dialogues_data([{"text": "行くぞ！", "when": {"event": "use_skill", "min_damage": 0}}])
			. is_empty()
		),
		"正常定義検証は空"
	)
	var bad_issues: Array = Contract.validate_battle_dialogues_data(["bad", {"text": ""}, {"text": "ok", "min_damage": "x"}])
	_check(bad_issues.size() == 3, "不正定義3件を検出")

	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_BATTLE_DIALOGUE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)
