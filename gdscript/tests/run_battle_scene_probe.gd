# {
#   責務: [run_battle_scene_probe: 戦闘シーンが実Sessionと表示部品をつなぎ、操作から決着まで進むことを実Godotで検証します。]
#   フィールド: [
#     MAX_COMMANDS: 一戦で押すコマンド数の上限。超えた場合は無限進行とみなします
#     failures: 失敗した期待動作の説明一覧
#     _roll: 検査対象へ渡す固定の乱数値
#   ]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
const Order = preload("res://engine/turn_order.gd")
const MAX_COMMANDS := 200
var failures: PackedStringArray = []
var _roll := 0.5


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します。]
#   処理: [1: 検査本体を遅延実行します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全場面を順に検査し、失敗一覧をBase64のJSONで出力します。]
#   処理: [1: こうげき・ぼうぎょ・拒否・勝利・敗北・敵の拒否・開始の拒否を検査し、終了コードを返します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	await _check_attack()
	await _check_defend()
	await _check_rejection()
	await _check_outcome(10, 1, "attack", "attack", "allies", "勝利")
	await _check_outcome(1, 10, "defend", "attack", "enemies", "敗北")
	await _check_return_key()
	await _check_long_battle()
	await _check_enemy_rejection()
	await _check_end_turn_bleeding()
	await _check_simultaneous_bleeding_knockout()
	await _check_start_refusal()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_SCENE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_record: 検査用の保存個体レコードを作ります。]
#   処理: [1: 指定のidとレベルのスライムを組み立てます。]
#   引数: [
#     id: 個体id
#     monster_name: 表示名
#     level: レベル
#   ]
#   戻り値: [result: monsterとaiを持つ辞書]
# }
func _record(id: String, monster_name: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": "slime",
			"name": monster_name,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null,
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_session: 味方1体と敵1体で開始済みの戦闘Sessionを作ります。]
#   処理: [1: 専用の内容フォルダからRepositoryを作り、味方を先頭にした並びで開始します。]
#   引数: [
#     ally_level: 味方のレベル
#     enemy_level: 敵のレベル
#   ]
#   戻り値: [result: 開始済みのbattle_session_application]
# }
func _session(ally_level: int, enemy_level: int) -> RefCounted:
	var application = SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var started: Dictionary = application.start([_record("a1", "みかた", ally_level)], [_record("e1", "てき", enemy_level)], order)
	_check(started["ok"], "Sessionを開始できる: " + str(started.get("reason", "")))
	return application


# {
#   責務: [_scene: 戦闘シーンを画面へ追加し、通知の記録を用意します。開始はしません。]
#   処理: [1: シーンを生成して親へ追加し、決着と停止の通知を配列へ記録します。]
#   引数: [events: 通知を追記する配列]
#   戻り値: [result: 戦闘シーン]
# }
func _scene(events: Array) -> Control:
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	scene.battle_finished.connect(func(winner: String): events.append("finished:" + winner))
	scene.battle_halted.connect(func(reason: String): events.append("halted:" + reason))
	scene.return_requested.connect(func(winner: String): events.append("returned:" + winner))
	return scene


# {
#   責務: [_start: 固定の敵行動と固定の乱数で戦闘シーンを開始します。]
#   処理: [1: 敵は常に指定のスキルを返し、乱数は現在の_rollを返します。]
#   引数: [
#     scene: 戦闘シーン
#     session: 開始済みSession
#     enemy_skill: 敵が使うスキルid
#   ]
#   戻り値: [result: 開始結果]
# }
func _start(scene: Control, session: RefCounted, enemy_skill: String) -> Dictionary:
	_roll = 0.5
	return scene.start(
		session, func(_state: Dictionary, _ticket: Dictionary) -> String: return enemy_skill, func() -> float: return _roll
	)


# {
#   責務: [_press: 画面のコマンドボタンを押し、反映を待ちます。]
#   処理: [1: ボタンのpressedを発行し、2フレーム待ちます。]
#   引数: [
#     scene: 戦闘シーン
#     index: 0はこうげき、1はぼうぎょ
#   ]
#   戻り値: [result: ボタンが存在して押せたか]
# }
func _press(scene: Control, index: int) -> bool:
	if scene.view.command_buttons.size() <= index:
		_check(false, "コマンドボタンがある")
		return false
	(scene.view.command_buttons[index] as Button).pressed.emit()
	await process_frame
	await process_frame
	return true


# {
#   責務: [_hp: snapshotから一体の現在HPを取り出します。]
#   処理: [1: 指定陣営の先頭の個体のHPを返します。]
#   引数: [
#     state: 戦闘Sessionのsnapshot
#     side: allies または enemies
#   ]
#   戻り値: [result: 現在HP]
# }
func _hp(state: Dictionary, side: String) -> int:
	return int(state["teams"][side][0]["hp"])


# {
#   責務: [_check_attack: こうげきで対象のHPが減り、次の手番へ進むことを確認します。]
#   処理: [
#     1: 敵がぼうぎょする戦闘を開始し、味方の手番でコマンドが出ることを確認します
#     2: キーボードの決定でこうげきを選び、敵HPの減少と次の手番を確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_attack() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(5, 5)
	_check(_start(scene, session, "defend")["ok"], "戦闘シーンを開始できる")
	await process_frame
	await process_frame
	_check(scene.view.command_buttons.size() == 3, "味方の手番でコマンドを3つ出す（にげるを含む）")
	var before: Dictionary = session.snapshot()
	_check(before["pending"]["ticket"]["actor"]["side"] == "allies", "入力待ちは味方の予約")
	var press := InputEventAction.new()
	press.action = "ui_accept"
	press.pressed = true
	Input.parse_input_event(press)
	var release := InputEventAction.new()
	release.action = "ui_accept"
	release.pressed = false
	Input.parse_input_event(release)
	for frame in 4:
		await process_frame
	var after: Dictionary = session.snapshot()
	_check(_hp(after, "enemies") < _hp(before, "enemies"), "決定入力のこうげきで敵HPが減る")
	_check(_hp(after, "allies") == _hp(before, "allies"), "ぼうぎょする敵は味方HPを減らさない")
	_check(after["pending"]["ticket"] != before["pending"]["ticket"], "次の手番へ進む")
	_check(int(after["round"]) == int(before["round"]) + 1, "ラウンド終端で次のラウンドを始める")
	var lost := _hp(before, "enemies") - _hp(after, "enemies")
	_check("\n".join(scene.log_lines).contains("てきに%dのダメージ" % lost), "実ダメージをログに出す")
	_check(events.is_empty(), "決着前は通知しない")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_defend: ぼうぎょでHPとMPが変わらず、次の手番へ進むことを確認します。]
#   処理: [1: 敵もぼうぎょする戦闘でぼうぎょを選び、資源の一致と予約の更新を確認します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_defend() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(5, 5)
	_start(scene, session, "defend")
	await process_frame
	var before: Dictionary = session.snapshot()
	if await _press(scene, 1):
		var after: Dictionary = session.snapshot()
		_check(after["teams"] == before["teams"], "ぼうぎょはHPとMPを変えない")
		_check(after["pending"]["ticket"] != before["pending"]["ticket"], "ぼうぎょ後に次の手番へ進む")
		_check("\n".join(scene.log_lines).contains("みかたはぼうぎょした"), "ぼうぎょをログに出す")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_end_turn_bleeding: 通常終了したラウンドの終端で、出血を味方に一回だけ適用することを確認します。]
#   処理: [
#     1: 出血を持つ味方で、防御どうしのラウンドを終えて次の手番まで進める
#     2: 最大HPの2%（最低1）だけ減り、2回目の適用では増えないことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_end_turn_bleeding() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _stateful_session({"allies": {"a1": ["bleeding"]}, "enemies": {"e1": []}})
	_start(scene, session, "defend")
	await process_frame
	var before: Dictionary = _member_of(session, "allies", "a1")
	var max_hp: int = before["stats"]["hp"]
	var expected: int = maxi(1, int(max_hp * 0.02))
	if await _press(scene, 1):
		var after: Dictionary = _member_of(session, "allies", "a1")
		_check(after["hp"] == before["hp"] - expected, "ラウンド終端で出血を一回分だけ適用する")
		_check(session.snapshot()["round"] == 2 and session.snapshot()["pending"] != null, "出血の後に次のラウンドの手番へ進む")
	scene.queue_free()
	await process_frame


# {
#   責務: [_stateful_session: 状態を持つSessionを、一人ずつの味方と敵で開始します。]
#   処理: [1: 指定の状態を初期値にして状態付き開始を行い、成功を検査してから返します。]
#   引数: [
#     statuses: 個体ごとの初期状態の辞書
#     ally_level: 味方のレベル
#     enemy_level: 敵のレベル
#   ]
#   戻り値: [result: 状態付きで開始したSessionアプリケーション]
# }
func _stateful_session(statuses: Dictionary, ally_level: int = 5, enemy_level: int = 5) -> RefCounted:
	var application = SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var started: Dictionary = application.start_with_statuses(
		[_record("a1", "みかた", ally_level)], [_record("e1", "てき", enemy_level)], order, statuses
	)
	_check(started["ok"], "状態付きSessionを開始できる: " + str(started.get("reason", "")))
	return application


# {
#   責務: [_member_of: Sessionの陣営と個体idから、その個体の表示用snapshotを返します。]
#   処理: [1: 陣営の一覧を順に調べ、idが一致する個体の辞書を返します。]
#   引数: [
#     session: Sessionアプリケーション
#     side: allies または enemies
#     id: 個体id
#   ]
#   戻り値: [result: 個体のsnapshot。見つからなければ空の辞書]
# }
func _member_of(session: RefCounted, side: String, id: String) -> Dictionary:
	for member: Variant in session.snapshot()["teams"][side]:
		if member["identity"]["id"] == id:
			return member
	return {}


# {
#   責務: [_check_simultaneous_bleeding_knockout: 同じ速さの両者が同じラウンドの終端で出血により全滅した場合、味方の勝利になることを確認します。]
#   処理: [
#     1: 両者とも出血を持つレベル1で始め、毎ラウンド防御を選ぶ
#     2: 決着の通知が届くまで進め、味方の勝利と、両者が戦闘不能になったことを確認する
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_simultaneous_bleeding_knockout() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _stateful_session({"allies": {"a1": ["bleeding"]}, "enemies": {"e1": ["bleeding"]}}, 1, 1)
	_start(scene, session, "defend")
	await process_frame
	var rounds := 0
	while events.is_empty() and rounds < 200 and scene.view.command_buttons.size() == 3:
		(scene.view.command_buttons[1] as Button).pressed.emit()
		await process_frame
		await process_frame
		rounds += 1
	_check(events == ["finished:allies"], "同時に全滅しても味方の勝利になる: " + str(events))
	_check(not _member_of(session, "allies", "a1")["alive"] and not _member_of(session, "enemies", "e1")["alive"], "両者とも戦闘不能になる")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_rejection: 拒否された要求で資源と予約が変わらず、入力を待ち直すことを確認します。]
#   処理: [1: 範囲外の乱数でこうげきを選び、状態の一致と理由のログを確認してから、正しい乱数で続けます。]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_rejection() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(5, 5)
	_start(scene, session, "defend")
	await process_frame
	var before: Dictionary = session.snapshot()
	_roll = 5.0
	if await _press(scene, 0):
		_check(session.snapshot() == before, "拒否された要求はSessionを変えない")
		_check("\n".join(scene.log_lines).contains("こうどうできません"), "拒否の理由をログに出す")
		_check(scene.view.command_buttons.size() == 3 and events.is_empty(), "拒否後も入力を待つ")
		_roll = 0.5
		if await _press(scene, 0):
			_check(_hp(session.snapshot(), "enemies") < _hp(before, "enemies"), "拒否後の再入力は解決できる")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_outcome: 固定の乱数で開始から決着まで進み、通知が一度だけ届くことを確認します。]
#   処理: [
#     1: コマンドが消えるまで味方のコマンドを押します
#     2: 勝者の通知が一件、結果の行、操作の消去、片陣営の全滅を確認します
#   ]
#   引数: [
#     ally_level: 味方のレベル
#     enemy_level: 敵のレベル
#     ally_skill: 味方が選ぶスキルid
#     enemy_skill: 敵が使うスキルid
#     winner: 期待する勝者の陣営
#     result_word: 期待する結果の行の語
#   ]
#   戻り値: [result: なし]
# }
func _check_outcome(
	ally_level: int, enemy_level: int, ally_skill: String, enemy_skill: String, winner: String, result_word: String
) -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(ally_level, enemy_level)
	_start(scene, session, enemy_skill)
	await process_frame
	var index := 0 if ally_skill == "attack" else 1
	var count := 0
	while not scene.view.command_buttons.is_empty() and count < MAX_COMMANDS:
		if not await _press(scene, index):
			break
		count += 1
	_check(count < MAX_COMMANDS, "上限内で決着する")
	_check(events == ["finished:" + winner], "決着の通知は一度だけ: " + str(events))
	_check(scene.view.command_buttons.is_empty(), "決着後は操作を消す")
	_check(scene.log_lines.size() > 0 and scene.log_lines[-1].contains(result_word), "結果の行を足す")
	var loser := "enemies" if winner == "allies" else "allies"
	_check(_hp(session.snapshot(), loser) == 0, "負けた陣営は全員倒れる")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_return_key: 決着後の戻る操作が、Enterの離しだけでは発火せず、押して離したときだけ1回発火することを確認します。]
#   処理: [
#     1: 味方が勝つ戦闘を決着まで進め、戻るボタンが表示されてフォーカスを持つことを確かめます
#     2: Enterの離しだけを送り、戻りの通知が出ないことを確かめます
#     3: Enterの押下と離しを送り、戻りの通知が1回だけ出ることを確かめ、続けて入力しても増えないことを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_return_key() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(10, 1)
	_start(scene, session, "attack")
	await process_frame
	var count := 0
	while not scene.view.command_buttons.is_empty() and count < MAX_COMMANDS:
		if not await _press(scene, 0):
			break
		count += 1
	_check(events == ["finished:allies"], "決着の通知だけで戻りは出ない: " + str(events))
	var button: Control = scene.view.return_button
	_check(button != null and button.is_visible_in_tree(), "決着後に戻るボタンが表示される")
	_check(button != null and button.text == "フィールドへ戻る", "戻るボタンの文言はフィールドへ戻る")
	await process_frame
	await process_frame
	_check(root.get_viewport().gui_get_focus_owner() == button, "戻るボタンがフォーカスを持つ")
	_send_enter(false)
	await process_frame
	await process_frame
	_check(_returns(events) == 0, "Enterの離しだけでは戻らない: " + str(events))
	_send_enter(true)
	_send_enter(false)
	await process_frame
	await process_frame
	_check(_returns(events) == 1 and events.has("returned:allies"), "押して離すと戻りが1回出る: " + str(events))
	_send_enter(true)
	_send_enter(false)
	await process_frame
	await process_frame
	_check(_returns(events) == 1, "続けて入力しても戻りは増えない: " + str(events))
	scene.queue_free()
	await process_frame


# {
#   責務: [_returns: 通知の記録から戻り要求の件数を数えます。]
#   処理: [1: 先頭が returned: の記録を数えます。]
#   引数: [events: 通知の記録]
#   戻り値: [result: 戻り要求の件数（int）]
# }
func _returns(events: Array) -> int:
	var count := 0
	for item: Variant in events:
		if str(item).begins_with("returned:"):
			count += 1
	return count


# {
#   責務: [_send_enter: Enterキーの押下または離しを、ビューポートの入力として送ります。]
#   処理: [1: Enterのキーイベントを作り、ビューポートへ渡します。]
#   引数: [pressed: 押下ならtrue、離しならfalse]
#   戻り値: [result: なし]
# }
func _send_enter(pressed: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_ENTER
	key.physical_keycode = KEY_ENTER
	key.pressed = pressed
	root.get_viewport().push_input(key)


# {
#   責務: [_check_long_battle: 複数ラウンドをまたぐ互角の戦闘が決着まで進むことを確認します。]
#   処理: [1: 同じレベルで双方がこうげきし、2ラウンド以上かけて一度だけ決着することを確認します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_long_battle() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(5, 5)
	_start(scene, session, "attack")
	await process_frame
	var count := 0
	while not scene.view.command_buttons.is_empty() and count < MAX_COMMANDS:
		if not await _press(scene, 0):
			break
		count += 1
	_check(events.size() == 1 and str(events[0]).begins_with("finished:"), "互角の戦闘も一度だけ決着する: " + str(events))
	_check(int(session.snapshot()["round"]) >= 2, "複数ラウンドを進める")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_enemy_rejection: 敵の行動が拒否された場合に、進行を止めて一度だけ通知することを確認します。]
#   処理: [1: 敵が未対応のスキルを返す戦闘を進め、停止通知・操作の消去・敵手番の予約保持を確認します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_enemy_rejection() -> void:
	var events: Array = []
	var scene := _scene(events)
	var session := _session(5, 5)
	_start(scene, session, "flee")
	await process_frame
	if not scene.view.command_buttons.is_empty():
		await _press(scene, 1)
	_check(events == ["halted:unsupported_action"], "敵の拒否は一度だけ停止を通知する: " + str(events))
	_check(scene.view.command_buttons.is_empty(), "停止後は操作を消す")
	_check(session.snapshot()["pending"]["stage"] == "offered", "拒否された敵の予約は消費しない")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_start_refusal: 追加前の呼出し、未開始のSession、二重開始を拒否することを確認します。]
#   処理: [1: ツリー追加前の開始、未開始Sessionでの開始、開始済みシーンへの再開始を確認します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_start_refusal() -> void:
	var detached: Control = load("res://application/battle_scene_application.gd").new()
	var early: Dictionary = _start(detached, _session(5, 5), "defend")
	_check(not early["ok"] and early["reason"] == "scene_not_ready", "ツリー追加前の開始を拒否する")
	detached.free()
	var events: Array = []
	var scene := _scene(events)
	var idle = SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var refused: Dictionary = _start(scene, idle, "defend")
	_check(not refused["ok"] and refused["reason"] == "session_not_started", "未開始のSessionを拒否する")
	var session := _session(5, 5)
	_check(_start(scene, session, "defend")["ok"], "拒否の後は開始できる")
	var again: Dictionary = _start(scene, session, "defend")
	_check(not again["ok"] and again["reason"] == "already_started", "二重開始を拒否する")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check: 条件が偽なら失敗一覧へ説明を追加します。]
#   処理: [1: 偽の時だけ説明を追加します。]
#   引数: [
#     condition: 期待する条件
#     message: 失敗時の説明
#   ]
#   戻り値: [result: なし]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
