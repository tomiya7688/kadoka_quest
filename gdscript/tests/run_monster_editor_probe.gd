# {
#   責務: [run_monster_editor_probe: 実Godot環境で可変ドット絵キャンバス・種族エディタモデル・monster_editor.tscn起動を検証します]
#   フィールド: [failures: 失敗した検証項目のメッセージ一覧]
# }
extends SceneTree

const DataCatalogEditor = preload("res://developer/data_catalog_editor.gd")
const MonsterEditorModel = preload("res://developer/monster_editor_model.gd")
const PixelCanvasModel = preload("res://developer/pixel_canvas_model.gd")
const MonsterEditorScene = preload("res://scenes/monster_editor.tscn")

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
#     2: キャンバス機能、正規data/species読込、一時コピー編集/作成/拒否、シーン初期化を検証します
#     3: KADOKA_CONTRACT_RESULT=形式で結果を出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(1100, 680)
	var args := OS.get_cmdline_user_args()
	var temp_root: String = args[0] if args.size() >= 1 else ""
	_verify_canonical_species_read_only()
	if temp_root.is_empty():
		failures.append("一時コンテンツルート引数が指定されていません。")
	else:
		_verify_pixel_canvas(temp_root)
		_verify_species_edit_create_and_validation(temp_root)
		_verify_scene_startup(temp_root)
	var payload := JSON.stringify({"ok": failures.is_empty(), "failures": Array(failures)})
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(payload))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_verify_pixel_canvas: 可変サイズ生成・Bresenham補間・塗りつぶし・スポイト・Undo/Redo・PNG保存再読込を検証します]
#   処理: [
#     1: 1x1/16x16/64x64/128x128のキャンバス生成と0x0拒否を確認します
#     2: draw_lineで連続画素が塗られること、flood_fill・pick_color・Undo/Redoの動作を確認します
#     3: 一時PNGへ保存し別キャンバスへ再読込して画素が完全一致することを確認します
#   ]
#   引数: [temp_root: PNG入出力先として使う一時ルート（String）]
#   戻り値: [result: なし]
# }
func _verify_pixel_canvas(temp_root: String) -> void:
	var canvas := PixelCanvasModel.new()
	var bad_setup := canvas.setup(0, 16)
	if bool(bad_setup.get("ok", false)):
		failures.append("無効サイズ(0x16)のキャンバス生成が拒否されませんでした。")
	for dim in [1, 16, 64, 128]:
		var res := canvas.setup(dim, dim, Color(0, 0, 0, 0))
		if not bool(res.get("ok", false)):
			failures.append("キャンバス生成に失敗しました: %dx%d" % [dim, dim])
			return
		if canvas.get_width() != dim or canvas.get_height() != dim:
			failures.append("キャンバス寸法が一致しません: %dx%d" % [dim, dim])
			return

	# Bresenham線分補間（対角・水平）の連続性を検証
	canvas.setup(16, 16, Color(0, 0, 0, 0))
	var line_col := Color8(242, 140, 40, 255)
	var painted := canvas.draw_line(0, 0, 15, 15, line_col, true)
	if painted != 16:
		failures.append("Bresenham対角線の描画画素数が期待値16と異なります: %d" % painted)
	for i in range(16):
		var px := canvas.get_pixel(i, i)
		if px.r8 != 242 or px.g8 != 140 or px.b8 != 40 or px.a8 != 255:
			failures.append("Bresenham対角線の画素(%d,%d)が連続していません。" % [i, i])
			break

	# スポイト検証
	var picked := canvas.pick_color(5, 5)
	if picked.r8 != 242 or picked.g8 != 140 or picked.b8 != 40 or picked.a8 != 255:
		failures.append("スポイト(pick_color)が正しい色を取得できませんでした。")

	# Undo / Redo 検証
	if not canvas.undo():
		failures.append("draw_line後のUndoに失敗しました。")
	if canvas.get_pixel(5, 5).a8 != 0:
		failures.append("Undo後に画素(5,5)が透明に戻りませんでした。")
	if not canvas.redo():
		failures.append("Undo後のRedoに失敗しました。")
	if canvas.get_pixel(5, 5).r8 != 242:
		failures.append("Redo後に画素(5,5)が復元されませんでした。")

	# 塗りつぶし検証（左下領域）
	var fill_col := Color8(66, 165, 245, 255)
	var filled := canvas.flood_fill(0, 15, fill_col, true)
	if filled <= 0:
		failures.append("flood_fillが1画素も塗りつぶせませんでした。")
	if canvas.get_pixel(0, 15).b8 != 245:
		failures.append("flood_fill開始画素の色が更新されていません。")

	# リサイズ検証（既存左上画素を保持）
	var resize_res := canvas.resize(32, 24, Color(0, 0, 0, 0), true)
	if not bool(resize_res.get("ok", false)) or canvas.get_width() != 32 or canvas.get_height() != 24:
		failures.append("キャンバスリサイズ(32x24)に失敗しました。")
	if canvas.get_pixel(0, 0).r8 != 242:
		failures.append("リサイズ後に既存画素(0,0)が保持されていません。")

	# PNG保存＆再読込の一致検証
	var png_path := temp_root.path_join("sprites/test_monster.png")
	var saved := canvas.save_png(png_path)
	if not bool(saved.get("ok", false)):
		failures.append("PNG保存に失敗しました: %s" % String(saved.get("error", "")))
		return
	var reloaded := PixelCanvasModel.new()
	var loaded := reloaded.load_png(png_path, false)
	if not bool(loaded.get("ok", false)):
		failures.append("PNG再読込に失敗しました: %s" % String(loaded.get("error", "")))
		return
	if reloaded.get_width() != canvas.get_width() or reloaded.get_height() != canvas.get_height():
		failures.append("PNG再読込後のサイズが一致しません。")
		return
	var img_a := canvas.to_image()
	var img_b := reloaded.to_image()
	if img_a.get_data() != img_b.get_data():
		failures.append("PNG保存前後のピクセルデータが完全一致しません。")


# {
#   責務: [_verify_canonical_species_read_only: 正規data/species/配下の全種族定義を読み取り専用で読込・検証します]
#   処理: [
#     1: list_speciesが1件以上を返すことを確認します
#     2: 全species.jsonがload_speciesとvalidate_speciesを通過することを確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _verify_canonical_species_read_only() -> void:
	var content_root := DataCatalogEditor.resolve_content_root()
	var entries := MonsterEditorModel.list_species(content_root)
	if entries.is_empty():
		failures.append("正規data/speciesの種族一覧が空です。")
		return
	for entry in entries:
		var sid := String(entry.get("id", ""))
		var loaded := MonsterEditorModel.load_species(sid, content_root)
		if not bool(loaded.get("ok", false)):
			failures.append("正規種族 '%s' の読込に失敗しました: %s" % [sid, String(loaded.get("error", ""))])
			continue
		var validation := MonsterEditorModel.validate_species(loaded.get("data", {}))
		if not bool(validation.get("ok", false)):
			failures.append("正規種族 '%s' の検証に失敗しました: %s" % [sid, str(validation.get("errors", []))])


# {
#   責務: [_verify_species_edit_create_and_validation: 一時コピーでの編集・未知キー保持・新規作成・不正入力拒否・破損JSON上書き拒否を検証します]
#   処理: [
#     1: ball_slimeへ未知キーとbase_stats/resistances/status_resistances/learnset/battle_dialoguesを編集保存して再読込一致を確認します
#     2: 新規種族作成・保存・再読込を確認します
#     3: 空ID拒否および破損species.jsonの上書き拒否を確認します
#   ]
#   引数: [temp_root: 書き込み検証に使う一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_species_edit_create_and_validation(temp_root: String) -> void:
	var loaded := MonsterEditorModel.load_species("ball_slime", temp_root)
	if not bool(loaded.get("ok", false)):
		failures.append("一時コピーのball_slime読込に失敗しました: %s" % String(loaded.get("error", "")))
		return
	var data: Dictionary = loaded.get("data", {})
	data["display_name"] = "更新ボールスライム"
	data["base_stats"] = {"hp": 45, "mp": 20, "atk": 18, "def": 14, "spd": 25}
	data["resistances"] = {"wind": "strong", "earth": "weak"}
	data["status_resistances"] = {"poison": "strong"}
	data["learnset"] = [{"level": 1, "skill_id": "scratch"}]
	data["battle_dialogues"] = [{"id": "intro_default", "event": "intro", "text": "ぷるん！"}]
	data["custom_unknown_key"] = {"keep": true}
	var saved := MonsterEditorModel.save_species(data, temp_root, true)
	if not bool(saved.get("ok", false)):
		failures.append("一時コピーの種族保存に失敗しました: %s" % str(saved.get("errors", [])))
		return
	var reloaded := MonsterEditorModel.load_species("ball_slime", temp_root)
	var rd: Dictionary = reloaded.get("data", {})
	if String(rd.get("display_name", "")) != "更新ボールスライム":
		failures.append("再読込後のdisplay_nameが一致しません。")
	if not rd.has("custom_unknown_key"):
		failures.append("保存後に未知キー(custom_unknown_key)が失われました。")
	if not (rd.get("learnset", null) is Array) or rd["learnset"].size() != 1:
		failures.append("再読込後のlearnsetが期待値と一致しません。")
	if not (rd.get("battle_dialogues", null) is Array) or rd["battle_dialogues"].size() != 1:
		failures.append("再読込後のbattle_dialoguesが期待値と一致しません。")

	# 新規種族作成
	var created := MonsterEditorModel.create_and_save_species("probe_slime", "プローブスライム", temp_root)
	if not bool(created.get("ok", false)):
		failures.append("新規種族作成に失敗しました: %s" % str(created.get("errors", [])))
	var dup_created := MonsterEditorModel.create_and_save_species("probe_slime", "重複", temp_root)
	if bool(dup_created.get("ok", false)):
		failures.append("同名の新規種族上書きが拒否されませんでした。")

	# 不正ID拒否
	var bad_id := MonsterEditorModel.save_species({"id": "../evil", "display_name": "不正"}, temp_root, true)
	if bool(bad_id.get("ok", false)):
		failures.append("不正な種族ID('../evil')の保存が拒否されませんでした。")

	# 破損JSONの上書き拒否
	var broken_dir := temp_root.path_join("data/species/broken_species")
	DirAccess.make_dir_recursive_absolute(broken_dir)
	var broken_path := broken_dir.path_join("species.json")
	var bf := FileAccess.open(broken_path, FileAccess.WRITE)
	bf.store_string("{corrupted")
	bf.close()
	var overwrite_res := MonsterEditorModel.save_species({"id": "broken_species", "display_name": "修復しない"}, temp_root, true)
	if bool(overwrite_res.get("ok", false)):
		failures.append("破損JSONに対する上書き保存が拒否されませんでした。")


# {
#   責務: [_verify_scene_startup: monster_editor.tscnがヘッドレスで起動・初期化・操作できることを確認します]
#   処理: [
#     1: シーンをインスタンス化して一時コンテンツルートを設定します
#     2: キャンバスモデル取得と種族選択・検証を実行してから解放します
#   ]
#   引数: [temp_root: シーンへ渡す一時コンテンツルート（String）]
#   戻り値: [result: なし]
# }
func _verify_scene_startup(temp_root: String) -> void:
	var view := MonsterEditorScene.instantiate()
	if view == null:
		failures.append("monster_editor.tscnのインスタンス化に失敗しました。")
		return
	view.set_content_root(temp_root)
	root.add_child(view)
	var canvas_model: PixelCanvasModel = view.get_canvas_model()
	if canvas_model == null:
		failures.append("MonsterEditorシーンからPixelCanvasModelを取得できませんでした。")
	if not bool(view.select_species_by_id("ball_slime")):
		failures.append("MonsterEditorシーン上でball_slimeを選択できませんでした。")
	var validation: Dictionary = view.validate_current_species()
	if not bool(validation.get("ok", false)):
		failures.append("MonsterEditorシーン上の種族検証に失敗しました: %s" % str(validation.get("errors", [])))
	view.queue_free()
