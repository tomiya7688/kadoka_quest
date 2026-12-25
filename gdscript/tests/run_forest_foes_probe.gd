# {
#   責務: [run_forest_foes_probe: くさかぶりのしびれ針・つのまめのためる・敵の選び方を、実データの戦闘で検査します]
#   フィールド: [
#     failures: 失敗した検査の説明一覧（PackedStringArray）
#     _value: 乱数の代わりに返す値（float）
#     _enemy_turns: 敵の行動を選んだ回数（int）
#   ]
# }
extends SceneTree

const Application = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
const EnemyAction = preload("res://application/enemy_action.gd")
const Records = preload("res://engine/monster_record_contract.gd")

var failures: PackedStringArray = []
var _value := 0.5
var _enemy_turns := 0


# {
#   責務: [_initialize: 検査を次のフレームで実行します]
#   処理: [1: _run を呼び出し予約にする]
#   引数: []
#   戻り値: [result: なし（None）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 3つの検査を順に行い、結果を1行で出して終了コードを決めます]
#   処理: [1: 敵の選び方を調べる  2: まひを味方に付ける  3: ためるの後の攻撃を調べる  4: 結果をbase64で出す]
#   引数: []
#   戻り値: [result: なし（None）。終了コードで成否を返します]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	_check_enemy_choice()
	await _check_paralysis_on_allies()
	await _check_focus_then_strong_attack()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件が偽なら失敗の説明を一覧へ足します]
#   処理: [1: 条件が偽なら説明を追加する]
#   引数: [
#     condition: 検査の結果（bool）
#     message: 失敗時に出す説明（String）
#   ]
#   戻り値: [result: なし（None）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_repository: 環境変数で指定した内容フォルダの定義を読む窓口を作ります]
#   処理: [1: KADOKA_CONTENT_ROOT を使ってContentRepositoryを作る]
#   引数: []
#   戻り値: [result: リポジトリ（RefCounted）]
# }
func _repository() -> RefCounted:
	return Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))


# {
#   責務: [_record: 種族と能力を指定して、戦闘用の個体記録を作ります]
#   処理: [1: 種族定義を読む  2: 個体記録を作る]
#   引数: [
#     id: 個体のID（String）
#     species: 種族ID（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: 個体記録（Dictionary）]
# }
func _record(id: String, species: String, level: int) -> Dictionary:
	return Records.create_record(id, _repository().load_species(species), id, level, "probe")


# {
#   責務: [_battle: 味方1体と敵1体の戦闘を、状態なしで開始します]
#   処理: [1: 応用層を作る  2: 行動順と状態を決めて戦闘を開始する]
#   引数: [
#     ally: 味方の種族IDとレベル（Array）
#     enemy: 敵の種族IDとレベル（Array）
#   ]
#   戻り値: [result: 戦闘の応用層（RefCounted）]
# }
func _battle(ally: Array, enemy: Array) -> RefCounted:
	var application = Application.new(_repository())
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var started: Dictionary = application.start_with_statuses(
		[_record("a1", ally[0], ally[1])],
		[_record("e1", enemy[0], enemy[1])],
		order,
		{"allies": {"a1": []}, "enemies": {"e1": []}}
	)
	_check(started["ok"], "戦闘を開始できる: " + str(started.get("reason", "")))
	return application


# {
#   責務: [_scene: 戦闘画面を作り、敵の行動を指定の関数で選ばせます]
#   処理: [1: 画面を作って追加する  2: 敵の選択と乱数を差し込んで開始する]
#   引数: [
#     application: 戦闘の応用層（RefCounted）
#     enemy_choice: 敵の特技を返す関数（Callable）
#   ]
#   戻り値: [result: 戦闘画面（Control）]
# }
func _scene(application: RefCounted, enemy_choice: Callable) -> Control:
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	var chooser := func(state: Dictionary, ticket: Dictionary) -> String:
		_enemy_turns += 1
		return enemy_choice.call(state, ticket)
	var roll := func() -> float: return _value
	var started: Dictionary = scene.start(application, chooser, roll)
	_check(started["ok"], "画面を開始できる")
	return scene


# {
#   責務: [_press: 表示中の行動ボタンのうち、文字が一致するものを押します]
#   処理: [1: ボタンの文字を調べる  2: 一致したら押して2フレーム待つ]
#   引数: [
#     scene: 戦闘画面（Control）
#     label: ボタンの先頭の文字（String）
#   ]
#   戻り値: [result: 押せたらtrue（bool）]
# }
func _press(scene: Control, label: String) -> bool:
	for button: Button in scene.view.command_buttons:
		if button.text.begins_with(label):
			button.pressed.emit()
			await process_frame
			await process_frame
			return true
	return false


# {
#   責務: [_play_until_enemy_acted: 味方が攻撃を選びながら、敵が1回行動するまで進めます]
#   処理: [1: 敵の行動回数が増えるまで「こうげき」を押す  2: 押せなくなったら止める]
#   引数: [
#     scene: 戦闘画面（Control）
#     limit: 最大の回数（int）
#   ]
#   戻り値: [result: なし（None）]
# }
func _play_until_enemy_acted(scene: Control, limit: int) -> void:
	var before := _enemy_turns
	for _turn in limit:
		if _enemy_turns > before:
			return
		if not await _press(scene, "こうげき"):
			return


# {
#   責務: [_check_enemy_choice: くさかぶりはしびれ針を、つのまめはためるを選ぶことがあることを確かめます]
#   処理: [1: 味方の行動を飛ばして敵の番にする  2: 乱数を固定して600回選び、選んだ特技を数える。特技とこうげきの両方が選ばれることを確かめる]
#   引数: []
#   戻り値: [result: なし（None）]
# }
func _check_enemy_choice() -> void:
	var document: Dictionary = _repository().load_skills()["value"]
	for case: Array in [["kusakaburi", "paralysis_needle"], ["tsunomame", "focus"]]:
		var application := _battle(["slime", 7], [case[0], 7])
		var ticket: Dictionary = application.next_actor()["pending"]["ticket"]
		if ticket["actor"]["side"] == "allies":
			application.resolve_basic_defend({"ticket": ticket, "skill_id": "defend"})
			ticket = application.next_actor()["pending"]["ticket"]
		var random := RandomNumberGenerator.new()
		random.seed = 7
		var picked := {}
		var ai: Dictionary = _record("e1", case[0], 7)["ai"]
		for _index in 600:
			var chosen: String = EnemyAction.choose(
				application.snapshot(), ticket, application, ai, document, false, func() -> float: return random.randf()
			)
			picked[chosen] = picked.get(chosen, 0) + 1
		_check(picked.get(case[1], 0) > 0, "%sは%sを選ぶことがある: %s" % [case[0], case[1], str(picked)])
		# 特技だけ、またはこうげきだけに偏らず、両方が選ばれることを確かめます。
		_check(picked.get("attack", 0) > 0, "%sはこうげきも選ぶ: %s" % [case[0], str(picked)])


# {
#   責務: [_check_paralysis_on_allies: くさかぶりのしびれ針が、仲間と主人公をまひにすることを確かめます]
#   処理: [1: 敵がしびれ針を選ぶ戦闘を、乱数を必ず当たる値にして始める  2: 味方が行動するまで進め、まひを調べる]
#   引数: []
#   戻り値: [result: なし（None）]
# }
func _check_paralysis_on_allies() -> void:
	for ally in ["slime", "hero"]:
		_value = 0.1
		_enemy_turns = 0
		var application := _battle([ally, 9], ["kusakaburi", 9])
		var scene := _scene(application, func(_state: Dictionary, _ticket: Dictionary) -> String: return "paralysis_needle")
		await _play_until_enemy_acted(scene, 20)
		var effects: Array = application.status({"side": "allies", "id": "a1"})["snapshot"]["status_effects"]
		var ids: Array = effects.map(func(effect): return effect if effect is String else effect["id"])
		_check("paralysis" in ids, "%sがくさかぶりのしびれ針でまひしない: %s" % [ally, str(ids)])
		scene.queue_free()
		await process_frame


# {
#   責務: [_check_focus_then_strong_attack: つのまめが、ためるの後の攻撃で強化を一度使い切ることを確かめます]
#   処理: [1: 1回目の敵の行動をためるにし、倍率1.5を確かめる  2: 2回目の敵の行動の後、倍率が1.0に戻ることを確かめる]
#   引数: []
#   戻り値: [result: なし（None）]
# }
func _check_focus_then_strong_attack() -> void:
	_value = 0.5
	_enemy_turns = 0
	var application := _battle(["slime", 9], ["tsunomame", 9])
	var choices: Array = ["focus", "attack"]
	var scene := _scene(
		application, func(_state: Dictionary, _ticket: Dictionary) -> String: return choices[mini(_enemy_turns - 1, 1)]
	)
	# 敵の行動は、1回目がためる、2回目が通常攻撃になるように選ばせます。
	var session = application.get("_session")
	await _play_until_enemy_acted(scene, 20)
	_check(session.attack_multiplier({"side": "enemies", "id": "e1"}) == 1.5, "ためるの後、つのまめの攻撃倍率は1.5")
	await _play_until_enemy_acted(scene, 20)
	_check(session.attack_multiplier({"side": "enemies", "id": "e1"}) == 1.0, "次の攻撃で倍率を使い切る")
	scene.queue_free()
	await process_frame
