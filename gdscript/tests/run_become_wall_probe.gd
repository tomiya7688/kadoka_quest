# {
#   責務: [run_become_wall_probe: 「壁になる」（become_wall）の標的集中・全体攻撃非対象・本人対象・次ターン解除を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
const Scene = preload("res://application/battle_scene_application.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検証本体を遅延実行へ予約します]
#   処理: [1: _runをcall_deferredで呼び出します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全検証項目を実行し、結果をJSON(Base64)で出力します]
#   処理: [1: 単体集中・全体攻撃・本人対象・次ターン解除を順に検査してquitします]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	await _check_redirects_single_target_and_expires()
	await _check_breath_hits_all_allies()
	await _check_self_intended_target_normal()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件が偽のときに失敗説明を追加します]
#   処理: [1: 偽ならfailuresへappendします]
#   引数: [
#     condition: 期待する条件（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_member: 個体辞書を作ります]
#   処理: [1: テスト用の最小個体レコードを返します]
#   引数: [
#     id: 個体id（String）
#     name: 表示名（String）
#     species_id: 種族id（String）
#     level: 行動順調整用のレベル（int）
#   ]
#   戻り値: [result: 個体辞書（Dictionary）]
# }
func _member(id: String, name: String, species_id: String, level: int = 1) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": species_id,
			"name": name,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null,
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_start_session: 指定の味方・敵で戦闘Sessionを開始します]
#   処理: [1: Repositoryを読み、start_for_playで開始します]
#   引数: [
#     allies: 味方一覧（Array）
#     enemies: 敵一覧（Array）
#     order: 同速時の並び（Array）
#   ]
#   戻り値: [result: 開始済みSession（RefCounted）]
# }
func _start_session(allies: Array, enemies: Array, order: Array) -> RefCounted:
	var repository := Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var session := SessionApplication.new(repository)
	var started: Dictionary = session.start_for_play(allies, enemies, order)
	_check(started["ok"], "Sessionを開始できる: %s" % str(started.get("reason", "")))
	return session


# {
#   責務: [_hp: snapshotから指定個体の現在HPを返します]
#   処理: [1: 陣営一覧からid一致のHPを取得します]
#   引数: [
#     state: snapshot（Dictionary）
#     side: 陣営（String）
#     id: 個体id（String）
#   ]
#   戻り値: [result: 現在HP（int）]
# }
func _hp(state: Dictionary, side: String, id: String) -> int:
	for member: Dictionary in state["teams"][side]:
		if member["identity"]["id"] == id:
			return int(member["hp"])
	return -1


# {
#   責務: [_check_redirects_single_target_and_expires: 複数味方で単体攻撃が使用者へ集中し、次ターンには残らないことを確認します]
#   処理: [
#     1: a1(通常), a2(wall, 最速) vs e1(attack, 中速)で戦闘開始
#     2: 1ターン目でa2がbecome_wallを使用、e1の単体攻撃がa2へ向かうことを確認
#     3: 2ターン目開始時にdraw_attacksがfalseへ戻り、e1の単体攻撃がa1へ向かうことを確認
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_redirects_single_target_and_expires() -> void:
	var allies := [_member("a1", "アリス", "slime", 1), _member("a2", "カベ", "probe_wall", 10)]
	var enemies := [_member("e1", "ゴブ", "slime", 5)]
	var order := [
		{"side": "allies", "id": "a2"},
		{"side": "enemies", "id": "e1"},
		{"side": "allies", "id": "a1"},
	]
	var session := _start_session(allies, enemies, order)
	var before: Dictionary = session.snapshot()
	var a1_max := _hp(before, "allies", "a1")
	var a2_max := _hp(before, "allies", "a2")
	var scene: Control = Scene.new()
	root.add_child(scene)
	var started: Dictionary = scene.start(
		session,
		func(_state: Dictionary, _ticket: Dictionary) -> String: return "attack",
		func() -> float: return 0.5
	)
	_check(started["ok"], "戦闘画面を開始できる（単体集中）")
	await process_frame
	await process_frame
	var a2_ticket: Dictionary = session.snapshot()["pending"]["ticket"]
	_check(a2_ticket["actor"]["id"] == "a2", "a2が最初に行動する")
	# 「とくぎ」→「壁になる」を選択して実行
	_press(scene, "とくぎ")
	await process_frame
	await process_frame
	_press(scene, "壁になる")
	await process_frame
	await process_frame
	# e1の単体攻撃が終わりa1の番になる。a2だけダメージを受け、a1は無傷、guardは1.0のまま。
	var after_enemy: Dictionary = session.snapshot()
	_check(_hp(after_enemy, "allies", "a1") == a1_max, "敵の単体攻撃がa1に当たらない")
	_check(_hp(after_enemy, "allies", "a2") < a2_max, "敵の単体攻撃が壁になったa2に当たる")
	_check(float(session.effects()["teams"]["allies"]["a2"]) == 1.0, "ダメージ軽減倍率が付かない（1.0）")
	_check(bool(session.draw_attacks({"side": "allies", "id": "a2"})["draw_attacks"]), "同一ターン中はdraw_attacksがtrue")
	# a1がぼうぎょして1ターン目を終える -> 2ターン目でa2がぼうぎょ -> e1の攻撃はa1へ向かう
	var a1_before_r2 := _hp(after_enemy, "allies", "a1")
	var a2_before_r2 := _hp(after_enemy, "allies", "a2")
	_press(scene, "ぼうぎょ")
	await process_frame
	await process_frame
	_check(not bool(session.draw_attacks({"side": "allies", "id": "a2"})["draw_attacks"]), "次ターンにdraw_attacksが残らない")
	_press(scene, "ぼうぎょ")
	await process_frame
	await process_frame
	var after_r2: Dictionary = session.snapshot()
	_check(_hp(after_r2, "allies", "a1") < a1_before_r2, "次ターンの単体攻撃は通常通りa1へ戻る")
	_check(_hp(after_r2, "allies", "a2") == a2_before_r2, "次ターンはa2に集中しない")
	scene.queue_free()


# {
#   責務: [_check_breath_hits_all_allies: 全体攻撃（fire_breath）が対象変更されず全員へ当たることを確認します]
#   処理: [1: a2がbecome_wallを使った後、e1のfire_breathがa1とa2の両方を削ることを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_breath_hits_all_allies() -> void:
	var allies := [_member("a1", "アリス", "slime", 1), _member("a2", "カベ", "probe_wall", 10)]
	var enemies := [_member("e1", "ドラゴン", "probe_breath", 5)]
	var order := [
		{"side": "allies", "id": "a2"},
		{"side": "enemies", "id": "e1"},
		{"side": "allies", "id": "a1"},
	]
	var session := _start_session(allies, enemies, order)
	var before: Dictionary = session.snapshot()
	var a1_max := _hp(before, "allies", "a1")
	var a2_max := _hp(before, "allies", "a2")
	var scene: Control = Scene.new()
	root.add_child(scene)
	var started: Dictionary = scene.start(
		session,
		func(_state: Dictionary, _ticket: Dictionary) -> String: return "fire_breath",
		func() -> float: return 0.5
	)
	_check(started["ok"], "戦闘画面を開始できる（全体攻撃）")
	await process_frame
	await process_frame
	_press(scene, "とくぎ")
	await process_frame
	await process_frame
	_press(scene, "壁になる")
	await process_frame
	await process_frame
	var after: Dictionary = session.snapshot()
	_check(_hp(after, "allies", "a1") < a1_max, "fire_breathがa1にも当たる")
	_check(_hp(after, "allies", "a2") < a2_max, "fire_breathがa2にも当たる")
	scene.queue_free()


# {
#   責務: [_check_self_intended_target_normal: 使用者自身が先頭（本来の対象）でも通常通り処理されることを確認します]
#   処理: [1: a1(wall, 最速)がbecome_wallを使い、e1の単体攻撃がa1に当たりa2は無傷であることを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_self_intended_target_normal() -> void:
	var allies := [_member("a1", "カベ", "probe_wall", 10), _member("a2", "ボブ", "slime", 1)]
	var enemies := [_member("e1", "ゴブ", "slime", 5)]
	var order := [
		{"side": "allies", "id": "a1"},
		{"side": "enemies", "id": "e1"},
		{"side": "allies", "id": "a2"},
	]
	var session := _start_session(allies, enemies, order)
	var before: Dictionary = session.snapshot()
	var a1_max := _hp(before, "allies", "a1")
	var a2_max := _hp(before, "allies", "a2")
	var scene: Control = Scene.new()
	root.add_child(scene)
	var started: Dictionary = scene.start(
		session,
		func(_state: Dictionary, _ticket: Dictionary) -> String: return "attack",
		func() -> float: return 0.5
	)
	_check(started["ok"], "戦闘画面を開始できる（本人対象）")
	await process_frame
	await process_frame
	_press(scene, "とくぎ")
	await process_frame
	await process_frame
	_press(scene, "壁になる")
	await process_frame
	await process_frame
	var after: Dictionary = session.snapshot()
	_check(_hp(after, "allies", "a1") < a1_max, "本人対象でもa1が通常通り被弾する")
	_check(_hp(after, "allies", "a2") == a2_max, "a2は無傷")
	scene.queue_free()


# {
#   責務: [_press: 指定の文字で始まるコマンドボタンを押します]
#   処理: [1: button.textがprefixで始まる最初のボタンにpressedを発行します]
#   引数: [
#     scene: 戦闘シーン（Control）
#     prefix: 先頭文字列（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _press(scene: Control, prefix: String) -> void:
	for button: Button in scene.view.command_buttons:
		if button.text.begins_with(prefix):
			button.pressed.emit()
			return
	failures.append("ボタンが見つからない: %s" % prefix)
