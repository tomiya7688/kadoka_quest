# {
#   責務: [run_wild_encounter_probe: 野生遭遇の純粋契約の結果と、フィールドからの戦闘シーン起動・復帰を実Godotで確認します]
#   フィールド: []
# }
extends SceneTree

const WildEncounter = preload("res://engine/wild_encounter.gd")
const FIELD_SCENE := "res://scenes/field.tscn"


# {
#   責務: [_initialize: 契約の判定結果を出力し、フィールドの遭遇から戦闘シーンの起動と復帰までを確認します]
#   処理: [
#     1: 引数のJSONにある抽選・レベルの事例を契約で計算します
#     2: フィールドへ検証用パーティを与えて遭遇を起こし、戦闘シーンが開くことを確認します
#     3: 戦闘の決着シグナルでフィールドへ戻ることを確認し、結果をbase64のJSONで出力します
#   ]
#   引数: []
#   戻り値: [result: なし（void）。失敗時は結果に理由を含めます]
# }
func _initialize() -> void:
	var request: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])
	)
	var result := {"picks": [], "levels": [], "metal": []}
	for roll: float in request["pick_rolls"]:
		var picked: Dictionary = WildEncounter.pick(request["spawns"], roll)
		result["picks"].append(picked["spawn"]["species_id"] if picked["ok"] else picked["reason"])
	for item: Dictionary in request["level_cases"]:
		var leveled: Dictionary = WildEncounter.level_for(
			item["spawn"], item.get("party", []), item["context"], item["roll"]
		)
		result["levels"].append(leveled.get("level", leveled.get("reason")))
	for party: Array in request["metal_parties"]:
		result["metal"].append(WildEncounter.metal_area_level_range(party))
	result["rejects"] = [
		WildEncounter.pick([], 0.5).get("reason"),
		WildEncounter.pick([{"species_id": "slime", "weight": 0}], 0.5).get("reason"),
		WildEncounter.pick([{"species_id": "slime", "min_level": 9, "max_level": 3}], 0.5).get(
			"reason"
		),
		WildEncounter.pick(request["spawns"], 1.0).get("reason"),
	]
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	var scene := {
		"opened": false,
		"closed": false,
		"enemy_species": "",
		"blocked_while_open": false,
		"blocked_by_menu": false,
		"party_cap": 0
	}
	field.open_map("fresh_forest")
	var ally := {
		"monster":
		{
			"id": "a1",
			"species_id": "slime",
			"name": "a1",
			"schema_version": 1,
			"level": 5,
			"plus_choices": [],
			"equipment_id": null
		},
		"ai": {"schema_version": 1},
	}
	var party: Array = []
	for index in range(5):
		var member: Dictionary = ally.duplicate(true)
		member["monster"]["id"] = "a%d" % (index + 1)
		party.append({"id": member["monster"]["id"], "record": member})
	field.owned_snapshot = {"records": {}, "party": party, "warnings": []}
	field.chrome.menu.visible = true
	scene["blocked_by_menu"] = not field.start_wild_battle(0.0, 0.0) and field.battle_scene == null
	field.chrome.menu.visible = false
	scene["opened"] = field.start_wild_battle(0.0, 0.0) and field.battle_scene != null
	if scene["opened"]:
		var snapshot: Dictionary = field.battle_scene._session.snapshot()
		scene["enemy_species"] = str(snapshot["teams"]["enemies"][0]["identity"]["species_id"])
		scene["party_cap"] = snapshot["teams"]["allies"].size()
		scene["blocked_while_open"] = not field.start_wild_battle(0.0, 0.0)
		var battle: Control = field.battle_scene
		scene["status_before_finish"] = field.status.text
		# こうげきを押し、決着まで進めます。上限で打ち切った場合は決着扱いにしません。
		var presses := 0
		while not battle.view.command_buttons.is_empty() and presses < 200:
			(battle.view.command_buttons[0] as Button).pressed.emit()
			await process_frame
			await process_frame
			presses += 1
		scene["finished"] = (
			battle.view.command_buttons.is_empty() and battle.view.return_button != null
		)
		scene["open_after_finish"] = field.battle_scene == battle
		scene["blocked_after_finish"] = not field.start_wild_battle(0.0, 0.0)
		# 決着後の戦闘画面が残る間は、Escapeでもフィールドのメニューを開けないことを確認します。
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.physical_keycode = KEY_ESCAPE
		escape.pressed = true
		field.get_viewport().push_input(escape)
		await process_frame
		scene["menu_blocked_while_open"] = not field.chrome.menu.visible
		# Tab、Shift+Tab、上下左右を実際に送っても、フォーカスは戻るボタンに留まる必要があります。
		var focus_kept := true
		for key: Array in [
			[KEY_TAB, false],
			[KEY_TAB, true],
			[KEY_DOWN, false],
			[KEY_UP, false],
			[KEY_LEFT, false],
			[KEY_RIGHT, false]
		]:
			_send_key(field, key[0], key[1])
			await process_frame
			focus_kept = (
				focus_kept
				and field.get_viewport().gui_get_focus_owner() == battle.view.return_button
			)
		scene["focus_kept_by_keys"] = focus_kept
		# Enterで戻るボタンを押し、戦闘画面を閉じます。背面のメニューは開いてはいけません。
		_send_key(field, KEY_ENTER, false)
		await process_frame
		await process_frame
		scene["closed"] = field.battle_scene == null
		scene["menu_visible_after_enter"] = field.chrome.menu.visible
		scene["status_after_return"] = field.status.text
	print(
		(
			"KADOKA_WILD_ENCOUNTER_RESULT="
			+ Marshalls.utf8_to_base64(JSON.stringify({"contract": result, "scene": scene}))
		)
	)
	quit(0)


# {
#   責務: [_send_key: 検査用のキーを押下と離しの順で、フィールドのビューポートへ実際に送ります]
#   処理: [
#     1: 押下と離しのInputEventKeyを作ります
#     2: それぞれをpush_inputでビューポートへ送ります
#   ]
#   引数: [
#     field: 入力を受けるフィールド
#     keycode: 送るキー
#     shift: Shiftを押した状態で送るか
#   ]
#   戻り値: [result: なし]
# }
func _send_key(field: Control, keycode: Key, shift: bool) -> void:
	# 押下だけでは Button が発火しないため、離しも送ります。
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.shift_pressed = shift
		event.pressed = pressed
		field.get_viewport().push_input(event)
