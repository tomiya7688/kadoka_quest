# {
#   責務: [run_experience_probe: 経験値の計算と、本物のフィールドでの付与・保存・再試行を、一時セーブで確かめます]
#   フィールド: []
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const RESULT_PREFIX := "KADOKA_EXPERIENCE_RESULT="
const Rules = preload("res://engine/experience_rules.gd")
const Repository = preload("res://data/content_repository.gd")
const Flaky = preload("res://tests/flaky_field_persistence.gd")


# {
#   責務: [_initialize: 指定の場面を実行し、結果をbase64のJSONで出力します]
#   処理: [1: contractは純粋計算を、ほかはフィールドの場面を実行して終了コード0で終了します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var scenario: String = OS.get_cmdline_user_args()[0]
	var result := _contract() if scenario == "contract" else await _field_scenario(scenario)
	print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)


# {
#   責務: [_contract: 設定の検査と経験値の計算の結果を集めます]
#   処理: [1: 正規の設定で曲線ごとの必要経験値、撃破経験値、レベル上昇、不正な入力の扱いを計算します]
#   引数: []
#   戻り値: [result: 各計算の結果（Dictionary）]
# }
func _contract() -> Dictionary:
	var repository = Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var rules: Dictionary = Rules.validate(repository.load_experience())["rules"]
	var required := {}
	for curve: String in ["very_easy", "easy", "normal", "hard"]:
		required[curve] = range(1, 100).map(func(level): return Rules.required(rules, level, curve))
	var metal: Variant = repository.load_species("metal_slime")["experience_reward"]
	var enemy := func(id: String, hp: int, fled: bool) -> Dictionary: return {"identity": {"id": id}, "hp": hp, "fled": fled}
	var details := {
		"a": {"level": 10, "reward": null},
		"b": {"level": 10, "reward": metal},
		"c": {"level": 50, "reward": null},
		"d": {"level": 50, "reward": null},
	}
	var enemies := [enemy.call("a", 0, false), enemy.call("b", 0, false), enemy.call("c", 0, true), enemy.call("d", 3, false)]
	var defeated: Array = Rules.defeated(enemies, details)
	var invalid := [-1, 1.5, "3", true, null, 1e300].map(func(v): return Rules.experience_value({"experience": v}))
	var rejected := [null, {}, {"schema_version": 1, "normal_enemy": {"victory_bonus": 8, "per_level": 3}, "curves": {}}]
	return {
		"required": required,
		"defeated": defeated.size(),
		"mixed": Rules.battle_total(rules, defeated),
		"custom_only": Rules.battle_total(rules, [details["b"]]),
		"none": Rules.battle_total(rules, []),
		"multi": Rules.apply(rules, 1, 0, 200, "normal"),
		"cap": Rules.apply(rules, 99, 0, 3000, "normal"),
		"at_cap": Rules.apply(rules, 100, 7, 3000, "normal"),
		"unknown": [Rules.required(rules, 5, "nope"), Rules.required(rules, 5, null)],
		"invalid": invalid,
		"missing": Rules.experience_value({}),
		"rejected": rejected.map(func(data): return Rules.validate(data)["ok"]),
	}


# {
#   責務: [_field_scenario: 本物のフィールドで場面を実行し、呼出し・文言・個体一覧を記録します]
#   処理: [
#     1: 必要な場面では検査用の保存サービスへ差し替え、失敗や外部変更を設定します
#     2: 戦闘を開き、敵や味方のHPを減らして決着の信号を通知し、戻る操作まで進めます
#   ]
#   引数: [scenario: 場面の名前（String）]
#   戻り値: [result: 場面の記録（Dictionary）]
# }
func _field_scenario(scenario: String) -> Dictionary:
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	var result := {}
	if scenario == "boot":
		field.open_owned_roster()
		var view = field.roster_view.status_view
		var records: Dictionary = field.owned_snapshot["records"]
		var texts := {}
		for id: String in records:
			view.show_record(records[id], 0, 1)
			texts[id] = view.body.text
		result["texts"] = texts
		return result
	var flaky := Flaky.new(
		field.persistence.repository, field.persistence.store, field.persistence.blocks, field.persistence.profile_name
	)
	field.persistence = flaky
	var profile: String = flaky.store.resolve_profile(flaky.profile_name)["path"]
	if scenario == "retry":
		flaky.fail_resources = 1
		flaky.fail_monsters = {"m2": 1}
	elif scenario == "fail_twice":
		flaky.fail_resources = 2
		flaky.fail_monsters = {"m2": 2}
	elif scenario == "external":
		flaky.touch_path = profile.path_join("monsters/m1/monster.json")
	field.open_map("fresh_forest")
	result["opened"] = field.start_wild_battle(0.0, 0.0)
	var battle = field.battle_scene
	var teams: Dictionary = battle._session._session._teams
	if scenario == "no_save":
		DirAccess.remove_absolute(profile.path_join("state.json"))
	# 保存の再試行などを見る場面では全員を立たせ、それ以外は味方の一体を戦闘不能にして、敵を倒した状態にします。
	if scenario not in ["victory_standing", "retry", "fail_twice", "external"]:
		teams["allies"][1].take_damage(999999)
	if scenario == "escape":
		battle.battle_escaped.emit()
	else:
		var winner := "enemies" if scenario == "defeat" else "allies"
		if winner == "allies":
			teams["enemies"][0].take_damage(999999)
		battle.battle_finished.emit(winner)
		result["calls_after_finish"] = flaky.calls.duplicate()
		result["files_after_finish"] = _monsters(profile)
		result["state_after_finish"] = FileAccess.get_file_as_string(profile.path_join("state.json"))
		battle.return_requested.emit(winner)
	await process_frame
	result["calls"] = flaky.calls
	result["status"] = field.status.text
	result["closed"] = field.battle_scene == null
	var levels := {}
	for id: String in field.owned_snapshot.get("records", {}):
		levels[id] = int(field.owned_snapshot["records"][id]["monster"]["level"])
	result["snapshot_levels"] = levels
	return result


# {
#   責務: [_monsters: 保存先の個体ごとのmonster.jsonの文字列を返します]
#   処理: [1: monstersの各フォルダのmonster.jsonをそのまま読みます]
#   引数: [profile: プロファイルのパス（String）]
#   戻り値: [result: 個体idから文字列への辞書（Dictionary）]
# }
func _monsters(profile: String) -> Dictionary:
	var files := {}
	for id: String in DirAccess.get_directories_at(profile.path_join("monsters")):
		files[id] = FileAccess.get_file_as_string(profile.path_join("monsters").path_join(id).path_join("monster.json"))
	return files
