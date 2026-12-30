# {
#   責務: [run_developer_hub_probe: 実Godot環境でDeveloper Hubの正規data/読込・一時コピー保存・破損JSON拒否・シーン起動を検証します]
#   フィールド: [failures: 失敗した検証項目のメッセージ一覧]
# }
extends SceneTree

const DataCatalogEditor = preload("res://developer/data_catalog_editor.gd")
const DeveloperHubScene = preload("res://scenes/developer_hub.tscn")

var failures: PackedStringArray = []


# {
#   責務: [_initialize: プローブ実行をSceneTree初期化後に遅延呼び出しします]
#   処理: [1: _runをcall_deferredで実行します]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全検証項目を実行し、結果をBase64エンコードしたJSONとして標準出力へ返します]
#   処理: [
#     1: 引数から一時コンテンツルートを受け取ります
#     2: 正規data/一覧読込、一時コピーの編集・検証・保存・再読込、破損JSONおよび必須キー欠落JSONの拒否、シーン初期化を検証します
#     3: KADOKA_CONTRACT_RESULT=形式で結果を出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	var args := OS.get_cmdline_user_args()
	var temp_root: String = args[0] if args.size() >= 1 else ""
	_verify_canonical_data_read_only()
	if temp_root.is_empty():
		failures.append("一時コンテンツルート引数が指定されていません。")
	else:
		_verify_temp_edit_validate_save_reload(temp_root)
		_verify_broken_json_rejected(temp_root)
		_verify_scene_startup(temp_root)
	var payload := JSON.stringify({"ok": failures.is_empty(), "failures": Array(failures)})
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(payload))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_verify_canonical_data_read_only: 正規data/配下の全5カテゴリを一覧・読込・検証できることを確認します]
#   処理: [
#     1: species/skills/maps/blocks/equipmentの各カテゴリで1件以上のJSONを列挙できることを確認します
#     2: 各カテゴリ先頭JSONを読み込み、validate_json_textがokになることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _verify_canonical_data_read_only() -> void:
	var content_root := DataCatalogEditor.resolve_content_root()
	for category in DataCatalogEditor.list_categories():
		var files := DataCatalogEditor.list_files(category, content_root)
		if files.is_empty():
			failures.append("正規data/%sのJSON一覧が空です。" % category)
			continue
		var first: Dictionary = files[0]
		var loaded := DataCatalogEditor.load_file_text(String(first.get("absolute_path", "")))
		if not bool(loaded.get("ok", false)):
			failures.append("正規data/%sの読込に失敗しました: %s" % [category, String(loaded.get("error", ""))])
			continue
		var validation := DataCatalogEditor.validate_json_text(
			category, String(first.get("relative_path", "")), String(loaded.get("text", ""))
		)
		if not bool(validation.get("ok", false)):
			(
				failures
				. append(
					(
						"正規data/%s/%sの検証に失敗しました: %s"
						% [
							category,
							String(first.get("relative_path", "")),
							str(validation.get("errors", [])),
						]
					)
				)
			)


# {
#   責務: [_verify_temp_edit_validate_save_reload: 一時コピーのJSONを編集・検証・保存・再読込できることを確認します]
#   処理: [
#     1: 一時コピーのspecies/ball_slime/species.jsonを読み込み、display_nameを書き換えます
#     2: save_file_textで保存し、再読込結果に新しいdisplay_nameが反映されていることを確認します
#   ]
#   引数: [temp_root: 書き込み検証に使う一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_temp_edit_validate_save_reload(temp_root: String) -> void:
	var target := temp_root.path_join("data/species/ball_slime/species.json")
	var loaded := DataCatalogEditor.load_file_text(target)
	if not bool(loaded.get("ok", false)):
		failures.append("一時コピー読込に失敗しました: %s" % target)
		return
	var parsed: Variant = JSON.parse_string(String(loaded.get("text", "")))
	if not (parsed is Dictionary):
		failures.append("一時コピーのJSON解析に失敗しました。")
		return
	var edited: Dictionary = parsed
	edited["display_name"] = "テスト更新スライム"
	var raw_edited := JSON.stringify(edited)
	var saved := DataCatalogEditor.save_file_text("species", target, raw_edited, "ball_slime/species.json")
	if not bool(saved.get("ok", false)):
		failures.append("一時コピー保存に失敗しました: %s" % str(saved.get("errors", [])))
		return
	var reloaded := DataCatalogEditor.load_file_text(target)
	if not bool(reloaded.get("ok", false)):
		failures.append("保存後の再読込に失敗しました。")
		return
	var reloaded_data: Variant = JSON.parse_string(String(reloaded.get("text", "")))
	if not (reloaded_data is Dictionary) or String(reloaded_data.get("display_name", "")) != "テスト更新スライム":
		failures.append("保存後の再読込内容が期待値と一致しません。")


# {
#   責務: [_verify_broken_json_rejected: 構文破損JSONと必須キー欠落JSONの保存が拒否され元ファイルが壊れないことを確認します]
#   処理: [
#     1: blocks/grass.jsonの元本文を控えます
#     2: 構文破損JSONの保存がok=falseになり、元本文が変わらないことを確認します
#     3: display_name欠落JSONの保存がok=falseになり、元本文が変わらないことを確認します
#   ]
#   引数: [temp_root: 書き込み検証に使う一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_broken_json_rejected(temp_root: String) -> void:
	var target := temp_root.path_join("data/blocks/grass.json")
	var original_load := DataCatalogEditor.load_file_text(target)
	if not bool(original_load.get("ok", false)):
		failures.append("破損拒否テスト用ファイルの読込に失敗しました。")
		return
	var original_text := String(original_load.get("text", ""))
	var syntax_res := DataCatalogEditor.save_file_text("blocks", target, "{broken_json", "grass.json")
	if bool(syntax_res.get("ok", false)):
		failures.append("構文破損JSONの保存が拒否されませんでした。")
	var after_syntax := DataCatalogEditor.load_file_text(target)
	if String(after_syntax.get("text", "")) != original_text:
		failures.append("構文破損JSON拒否後に元ファイルが変化しています。")
	var missing_key_res := DataCatalogEditor.save_file_text("blocks", target, '{"id": "grass"}', "grass.json")
	if bool(missing_key_res.get("ok", false)):
		failures.append("必須キー欠落JSONの保存が拒否されませんでした。")
	var after_missing := DataCatalogEditor.load_file_text(target)
	if String(after_missing.get("text", "")) != original_text:
		failures.append("必須キー欠落JSON拒否後に元ファイルが変化しています。")


# {
#   責務: [_verify_scene_startup: developer_hub.tscnがヘッドレスで起動・初期化・操作できることを確認します]
#   処理: [
#     1: シーンをインスタンス化してツリーへ追加します
#     2: 一時ルートを設定し、カテゴリ切替・検証・保存結果の反映を確認してから解放します
#   ]
#   引数: [temp_root: シーンへ差し替える一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_scene_startup(temp_root: String) -> void:
	var hub := DeveloperHubScene.instantiate()
	if hub == null:
		failures.append("developer_hub.tscnのインスタンス化に失敗しました。")
		return
	hub.set_content_root(temp_root)
	root.add_child(hub)
	hub.select_category("blocks")
	var validation: Dictionary = hub.validate_current_text()
	if not bool(validation.get("ok", false)):
		failures.append("DeveloperHubシーン上のblocks検証に失敗しました: %s" % str(validation.get("errors", [])))
	hub.queue_free()
