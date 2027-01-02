# {
#   責務: [run_map_editor_probe: 実Godot環境でマップエディタの正規data/maps読込・一時コピー編集と保存・Undo/Redo・place_use追加・Lvレンジ検証・シーン起動を検証します]
#   フィールド: [failures: 失敗した検証項目のメッセージ一覧]
# }
extends SceneTree

const MapEditorModel = preload("res://developer/map_editor_model.gd")
const MapEditorScene = preload("res://scenes/map_editor.tscn")

var failures: PackedStringArray = []


# {
#   責務: [_initialize: SceneTree初期化後にプローブ実行を遅延起動します]
#   処理: [1: _runをcall_deferredで実行します]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全検証項目を実行し、結果をBase64 JSONとして標準出力へ出力して終了します]
#   処理: [
#     1: コマンドライン引数から一時コンテンツルートを受け取ります
#     2: 正規data/maps読込、一時コピー編集/保存/再読込、不正入力拒否、シーン起動を検証します
#     3: KADOKA_CONTRACT_RESULT=形式で結果を出力してquitします
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(1024, 640)
	var args := OS.get_cmdline_user_args()
	var temp_root: String = args[0] if args.size() >= 1 else ""
	_verify_canonical_maps_read_only()
	if temp_root.is_empty():
		failures.append("一時コンテンツルート引数が指定されていません。")
	else:
		_verify_edit_undo_redo_save_reload(temp_root)
		_verify_invalid_inputs_rejected(temp_root)
		_verify_scene_startup(temp_root)
	var payload := JSON.stringify({"ok": failures.is_empty(), "failures": Array(failures)})
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(payload))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_verify_canonical_maps_read_only: 正規data/maps配下の全マップを読み込み・検証できることを確認します]
#   処理: [1: list_mapsで全マップを列挙し、それぞれload_mapしてokであることを確認します]
#   引数: []
#   戻り値: [result: なし]
# }
func _verify_canonical_maps_read_only() -> void:
	var content_root := MapEditorModel.resolve_content_root()
	var maps := MapEditorModel.list_maps(content_root)
	if maps.is_empty():
		failures.append("正規data/mapsのマップ一覧が空です。")
		return
	var model := MapEditorModel.new()
	for entry in maps:
		var path := String(entry.get("absolute_path", ""))
		var loaded := model.load_map(path)
		if not bool(loaded.get("ok", false)):
			failures.append("正規マップ %s の読込・検証に失敗しました: %s" % [String(entry.get("map_id", "")), str(loaded.get("errors", []))])


# {
#   責務: [_verify_edit_undo_redo_save_reload: 一時コピーでタイル塗装・Undo/Redo・place_use追加・未知キー保持・Lvレンジ編集・保存・再読込一致を確認します]
#   処理: [
#     1: fresh_forestを一時ルートから読み込みます
#     2: タイル編集後にUndoで戻りRedoで再適用されることを確認します
#     3: place_useイベント追加と既存イベント更新（未知キー保持）を行います
#     4: 野生出現Lvレンジとpop_rate/ai_weightsを編集して保存・再読込し一致を確認します
#   ]
#   引数: [temp_root: 書き込み検証用の一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_edit_undo_redo_save_reload(temp_root: String) -> void:
	var model := MapEditorModel.new()
	var load_res := model.load_map_by_id("fresh_forest", temp_root)
	if not bool(load_res.get("ok", false)):
		failures.append("一時マップ読込に失敗しました: %s" % str(load_res.get("errors", [])))
		return
	var orig_tile := model.get_tile(1, 1)
	var paint_tile := "water" if orig_tile != "water" else "path"
	var set_res := model.set_tile(1, 1, paint_tile)
	if not bool(set_res.get("ok", false)) or model.get_tile(1, 1) != paint_tile:
		failures.append("タイル塗装に失敗しました。")
		return
	var undo_res := model.undo()
	if not bool(undo_res.get("ok", false)) or model.get_tile(1, 1) != orig_tile:
		failures.append("Undoでタイルが元に戻りませんでした。")
		return
	var redo_res := model.redo()
	if not bool(redo_res.get("ok", false)) or model.get_tile(1, 1) != paint_tile:
		failures.append("Redoでタイルが再適用されませんでした。")
		return

	# 既存イベントへ未知キーを持たせて更新し、保持されることを確認
	var events := model.get_events()
	if events.is_empty():
		failures.append("fresh_forestのeventsが空です。")
		return
	var upd_unknown := model.update_event(0, {"custom_meta_key": "keep_me", "text": "更新済み案内"})
	if not bool(upd_unknown.get("ok", false)):
		failures.append("イベント更新に失敗しました: %s" % String(upd_unknown.get("error", "")))
		return
	var upd_text_only := model.update_event(0, {"text": "再更新済み案内"})
	if not bool(upd_text_only.get("ok", false)):
		failures.append("イベント再更新に失敗しました。")
		return
	if String(model.get_events()[0].get("custom_meta_key", "")) != "keep_me":
		failures.append("イベント更新時に未知キーが保持されませんでした。")
		return

	# #189 place_use イベントの追加
	var place_event := {
		"id": "probe_place_use",
		"type": "place_use",
		"x": 5,
		"y": 5,
		"activation": "interact",
		"text": "道具で仕掛けを動かした。",
		"requires_tool": "rope",
	}
	var add_ev_res := model.add_event(place_event)
	if not bool(add_ev_res.get("ok", false)):
		failures.append("place_useイベント追加に失敗しました: %s" % String(add_ev_res.get("error", "")))
		return

	# #180 出現Lvレンジ・pop_rate・AI重みの編集
	var spawns := model.get_spawns()
	if spawns.is_empty():
		failures.append("fresh_forestのspawnsが空です。")
		return
	var lv_res := model.set_spawn_level_range(0, 8, 14)
	if not bool(lv_res.get("ok", false)):
		failures.append("出現Lvレンジ編集に失敗しました: %s" % String(lv_res.get("error", "")))
		return
	var pop_res := model.set_spawn_pop_rate(0, 1.5)
	if not bool(pop_res.get("ok", false)):
		failures.append("出現pop_rate編集に失敗しました: %s" % String(pop_res.get("error", "")))
		return
	var ai_res := model.set_spawn_ai_weights(0, {"aggressive": 0.7, "wander": 0.3})
	if not bool(ai_res.get("ok", false)):
		failures.append("出現ai_weights編集に失敗しました: %s" % String(ai_res.get("error", "")))
		return
	var map_pop_res := model.set_map_pop_rate(1.25)
	if not bool(map_pop_res.get("ok", false)):
		failures.append("マップpop_rate編集に失敗しました: %s" % String(map_pop_res.get("error", "")))
		return

	var save_res := model.save_map()
	if not bool(save_res.get("ok", false)):
		failures.append("一時マップ保存に失敗しました: %s" % str(save_res.get("errors", [])))
		return

	var reloaded := MapEditorModel.new()
	var reload_res := reloaded.load_map_by_id("fresh_forest", temp_root)
	if not bool(reload_res.get("ok", false)):
		failures.append("保存後の再読込に失敗しました: %s" % str(reload_res.get("errors", [])))
		return
	if reloaded.get_tile(1, 1) != paint_tile:
		failures.append("保存・再読込後のタイルが一致しません。")
	var found_place_use := false
	for ev in reloaded.get_events():
		if String(ev.get("id", "")) == "probe_place_use" and String(ev.get("type", "")) == "place_use":
			found_place_use = String(ev.get("requires_tool", "")) == "rope"
	if not found_place_use:
		failures.append("保存・再読込後にplace_useイベントが保持されていません。")
	var sp0: Dictionary = reloaded.get_spawns()[0]
	if int(sp0.get("min_level", -1)) != 8 or int(sp0.get("max_level", -1)) != 14:
		failures.append("保存・再読込後の出現Lvレンジが一致しません。")
	if float(sp0.get("pop_rate", -1.0)) != 1.5:
		failures.append("保存・再読込後の出現pop_rateが一致しません。")
	if String(reloaded.get_events()[0].get("custom_meta_key", "")) != "keep_me":
		failures.append("保存・再読込後に未知キーが保持されていません。")


# {
#   責務: [_verify_invalid_inputs_rejected: 不正Lvレンジ・範囲外タイル・破損JSON上書きが安全に拒否されることを確認します]
#   処理: [
#     1: 範囲外タイル編集がok=falseになることを確認します
#     2: min_level > max_levelおよびmin_level <= 0が拒否されることを確認します
#     3: 破損JSONのsave_raw_json_guardedが拒否され元ファイルが壊れないことを確認します
#   ]
#   引数: [temp_root: 書き込み検証用の一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_invalid_inputs_rejected(temp_root: String) -> void:
	var model := MapEditorModel.new()
	var loaded := model.load_map_by_id("fresh_forest", temp_root)
	if not bool(loaded.get("ok", false)):
		failures.append("不正入力検証用マップの読込に失敗しました。")
		return
	var oob_res := model.set_tile(-1, 0, "grass")
	if bool(oob_res.get("ok", false)):
		failures.append("負座標タイル編集が拒否されませんでした。")
	var oob_res2 := model.set_tile(model.get_width(), model.get_height(), "grass")
	if bool(oob_res2.get("ok", false)):
		failures.append("上限外座標タイル編集が拒否されませんでした。")
	var bad_lv := model.set_spawn_level_range(0, 15, 5)
	if bool(bad_lv.get("ok", false)):
		failures.append("min_level > max_level が拒否されませんでした。")
	var zero_lv := model.set_spawn_level_range(0, 0, 5)
	if bool(zero_lv.get("ok", false)):
		failures.append("min_level == 0 が拒否されませんでした。")
	var bad_pop := model.set_spawn_pop_rate(0, -0.5)
	if bool(bad_pop.get("ok", false)):
		failures.append("負のpop_rateが拒否されませんでした。")
	var target_path := model.get_map_path()
	var before_file := FileAccess.open(target_path, FileAccess.READ)
	var before_text := before_file.get_as_text() if before_file != null else ""
	if before_file != null:
		before_file.close()
	var broken_save := MapEditorModel.save_raw_json_guarded(target_path, "{broken_map_json")
	if bool(broken_save.get("ok", false)):
		failures.append("破損JSONの上書き保存が拒否されませんでした。")
	var after_file := FileAccess.open(target_path, FileAccess.READ)
	var after_text := after_file.get_as_text() if after_file != null else ""
	if after_file != null:
		after_file.close()
	if before_text != after_text:
		failures.append("破損JSON拒否後に元map.jsonが変化しています。")


# {
#   責務: [_verify_scene_startup: map_editor.tscnがヘッドレス環境で起動・初期化・マップ読込・検証できることを確認します]
#   処理: [
#     1: シーンをインスタンス化し、一時ルートを設定してツリーへ追加します
#     2: fresh_forestを選択しvalidate_currentがokになることを確認してから解放します
#   ]
#   引数: [temp_root: 検証用の一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_scene_startup(temp_root: String) -> void:
	var editor := MapEditorScene.instantiate()
	if editor == null:
		failures.append("map_editor.tscnのインスタンス化に失敗しました。")
		return
	editor.set_content_root(temp_root)
	root.add_child(editor)
	var selected: bool = editor.select_map_by_id("fresh_forest")
	if not selected:
		failures.append("map_editor.tscnでfresh_forestを選択できませんでした。")
	var val_res: Dictionary = editor.validate_current()
	if not bool(val_res.get("ok", false)):
		failures.append("map_editor.tscnの検証に失敗しました: %s" % str(val_res.get("errors", [])))
	editor.queue_free()
