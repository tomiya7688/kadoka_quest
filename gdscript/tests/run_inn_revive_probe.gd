# {
#   責務: [run_inn_revive_probe: 全員が戦闘不能なら野生戦が起こらず、宿屋で休むと全快で出られることを実Godotのフィールドで確認します]
#   フィールド: []
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"


# {
#   責務: [_initialize: 全員がHP0のセーブで遭遇を試み、宿屋を使ってからもう一度遭遇させて、各時点の内容を出力します]
#   処理: [
#     1: 遭遇が起きないこと、案内の文、戦闘画面の有無、保存内容を記録します
#     2: 宿屋イベントを処理してから野生戦を開始し、味方の開始時のHP・MPを記録します
#     3: 結果をbase64のJSONで出力し、終了コード0で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var result := {}
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("greenwood")
	result["opened_down"] = field.start_wild_battle(0.0, 0.0)
	result["no_scene"] = field.battle_scene == null
	result["status_down"] = field.status.text
	var loaded: Dictionary = field.persistence.load_position()
	result["saved_down"] = loaded.get("value", {}) if loaded["ok"] else {}
	for event: Dictionary in field.session.world.get("events", []):
		if event.get("type") == "inn":
			field._handle_event(event)
	result["opened_after"] = field.start_wild_battle(0.0, 0.0)
	var allies := {}
	if field.battle_scene != null:
		for member: Dictionary in field.battle_scene._session.snapshot()["teams"]["allies"]:
			allies[member["identity"]["id"]] = {
				"hp": member["hp"], "mp": member["mp"], "max_hp": member["stats"]["hp"], "max_mp": member["stats"]["mp"]
			}
	result["battle_start"] = allies
	print("KADOKA_INN_REVIVE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)
