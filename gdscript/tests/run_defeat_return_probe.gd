# {
#   責務: [run_defeat_return_probe: 全滅・勝利・逃走・中断の後の場所と文言を、本物のFieldApplicationと一時セーブで確かめます]
#   フィールド: []
# }
extends SceneTree
## 全滅・勝利・逃走・中断の後の場所と文言を、本物のFieldApplicationと一時セーブで確かめます。

const FIELD_SCENE := "res://scenes/field.tscn"
const RESULT_PREFIX := "KADOKA_DEFEAT_RETURN_RESULT="
const MAX_PRESSES := 200
const MAX_FRAMES := 3000


# {
#   責務: [_initialize: 指定された場面を本物のフィールドで実行し、その後の場所・文言・セーブを結果として出力します]
#   処理: [
#     1: 一時セーブを読み込んだフィールドを作り、開始時の場所を記録します
#     2: 場面に応じて、戦闘の決着（勝敗・逃走・中断）をシーンの信号で通知するか、保存なし・保存先なしの復活を直接要求します
#     3: 終わった後の場所・文言・戦闘画面の有無を記録し、復活地点を保存して読み直した結果も記録します
#     4: 結果をbase64のJSONで出力し、終了コード0で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var scenario := _scenario()
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	var result := {"scenario": scenario}
	if scenario == "no_persistence":
		field.persistence = null
	if scenario == "no_save" or scenario == "no_persistence":
		# 保存が無い、または保存先が無い場合は、戦闘を開かずに復活の処理だけを本物のハンドラーで通します。
		result["before"] = _position(field)
		field._on_wild_battle_return_requested("enemies")
	else:
		# はじまりの街には出現地点が無いため、戦闘は出現地点のあるマップで行います。
		field.open_map("fresh_forest")
		await process_frame
		result["before"] = _position(field)
		result["opened"] = field.start_wild_battle(0.0, 0.0)
		if not result["opened"]:
			# 戦闘が始まらないまま待つと検証が止まるため、理由を出して失敗で終えます。
			result["error"] = "battle_not_started"
			print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(result)))
			quit(1)
			return
		var battle = field.battle_scene
		result["start_hp"] = _allies_hp(battle)
		if scenario == "defeat_broken_save":
			# 戦闘を始めた後にセーブを壊し、読めない復活地点を再現します。
			_break_state_file()
		if scenario == "defeat_battle":
			# 本物の戦闘を、味方がぼうぎょを選び続けて敵に全滅させます。決着後は画面の戻るボタンで戻ります。
			result["winner"] = await _fight_by_defending(field)
			if result["winner"] != "enemies":
				result["error"] = "battle_not_defeated: " + str(result["winner"])
				print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(result)))
				quit(1)
				return
			(battle.view.return_button as Button).pressed.emit()
			await process_frame
		elif scenario == "escape":
			battle.battle_escaped.emit()
		elif scenario == "halt":
			battle.battle_halted.emit("probe")
		else:
			# 乱数で勝敗を選べないため、決着の信号を通知し、戻る操作の信号で本物の復活処理を通します。
			var winner := "allies" if scenario == "allies" else "enemies"
			battle.battle_finished.emit(winner)
			battle.return_requested.emit(winner)
		await process_frame
	result["after"] = _position(field)
	result["status"] = field.status.text
	result["battle_closed"] = field.battle_scene == null
	if scenario == "defeat_save_reload" or scenario == "defeat_battle":
		_record_reload(field, result)
	print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)


# {
#   責務: [_break_state_file: 一時セーブのstate.jsonを壊れたJSONに置き換えます]
#   処理: [1: 保存先のdefaultフォルダのstate.jsonを、閉じていない不正な文字列で上書きします]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _break_state_file() -> void:
	var path := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("default").path_join("state.json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{ broken")
	file.close()


# {
#   責務: [_fight_by_defending: 味方がぼうぎょを選び続けて、本物の戦闘を決着（敵の勝利か上限での打ち切り）まで進めます]
#   処理: [
#     1: 戦闘画面の戻るボタンが出るまで、味方のコマンドが出ている時はぼうぎょ（2番目）を押します
#     2: 押した回数とフレーム数に上限を設け、上限を超えたら未決着として返します
#     3: 決着したら勝者を返します
#   ]
#   引数: [field: 戦闘シーンを開いているフィールド]
#   戻り値: [result: 勝者（enemies/allies）、未決着は"unfinished"、戦闘が閉じられた場合は"halted"（String）]
# }
func _fight_by_defending(field: Control) -> String:
	var battle = field.battle_scene
	var presses := 0
	var frames := 0
	while battle.view.return_button == null and presses < MAX_PRESSES and frames < MAX_FRAMES:
		if field.battle_scene == null:
			return "halted"
		if battle.view.command_buttons.size() >= 2:
			(battle.view.command_buttons[1] as Button).pressed.emit()
			presses += 1
		await process_frame
		frames += 1
	if battle.view.return_button == null:
		return "unfinished"
	return battle._winner


# {
#   責務: [_allies_hp: 開いている戦闘の味方の現在HPを個体の順に返します]
#   処理: [1: 戦闘Sessionのsnapshotから味方のhpだけを取り出します]
#   引数: [battle: 戦闘シーン]
#   戻り値: [result: 味方のHPの並び（Array）]
# }
func _allies_hp(battle) -> Array:
	var hp: Array = []
	for member: Dictionary in battle._session.snapshot()["teams"]["allies"]:
		hp.append(member["hp"])
	return hp


# {
#   責務: [_scenario: 実行する場面の名前を、ユーザー引数から取り出します]
#   処理: [1: 利用者引数の先頭を返し、無ければ既定の場面を返します]
#   引数: []
#   戻り値: [result: 場面の名前（String）]
# }
func _scenario() -> String:
	var args := OS.get_cmdline_user_args()
	return args[0] if not args.is_empty() else "defeat"


# {
#   責務: [_position: フィールドの今のマップ・座標・向きを記録用の辞書にします]
#   処理: [1: セッションのマップidと座標・向きを取り出します]
#   引数: [field: 表示中のフィールド]
#   戻り値: [result: マップid・x・y・directionを持つ辞書（Dictionary）]
# }
func _position(field: Control) -> Dictionary:
	var session = field.session
	return {
		"map_id": str(session.world.get("id", "")),
		"x": session.x,
		"y": session.y,
		"direction": session.direction,
	}


# {
#   責務: [_record_reload: 復活の後の場所を保存し、読み直した復活地点・場所・回復の状態を結果へ書き足します]
#   処理: [
#     1: フィールドの現在地を一時セーブへ保存し、保存の成否を記録します
#     2: 保存を読み直し、復活地点・プレイヤーの位置・保存済みHP・MPを記録します
#   ]
#   引数: [
#     field: 表示中のフィールド
#     result: 結果の辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）。resultへ書き足します]
# }
func _record_reload(field: Control, result: Dictionary) -> void:
	var saved: Dictionary = field.persistence.save_position(field.session)
	result["save_ok"] = saved["ok"]
	var reloaded: Dictionary = field.persistence.load_position()
	result["reload_ok"] = reloaded["ok"]
	if not reloaded["ok"]:
		return
	var value: Dictionary = reloaded["value"]
	result["reloaded_map"] = value.get("map_id")
	result["reloaded_player"] = value.get("player")
	result["reloaded_revive"] = value.get("revive_point")
	result["reloaded_resources"] = value.get("party_resources", {})
