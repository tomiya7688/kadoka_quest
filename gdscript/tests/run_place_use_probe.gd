# {
#   責務: [run_place_use_probe: 場所で使う道具と特技を、実データと実フィールド画面で検査します。範囲、拒否、保存の失敗、一度きり、キー操作を確かめます]
#   フィールド: [
#     failures: 失敗した検査の説明（PackedStringArray）
#     checks: 検査の件数（int）
#     field: 本物のフィールド画面
#   ]
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const Inventory = preload("res://application/inventory.gd")
const FieldItemUse = preload("res://application/field_item_use.gd")
const Contract = preload("res://engine/place_use_contract.gd")

var failures: PackedStringArray = []
var checks := 0
var field


# {
#   責務: [FlakyPersistence: 指定の回の保存だけを失敗させる、検査用の保存先です]
#   フィールド: [
#     inner: 本物の保存先（RefCounted）
#     calls: 保存を呼んだ回数（int）
#     failing_calls: 失敗させる回の番号（Array）
#   ]
# }
class FlakyPersistence:
	extends RefCounted
	var inner: RefCounted
	var calls := 0
	var failing_calls: Array = []

	# {
	#   責務: [_init: 本物の保存先を受け取ります]
	#   処理: [1: 本物のfield_persistenceを保持します]
	#   引数: [target: 本物のfield_persistence（RefCounted）]
	#   戻り値: [result: なし（void）]
	# }
	func _init(target: RefCounted) -> void:
		inner = target

	# {
	#   責務: [read_owned_roster: 仲間の読込を本物へ渡します]
	#   処理: [1: 本物の結果を返します]
	#   引数: []
	#   戻り値: [result: 所有個体一覧の結果（Dictionary）]
	# }
	func read_owned_roster() -> Dictionary:
		return inner.read_owned_roster()

	# {
	#   責務: [save_party_resources: 指定の回数目だけ失敗させます]
	#   処理: [1: 回数を数え、指定の回は保存せず失敗を返し、他は本物へ渡します]
	#   引数: [updates: 個体idから{hp, mp}またはnull（Dictionary）]
	#   戻り値: [result: 保存結果（Dictionary）]
	# }
	func save_party_resources(updates: Dictionary) -> Dictionary:
		calls += 1
		if calls in failing_calls:
			return {"ok": false, "message": "保存に失敗（検査）"}
		return inner.save_party_resources(updates)


# {
#   責務: [_initialize: SceneTreeの初期化後に検査を予約します]
#   処理: [1: _runを遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 検査を順に実行し、結果をbase64のJSONで出力して終了します]
#   処理: [1: 画面を960x540で作り、判定・道具・特技・キー操作の順に検査します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	field = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	_check_contract()
	_check_items()
	_check_skills()
	_check_other_maps()
	await _check_item_screen()
	await _check_skill_screen()
	await _check_reload()
	print(
		(
			"KADOKA_PLACE_USE_RESULT="
			+ Marshalls.utf8_to_base64(
				JSON.stringify({"ok": failures.is_empty(), "failures": Array(failures), "checks": checks})
			)
		)
	)
	quit(0)


# {
#   責務: [_check_contract: 範囲の境目と、不正な定義の拒否を検査します]
#   処理: [1: 村の花だんの定義を元に、距離と項目を変えて判定します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_contract() -> void:
	_open("rokuta_village", 2, 12, "right")
	var event := _event("rokuta_flower_bed")
	var names: Dictionary = field._item_names()
	for cell: Vector2i in [Vector2i(18, 7), Vector2i(17, 7), Vector2i(19, 7), Vector2i(18, 6), Vector2i(18, 8)]:
		_check(Contract.in_range(event, cell.x, cell.y), "距離1以内は範囲内 %s" % cell)
	for cell: Vector2i in [Vector2i(17, 6), Vector2i(19, 8), Vector2i(16, 7), Vector2i(18, 9)]:
		_check(not Contract.in_range(event, cell.x, cell.y), "距離2は範囲外 %s" % cell)
	_check(Contract.parse(event, names)["ok"], "実データは正しい")
	var bare := {"type": "use_requirement", "x": 1, "y": 1, "required": {"kind": "item", "id": "kago"}}
	var parsed: Dictionary = Contract.parse(bare, names)
	_check(parsed["ok"] and parsed["radius"] == 0 and not parsed["consume"] and not parsed["once"], "省略値")
	var broken: Array = [
		{"radius": -1},
		{"radius": 1.5},
		{"required": {"kind": "monster", "id": "a"}},
		{"required": {"kind": "item", "id": ""}},
		{"consume": "yes"},
		{"effect": {"kind": "run_script"}},
		{"effect": {"kind": "gain_item", "item": "nothing"}},
		{"effect": {"kind": "gain_item", "item": "herb", "quantity": 100}},
		{"effect": {"once": 1}},
	]
	for change: Dictionary in broken:
		var bad := event.duplicate(true)
		bad.merge(change, true)
		_check(not Contract.parse(bad, names)["ok"], "不正な定義を拒否 %s" % change)
	var skill_consume := _event("rokuta_flower_bed").duplicate(true)
	skill_consume["required"] = {"kind": "skill", "id": "roll"}
	_check(not Contract.parse(skill_consume, names)["ok"], "特技にconsumeは書けない")


# {
#   責務: [_check_items: 道具の仕掛けの一致・拒否・保存の失敗・一度きり・繰り返しを検査します]
#   処理: [1: 村の花だんを使い、所持品ファイルの中身を前後で比べます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_items() -> void:
	_write_items({"magic_water": 2, "herb": 1, "kago": 1})
	_open("rokuta_village", 21, 7, "left")
	var service: RefCounted = _service()
	var before := _items_text()
	_check(not service.matches_item("magic_water"), "範囲外は一致しない")
	var result: Dictionary = service.use_item("magic_water")
	_check(not result["ok"] and not result["matched"], "範囲外は何も起きない")
	_open("rokuta_village", 19, 7, "left")
	_check(not service.matches_item("herb"), "違う道具は一致しない")
	_check(not service.use_item("herb")["matched"], "違う道具は何も起きない")
	_check(_items_text() == before, "違う場所・道具では減らない")

	# 持っていない時は使えません。
	_write_items({"magic_water": 0})
	before = _items_text()
	result = service.use_item("magic_water")
	_check(result["matched"] and not result["ok"] and result["message"] == "持っていません。", "持っていない")
	_check(_items_text() == before, "持っていない時は変えない")

	# 報酬の上限を超えると保存に失敗し、道具は減りません。
	_write_items({"magic_water": 2, "miracle_water": 9007199254740991})
	before = _items_text()
	result = service.use_item("magic_water")
	_check(result["matched"] and not result["ok"], "報酬を入れられない時は失敗: " + str(result["message"]))
	_check(_items_text() == before, "報酬の失敗では道具も記録も変わらない")

	# 不正な定義は理由を返し、何も変えません。
	_write_items({"magic_water": 2})
	before = _items_text()
	var event := _event("rokuta_flower_bed")
	var original := event.duplicate(true)
	event["effect"]["quantity"] = 0
	result = service.use_item("magic_water")
	_check(not result["ok"] and str(result["message"]).begins_with("仕掛けのデータ"), "不正な定義は理由を出す")
	field.session.x = 19
	field._handle_interaction(field.session.interact())
	_check(field.status.text.begins_with("仕掛けのデータ"), "調べても理由を出す")
	_check(_items_text() == before, "不正な定義では減らない")
	event.merge(original, true)

	# 正しい場所と道具では、減らす・報酬・記録が1回で行われます。
	result = service.use_item("magic_water")
	_check(result["ok"] and result["message"] == "花がいっせいに咲いた。", "仕掛けが動く")
	var items := _items()
	_check(items["items"]["magic_water"] == 1 and items["items"]["miracle_water"] == 1, "道具が減り報酬が入る")
	_check(items["claimed_events"].has("rokuta_village/rokuta_flower_bed"), "終わった記録が付く")
	before = _items_text()
	_check(not _service().matches_item("magic_water"), "一度きりは二度一致しない")
	_check(not _service().use_item("magic_water")["matched"], "一度きりは二度動かない")
	_check(_items_text() == before, "二度目は何も変えない")

	# 何度でも動く仕掛けは記録を付けません。何も変えないmessageは書込みもしません。
	_write_items({"kago": 1})
	event["required"] = {"kind": "item", "id": "kago"}
	event["consume"] = false
	event["effect"] = {"kind": "message", "status": "音がした。"}
	before = _items_text()
	for _i in 2:
		result = service.use_item("kago")
		_check(result["ok"] and result["message"] == "音がした。", "messageは何度でも動く")
	_check(_items_text() == before, "messageは何も書かない")
	event["effect"] = {"kind": "gain_item", "item": "herb", "quantity": 2}
	for _i in 2:
		_check(service.use_item("kago")["ok"], "繰り返せる報酬")
	items = _items()
	_check(items["items"]["herb"] == 4 and items["items"]["kago"] == 1, "consume=falseは減らさず、毎回入る")
	_check(not items.has("claimed_events"), "繰り返す仕掛けは記録を付けない")
	event["effect"] = {"once": true}
	_check(service.use_item("kago")["ok"], "一度きりのmessage")
	_check(_items()["claimed_events"].has("rokuta_village/rokuta_flower_bed"), "messageのonceも記録する")
	_check(not service.use_item("kago")["matched"], "messageのonceは二度動かない")
	event.merge(original, true)


# {
#   責務: [_check_skills: 特技の一致・MP不足・戦闘不能・保存の失敗と復元・一度きりを検査します]
#   処理: [1: 山道のつるの宝箱を使い、セーブのMPと所持品を前後で比べます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_skills() -> void:
	_write_items({})
	_resources({"m1": null, "m2": null})
	_open("rokuta_mountain", 8, 4, "left")
	var service: RefCounted = _service()
	var rows: Array = service.skill_rows()["rows"]
	var skills: Array = rows.filter(func(row): return row["member_id"] == "m1").map(func(row): return row["skill_id"])
	_check("roll" in skills, "覚えた特技が並ぶ")
	_check(rows.all(func(row): return row["skill_id"] not in ["attack", "defend"]), "こうげき・ぼうぎょは出さない")
	var max_mp: int = rows[0]["max_mp"]
	var result: Dictionary = service.use_skill("m1", "roll")
	_check(not result["ok"] and not result["matched"] and result["message"] == "ここでは何も起きない。", "範囲外")
	_check(_saved("m1") == null, "範囲外ではMPが減らない")
	_open("rokuta_mountain", 6, 4, "left")
	var other: Array = skills.filter(func(id): return id != "roll")
	if not other.is_empty():
		_check(not service.use_skill("m1", other[0])["matched"], "違う特技は何も起きない")
	var untaught: Dictionary = service.use_skill("m2", "roll")
	_check(not untaught["ok"] and str(untaught["message"]).contains("覚えていません"), "Lv1は覚えていない: " + str(untaught["message"]))
	_check(not _items().get("claimed_events", []).has("rokuta_mountain/rokuta_mountain_rock_chest"), "覚えていない時は記録が付かない")
	_check(_saved("m1") == null and _saved("m2") == null, "使えない時はMPが減らない")

	_resources({"m1": {"hp": 10, "mp": 1}})
	result = service.use_skill("m1", "roll")
	_check(not result["ok"] and result["message"] == "MPが足りません。", "MP不足")
	_check(_saved("m1")["mp"] == 1, "MP不足では減らない")
	_resources({"m1": {"hp": 0, "mp": 20}})
	result = service.use_skill("m1", "roll")
	_check(not result["ok"] and str(result["message"]).contains("倒れています"), "倒れている")
	_check(_saved("m1")["mp"] == 20, "倒れている時は減らない")

	# 報酬を入れられない時は、MPを元の保存値へ戻します（保存値なしは削除）。
	_write_items({"herb_special": 9007199254740991})
	var before := _items_text()
	_resources({"m1": null})
	result = service.use_skill("m1", "roll")
	_check(not result["ok"] and str(result["message"]).contains("元に戻しました"), "失敗の理由: " + str(result["message"]))
	_check(_saved("m1") == null and _items_text() == before, "MPと道具が元のまま")
	_resources({"m1": {"hp": 10, "mp": 9}})
	service.use_skill("m1", "roll")
	_check(_saved("m1")["mp"] == 9, "保存値があればその値へ戻す")

	# MPの保存に失敗したら、報酬も記録も残しません。
	_write_items({})
	before = _items_text()
	var flaky := FlakyPersistence.new(field.persistence)
	flaky.failing_calls = [1]
	result = _service(flaky).use_skill("m1", "roll")
	_check(not result["ok"] and str(result["message"]).begins_with("MPを保存できません"), "MPの保存失敗")
	_check(_items_text() == before and _saved("m1")["mp"] == 9, "何も変わらない")

	# 戻す保存も失敗した時は、未保存の更新へ残し、次の読込で書き直します。
	_write_items({"herb_special": 9007199254740991})
	flaky = FlakyPersistence.new(field.persistence)
	flaky.failing_calls = [2]
	var stuck: RefCounted = _service(flaky)
	result = stuck.use_skill("m1", "roll")
	_check(not result["ok"] and not field._pending_resources.is_empty(), "戻せないMPは未保存の更新へ残す")
	flaky.failing_calls = [3]
	_check(not stuck.skill_rows()["ok"], "書けない間は使えない")
	_check(service.skill_rows()["ok"] and _saved("m1")["mp"] == 9, "次の読込で元に戻る")
	_check(field._pending_resources.is_empty(), "未保存の更新が残らない")

	# 成功すると、MPを使い、報酬と記録が付き、目印が空の宝箱になります。
	_write_items({})
	_resources({"m1": null})
	field._reload_markers()
	_check(_marker(5, 4) == "chest", "仕掛けの前は宝箱")
	result = service.use_skill("m1", "roll")
	_check(result["ok"] and result["message"] == "ころがって岩を押しのけた。宝箱が開いた。", "特技の仕掛けが動く")
	_check(_saved("m1")["mp"] == max_mp - 2, "MPを2使う")
	_check(_items()["items"]["herb_special"] == 1, "特やくそうが入る")
	field._reload_markers()
	_check(_marker(5, 4) == "chest_used", "終わった後は空の宝箱")
	before = _items_text()
	_check(not service.use_skill("m1", "roll")["matched"], "二度は動かない")
	_check(_saved("m1")["mp"] == max_mp - 2 and _items_text() == before, "二度目はMPも道具も変わらない")
	_resources({"m1": null})


# {
#   責務: [_check_other_maps: 仕掛けの無いマップでは、どの道具にも反応しないことを検査します]
#   処理: [1: はじまりの街で道具と特技を使い、何も変わらないことを確かめます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_other_maps() -> void:
	_write_items({"magic_water": 1})
	_open("starting_town", 2, 2, "right")
	var before := _items_text()
	var service: RefCounted = _service()
	_check(not service.matches_item("magic_water"), "仕掛けの無いマップは一致しない")
	_check(not service.use_skill("m1", "roll")["matched"], "特技も一致しない")
	_check(_items_text() == before and _saved("m1") == null, "何も変わらない")


# {
#   責務: [_check_item_screen: 調べる、メニュー、もちもの、使うを実際のキー操作で最後まで行います]
#   処理: [1: 村の花だんの左に立ち、キーだけで操作して画面と保存を確かめます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_item_screen() -> void:
	_write_items({"magic_water": 2, "herb": 1, "kago": 1})
	_open("rokuta_village", 19, 7, "left")
	await _frames(3)
	await _hold(KEY_LEFT)
	_check(field.session.x == 19, "花だんのマスは通れない")
	await _press(KEY_E)
	_check(field.chrome.dialogue.visible and field.status.text.begins_with("かわいた花だんだ。"), "調べると手がかり")
	await _press(KEY_ESCAPE)

	# カギのように場所でだけ使う道具は、範囲内の時だけ「使う」を押せます。
	var event := _event("rokuta_flower_bed")
	var original := event.duplicate(true)
	event["required"] = {"kind": "item", "id": "kago"}
	await _open_menu_item("もちもの")
	await _select_item("kago")
	_check(not field.inventory_view.use_button.disabled, "範囲内ではカゴの「使う」を押せる")
	await _press(KEY_ESCAPE)
	field.session.x = 22
	await _open_menu_item("もちもの")
	await _select_item("kago")
	_check(field.inventory_view.use_button.disabled, "範囲外ではカゴの「使う」は押せない")
	await _press(KEY_ESCAPE)
	# ふだん使える道具は、範囲内では仕掛けが先、範囲外では仲間を選ぶ画面になります。
	event["required"] = {"kind": "item", "id": "herb"}
	await _open_menu_item("もちもの")
	await _use_selected("herb")
	_check(field.inventory_view.member_list.visible, "範囲外の回復薬は仲間を選ぶ")
	await _press(KEY_ESCAPE)
	await _press(KEY_ESCAPE)
	_check(not field.inventory_view.visible, "Escで所持品画面を閉じる")
	event.merge(original, true)

	field.session.x = 19
	await _open_menu_item("もちもの")
	await _use_selected("magic_water")
	await _frames(3)
	_check(not field.inventory_view.visible, "動いたら画面を閉じる")
	_check(field.chrome.dialogue.visible, "結果の会話枠が出る")
	field.chrome.dialogue_frame.reveal_all()
	var text: String = field.chrome.dialogue_text.text
	_check(text == "花がいっせいに咲いた。\n受け取った: きせきの水 1個", "結果の文: " + text)
	_check(field.session.x == 19 and field.session.y == 7, "位置は変わらない")
	_check(_items()["items"]["magic_water"] == 1 and _items()["items"]["miracle_water"] == 1, "保存された")
	await _press(KEY_ESCAPE)
	await _press(KEY_E)
	_check(field.status.text == "花が元気に咲いている。", "終わった後に調べた文")
	await _press(KEY_ESCAPE)


# {
#   責務: [_check_skill_screen: 調べる、とくぎ画面、背面の操作の遮断、特技の使用を実際のキー操作で行います]
#   処理: [1: 山道のつるの宝箱の右に立ち、キーだけで操作して画面と保存を確かめます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_skill_screen() -> void:
	_write_items({})
	_resources({"m1": null})
	_open("rokuta_mountain", 6, 4, "left")
	await _frames(3)
	await _press(KEY_E)
	_check(field.status.text.begins_with("大きな岩が宝箱をふさいでいる。"), "調べると手がかり")
	await _press(KEY_ESCAPE)
	await _press(KEY_ESCAPE)
	# 縦スクロール枠に欠けずに全部が見えることを、枠の位置で確かめます。
	var view: Rect2 = field.chrome.menu.get_child(0).get_global_rect()
	_check(Rect2(Vector2.ZERO, Vector2(960, 540)).encloses(view), "メニューの枠が960x540に収まる: %s" % view)
	for control: Control in field.chrome.menu_actions + [field.chrome.key_help]:
		_check(view.encloses(control.get_global_rect()), "メニューの項目が欠けない: %s / %s" % [control.get_global_rect(), view])
	await _press(KEY_ESCAPE)

	await _open_menu_item("とくぎ")
	_check(field.skill_view.visible and field.skill_view.skill_list.has_focus(), "とくぎ画面の一覧に焦点")
	_check(field.chrome.menu_button.disabled, "画面中はメニューボタンが無効")
	var state_before := _state_text()
	var status_before: String = field.status.text
	await _hold(KEY_RIGHT)
	for key: Key in [KEY_F5, KEY_F9, KEY_F6]:
		await _press(key)
	_check(field.session.x == 6 and field.session.y == 4, "背面は移動しない")
	_check(_state_text() == state_before and field.status.text == status_before, "背面の保存と読込は動かない")
	_check(not field.roster_view.visible and field.skill_view.visible, "背面の台帳は開かない")
	await _press(KEY_ESCAPE)
	_check(not field.skill_view.visible and not field.chrome.menu_button.disabled, "Escで閉じる")

	# 範囲外では理由を出して画面に残り、MPは減りません。
	field.session.x = 8
	await _open_menu_item("とくぎ")
	await _choose_skill("m1", "roll")
	_check(field.skill_view.visible and field.skill_view.note.text == "ここでは何も起きない。", "範囲外の文")
	_check(_saved("m1") == null, "範囲外ではMPが減らない")
	await _press(KEY_ESCAPE)

	field.session.x = 6
	await _open_menu_item("とくぎ")
	await _choose_skill("m1", "roll")
	await _frames(3)
	_check(not field.skill_view.visible and field.chrome.dialogue.visible, "動いたら閉じて会話枠に出す")
	field.chrome.dialogue_frame.reveal_all()
	var text: String = field.chrome.dialogue_text.text
	_check(text == "ころがって岩を押しのけた。宝箱が開いた。\n受け取った: 特やくそう 1個", "結果の文: " + text)
	_check(_saved("m1") != null and _items()["items"]["herb_special"] == 1, "MPと道具が保存された")
	_check(_marker(5, 4) == "chest_used", "画面の目印が空の宝箱")
	await _press(KEY_ESCAPE)


# {
#   責務: [_check_reload: 新しいフィールド画面で読み直しても、一度きりの仕掛けが動かないことを検査します]
#   処理: [1: 画面を作り直し、同じセーブで目印と使用を確かめます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_reload() -> void:
	field.queue_free()
	await process_frame
	field = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	_open("rokuta_mountain", 6, 4, "left")
	_check(_marker(5, 4) == "chest_used", "読み直しても空の宝箱")
	var before := _items_text()
	_check(not _service().use_skill("m1", "roll")["matched"], "読み直しても二度動かない")
	_check(_items_text() == before, "所持品は変わらない")


# {
#   責務: [_open: マップを指定の位置と向きで開きます]
#   処理: [1: open_mapを呼び、失敗を記録します]
#   引数: [
#     map_id: マップID（String）
#     x: x座標（int）
#     y: y座標（int）
#     direction: 向き（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _open(map_id: String, x: int, y: int, direction: String) -> void:
	_check(field.open_map(map_id, {"x": x, "y": y, "direction": direction}), "地図を開く " + map_id)


# {
#   責務: [_service: 今の画面の位置で仕掛けを動かす担当を作ります]
#   処理: [1: フィールドと同じ組み立てで作り、指定があれば保存先を差し替えます]
#   引数: [persistence: 差し替える保存先。省略はnull（RefCounted）]
#   戻り値: [result: place_use（RefCounted）]
# }
func _service(persistence: RefCounted = null) -> RefCounted:
	var inventory: RefCounted = field._new_inventory()
	var target: RefCounted = persistence if persistence != null else field.persistence
	var item_use := FieldItemUse.new(field.repository, target, inventory, {})
	item_use.pending_resources = field._pending_resources
	return field._new_place_use(inventory, item_use)


# {
#   責務: [_event: 今のマップのイベントをIDで取り出します]
#   処理: [1: 一致するイベントの参照を返します]
#   引数: [id: イベントID（String）]
#   戻り値: [result: イベント（Dictionary）]
# }
func _event(id: String) -> Dictionary:
	for event: Dictionary in field.session.world["events"]:
		if event.get("id") == id:
			return event
	_check(false, "イベントがある " + id)
	return {}


# {
#   責務: [_marker: 指定のマスの目印の絵の名前を返します]
#   処理: [1: 画面の目印の配列から探します]
#   引数: [
#     x: x座標（int）
#     y: y座標（int）
#   ]
#   戻り値: [result: 絵の名前。無ければ空文字（String）]
# }
func _marker(x: int, y: int) -> String:
	for marker: Dictionary in field.field_markers:
		if marker["x"] == x and marker["y"] == y:
			return marker["sprite"]
	return ""


# {
#   責務: [_profile: 既定の保存フォルダのパスを返します]
#   処理: [1: セーブ領域にdefaultを足します]
#   引数: []
#   戻り値: [result: パス（String）]
# }
func _profile() -> String:
	return OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("default")


# {
#   責務: [_write_items: 所持品ファイルを指定の個数で作り直します]
#   処理: [1: 記録の無い所持品文書を書きます]
#   引数: [items: 道具IDごとの個数（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _write_items(items: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(_profile().path_join("items"))
	var file := FileAccess.open(_profile().path_join("items/items.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"schema_version": 1, "items": items}))
	file.close()


# {
#   責務: [_items_text: 所持品ファイルの文字列を返します]
#   処理: [1: ファイルを読みます]
#   引数: []
#   戻り値: [result: ファイルの中身（String）]
# }
func _items_text() -> String:
	return FileAccess.get_file_as_string(_profile().path_join("items/items.json"))


# {
#   責務: [_items: 所持品文書を返します]
#   処理: [1: 保存済みの所持品を読み込みます]
#   引数: []
#   戻り値: [result: 所持品文書（Dictionary）]
# }
func _items() -> Dictionary:
	return field._new_inventory().load_items()["document"]


# {
#   責務: [_state_text: セーブ状態ファイルの文字列を返します]
#   処理: [1: ファイルを読みます]
#   引数: []
#   戻り値: [result: ファイルの中身（String）]
# }
func _state_text() -> String:
	return FileAccess.get_file_as_string(_profile().path_join("state.json"))


# {
#   責務: [_resources: セーブの現在HP・MPを書き換えます]
#   処理: [1: 本物の保存先で保存し、失敗を記録します]
#   引数: [updates: 個体idから{hp, mp}またはnull（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _resources(updates: Dictionary) -> void:
	_check(field.persistence.save_party_resources(updates)["ok"], "HP・MPを用意する")


# {
#   責務: [_saved: 個体の保存値を返します]
#   処理: [1: セーブ状態のparty_resourcesを読みます]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: {hp, mp}。無ければnull（Variant）]
# }
func _saved(id: String) -> Variant:
	var state: Dictionary = JSON.parse_string(_state_text())
	return state.get("party_resources", {}).get(id)


# {
#   責務: [_open_menu_item: Escでメニューを開き、下キーで指定の項目へ移ってEnterで選びます]
#   処理: [1: キー操作だけで項目を開きます]
#   引数: [label: 項目の表示名（String）]
#   戻り値: [result: なし（void）]
# }
func _open_menu_item(label: String) -> void:
	await _press(KEY_ESCAPE)
	_check(field.chrome.menu.visible, "Escでメニューが開く")
	for _i in field.chrome.menu_actions.size():
		var owner: Control = root.gui_get_focus_owner()
		if owner is Button and owner.text == label:
			break
		await _press(KEY_DOWN)
	await _press(KEY_ENTER)


# {
#   責務: [_select_item: 所持品の一覧で、上下キーで指定の道具を選びます]
#   処理: [1: 先頭から下キーで目的の行へ移ります]
#   引数: [id: 道具ID（String）]
#   戻り値: [result: なし（void）]
# }
func _select_item(id: String) -> void:
	var index: int = field.inventory_view._ids.find(id)
	_check(index >= 0, "一覧にある " + id)
	for _i in index:
		await _press(KEY_DOWN)


# {
#   責務: [_use_selected: 道具を選び、Tabで「使う」へ移ってEnterで押します]
#   処理: [1: 一覧から並べ替え、使うの順にTabで移ります]
#   引数: [id: 道具ID（String）]
#   戻り値: [result: なし（void）]
# }
func _use_selected(id: String) -> void:
	await _select_item(id)
	await _press(KEY_TAB)
	await _press(KEY_TAB)
	_check(field.inventory_view.use_button.has_focus(), "Tabで「使う」に移る")
	await _press(KEY_ENTER)


# {
#   責務: [_choose_skill: とくぎ一覧で仲間と特技の行を下キーで選び、Enterで使います]
#   処理: [1: 目的の行番号まで下キーを押します]
#   引数: [
#     member_id: 個体ID（String）
#     skill_id: 特技ID（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _choose_skill(member_id: String, skill_id: String) -> void:
	var index := -1
	for position in field.skill_view._rows.size():
		var row: Dictionary = field.skill_view._rows[position]
		if row["member_id"] == member_id and row["skill_id"] == skill_id:
			index = position
	_check(index >= 0, "特技の行がある " + skill_id)
	for _i in index:
		await _press(KEY_DOWN)
	await _press(KEY_ENTER)


# {
#   責務: [_frames: 指定の枚数だけ描画を進めます]
#   処理: [1: process_frameを待ちます]
#   引数: [count: 枚数（int）]
#   戻り値: [result: なし（void）]
# }
func _frames(count: int) -> void:
	for _i in count:
		await process_frame


# {
#   責務: [_press: 1つのキーを押して離します]
#   処理: [1: 押下と解放を入力へ送り、処理を待ちます]
#   引数: [code: 物理キーのコード（Key）]
#   戻り値: [result: なし（void）]
# }
func _press(code: Key) -> void:
	Input.parse_input_event(_key(code, true))
	await process_frame
	Input.parse_input_event(_key(code, false))
	await _frames(3)


# {
#   責務: [_hold: 方向キーを数フレーム押し続けます]
#   処理: [1: 押下を送り、数フレーム後に解放します]
#   引数: [code: 物理キーのコード（Key）]
#   戻り値: [result: なし（void）]
# }
func _hold(code: Key) -> void:
	Input.parse_input_event(_key(code, true))
	await _frames(4)
	Input.parse_input_event(_key(code, false))
	await process_frame


# {
#   責務: [_key: 物理キーのイベントを作ります]
#   処理: [1: キーコードと押下の状態を入れます]
#   引数: [
#     code: 物理キーのコード（Key）
#     pressed: 押下ならtrue（bool）
#   ]
#   戻り値: [result: キーイベント（InputEventKey）]
# }
func _key(code: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	return event


# {
#   責務: [_check: 条件を数え、偽なら説明を失敗に記録します]
#   処理: [1: 件数を増やし、失敗を足します]
#   引数: [
#     condition: 検査の条件（bool）
#     label: 説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
