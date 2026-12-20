# {
#   責務: [run_inn_heal_probe: 実Godotのフィールドで宿屋イベントを処理し、味方のHP・MPが全快になって保存・再戦へ反映されることを確認します]
#   フィールド: []
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"


# {
#   責務: [_initialize: 保存済みの減ったHPを持つフィールドで宿屋イベントを二回使い、各時点の保存内容・表示・再戦開始時の味方の状態を出力します]
#   処理: [
#     1: greenwoodを開き、宿屋イベントの定義と使用前の保存内容を記録します
#     2: 宿屋イベントを処理し、表示文・保存内容・所有個体一覧の写しを記録します
#     3: 保存を読み直した状態で野生戦闘を開始し、味方の開始時のHP・MPを記録します
#     4: もう一度宿屋イベントを処理し、何度でも使えることの表示文を記録します
#     5: 結果をbase64のJSONで出力し、終了コード0で終了します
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
	var inn := {}
	for event: Dictionary in field.session.world.get("events", []):
		if event.get("type") == "inn":
			inn = event
	result["inn"] = inn
	result["saved_before"] = _saved_state(field)
	field._handle_event(inn)
	result["status_first"] = field.status.text
	result["saved_after"] = _saved_state(field)
	result["snapshot_after"] = field.owned_snapshot.get("party_resources", {})
	result["opened"] = field.start_wild_battle(0.0, 0.0)
	result["battle_start"] = _allies(field)
	field._handle_event(inn)
	result["status_second"] = field.status.text
	print("KADOKA_INN_HEAL_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)


# {
#   責務: [_allies: 開いている戦闘の味方の現在HP・MPと最大値を、個体idごとに返します]
#   処理: [1: 戦闘Sessionのsnapshotから味方の資源だけを取り出します]
#   引数: [field: 戦闘シーンを開いているフィールド]
#   戻り値: [result: 個体idからhp・mp・max_hp・max_mpへの辞書（Dictionary）]
# }
func _allies(field: Control) -> Dictionary:
	var allies := {}
	if field.battle_scene == null:
		return allies
	for member: Dictionary in field.battle_scene._session.snapshot()["teams"]["allies"]:
		allies[member["identity"]["id"]] = {
			"hp": member["hp"], "mp": member["mp"], "max_hp": member["stats"]["hp"], "max_mp": member["stats"]["mp"]
		}
	return allies


# {
#   責務: [_saved_state: ディスク上のセーブ（state.json）の内容を読み直して返します]
#   処理: [1: 保存済みの読込経路で現在のセーブを読み、値を返します]
#   引数: [field: 保存先を持つフィールド]
#   戻り値: [result: セーブ状態（Dictionary）。読めなければ空]
# }
func _saved_state(field: Control) -> Dictionary:
	var loaded: Dictionary = field.persistence.load_position()
	return loaded.get("value", {}) if loaded["ok"] else {}
