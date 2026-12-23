# {
#   責務: [run_battle_escape_probe: 戦闘の「にげる」の成否・手番・予約・コマンドの並び・フィールド接続を実Godotで検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧
#     _save_root: Python版で作ったプロファイルの保存先
#     _roll_value: 戦闘画面へ渡す固定の乱数値
#     _roll_calls: 乱数関数が呼ばれた回数
#   ]
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const Escape = preload("res://engine/escape_action.gd")
const SessionApplication = preload("res://application/battle_session_application.gd")
const Inventory = preload("res://application/inventory.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Repository = preload("res://data/content_repository.gd")
const Style = preload("res://ui/pixel_theme.gd")
var failures: PackedStringArray = []
var _save_root := ""
var _roll_value := 0.0
var _roll_calls := 0


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全場面を順に検査し、失敗一覧をBase64のJSONで出力します]
#   処理: [1: 行動単体、画面操作、コマンドの並び、フィールド接続を検査し、終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	Style.ensure_gamepad_actions()
	_save_root = OS.get_cmdline_user_args()[0]
	_check_action()
	await _check_scene_success()
	await _check_scene_failure()
	await _check_scene_invalid()
	await _check_commands()
	await _check_field()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_BATTLE_ESCAPE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_snapshot: 満資源の戦闘個体を作ります]
#   処理: [1: Sessionの開始に必要な個体情報と能力値を組み立てます]
#   引数: [
#     id: 個体id（String）
#     speed: 素早さ（int）
#   ]
#   戻り値: [result: 戦闘開始用の個体辞書（Dictionary）]
# }
func _snapshot(id: String, speed: int) -> Dictionary:
	return {
		"identity": {"id": id, "species_id": "slime", "name": id},
		"stats": {"hp": 20, "mp": 0, "attack": 1, "defense": 1, "magic": 1, "speed": speed},
		"hp": 20,
		"mp": 0,
		"fled": false,
		"alive": true,
	}


# {
#   責務: [_new_action: 味方二体と敵一体の、味方が先に動くラウンドを開始した行動処理とSessionを作ります]
#   処理: [1: Sessionを開始し、味方a1・a2・敵e1の順でラウンドを始めます]
#   引数: []
#   戻り値: [result: sessionとactionを持つ辞書（Dictionary）]
# }
func _new_action() -> Dictionary:
	var session = Session.new()
	_check(session.start([_snapshot("a1", 5), _snapshot("a2", 4)], [_snapshot("e1", 1)])["ok"], "行動検査のSessionを開始できる")
	var order := [{"side": "allies", "id": "a1"}, {"side": "allies", "id": "a2"}, {"side": "enemies", "id": "e1"}]
	_check(session.begin_round(order)["ok"], "行動検査のラウンドを開始できる")
	return {"session": session, "action": Escape.new(session)}


# {
#   責務: [_check_action: 行動単体の成功・失敗・境界値・拒否・二重使用を検査します]
#   処理: [
#     1: 不正な要求と範囲外のrollが何も変えないことを確認します
#     2: 0.0は成功、0.7は失敗、0.99と1.0は失敗になることを確認します
#     3: 成功は戦闘を勝敗なしで止め、失敗は手番を一つだけ進めることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_action() -> void:
	var built := _new_action()
	var session = built["session"]
	var action = built["action"]
	var ticket: Dictionary = session.next_actor()["pending"]["ticket"]
	var before: Dictionary = session.snapshot()
	_check(not action.inspect({})["ok"], "予約なしの検査は拒否する")
	_check(not action.inspect({"ticket": ticket, "x": 1})["ok"], "余分な指定の検査は拒否する")
	_check(not action.resolve({"ticket": ticket})["ok"], "rollなしは拒否する")
	for bad: Variant in [-0.1, 1.01, "0.1", null]:
		_check(not action.resolve({"ticket": ticket, "roll": bad})["ok"], "範囲外のrollは拒否する: " + str(bad))
	_check(not action.resolve({"ticket": {"round": 9, "slot": 0, "actor": ticket["actor"]}, "roll": 0.0})["ok"], "古い予約は拒否する")
	_check(session.snapshot() == before, "拒否は何も変えない")
	_check(action.inspect({"ticket": ticket})["ok"], "味方の予約は検査を通る")
	_check(session.snapshot() == before, "検査は何も変えない")
	# 失敗: 境界値0.7も失敗として扱い、手番を一つだけ進めます。
	var failed: Dictionary = action.resolve({"ticket": ticket, "roll": 0.7})
	_check(failed["ok"] and failed["executed"] and not failed["escaped"], "0.7は失敗する: " + str(failed))
	_check(int(session.snapshot()["cursor"]) == int(before["cursor"]) + 1, "失敗は手番を一つ消費する")
	_check(session.snapshot()["pending"] == null and session.snapshot()["phase"] == "round_active", "失敗は戦闘を止めない")
	_check(not action.resolve({"ticket": ticket, "roll": 0.0})["ok"], "使用済みの予約は再実行しない")
	_check(int(session.snapshot()["cursor"]) == int(before["cursor"]) + 1, "二重使用は手番を進めない")
	# 成功: 次の味方の手番で0.0を渡すと、勝敗なしで止まります。
	var next_ticket: Dictionary = session.next_actor()["pending"]["ticket"]
	var escaped: Dictionary = action.resolve({"ticket": next_ticket, "roll": 0.0})
	_check(escaped["ok"] and escaped["executed"] and escaped["escaped"], "0.0は成功する: " + str(escaped))
	_check(session.snapshot()["phase"] == "stopped", "成功は戦闘を停止する")
	_check(session.snapshot()["pending"] == null, "成功後に予約は残らない")
	_check(not action.resolve({"ticket": next_ticket, "roll": 0.0})["ok"], "成功後の予約は再実行しない")
	var alive: Array = session.snapshot()["teams"]["enemies"].map(func(member): return member["alive"])
	_check(alive == [true], "逃走は敵を倒さない")
	# 0.99と1.0は失敗、0.6999は成功の境界を別のSessionで確認します。1.0は上限として受け入れ、失敗として手番を消費します。
	for pair: Array in [[0.99, false], [1.0, false], [0.6999, true]]:
		var other := _new_action()
		var other_ticket: Dictionary = other["session"].next_actor()["pending"]["ticket"]
		var result: Dictionary = other["action"].resolve({"ticket": other_ticket, "roll": pair[0]})
		_check(result["ok"] and result["escaped"] == pair[1], "rollの境界: %s" % str(pair))
	# 敵の手番では逃げられません。
	var enemy_side := _new_action()
	var enemy_session = enemy_side["session"]
	for _i in 2:
		var step: Dictionary = enemy_session.next_actor()["pending"]["ticket"]
		enemy_session.claim(step)
		enemy_session.finish(step)
	var enemy_ticket: Dictionary = enemy_session.next_actor()["pending"]["ticket"]
	_check(enemy_side["action"].inspect({"ticket": enemy_ticket}).get("reason") == "escape_actor_not_ally", "敵の手番は拒否する")


# {
#   責務: [_record: 検査用の保存個体レコードを作ります]
#   処理: [1: 指定のidとレベルのスライムを組み立てます]
#   引数: [
#     id: 個体id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: monsterとaiを持つ辞書（Dictionary）]
# }
func _record(id: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": "slime",
			"name": id,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_fixed_roll: 固定値を返し、呼出し回数を数える乱数関数を返します]
#   処理: [1: 呼ばれるたびに回数を増やして固定値を返す関数を作ります]
#   引数: []
#   戻り値: [result: 乱数関数（Callable）]
# }
func _fixed_roll() -> Callable:
	return func() -> float:
		_roll_calls += 1
		return _roll_value


# {
#   責務: [_open: 味方一体と敵一体の戦闘画面を、固定の乱数で開きます]
#   処理: [
#     1: 味方が先に動くSessionを開始します
#     2: 戦闘画面を追加し、固定乱数と指定の所持品を渡し、通知を数えます
#   ]
#   引数: [
#     roll_value: 固定の乱数値（float）
#     inventory: 所持品。なしならnull（RefCounted）
#     events: 通知名を記録する配列（Array）
#   ]
#   戻り値: [result: sceneとsessionを持つ辞書（Dictionary）]
# }
func _open(roll_value: float, inventory: RefCounted, events: Array) -> Dictionary:
	var session: RefCounted = SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	_check(session.start([_record("a1", 20)], [_record("e1", 1)], order)["ok"], "画面検査のSessionを開始できる")
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	scene.battle_escaped.connect(func() -> void: events.append("escaped"))
	scene.battle_finished.connect(func(_winner: String) -> void: events.append("finished"))
	scene.return_requested.connect(func(_winner: String) -> void: events.append("return"))
	scene.battle_halted.connect(func(_reason: String) -> void: events.append("halted"))
	_roll_value = roll_value
	_roll_calls = 0
	var started: Dictionary = scene.start(
		session, func(_state: Dictionary, _ticket: Dictionary) -> String: return "defend", _fixed_roll(), inventory
	)
	_check(started["ok"], "戦闘画面を開始できる")
	await process_frame
	await process_frame
	return {"scene": scene, "session": session}


# {
#   責務: [_press: 指定番号のコマンドボタンを押して反映を待ちます]
#   処理: [1: pressedを通知して二フレーム待ちます]
#   引数: [
#     scene: 戦闘画面（Control）
#     index: コマンドの番号（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _press(scene: Control, index: int) -> void:
	(scene.view.command_buttons[index] as Button).pressed.emit()
	await process_frame
	await process_frame


# {
#   責務: [_check_scene_success: 逃走の成功が戦闘を勝敗なしで止め、逃走だけを一度通知することを検査します]
#   処理: [1: rollを0.0にして「にげる」を押し、ログ・停止・通知・乱数の回数を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_scene_success() -> void:
	var events: Array = []
	var opened: Dictionary = await _open(0.0, null, events)
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var names: Array = scene.view.command_buttons.map(func(button): return button.text)
	await _press(scene, names.find("にげる"))
	_check(events == ["escaped"], "逃走だけを一度通知する: " + str(events))
	_check(scene.log_lines.has("逃げ切った。"), "逃走のログを出す: " + str(scene.log_lines))
	_check(not scene.log_lines.has("勝利しました。") and not scene.log_lines.has("敗北しました。"), "勝敗のログを出さない")
	_check(session.snapshot()["phase"] == "stopped", "戦闘が止まる")
	_check(_roll_calls == 1, "乱数を一回だけ使う: %d" % _roll_calls)
	_check(scene.view.command_buttons.is_empty(), "逃走後は操作を消す")
	# 戻るボタンは勝敗の通知経路のため、逃走では何も通知しません。
	scene._on_return_selected()
	_check(events == ["escaped"], "逃走後は戻る要求も出さない: " + str(events))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_scene_failure: 逃走の失敗が味方の手番を一つ消費して次へ進み、予約を二重に使わないことを検査します]
#   処理: [1: rollを0.99にして「にげる」を押し、ログ・ラウンドの進行・新しい予約・通知を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_scene_failure() -> void:
	var events: Array = []
	var opened: Dictionary = await _open(0.99, null, events)
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var before: Dictionary = session.snapshot()
	var names: Array = scene.view.command_buttons.map(func(button): return button.text)
	var calls_before := _roll_calls
	await _press(scene, names.find("にげる"))
	_check(scene.log_lines.has("逃げられなかった。"), "失敗のログを出す: " + str(scene.log_lines))
	_check(not scene.log_lines.has("逃げ切った。"), "失敗で逃げ切ったログを出さない")
	_check(events.is_empty(), "失敗は何も通知しない: " + str(events))
	_check(int(session.snapshot()["round"]) == int(before["round"]) + 1, "手番を使い、敵の後で次のラウンドへ進む")
	_check(session.snapshot()["pending"]["ticket"] != before["pending"]["ticket"], "新しい予約になる")
	_check(scene.view.command_buttons.size() == 4, "次の手番も入力を待つ")
	_check(_roll_calls > calls_before, "乱数を使う")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_scene_invalid: 予約が不正なとき何も消費せず、同じ手番の入力を待つことを検査します]
#   処理: [1: 現在の予約を古い内容へ差し替えて「にげる」を押し、Sessionと乱数が不変で入力が残ることを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_scene_invalid() -> void:
	var events: Array = []
	var opened: Dictionary = await _open(0.0, null, events)
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var real_ticket: Dictionary = scene._ticket.duplicate(true)
	var before: Dictionary = session.snapshot()
	scene._ticket = {"round": 99, "slot": 0, "actor": real_ticket["actor"]}
	await _press(scene, 3)
	_check(session.snapshot() == before, "不正な予約は戦闘を変えない")
	_check(_roll_calls == 0, "不正な予約は乱数を使わない")
	_check(events.is_empty(), "不正な予約は何も通知しない: " + str(events))
	_check(
		not scene.log_lines.is_empty() and scene.log_lines[-1].begins_with("こうどうできません"), "理由のログを出す: " + str(scene.log_lines)
	)
	_check(scene.view.command_buttons.size() == 4, "入力を待つ")
	# 本来の予約へ戻せば、同じ手番で逃げられます。
	scene._ticket = real_ticket
	await _press(scene, 3)
	_check(events == ["escaped"], "同じ手番で改めて逃げられる: " + str(events))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_commands: コマンドの並びと名前による分岐を所持品の有無ごとに検査します]
#   処理: [
#     1: 所持品なしでも「にげる」が末尾に出ることを確認します
#     2: 所持品ありは「どうぐ」の次に「にげる」が出て、どうぐは逃走にならないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_commands() -> void:
	var events: Array = []
	var plain: Dictionary = await _open(0.0, null, events)
	var names: Array = plain["scene"].view.command_buttons.map(func(button): return button.text)
	_check(names == ["こうげき", "ぼうぎょ", "とくぎ", "にげる"], "所持品がなくてもにげるを出す: " + str(names))
	plain["scene"].queue_free()
	await process_frame
	var inventory = Inventory.new(SaveStore.new(_save_root), "default")
	var held: Dictionary = await _open(0.0, inventory, events)
	# 道具の一覧は果物カタログの定義から作るため、みかんとまとめたみかんの定義を設定します。
	held["scene"].set_fruit_catalog(
		{
			"orange": {"name": "みかん", "heal_rate": 0.2, "favorites": {}},
			"orange_bundle": {"name": "まとめたみかん", "heal_rate": 0.2, "favorites": {}}
		}
	)
	var held_names: Array = held["scene"].view.command_buttons.map(func(button): return button.text)
	_check(held_names == ["こうげき", "ぼうぎょ", "とくぎ", "どうぐ", "にげる"], "所持品があれば五つ並べる: " + str(held_names))
	await _press(held["scene"], 3)
	# どうぐは道具の一覧を開くため、まとめたみかんを選んで使います。
	var bundle_index := -1
	var item_buttons: Array = held["scene"].view.command_buttons.map(func(button): return button.text)
	for index in range(item_buttons.size()):
		if str(item_buttons[index]).begins_with("まとめたみかん"):
			bundle_index = index
	_check(bundle_index >= 0, "まとめたみかんを一覧から選べる: " + str(item_buttons))
	await _press(held["scene"], bundle_index)
	_check(events.is_empty(), "どうぐは逃走にならない: " + str(events))
	_check(held["scene"].log_lines.has("まとめたみかんを分けた。パーティのHPが回復した。"), "どうぐを使える")
	await _press(held["scene"], 4)
	_check(events == ["escaped"], "五番目のにげるで逃げられる: " + str(events))
	held["scene"].queue_free()
	await process_frame


# {
#   責務: [_check_field: フィールドが逃走の通知で戦闘シーンを閉じ、敗北の文言を出さないことを検査します]
#   処理: [1: 野生戦闘を開始して逃走を通知し、シーンの除去と文言を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_field() -> void:
	var field: Control = load("res://scenes/field.tscn").instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("fresh_forest")
	field.owned_snapshot = {"records": {}, "party": [{"id": "a1", "record": _record("a1", 20)}], "warnings": []}
	var opened: bool = field.start_wild_battle(0.0, 0.0)
	_check(opened, "フィールドから戦闘を開始できる")
	if opened:
		var scene: Control = field.battle_scene
		await process_frame
		await process_frame
		var names: Array = scene.view.command_buttons.map(func(button): return button.text)
		_check(names.back() == "にげる", "フィールドの戦闘にもにげるを出す: " + str(names))
		scene.battle_escaped.emit()
		await process_frame
		_check(field.battle_scene == null, "逃走で戦闘シーンを閉じる")
		_check(field.status.text == "戦闘から逃げ切った。", "逃走の文言を出す: " + field.status.text)
	field.queue_free()
	await process_frame
