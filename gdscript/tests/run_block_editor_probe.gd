# {
#   責務: [run_block_editor_probe: 実Godot環境でブロックエディタの正規data/読込・作成・編集・保存・不正拒否・未知キー保持・シーン起動を検証します]
#   フィールド: [failures: 失敗した検証項目のメッセージ一覧]
# }
extends SceneTree

const BlockEditorModel = preload("res://developer/block_editor_model.gd")
const BlockEditorScene = preload("res://scenes/block_editor.tscn")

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
#   責務: [_run: 全検証項目を実行し、結果をBase64エンコードしたJSONとして標準出力へ出力します]
#   処理: [
#     1: 引数から一時コンテンツルートを受け取ります
#     2: 正規data/blocks読込、一時コピーのCRUDと未知キー保持、不正入力・破損JSON保護、シーン起動、保存先と衝突、型が壊れたJSONの表示を検証します
#     3: KADOKA_CONTRACT_RESULT=形式で結果を出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	var args := OS.get_cmdline_user_args()
	var temp_root: String = args[0] if args.size() >= 1 else ""
	_verify_canonical_blocks_read_only()
	if temp_root.is_empty():
		failures.append("一時コンテンツルート引数が指定されていません。")
	else:
		_verify_temp_crud_and_unknown_keys(temp_root)
		_verify_invalid_inputs_and_corrupt_protection(temp_root)
		_verify_scene_startup(temp_root)
		# 他の検証用ファイルに影響されないよう、専用の空ルートで画面操作を検証します
		_verify_save_destination_and_conflicts(temp_root.path_join("save_case"))
		_verify_broken_types_display(temp_root.path_join("broken_case"))
	var payload := JSON.stringify({"ok": failures.is_empty(), "failures": Array(failures)})
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(payload))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_verify_canonical_blocks_read_only: 正規data/blocks配下の全JSONを読み込み・検証できることを確認します]
#   処理: [
#     1: BlockEditorModel.list_blocksで全件を取得し1件以上あることを確認します
#     2: 全エントリのvalidがtrueであることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _verify_canonical_blocks_read_only() -> void:
	var content_root := BlockEditorModel.resolve_content_root()
	var blocks := BlockEditorModel.list_blocks(content_root)
	if blocks.is_empty():
		failures.append("正規data/blocksの一覧が空です。")
		return
	for entry in blocks:
		if not bool(entry.get("valid", false)):
			failures.append("正規ブロックの検証に失敗しました (%s): %s" % [String(entry.get("file_name", "")), String(entry.get("error", ""))])


# {
#   責務: [_verify_temp_crud_and_unknown_keys: 一時コピーで新規作成・編集・未知キー保持・保存・再読込の一致を検証します]
#   処理: [
#     1: 新規ブロックcrystal_floorを作成・保存し再読込で一致を確認します
#     2: 未知キーを付与した辞書へフォーム更新相当のマージを行い、保存・再読込後に未知キーが保持されていることを確認します
#     3: appearance.type=pathでの保存・再読込も確認します
#   ]
#   引数: [temp_root: 書き込み検証用の一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_temp_crud_and_unknown_keys(temp_root: String) -> void:
	var created := BlockEditorModel.create_and_save_block("crystal_floor", "水晶の床", temp_root)
	if not bool(created.get("ok", false)):
		failures.append("新規ブロック作成に失敗しました: %s" % str(created.get("errors", [])))
		return
	var loaded := BlockEditorModel.load_block_by_id("crystal_floor", temp_root)
	if not bool(loaded.get("ok", false)):
		failures.append("新規作成ブロックの再読込に失敗しました: %s" % String(loaded.get("error", "")))
		return
	var base: Dictionary = loaded.get("data", {})
	base["custom_meta"] = {"note": "keep_me", "tier": 2}
	var edited := (
		BlockEditorModel
		. merge_block_fields(
			base,
			{
				"display_name": "輝く水晶の床",
				"player_walkable": true,
				"enemy_spawnable": true,
				"enemy_walkable": false,
				"appearance": {"type": "color", "value": "#3399FF"},
			}
		)
	)
	var saved := BlockEditorModel.save_block(edited, temp_root)
	if not bool(saved.get("ok", false)):
		failures.append("編集ブロック保存に失敗しました: %s" % str(saved.get("errors", [])))
		return
	var reloaded := BlockEditorModel.load_block_by_id("crystal_floor", temp_root)
	var rdata: Dictionary = reloaded.get("data", {})
	if String(rdata.get("display_name", "")) != "輝く水晶の床":
		failures.append("再読込後のdisplay_nameが一致しません。")
	if bool(rdata.get("enemy_spawnable", false)) != true or bool(rdata.get("enemy_walkable", true)) != false:
		failures.append("再読込後の通行・出現フラグが一致しません。")
	var app: Dictionary = rdata.get("appearance", {})
	if String(app.get("type", "")) != "color" or String(app.get("value", "")) != "#3399FF":
		failures.append("再読込後のappearance(color)が一致しません。")
	if not rdata.has("custom_meta") or String((rdata["custom_meta"] as Dictionary).get("note", "")) != "keep_me":
		failures.append("未知キーcustom_metaが保存後に保持されていません。")

	var path_edited := BlockEditorModel.merge_block_fields(
		rdata, {"appearance": {"type": "path", "value": "appearance/blocks/crystal_floor.png"}}
	)
	var path_saved := BlockEditorModel.save_block(path_edited, temp_root)
	if not bool(path_saved.get("ok", false)):
		failures.append("画像パス形式ブロック保存に失敗しました: %s" % str(path_saved.get("errors", [])))


# {
#   責務: [_verify_invalid_inputs_and_corrupt_protection: 不正値拒否と破損JSONの上書き拒否を確認します]
#   処理: [
#     1: 不正ID・空表示名・不正Hexカラー・トラバーサル画像パス・非boolフラグが拒否されることを確認します
#     2: 破損JSONファイルを作成し、同IDへの保存が拒否され元内容が変化しないことを確認します
#   ]
#   引数: [temp_root: 書き込み検証用の一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_invalid_inputs_and_corrupt_protection(temp_root: String) -> void:
	var bad_id := BlockEditorModel.create_default_block("../evil", "不正ID")
	if bool(BlockEditorModel.validate_block(bad_id).get("ok", false)):
		failures.append("不正IDが検証を通過しました。")
	var bad_name := BlockEditorModel.create_default_block("ok_id", "   ")
	bad_name["display_name"] = ""
	if bool(BlockEditorModel.validate_block(bad_name).get("ok", false)):
		failures.append("空display_nameが検証を通過しました。")
	var bad_color := BlockEditorModel.create_default_block("ok_color", "色テスト")
	bad_color["appearance"] = {"type": "color", "value": "not-a-color"}
	if bool(BlockEditorModel.validate_block(bad_color).get("ok", false)):
		failures.append("不正Hexカラーが検証を通過しました。")
	var bad_path := BlockEditorModel.create_default_block("ok_path", "パスタテスト")
	bad_path["appearance"] = {"type": "path", "value": "../secret.png"}
	if bool(BlockEditorModel.validate_block(bad_path).get("ok", false)):
		failures.append("パストラバーサル画像パスが検証を通過しました。")
	var bad_flag := BlockEditorModel.create_default_block("ok_flag", "フラグテスト")
	bad_flag["player_walkable"] = "yes"
	if bool(BlockEditorModel.validate_block(bad_flag).get("ok", false)):
		failures.append("非boolフラグが検証を通過しました。")

	var corrupt_path := BlockEditorModel.resolve_blocks_dir(temp_root).path_join("corrupt_block.json")
	var corrupt_content := "{not valid json"
	var f := FileAccess.open(corrupt_path, FileAccess.WRITE)
	if f == null:
		failures.append("破損JSONテストファイルを作成できませんでした。")
		return
	f.store_string(corrupt_content)
	f.close()
	var valid_overwrite := BlockEditorModel.create_default_block("corrupt_block", "上書き試行")
	var overwrite_res := BlockEditorModel.save_block(valid_overwrite, temp_root, corrupt_path, false)
	if bool(overwrite_res.get("ok", false)):
		failures.append("破損JSONファイルの上書きが拒否されませんでした。")
	var after := FileAccess.open(corrupt_path, FileAccess.READ)
	if after == null or after.get_as_text() != corrupt_content:
		failures.append("破損JSON拒否後に元ファイルが変化しています。")
	if after != null:
		after.close()


# {
#   責務: [_verify_scene_startup: block_editor.tscnがヘッドレスで起動・初期化・新規作成・検証できることを確認します]
#   処理: [
#     1: シーンをインスタンス化して一時ルートを設定しツリーへ追加します
#     2: 一覧選択・新規作成・検証の動作を確認して解放します
#   ]
#   引数: [temp_root: シーンへ差し替える一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_scene_startup(temp_root: String) -> void:
	var editor := BlockEditorScene.instantiate()
	if editor == null:
		failures.append("block_editor.tscnのインスタンス化に失敗しました。")
		return
	editor.set_content_root(temp_root)
	root.add_child(editor)
	var validation: Dictionary = editor.validate_current_block()
	if not bool(validation.get("ok", false)):
		failures.append("BlockEditorシーン上の初期検証に失敗しました: %s" % str(validation.get("errors", [])))
	var draft: Dictionary = editor.create_new_block("scene_draft_block", "シーン下書き")
	if String(draft.get("id", "")) != "scene_draft_block":
		failures.append("BlockEditorシーン上の新規作成IDが期待値と一致しません。")
	var draft_val: Dictionary = editor.validate_current_block()
	if not bool(draft_val.get("ok", false)):
		failures.append("BlockEditorシーン上の下書き検証に失敗しました: %s" % str(draft_val.get("errors", [])))
	editor.queue_free()


# {
#   責務: [_verify_save_destination_and_conflicts: 画面操作で保存先が現在のIDに従い、衝突と短い色指定が正しく扱われることを確認します]
#   処理: [
#     1: 新規下書きのIDを変えて保存し、新しい名前のファイルだけができることを確認します
#     2: 既存ブロックのIDを変えて保存し、旧ファイルが残ることと画面の通知を確認します
#     3: 衝突・大文字小文字違い・フォルダー外のID・アルファ付き色が拒否され、両ファイルが不変であることを確認します
#     4: #F00が#FF0000で保存されることを確認します
#   ]
#   引数: [case_root: この検証専用の空のコンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_save_destination_and_conflicts(case_root: String) -> void:
	var editor := _open_editor(case_root)
	var blocks_dir := BlockEditorModel.resolve_blocks_dir(case_root)
	var id_edit: LineEdit = editor.find_child("IdEdit", true, false)
	var value_edit: LineEdit = editor.find_child("AppearanceValueEdit", true, false)
	var status: Label = editor.find_child("StatusLabel", true, false)

	# 下書き作成後にIDを変えても、作成時の名前のファイルは作られません
	editor.create_new_block("draft_old", "下書き")
	id_edit.text = "draft_new"
	_expect(bool(editor.save_current_block().get("ok", false)), "ID変更した新規ブロックを保存できません。")
	_expect(FileAccess.file_exists(blocks_dir.path_join("draft_new.json")), "新しいIDのファイルがありません。")
	_expect(not FileAccess.file_exists(blocks_dir.path_join("draft_old.json")), "古いIDのファイルができています。")

	# 既存ブロックの改名では、参照切れとデータ消失を避けるため旧ファイルを残します
	id_edit.text = "renamed"
	_expect(bool(editor.save_current_block().get("ok", false)), "既存ブロックのID変更を保存できません。")
	_expect(FileAccess.file_exists(blocks_dir.path_join("renamed.json")), "改名後のファイルがありません。")
	_expect(FileAccess.file_exists(blocks_dir.path_join("draft_new.json")), "改名前のファイルが消えています。")
	_expect(status.text.contains("draft_new.json"), "旧ファイルを残した通知がありません。")

	# 衝突する保存は、相手と編集元のどちらも変更しません
	editor.create_new_block("other", "別ブロック")
	_expect(bool(editor.save_current_block().get("ok", false)), "衝突確認用ブロックを保存できません。")
	var other_before := FileAccess.get_file_as_bytes(blocks_dir.path_join("other.json"))
	var renamed_before := FileAccess.get_file_as_bytes(blocks_dir.path_join("renamed.json"))
	editor.select_block_by_id("other")
	for bad_id in ["renamed", "RENAMED", "Other", "../evil", "a/b", "a\\b", ".."]:
		id_edit.text = bad_id
		_expect(not bool(editor.save_current_block().get("ok", false)), "保存できてはいけないIDです: %s" % bad_id)
		_expect(status.text.begins_with("保存拒否"), "拒否理由が表示されていません: %s" % bad_id)
	editor.create_new_block("renamed", "衝突する下書き")
	_expect(not bool(editor.save_current_block().get("ok", false)), "新規下書きが既存ブロックを上書きしました。")
	_expect(FileAccess.get_file_as_bytes(blocks_dir.path_join("other.json")) == other_before, "編集元が変化しています。")
	_expect(FileAccess.get_file_as_bytes(blocks_dir.path_join("renamed.json")) == renamed_before, "衝突相手が変化しています。")

	# 短い色指定は6桁へ展開し、アルファ付きは拒否します
	editor.create_new_block("short_color", "短い色")
	value_edit.text = "#FF0000FF"
	_expect(not bool(editor.save_current_block().get("ok", false)), "アルファ付きの色が保存されました。")
	value_edit.text = "#F00"
	_expect(bool(editor.save_current_block().get("ok", false)), "短い色指定を保存できません。")
	var loaded := BlockEditorModel.load_block_by_id("short_color", case_root)
	var appearance: Dictionary = (loaded.get("data", {}) as Dictionary).get("appearance", {})
	_expect(appearance.get("value", "") == "#FF0000", "#F00が#FF0000で保存されていません。")
	_expect(value_edit.text == "#FF0000", "保存後の入力欄が保存内容と一致しません。")
	editor.queue_free()


# {
#   責務: [_verify_broken_types_display: 型が壊れたJSONを選んでも安全に表示され、誤りが残ることを確認します]
#   処理: [
#     1: 正常なブロックと、数値のid・表示名・外観や非辞書の外観を持つJSONを作成します
#     2: 壊れた項目を選び、前の内容が残らないことと誤りの表示を確認します
#   ]
#   引数: [case_root: この検証専用の空のコンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_broken_types_display(case_root: String) -> void:
	_expect(bool(BlockEditorModel.create_and_save_block("a_good", "正常", case_root).get("ok", false)), "正常ブロックを作成できません。")
	var broken := {
		"z_numbers": {"id": 5, "display_name": 7, "player_walkable": "yes", "appearance": {"type": 3, "value": 9}},
		"z_scalar": {"id": 6, "display_name": null, "enemy_walkable": null, "appearance": 4},
	}
	var blocks_dir := BlockEditorModel.resolve_blocks_dir(case_root)
	for file_id in broken:
		var file := FileAccess.open(blocks_dir.path_join("%s.json" % file_id), FileAccess.WRITE)
		if file == null:
			failures.append("型が壊れたJSONを作成できません: %s" % file_id)
			return
		file.store_string(JSON.stringify(broken[file_id]))
		file.close()

	var editor := _open_editor(case_root)
	var id_edit: LineEdit = editor.find_child("IdEdit", true, false)
	var name_edit: LineEdit = editor.find_child("DisplayNameEdit", true, false)
	var status: Label = editor.find_child("StatusLabel", true, false)
	# 正常な項目の表示後に壊れた項目を選び、残留を検出します
	for file_id in broken:
		editor.select_block_by_id("a_good")
		_expect(editor.select_block_by_id(file_id), "壊れた項目を選択できません: %s" % file_id)
		_expect(id_edit.text == "" and name_edit.text == "", "前の内容が残っています: %s" % file_id)
		_expect(status.text.contains("'id'") and status.text.contains("'display_name'"), "誤りが表示されていません: %s" % file_id)
	editor.queue_free()


# {
#   責務: [_open_editor: 指定ルートを参照するブロックエディタ画面を生成してツリーへ追加します]
#   処理: [
#     1: blocksディレクトリを用意します
#     2: シーンを生成し、ルートを設定してツリーへ追加します
#   ]
#   引数: [case_root: 画面が参照するコンテンツルート（String）]
#   戻り値: [result: 生成した画面ノード（Node）]
# }
func _open_editor(case_root: String) -> Node:
	DirAccess.make_dir_recursive_absolute(BlockEditorModel.resolve_blocks_dir(case_root))
	var editor := BlockEditorScene.instantiate()
	editor.set_content_root(case_root)
	root.add_child(editor)
	return editor


# {
#   責務: [_expect: 条件が偽なら失敗メッセージを記録します]
#   処理: [1: conditionを確認してfailuresへ追加します]
#   引数: [
#     condition: 成立すべき条件（bool）
#     message: 不成立時の記録内容（String）
#   ]
#   戻り値: [result: なし]
# }
func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
