# {
#   責務: [run_fixed_mob_battle_probe: 実フィールド画面で、戦闘になる固定モブとの戦闘の開始から勝利後の消滅までを確認します]
#   フィールド: []
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"


# {
#   責務: [_initialize: 固定モブに話しかけて戦闘を始め、勝利して戻るまでの観測結果を出力します]
#   処理: [
#     1: フィールド画面を作り、強い味方1体のパーティと住処の入口 (9,7) 右向きで入ります
#     2: 正面の固定モブに調べる操作を行い、戦闘の要求・文言・戦闘画面の敵を控えます
#     3: こうげきを押し続けて決着させ、Enterで戻る操作を行い、残った固定モブと消滅の記録を控えます
#   ]
#   引数: []
#   戻り値: [result: なし（void）。結果は1行のbase64 JSONで出力します]
# }
func _initialize() -> void:
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.set_process(false)
	# 短い戦闘で勝てるよう、レベルの高い味方を1体だけ用意します。
	var ally := {
		"monster":
		{
			"id": "a1",
			"species_id": "slime",
			"name": "a1",
			"schema_version": 1,
			"level": 50,
			"experience": 0,
			"plus_choices": [],
			"equipment_id": null
		},
		"ai": {"schema_version": 1}
	}
	field.owned_snapshot = {"records": {}, "party": [{"id": "a1", "record": ally}], "warnings": [], "party_resources": {}}
	var scene := {}
	scene["opened"] = field.open_map("ghost_home", {"x": 9, "y": 7, "direction": "right"})
	scene["mobs_before"] = _ids(field)
	var talk: Dictionary = field.session.interact()
	scene["talk_kind"] = str(talk.get("kind", ""))
	scene["talk_species"] = str(talk.get("species_id", ""))
	scene["talk_level"] = int(talk.get("level", 0))
	field._handle_interaction(talk)
	await process_frame
	scene["status_after_talk"] = field.status.text
	scene["battle_open"] = field.battle_scene != null
	scene["mobs_during_battle"] = _ids(field)
	if field.battle_scene != null:
		var snapshot: Dictionary = field.battle_scene._session.snapshot()
		scene["enemy_species"] = str(snapshot["teams"]["enemies"][0]["identity"]["species_id"])
		var battle: Control = field.battle_scene
		var presses := 0
		while not battle.view.command_buttons.is_empty() and presses < 200:
			(battle.view.command_buttons[0] as Button).pressed.emit()
			await process_frame
			await process_frame
			presses += 1
		scene["finished"] = (battle.view.command_buttons.is_empty() and battle.view.return_button != null)
		scene["mobs_before_return"] = _ids(field)
		_send_key(field, KEY_ENTER, false)
		await process_frame
		await process_frame
		scene["closed"] = field.battle_scene == null
		scene["mobs_after_return"] = _ids(field)
		scene["despawned"] = field.session.despawned_fixed_mobs.duplicate()
		scene["status_after_return"] = field.status.text
	print("KADOKA_FIXED_MOB_BATTLE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(scene)))
	quit(0)


# {
#   責務: [_ids: セッションに残っている固定モブの個体IDを並べます]
#   処理: [1: 固定モブの一覧の順に個体IDを集めます]
#   引数: [field: フィールド画面（Control）]
#   戻り値: [result: 個体IDの並び（Array）]
# }
func _ids(field: Control) -> Array:
	var ids: Array = []
	for npc: Dictionary in field.session.fixed_mobs.npcs:
		ids.append(str(npc.get("id", "")))
	return ids


# {
#   責務: [_send_key: 検査用のキーを押下と離しの順で、フィールドのビューポートへ実際に送ります]
#   処理: [
#     1: 押下と離しのInputEventKeyを作ります
#     2: それぞれをpush_inputでビューポートへ送ります
#   ]
#   引数: [
#     field: 入力を受けるフィールド（Control）
#     keycode: 送るキー（Key）
#     shift: Shiftを押した状態で送るか（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _send_key(field: Control, keycode: Key, shift: bool) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = keycode
		event.keycode = keycode
		event.pressed = pressed
		event.shift_pressed = shift
		field.get_viewport().push_input(event)
