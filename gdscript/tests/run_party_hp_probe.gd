# {
#   責務: [run_party_hp_probe: 野生戦闘の前後と再戦で、味方の現在HP・MPが保存・持ち越されることを実Godotのフィールドで確認します]
#   フィールド: []
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"


# {
#   責務: [_initialize: 検証用セーブを読み込んだフィールドで戦闘を二回行い、各時点の味方のHP・MPと保存内容を出力します。一回目が決着しなければ失敗として終了します]
#   処理: [
#     1: 一回目の戦闘の開始時・終了時の味方の状態と、決着直後にセーブへ保存された内容を記録します
#     2: 戻る操作で戦闘を閉じ、二回目の戦闘の開始時の味方の状態を記録します
#     3: 勝者が allies か enemies でなければ error を記録し、push_errorを出して、その時点の結果を出力して終了コード1で終了します
#     4: 決着していれば結果をbase64のJSONで出力し、終了コード0で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var result := {}
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("fresh_forest")
	result["party_resources_before"] = field.owned_snapshot.get("party_resources", {})
	result["opened_first"] = field.start_wild_battle(0.0, 0.0)
	result["first_start"] = _allies(field)
	var actors: Array = []
	var winner: String = await _fight(field, actors)
	result["winner"] = winner
	result["actors"] = actors
	if winner != "allies" and winner != "enemies":
		result["error"] = "battle_not_finished: winner=" + winner
		push_error("戦闘が決着しませんでした（勝者: %s）。" % winner)
		print("KADOKA_PARTY_HP_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
		quit(1)
		return
	result["first_end"] = _allies(field)
	result["saved_after_finish"] = _saved_state(field)
	result["snapshot_after_finish"] = field.owned_snapshot.get("party_resources", {})
	(field.battle_scene.view.return_button as Button).pressed.emit()
	await process_frame
	result["closed"] = field.battle_scene == null
	result["opened_second"] = field.start_wild_battle(0.0, 0.0)
	result["second_start"] = _allies(field)
	print("KADOKA_PARTY_HP_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)


# {
#   責務: [_fight: こうげきを押して戦闘を決着まで進め、勝者を返します]
#   処理: [1: コマンドが残る間、番の来た味方のidを記録してこうげきを押し続けます（上限で打ち切ります）。2: 戻るボタンの有無から決着を判定します。未決着なら "unfinished" を返します]
#   引数: [
#     field: 戦闘シーンを開いているフィールド
#     actors: 番の来た味方のidを追記する配列（Array）
#   ]
#   戻り値: [result: 決着していれば勝者（"allies" か "enemies"）、上限で打ち切られ未決着なら "unfinished"（String）]
# }
func _fight(field: Control, actors: Array) -> String:
	var battle: Control = field.battle_scene
	var presses := 0
	while not battle.view.command_buttons.is_empty() and presses < 200:
		actors.append(battle._ticket["actor"]["id"])
		(battle.view.command_buttons[0] as Button).pressed.emit()
		await process_frame
		await process_frame
		presses += 1
	if battle.view.return_button == null:
		return "unfinished"
	return battle._winner


# {
#   責務: [_allies: 開いている戦闘の味方の現在HP・MPと最大値を、個体idごとに返します]
#   処理: [1: 戦闘Sessionのsnapshotから味方の資源だけを取り出します]
#   引数: [field: 戦闘シーンを開いているフィールド]
#   戻り値: [result: 個体idからhp・mp・max_hp・max_mpへの辞書（Dictionary）]
# }
func _allies(field: Control) -> Dictionary:
	var allies := {}
	for member: Dictionary in field.battle_scene._session.snapshot()["teams"]["allies"]:
		allies[member["identity"]["id"]] = {
			"hp": member["hp"], "mp": member["mp"], "max_hp": member["stats"]["hp"], "max_mp": member["stats"]["mp"]
		}
	return allies


# {
#   責務: [_saved_state: ディスク上のセーブ（state.json）の内容を読み直して返します]
#   処理: [1: 保存済みの読込経路で現在のセーブを読み、値を返します]
#   引数: [field: 保存先を持つフィールド]
#   戻り値: [result: セーブ状態（Dictionary）。読めなければ空]
# }
func _saved_state(field: Control) -> Dictionary:
	var loaded: Dictionary = field.persistence.load_position()
	return loaded.get("value", {}) if loaded["ok"] else {}
