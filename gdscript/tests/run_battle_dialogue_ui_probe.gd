# {
#   責務: [run_battle_dialogue_ui_probe: 戦闘画面への条件付きセリフ接続を実Godotで検証する]
#   フィールド: [failures: 失敗した期待動作の説明一覧]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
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
#   責務: [_record: 検査用の保存個体レコードを作る]
#   処理: [1: 指定種族の個体レコード辞書を返す]
#   引数: [
#     id: 個体id（String）
#     species_id: 種族id（String）
#     monster_name: 表示名（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: monsterとaiを持つ辞書（Dictionary）]
# }
func _record(id: String, species_id: String, monster_name: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": species_id,
			"name": monster_name,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null,
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_has_line: ログ配列に指定文字列を含む行があるか判定する]
#   処理: [1: 各行を走査し部分一致があればtrueを返す]
#   引数: [
#     lines: 戦闘ログ配列（Array）
#     needle: 検索文字列（String）
#   ]
#   戻り値: [result: 一致があればtrue（bool）]
# }
func _has_line(lines: Array, needle: String) -> bool:
	for line: Variant in lines:
		if str(line).find(needle) >= 0:
			return true
	return false


# {
#   責務: [_run_case: 1回の攻撃で条件付きセリフのログ出力を検証する]
#   処理: [
#     1: 実データRepositoryから対象種族の定義を読み込みbattle_sceneへ渡す
#     2: 味方先手で「こうげき」を実行し、log_linesとview.log_label.textを確認する
#   ]
#   引数: [
#     attacker_species: 攻撃側の種族id（String）
#     defender_species: 防御側の種族id（String）
#     defender_name: 防御側の表示名（String）
#     expected_text: 期待するセリフ文字列。非表示期待なら空文字（String）
#     label: ケース名（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _run_case(
	attacker_species: String, defender_species: String, defender_name: String, expected_text: String, label: String
) -> void:
	var content_root := OS.get_environment("KADOKA_CONTENT_ROOT")
	var repo = Repository.new(content_root)
	var session = SessionApplication.new(repo)
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var started: Dictionary = session.start(
		[_record("a1", attacker_species, "みかた", 5)], [_record("e1", defender_species, defender_name, 1)], order
	)
	_check(started["ok"], label + ": Session開始成功 " + str(started))

	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	var species_map := {}
	var attacker_data: Dictionary = repo.load_species(attacker_species)
	var defender_data: Dictionary = repo.load_species(defender_species)
	if not attacker_data.is_empty():
		species_map[attacker_species] = attacker_data
	if not defender_data.is_empty():
		species_map[defender_species] = defender_data
	scene.set_species_data(species_map)
	var scene_started: Dictionary = scene.start(
		session, func(_state: Dictionary, _ticket: Dictionary) -> String: return "defend", func() -> float: return 0.5
	)
	_check(scene_started["ok"], label + ": シーン開始成功 " + str(scene_started))
	if scene.view == null or scene.view.command_buttons.is_empty():
		_check(false, label + ": コマンドボタンが空 log=" + str(scene.log_lines))
		root.remove_child(scene)
		scene.queue_free()
		await process_frame
		return

	# 味方の先頭コマンド（こうげき）を実行する
	var attack_button: Button = scene.view.command_buttons[0]
	attack_button.pressed.emit()
	await process_frame
	await process_frame

	if expected_text.is_empty():
		_check(not _has_line(scene.log_lines, "「"), label + ": 未設定種族はセリフを出さない")
	else:
		_check(_has_line(scene.log_lines, expected_text), label + ": log_linesにセリフが含まれる")
		_check(scene.view.log_label.text.find(expected_text) >= 0, label + ": UIのlog_labelにセリフが表示される")

	# ダメージ0の条件不成立を直接イベント評価経路でも確認する
	if not expected_text.is_empty():
		var before_size: int = scene.log_lines.size()
		var zero_member := {
			"identity": {"species_id": defender_species, "name": defender_name},
			"stats": {"hp": 10},
			"hp": 10,
		}
		scene._append_battle_dialogue(zero_member, scene._take_hit_event(zero_member, 0, "attack", "physical"))
		_check(scene.log_lines.size() == before_size, label + ": ダメージ0ではセリフを追加しない")

	root.remove_child(scene)
	scene.queue_free()
	await process_frame


# {
#   責務: [_run: 全テストケースを実行し結果をBase64 JSONで出力する]
#   処理: [1: まる被弾・かどか被弾・未設定種族・ダメージ0を検査し終了コードを返す]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	await _run_case("slime", "maru", "まる", "うわーーーーなのだ", "まる被弾")
	await _run_case("slime", "kadoka", "かどか", "いたい", "かどか被弾")
	await _run_case("maru", "slime", "スライム", "", "未設定種族")
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_BATTLE_DIALOGUE_UI_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)
