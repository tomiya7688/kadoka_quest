# {
#   責務: [run_party_item_probe: 戦闘の「どうぐ」の回復・手番・所持品の消費・画面操作・フィールド接続を実Godotで検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧
#     _save_root: Python版で作ったプロファイルの保存先
#   ]
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const PartyItem = preload("res://engine/party_item_action.gd")
const SessionApplication = preload("res://application/battle_session_application.gd")
const Inventory = preload("res://application/inventory.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Repository = preload("res://data/content_repository.gd")
const Style = preload("res://ui/pixel_theme.gd")
const USED_LINE := "まとめたみかんを分けた。パーティのHPが回復した。"
const NO_ITEM_LINE := "使える道具がありません。"
const READ_FAIL_LINE := "持ち物を読み込めませんでした。"
var failures: PackedStringArray = []
var _save_root := ""


# {
#   責務: [HealFailure: 所持品の消費後に回復が失敗する場面を再現するSession applicationです]
#   フィールド: []
# }
class HealFailure:
	extends "res://application/battle_session_application.gd"

	# {
	#   責務: [resolve_party_item: 予約を変更せず、回復の失敗を返します]
	#   処理: [1: 固定の拒否を返します]
	#   引数: [
	#     _request: 回復要求（Variant）
	#     _heal_rate: 回復割合（float）
	#   ]
	#   戻り値: [result: ok=falseとreason（Dictionary）]
	# }
	func resolve_party_item(_request: Variant, _heal_rate: float) -> Dictionary:
		return {"ok": false, "reason": "action_application_failed"}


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
#   処理: [1: 行動単体、画面操作、失敗、フィールド接続を検査し、終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	# ゲームパッドの決定はタイトル画面が起動時に割り当てるため、検査でも同じ割り当てを行います。
	Style.ensure_gamepad_actions()
	_save_root = OS.get_cmdline_user_args()[0]
	_check_action()
	_check_explicit_rate()
	await _check_buttons()
	await _check_bundle_rate()
	await _check_keyboard()
	await _check_unlisted("empty")
	await _check_refusal("missing", READ_FAIL_LINE)
	# 一度も保存していない（state.jsonが無い）場面は、読込失敗ではなく道具が無い場面として扱います。
	await _check_refusal("unsaved", NO_ITEM_LINE)
	await _check_refusal("invalid", READ_FAIL_LINE)
	await _check_heal_failure()
	await _check_field()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_PARTY_ITEM_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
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
#   責務: [_snapshot: 最大HPを指定した満資源の戦闘個体を作ります]
#   処理: [1: Sessionの開始に必要な個体情報と能力値を組み立てます]
#   引数: [
#     id: 個体id（String）
#     hp: 最大HP（int）
#     speed: 素早さ（int）
#   ]
#   戻り値: [result: 戦闘開始用の個体辞書（Dictionary）]
# }
func _snapshot(id: String, hp: int, speed: int) -> Dictionary:
	return {
		"identity": {"id": id, "species_id": "slime", "name": id},
		"stats": {"hp": hp, "mp": 0, "attack": 1, "defense": 1, "magic": 1, "speed": speed},
		"hp": hp,
		"mp": 0,
		"fled": false,
		"alive": true,
	}


# {
#   責務: [_hps: 味方のHPを参加順に取り出します]
#   処理: [1: snapshotの味方を順に読みます]
#   引数: [session: 戦闘Session（RefCounted）]
#   戻り値: [result: HPの配列（Array）]
# }
func _hps(session: RefCounted) -> Array:
	return session.snapshot()["teams"]["allies"].map(func(member): return int(member["hp"]))


# {
#   責務: [_check_action: 行動単体の回復量・対象・手番の消費・拒否を検査します]
#   処理: [
#     1: 最大HP3・10・50の味方と戦闘不能の味方を持つSessionを作ります
#     2: 不正な要求と敵の手番は何も変えないことを確認します
#     3: 味方の手番で回復と手番の進行を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_action() -> void:
	var session = Session.new()
	var allies := [_snapshot("small", 3, 9), _snapshot("near", 10, 8), _snapshot("big", 50, 7), _snapshot("down", 20, 6)]
	_check(session.start(allies, [_snapshot("foe", 30, 100)])["ok"], "行動検査のSessionを開始できる")
	for damage: Array in [["small", 2], ["near", 1], ["big", 30], ["down", 20]]:
		session.take_damage({"side": "allies", "id": damage[0]}, damage[1])
	var order := [{"side": "enemies", "id": "foe"}]
	for id in ["small", "near", "big"]:
		order.append({"side": "allies", "id": id})
	_check(session.begin_round(order)["ok"], "行動検査のラウンドを開始できる")
	var action = PartyItem.new(session)
	# 速い敵の手番では、味方の道具を使えないことを確認します。
	var enemy_ticket: Dictionary = session.next_actor()["pending"]["ticket"]
	var before: Dictionary = session.snapshot()
	_check(action.inspect({"ticket": enemy_ticket}).get("reason") == "item_actor_not_ally", "敵の手番は拒否する")
	_check(not action.resolve({"ticket": enemy_ticket})["ok"], "敵の手番は実行しない")
	_check(session.snapshot() == before, "敵の手番の拒否は何も変えない")
	session.claim(enemy_ticket)
	session.finish(enemy_ticket)
	var ticket: Dictionary = session.next_actor()["pending"]["ticket"]
	before = session.snapshot()
	_check(not action.resolve({"ticket": ticket, "target": "x"})["ok"], "余分な指定は拒否する")
	_check(not action.resolve({})["ok"], "予約なしは拒否する")
	_check(action.inspect({"ticket": ticket})["ok"], "味方の予約は検査を通る")
	_check(session.snapshot() == before, "検査と拒否は何も変えない")
	var used: Dictionary = action.resolve({"ticket": ticket})
	_check(used["ok"] and used["executed"], "味方の手番で実行できる: " + str(used))
	# 最大HP3は0.6を切り捨てず最低1、最大10は打ち止め、最大50は10回復、戦闘不能は0のままです。
	_check(_hps(session) == [2, 10, 30, 0], "回復量が仕様どおり: " + str(_hps(session)))
	_check(int(session.snapshot()["cursor"]) == int(before["cursor"]) + 1, "手番を一つ消費する")
	_check(session.snapshot()["pending"] == null, "予約は残らない")
	_check(not action.resolve({"ticket": ticket})["ok"], "使用済みの予約は再実行しない")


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
#   責務: [_open: 味方一体と敵一体の戦闘画面を、指定プロファイルの所持品つきで開きます]
#   処理: [
#     1: 味方が先に動くSessionを開始し、味方を傷つけます
#     2: 戦闘画面を追加してInventoryを渡します
#   ]
#   引数: [
#     profile: 保存先のプロファイル名（String）
#     session: 未開始のSession application（RefCounted）
#   ]
#   戻り値: [result: sceneとsessionを持つ辞書（Dictionary）]
# }
func _open(profile: String, session: RefCounted) -> Dictionary:
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	_check(session.start([_record("a1", 20)], [_record("e1", 1)], order)["ok"], "画面検査のSessionを開始できる")
	# 回復量が最大HPで打ち止めにならないよう、最大HPの半分を減らします。
	var max_hp: int = session.snapshot()["teams"]["allies"][0]["stats"]["hp"]
	session._session.take_damage({"side": "allies", "id": "a1"}, int(max_hp * 0.5))
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	# 道具の一覧は果物カタログで定義のある道具だけを出すため、本番と同じく定義を渡します。
	(
		scene
		. set_fruit_catalog(
			{
				"orange": {"name": "みかん", "heal_rate": 0.2, "favorites": {}},
				"orange_bundle": {"name": "まとめたみかん", "heal_rate": 0.2, "favorites": {}},
			}
		)
	)
	var inventory = Inventory.new(SaveStore.new(_save_root), profile)
	var started: Dictionary = scene.start(
		session,
		func(_state: Dictionary, _ticket: Dictionary) -> String: return "defend",
		func() -> float: return 0.5,
		inventory
	)
	_check(started["ok"], "所持品つきで戦闘画面を開始できる")
	await process_frame
	await process_frame
	return {"scene": scene, "session": session}


# {
#   責務: [_application: 実データを読むSession applicationを作ります]
#   処理: [1: 内容フォルダのリポジトリを渡します]
#   引数: []
#   戻り値: [result: 未開始のSession application（RefCounted）]
# }
func _application() -> RefCounted:
	return SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))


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
#   責務: [_use_bundle: どうぐからまとめたみかんを選び、全体回復を使います]
#   処理: [1: どうぐ（番号3）を押し、道具の一覧のまとめたみかん（番号1）を押します]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: なし（void）]
# }
func _use_bundle(scene: Control) -> void:
	await _press(scene, 3)
	# 道具の一覧は所持品だけを出すため、まとめたみかんの位置は所持数で変わります。表示の文字で探します。
	for index in scene.view.command_buttons.size():
		if str(scene.view.command_buttons[index].text).begins_with("まとめたみかん"):
			await _press(scene, index)
			return


# {
#   責務: [_key: 一つのキーを押して離し、反映を待ちます]
#   処理: [1: 押下と解放を入力へ流します]
#   引数: [code: キーコード（Key）]
#   戻り値: [result: なし（void）]
# }
func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
	await process_frame
	await process_frame


# {
#   責務: [_pad: ゲームパッドの一つのボタンを押して離し、反映を待ちます]
#   処理: [1: 押下と解放を入力へ流します]
#   引数: [button: ボタン番号（JoyButton）]
#   戻り値: [result: なし（void）]
# }
func _pad(button: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
	await process_frame
	await process_frame


# {
#   責務: [_check_buttons: ボタン操作でみかんを使い、ログ・回復・手番を検査します]
#   処理: [
#     1: 三つのコマンドが出ることを確認します
#     2: どうぐを押し、回復量と次の手番を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_buttons() -> void:
	var opened: Dictionary = await _open("default", _application())
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var names: Array = scene.view.command_buttons.map(func(button): return button.text)
	_check(names == ["こうげき", "ぼうぎょ", "とくぎ", "どうぐ", "にげる"], "五つのコマンドを出す: " + str(names))
	var before: Dictionary = session.snapshot()
	await _use_bundle(scene)
	var member: Dictionary = session.snapshot()["teams"]["allies"][0]
	var expected: int = int(before["teams"]["allies"][0]["hp"]) + maxi(1, int(float(member["stats"]["hp"]) * 0.2))
	_check(int(member["hp"]) == expected, "どうぐでHPを回復する: %s" % member["hp"])
	_check(scene.log_lines.has(USED_LINE), "使用のログを出す: " + str(scene.log_lines))
	_check(int(session.snapshot()["round"]) == int(before["round"]) + 1, "手番を使い、敵の後で次のラウンドへ進む")
	_check(session.snapshot()["pending"]["ticket"] != before["pending"]["ticket"], "新しい予約になる")
	_check(scene.view.command_buttons.size() == 5, "次の手番も五つのコマンドを出す")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_explicit_rate: 回復割合を引数で渡したとき、生存味方全員にその割合が使われ戦闘不能は回復しないことを検査します]
#   処理: [
#     1: 最大HP3・50・20の味方を用意し、小さい味方と大きい味方を減らし、戦闘不能の味方を作ります
#     2: 割合0.5で予約を実行し、生存者が最大HPの半分（最低1）回復し、戦闘不能は0のままであることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_explicit_rate() -> void:
	var session = Session.new()
	var allies := [_snapshot("small", 3, 9), _snapshot("big", 50, 7), _snapshot("down", 20, 6)]
	_check(session.start(allies, [_snapshot("foe", 30, 100)])["ok"], "割合の検査のSessionを開始できる")
	for damage: Array in [["small", 2], ["big", 30], ["down", 20]]:
		session.take_damage({"side": "allies", "id": damage[0]}, damage[1])
	# 戦闘不能の味方は行動順に入れず、回復されないことはHPの検査で確認します。
	var order := [{"side": "enemies", "id": "foe"}]
	for id in ["small", "big"]:
		order.append({"side": "allies", "id": id})
	_check(session.begin_round(order)["ok"], "割合の検査のラウンドを開始できる")
	# 先頭の敵の手番を終えてから、味方の手番を検査します。
	var enemy_ticket: Dictionary = session.next_actor()["pending"]["ticket"]
	session.claim(enemy_ticket)
	session.finish(enemy_ticket)
	var ticket: Dictionary = session.next_actor()["pending"]["ticket"]
	var used: Dictionary = PartyItem.new(session).resolve({"ticket": ticket}, 0.5)
	_check(used["ok"] and used["executed"], "割合0.5で味方の手番を実行できる: " + str(used))
	var hp := {}
	for member: Dictionary in session.snapshot()["teams"]["allies"]:
		hp[member["identity"]["id"]] = int(member["hp"])
	# 最大HP3の半分は1.5を切り捨てて1、最低1により1回復して2になり、最大HP50の半分は25回復して45になります。
	_check(hp == {"small": 2, "big": 45, "down": 0}, "割合0.5で生存味方全員が回復し戦闘不能は0のまま: " + str(hp))
	_check(session.snapshot()["pending"] == null, "予約は残らない")


# {
#   責務: [_check_bundle_rate: 持ち物のみかんの使用で、カタログのまとめたみかんの割合が戦闘画面の全体回復に使われることを検査します]
#   処理: [
#     1: まとめたみかんの割合0.3を設定してどうぐのボタンを押します
#     2: 味方のHPが最大HPの0.3（最低1）だけ増え、使用のログが出ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_bundle_rate() -> void:
	var opened: Dictionary = await _open("default", _application())
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	scene.set_fruit_catalog({"orange_bundle": {"name": "まとめたみかん", "heal_rate": 0.3, "favorites": {}}})
	var before: Dictionary = session.snapshot()
	await _use_bundle(scene)
	var member: Dictionary = session.snapshot()["teams"]["allies"][0]
	var expected: int = int(before["teams"]["allies"][0]["hp"]) + maxi(1, int(float(member["stats"]["hp"]) * 0.3))
	_check(int(member["hp"]) == expected, "まとめたみかんの割合0.3で回復する: %s" % member["hp"])
	_check(scene.log_lines.has(USED_LINE), "使用のログを出す: " + str(scene.log_lines))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_keyboard: 上下キーとTabが全コマンドを循環し、Enterとゲームパッドの決定でどうぐを使えることを検査します]
#   処理: [
#     1: Tabと上下キーの循環、左右キーで外へ出ないことを確認します
#     2: Enterで使い、次の手番ではゲームパッドの十字キーと決定で使います
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_keyboard() -> void:
	var opened: Dictionary = await _open("keyboard", _application())
	var scene: Control = opened["scene"]
	var buttons: Array = scene.view.command_buttons
	_check(buttons[0].has_focus(), "先頭へ初期フォーカスを置く")
	for index in [1, 2, 3, 4, 0]:
		await _key(KEY_TAB)
		_check(buttons[index].has_focus(), "Tabが五コマンドを循環する: %d" % index)
	await _key(KEY_UP)
	_check(buttons[4].has_focus(), "上キーで左の列の末尾のにげるへ移る")
	await _key(KEY_DOWN)
	_check(buttons[0].has_focus(), "下キーで末尾から先頭へ移る")
	for code: Key in [KEY_LEFT, KEY_RIGHT]:
		await _key(code)
		_check(buttons[1].has_focus(), "左右キーは同じ行の隣へ移る")
		await _key(code)
		_check(buttons[0].has_focus(), "左右キーは同じ行の中で戻り、外へ移らない")
	await _key(KEY_RIGHT)
	await _key(KEY_DOWN)
	await _key(KEY_ENTER)
	# どうぐを開くと道具の一覧が出るため、まとめたみかんへ移って決定します。
	_check(scene.view.command_buttons.size() == 3, "どうぐで道具の一覧を開く")
	await _key(KEY_DOWN)
	await _key(KEY_ENTER)
	_check(scene.log_lines.has(USED_LINE), "Enterでどうぐを使う: " + str(scene.log_lines))
	# 次の手番は先頭へフォーカスが戻るため、十字キーの上で末尾へ移して決定します。
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_check(scene.view.command_buttons[3].has_focus(), "十字キーでどうぐへ移る")
	var used: int = scene.log_lines.count(USED_LINE)
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	_check(scene.log_lines.count(USED_LINE) == used + 1, "ゲームパッドの決定でどうぐを使う: " + str(scene.log_lines))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_unlisted: 持っていないまとめたみかんは道具の一覧に出ず、戦闘を変えないことを検査します]
#   処理: [
#     1: どうぐを開き、まとめたみかんの表示が無いことを確認します
#     2: 戦闘のsnapshotが変わらないことを確認します
#   ]
#   引数: [profile: 保存先のプロファイル名（String）]
#   戻り値: [result: なし（void）]
# }
func _check_unlisted(profile: String) -> void:
	var opened: Dictionary = await _open(profile, _application())
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var before: Dictionary = session.snapshot()
	await _press(scene, 3)
	var labels: Array = scene.view.command_buttons.map(func(button): return button.text)
	_check(
		not labels.any(func(text): return str(text).begins_with("まとめたみかん")), profile + ": 持っていないまとめたみかんは出さない: " + str(labels)
	)
	_check(session.snapshot() == before, profile + ": 戦闘を変えない")


# {
#   責務: [_check_refusal: 所持品を消費できない場合に、戦闘を変えず入力を待つことを検査します]
#   処理: [1: どうぐを押し、Sessionが不変でログと入力待ちが残ることを確認し、こうどうできることも確認します]
#   引数: [
#     profile: 失敗条件を持つプロファイル名（String）
#     line: 期待するログの先頭（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_refusal(profile: String, line: String) -> void:
	var opened: Dictionary = await _open(profile, _application())
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var before: Dictionary = session.snapshot()
	await _use_bundle(scene)
	_check(session.snapshot() == before, profile + ": 戦闘を変えない")
	_check(
		not scene.log_lines.is_empty() and scene.log_lines[-1].begins_with(line),
		profile + ": 理由のログを出す: " + str(scene.log_lines)
	)
	_check(scene.view.command_buttons.size() == 5, profile + ": 入力を待つ")
	await _press(scene, 1)
	_check(session.snapshot()["pending"]["ticket"] != before["pending"]["ticket"], profile + ": 同じ手番で別の行動ができる")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_heal_failure: 消費後の回復失敗をログへ残し、入力を待つことを検査します]
#   処理: [1: 回復だけ失敗するSessionでどうぐを押し、ログと入力待ちを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_heal_failure() -> void:
	var session := HealFailure.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var opened: Dictionary = await _open("failure", session)
	var scene: Control = opened["scene"]
	var before: Dictionary = session.snapshot()
	await _use_bundle(scene)
	_check(session.snapshot() == before, "回復の失敗は戦闘を変えない")
	_check(
		scene.log_lines.has("まとめたみかんは減りましたが、回復できませんでした（action_application_failed）"), "消費後の失敗をログに残す: " + str(scene.log_lines)
	)
	_check(scene.view.command_buttons.size() == 5, "予約が未使用なら入力を待つ")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_field: フィールドの野生戦闘が所持品を渡し、どうぐが保存まで届くことを検査します]
#   処理: [1: 環境変数のセーブでフィールドを開き、戦闘でどうぐを使います]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_field() -> void:
	var field: Control = load("res://scenes/field.tscn").instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("fresh_forest")
	var record := _record("a1", 20)
	field.owned_snapshot = {"records": {}, "party": [{"id": "a1", "record": record}], "warnings": []}
	var opened: bool = field.start_wild_battle(0.0, 0.0)
	_check(opened, "フィールドから戦闘を開始できる")
	if opened:
		var scene: Control = field.battle_scene
		await process_frame
		await process_frame
		_check(scene.view.command_buttons.size() == 6, "フィールドの戦闘にどうぐとスカウトを出す")
		if scene.view.command_buttons.size() == 6:
			await _use_bundle(scene)
			_check(scene.log_lines.has(USED_LINE), "フィールドの戦闘でみかんを使う: " + str(scene.log_lines))
	field.queue_free()
	await process_frame
