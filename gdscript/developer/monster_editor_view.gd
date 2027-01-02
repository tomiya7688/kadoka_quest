# {
#   責務: [monster_editor_view: モンスター種族定義と可変ドット絵キャンバスを編集する独立したGodot開発者ツール画面です]
#   フィールド: [
#     _content_root: 対象コンテンツルートパス
#     _entries: 読込済み種族一覧
#     _current_data: 現在編集中の種族データ辞書（未知キー保持）
#     _canvas_model: 可変ドット絵キャンバスモデル
#     _canvas_texture: ドット絵プレビュー用ImageTexture
#     _active_tool: 現在の描画ツール（pen/eraser/fill/eyedropper）
#     _is_drawing: ドラッグ描画中フラグ
#     _last_draw_pos: 前回フレームのキャンバス画素座標
#   ]
# }
extends Control

const DataCatalogEditor = preload("res://developer/data_catalog_editor.gd")
const MonsterEditorModel = preload("res://developer/monster_editor_model.gd")
const PixelCanvasModel = preload("res://developer/pixel_canvas_model.gd")

const TOOL_PEN := "pen"
const TOOL_ERASER := "eraser"
const TOOL_FILL := "fill"
const TOOL_EYEDROPPER := "eyedropper"

var _content_root: String = ""
var _entries: Array[Dictionary] = []
var _current_data: Dictionary = {}
var _canvas_model: PixelCanvasModel = PixelCanvasModel.new()
var _canvas_texture: ImageTexture
var _active_tool: String = TOOL_PEN
var _draw_color: Color = Color(0.95, 0.55, 0.16, 1.0)
var _is_drawing: bool = false
var _last_draw_pos: Vector2i = Vector2i(-1, -1)

var _species_list: ItemList
var _new_id_edit: LineEdit
var _new_name_edit: LineEdit
var _id_edit: LineEdit
var _display_name_edit: LineEdit
var _family_edit: LineEdit
var _description_edit: TextEdit
var _base_stats_edit: TextEdit
var _resistances_edit: TextEdit
var _status_resistances_edit: TextEdit
var _learnset_edit: TextEdit
var _battle_dialogues_edit: TextEdit
var _canvas_width_spin: SpinBox
var _canvas_height_spin: SpinBox
var _tool_option: OptionButton
var _color_picker: ColorPickerButton
var _canvas_preview: TextureRect
var _png_path_edit: LineEdit
var _status_label: Label


# {
#   責務: [_ready: コンテンツルートを解決しUIを構築して種族一覧とキャンバスプレビューを初期化します]
#   処理: [
#     1: _content_rootが空ならDataCatalogEditor.resolve_content_rootで解決します
#     2: UIノードを構築して種族一覧を読み込みます
#     3: ドット絵プレビューテクスチャを初期更新します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	if _content_root.is_empty():
		_content_root = DataCatalogEditor.resolve_content_root()
	_build_ui()
	_refresh_canvas_preview()
	reload_species_list()


# {
#   責務: [set_content_root: 対象コンテンツルートを差し替え、UI構築済みであれば種族一覧を再読込します]
#   処理: [
#     1: _content_rootを正規化して更新します
#     2: _species_list構築済みならreload_species_listを呼びます
#   ]
#   引数: [root_path: 差し替えるコンテンツルートパス（String）]
#   戻り値: [result: なし]
# }
func set_content_root(root_path: String) -> void:
	_content_root = DataCatalogEditor.resolve_content_root(root_path)
	if _species_list != null:
		reload_species_list()


# {
#   責務: [get_canvas_model: 編集中の可変ドット絵キャンバスモデルを返します]
#   処理: [1: _canvas_modelを返します]
#   引数: []
#   戻り値: [result: PixelCanvasModelインスタンス（PixelCanvasModel）]
# }
func get_canvas_model() -> PixelCanvasModel:
	return _canvas_model


# {
#   責務: [reload_species_list: data/species配下の一覧を再取得しItemListを更新します]
#   処理: [
#     1: MonsterEditorModel.list_speciesで一覧を取得します
#     2: ItemListを再構築し、1件以上あれば先頭種族を読み込みます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func reload_species_list() -> void:
	_entries = MonsterEditorModel.list_species(_content_root)
	if _species_list != null:
		_species_list.clear()
		for entry in _entries:
			_species_list.add_item(String(entry.get("id", "")))
	if _entries.is_empty():
		_current_data = {}
		_set_status("種族データが見つかりません。", false)
		return
	select_species_by_index(0)


# {
#   責務: [select_species_by_id: 種族IDを指定して対象種族を読み込みフォームへ反映します]
#   処理: [
#     1: _entries内から一致するIDを検索してselect_species_by_indexへ委譲します
#   ]
#   引数: [species_id: 選択する種族ID（String）]
#   戻り値: [result: 見つかって読込できたらtrue（bool）]
# }
func select_species_by_id(species_id: String) -> bool:
	for i in range(_entries.size()):
		if String(_entries[i].get("id", "")) == species_id:
			select_species_by_index(i)
			return true
	_set_status("種族が見つかりません: %s" % species_id, true)
	return false


# {
#   責務: [select_species_by_index: 一覧インデックスの種族ファイルを読み込みフォームへ展開します]
#   処理: [
#     1: 範囲外インデックスを拒否します
#     2: MonsterEditorModel.load_speciesで読込し、成功時は各UI欄へ反映します
#   ]
#   引数: [index: 一覧インデックス（int）]
#   戻り値: [result: なし]
# }
func select_species_by_index(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	if _species_list != null and not _species_list.is_selected(index):
		_species_list.select(index)
	var species_id := String(_entries[index].get("id", ""))
	var loaded := MonsterEditorModel.load_species(species_id, _content_root)
	if not bool(loaded.get("ok", false)):
		_set_status(String(loaded.get("error", "種族の読込に失敗しました。")), true)
		return
	_current_data = loaded.get("data", {})
	_populate_form_from_data(_current_data)
	_set_status("読込完了: %s" % species_id, false)


# {
#   責務: [create_new_species: 新規種族テンプレートを作成して保存し一覧を再読込します]
#   処理: [
#     1: MonsterEditorModel.create_and_save_speciesを実行します
#     2: 成功時は一覧を更新して新規種族を選択します
#   ]
#   引数: [
#     species_id: 新規種族ID（String）
#     display_name: 新規種族の表示名（String）
#   ]
#   戻り値: [result: 作成・保存結果辞書（Dictionary）]
# }
func create_new_species(species_id: String, display_name: String) -> Dictionary:
	var result := MonsterEditorModel.create_and_save_species(species_id, display_name, _content_root)
	if bool(result.get("ok", false)):
		reload_species_list()
		select_species_by_id(species_id.strip_edges())
		_set_status("新規作成完了: %s" % species_id.strip_edges(), false)
	else:
		var errs: Array = result.get("errors", [])
		_set_status("新規作成拒否: %s" % "; ".join(PackedStringArray(errs)), true)
	return result


# {
#   責務: [apply_form_to_data: フォーム入力値を未知キーを保持したまま_current_dataへ反映します]
#   処理: [
#     1: 基本情報（id/display_name/family/description）を更新します
#     2: base_stats・resistances・status_resistances・learnset・battle_dialoguesのJSON欄を解析して検証します
#   ]
#   引数: []
#   戻り値: [result: ok・errors・dataを持つ辞書（Dictionary）]
# }
func apply_form_to_data() -> Dictionary:
	var errors: Array[String] = []
	var updated := _current_data.duplicate(true)
	if _id_edit != null:
		updated["id"] = _id_edit.text.strip_edges()
	if _display_name_edit != null:
		updated["display_name"] = _display_name_edit.text.strip_edges()
	if _family_edit != null:
		updated["family"] = _family_edit.text.strip_edges()
	if _description_edit != null:
		updated["description"] = _description_edit.text
	_apply_json_field(updated, "base_stats", _base_stats_edit, true, errors)
	_apply_json_field(updated, "resistances", _resistances_edit, true, errors)
	_apply_json_field(updated, "status_resistances", _status_resistances_edit, true, errors)
	_apply_json_field(updated, "learnset", _learnset_edit, false, errors)
	_apply_json_field(updated, "battle_dialogues", _battle_dialogues_edit, false, errors)
	if not errors.is_empty():
		return {"ok": false, "errors": errors, "data": updated}
	var validation := MonsterEditorModel.validate_species(updated)
	if not bool(validation.get("ok", false)):
		return {"ok": false, "errors": validation.get("errors", []), "data": updated}
	_current_data = updated
	return {"ok": true, "errors": [], "data": _current_data}


# {
#   責務: [save_current_species: フォーム内容を検証したうえで種族JSONをアトミック保存します]
#   処理: [
#     1: apply_form_to_dataで検証済み辞書を生成します
#     2: MonsterEditorModel.save_speciesを呼び出してステータスを更新します
#   ]
#   引数: []
#   戻り値: [result: 保存結果辞書（Dictionary）]
# }
func save_current_species() -> Dictionary:
	var applied := apply_form_to_data()
	if not bool(applied.get("ok", false)):
		var apply_errs: Array = applied.get("errors", [])
		_set_status("保存拒否: %s" % "; ".join(PackedStringArray(apply_errs)), true)
		return {"ok": false, "errors": apply_errs, "written_path": ""}
	var result := MonsterEditorModel.save_species(_current_data, _content_root, true)
	if bool(result.get("ok", false)):
		_set_status("保存完了: %s" % String(_current_data.get("id", "")), false)
	else:
		var save_errs: Array = result.get("errors", [])
		_set_status("保存拒否: %s" % "; ".join(PackedStringArray(save_errs)), true)
	return result


# {
#   責務: [validate_current_species: フォーム入力値のみを検証しステータスへ表示します]
#   処理: [1: apply_form_to_dataを実行して結果に応じたメッセージを表示します]
#   引数: []
#   戻り値: [result: 検証結果辞書（Dictionary）]
# }
func validate_current_species() -> Dictionary:
	var result := apply_form_to_data()
	if bool(result.get("ok", false)):
		_set_status("検証OK: %s" % String(_current_data.get("id", "")), false)
	else:
		var errs: Array = result.get("errors", [])
		_set_status("検証NG: %s" % "; ".join(PackedStringArray(errs)), true)
	return result


# {
#   責務: [resize_canvas: キャンバスを指定幅・高さへリサイズしてプレビューを更新します]
#   処理: [1: _canvas_model.resizeを実行し、成功時にテクスチャを再生成します]
#   引数: [
#     new_width: 新しい幅（int）
#     new_height: 新しい高さ（int）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func resize_canvas(new_width: int, new_height: int) -> Dictionary:
	var result := _canvas_model.resize(new_width, new_height)
	if bool(result.get("ok", false)):
		if _canvas_width_spin != null:
			_canvas_width_spin.value = _canvas_model.get_width()
		if _canvas_height_spin != null:
			_canvas_height_spin.value = _canvas_model.get_height()
		_refresh_canvas_preview()
		_set_status("キャンバス変更: %dx%d" % [_canvas_model.get_width(), _canvas_model.get_height()], false)
	else:
		_set_status(String(result.get("error", "リサイズに失敗しました。")), true)
	return result


# {
#   責務: [save_sprite_png: 現在のドット絵キャンバスを指定パスへPNG保存します]
#   処理: [1: _canvas_model.save_pngへ委譲してステータスを更新します]
#   引数: [file_path: 保存先PNGファイルパス（String）]
#   戻り値: [result: 保存結果辞書（Dictionary）]
# }
func save_sprite_png(file_path: String) -> Dictionary:
	var result := _canvas_model.save_png(file_path)
	if bool(result.get("ok", false)):
		_set_status("PNG保存完了: %s" % String(result.get("written_path", "")), false)
	else:
		_set_status("PNG保存失敗: %s" % String(result.get("error", "")), true)
	return result


# {
#   責務: [load_sprite_png: 指定PNGファイルをドット絵キャンバスへ読み込みプレビューを更新します]
#   処理: [1: _canvas_model.load_pngへ委譲し、成功時にサイズ欄とプレビューを更新します]
#   引数: [file_path: 読込元PNGファイルパス（String）]
#   戻り値: [result: 読込結果辞書（Dictionary）]
# }
func load_sprite_png(file_path: String) -> Dictionary:
	var result := _canvas_model.load_png(file_path)
	if bool(result.get("ok", false)):
		if _canvas_width_spin != null:
			_canvas_width_spin.value = _canvas_model.get_width()
		if _canvas_height_spin != null:
			_canvas_height_spin.value = _canvas_model.get_height()
		_refresh_canvas_preview()
		_set_status("PNG読込完了: %dx%d" % [_canvas_model.get_width(), _canvas_model.get_height()], false)
	else:
		_set_status("PNG読込失敗: %s" % String(result.get("error", "")), true)
	return result


# {
#   責務: [_build_ui: 種族一覧・能力/耐性/スキル編集フォーム・可変ドット絵キャンバスのUIを構築します]
#   処理: [
#     1: 上部ツールバー・中央3分割ペイン・下部ステータスバーを配置します
#     2: キャンバス描画用のマウス入力シグナルを接続します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 8)
	margin.add_child(root_box)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	root_box.add_child(toolbar)

	var title := Label.new()
	title.text = "Kadoka モンスター種族 & ドット絵エディタ"
	toolbar.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)

	var reload_btn := Button.new()
	reload_btn.text = "一覧再読込"
	reload_btn.pressed.connect(reload_species_list)
	toolbar.add_child(reload_btn)

	var validate_btn := Button.new()
	validate_btn.text = "検証"
	validate_btn.pressed.connect(validate_current_species)
	toolbar.add_child(validate_btn)

	var save_btn := Button.new()
	save_btn.text = "種族保存"
	save_btn.pressed.connect(save_current_species)
	toolbar.add_child(save_btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root_box.add_child(body)

	# 左ペイン: 種族一覧・新規作成
	var left_box := VBoxContainer.new()
	left_box.custom_minimum_size = Vector2(210, 0)
	left_box.add_theme_constant_override("separation", 6)
	body.add_child(left_box)

	var list_label := Label.new()
	list_label.text = "種族一覧"
	left_box.add_child(list_label)

	_species_list = ItemList.new()
	_species_list.name = "SpeciesList"
	_species_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_species_list.item_selected.connect(select_species_by_index)
	left_box.add_child(_species_list)

	_new_id_edit = LineEdit.new()
	_new_id_edit.placeholder_text = "新規ID (例: aqua_slime)"
	left_box.add_child(_new_id_edit)

	_new_name_edit = LineEdit.new()
	_new_name_edit.placeholder_text = "表示名 (例: アクアスライム)"
	left_box.add_child(_new_name_edit)

	var create_btn := Button.new()
	create_btn.text = "新規種族作成"
	create_btn.pressed.connect(_on_create_pressed)
	left_box.add_child(create_btn)

	# 中央ペイン: 種族データ編集フォーム
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)

	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 6)
	scroll.add_child(form)

	_id_edit = _add_line_field(form, "種族ID (id)")
	_display_name_edit = _add_line_field(form, "表示名 (display_name)")
	_family_edit = _add_line_field(form, "系統 (family)")
	_description_edit = _add_text_field(form, "説明 (description)", 54)
	_base_stats_edit = _add_text_field(form, "基本能力値 JSON (base_stats)", 72)
	_resistances_edit = _add_text_field(form, "属性耐性 JSON (resistances)", 72)
	_status_resistances_edit = _add_text_field(form, "状態耐性 JSON (status_resistances)", 64)
	_learnset_edit = _add_text_field(form, "習得スキル JSON (learnset)", 72)
	_battle_dialogues_edit = _add_text_field(form, "戦闘会話 JSON (battle_dialogues)", 72)

	# 右ペイン: 可変ドット絵キャンバス
	var canvas_box := VBoxContainer.new()
	canvas_box.custom_minimum_size = Vector2(300, 0)
	canvas_box.add_theme_constant_override("separation", 6)
	body.add_child(canvas_box)

	var canvas_title := Label.new()
	canvas_title.text = "可変ドット絵キャンバス"
	canvas_box.add_child(canvas_title)

	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 6)
	canvas_box.add_child(size_row)

	_canvas_width_spin = SpinBox.new()
	_canvas_width_spin.min_value = 1
	_canvas_width_spin.max_value = 4096
	_canvas_width_spin.value = _canvas_model.get_width()
	size_row.add_child(_canvas_width_spin)

	var times_lbl := Label.new()
	times_lbl.text = "x"
	size_row.add_child(times_lbl)

	_canvas_height_spin = SpinBox.new()
	_canvas_height_spin.min_value = 1
	_canvas_height_spin.max_value = 4096
	_canvas_height_spin.value = _canvas_model.get_height()
	size_row.add_child(_canvas_height_spin)

	var resize_btn := Button.new()
	resize_btn.text = "リサイズ"
	resize_btn.pressed.connect(_on_resize_pressed)
	size_row.add_child(resize_btn)

	var tool_row := HBoxContainer.new()
	tool_row.add_theme_constant_override("separation", 6)
	canvas_box.add_child(tool_row)

	_tool_option = OptionButton.new()
	_tool_option.add_item("ペン")
	_tool_option.add_item("消しゴム")
	_tool_option.add_item("塗りつぶし")
	_tool_option.add_item("スポイト")
	_tool_option.item_selected.connect(_on_tool_selected)
	tool_row.add_child(_tool_option)

	_color_picker = ColorPickerButton.new()
	_color_picker.custom_minimum_size = Vector2(56, 28)
	_color_picker.color = _draw_color
	_color_picker.color_changed.connect(_on_color_changed)
	tool_row.add_child(_color_picker)

	var history_row := HBoxContainer.new()
	history_row.add_theme_constant_override("separation", 6)
	canvas_box.add_child(history_row)

	var undo_btn := Button.new()
	undo_btn.text = "Undo"
	undo_btn.pressed.connect(_on_undo_pressed)
	history_row.add_child(undo_btn)

	var redo_btn := Button.new()
	redo_btn.text = "Redo"
	redo_btn.pressed.connect(_on_redo_pressed)
	history_row.add_child(redo_btn)

	var clear_btn := Button.new()
	clear_btn.text = "クリア"
	clear_btn.pressed.connect(_on_clear_pressed)
	history_row.add_child(clear_btn)

	_canvas_preview = TextureRect.new()
	_canvas_preview.name = "PixelCanvasPreview"
	_canvas_preview.custom_minimum_size = Vector2(256, 256)
	_canvas_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_canvas_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_canvas_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_canvas_preview.gui_input.connect(_on_canvas_gui_input)
	canvas_box.add_child(_canvas_preview)

	_png_path_edit = LineEdit.new()
	_png_path_edit.placeholder_text = "PNGファイルパス"
	canvas_box.add_child(_png_path_edit)

	var png_row := HBoxContainer.new()
	png_row.add_theme_constant_override("separation", 6)
	canvas_box.add_child(png_row)

	var png_save_btn := Button.new()
	png_save_btn.text = "PNG保存"
	png_save_btn.pressed.connect(func() -> void: save_sprite_png(_png_path_edit.text.strip_edges()))
	png_row.add_child(png_save_btn)

	var png_load_btn := Button.new()
	png_load_btn.text = "PNG読込"
	png_load_btn.pressed.connect(func() -> void: load_sprite_png(_png_path_edit.text.strip_edges()))
	png_row.add_child(png_load_btn)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.text = "準備完了"
	root_box.add_child(_status_label)


# {
#   責務: [_add_line_field: ラベル付き1行入力欄をフォームへ追加して返します]
#   処理: [1: LabelとLineEditを生成してparentへ追加します]
#   引数: [
#     parent: 追加先のVBoxContainer（VBoxContainer）
#     label_text: ラベル表示文（String）
#   ]
#   戻り値: [result: 生成したLineEdit（LineEdit）]
# }
func _add_line_field(parent: VBoxContainer, label_text: String) -> LineEdit:
	var lbl := Label.new()
	lbl.text = label_text
	parent.add_child(lbl)
	var edit := LineEdit.new()
	parent.add_child(edit)
	return edit


# {
#   責務: [_add_text_field: ラベル付き複数行入力欄をフォームへ追加して返します]
#   処理: [1: Labelと最小高さを指定したTextEditを生成してparentへ追加します]
#   引数: [
#     parent: 追加先のVBoxContainer（VBoxContainer）
#     label_text: ラベル表示文（String）
#     min_height: 最小高さ（float）
#   ]
#   戻り値: [result: 生成したTextEdit（TextEdit）]
# }
func _add_text_field(parent: VBoxContainer, label_text: String, min_height: float) -> TextEdit:
	var lbl := Label.new()
	lbl.text = label_text
	parent.add_child(lbl)
	var edit := TextEdit.new()
	edit.custom_minimum_size = Vector2(0, min_height)
	parent.add_child(edit)
	return edit


# {
#   責務: [_populate_form_from_data: 種族データ辞書の内容を各フォーム入力欄へ展開します]
#   処理: [1: 文字列項目とJSON編集項目をそれぞれ整形して反映します]
#   引数: [data: 反映元の種族データ辞書（Dictionary）]
#   戻り値: [result: なし]
# }
func _populate_form_from_data(data: Dictionary) -> void:
	if _id_edit != null:
		_id_edit.text = String(data.get("id", ""))
	if _display_name_edit != null:
		_display_name_edit.text = String(data.get("display_name", ""))
	if _family_edit != null:
		_family_edit.text = String(data.get("family", ""))
	if _description_edit != null:
		_description_edit.text = String(data.get("description", ""))
	if _base_stats_edit != null:
		_base_stats_edit.text = JSON.stringify(data.get("base_stats", {}), "  ")
	if _resistances_edit != null:
		_resistances_edit.text = JSON.stringify(data.get("resistances", {}), "  ")
	if _status_resistances_edit != null:
		_status_resistances_edit.text = JSON.stringify(data.get("status_resistances", {}), "  ")
	if _learnset_edit != null:
		_learnset_edit.text = JSON.stringify(data.get("learnset", []), "  ")
	if _battle_dialogues_edit != null:
		_battle_dialogues_edit.text = JSON.stringify(data.get("battle_dialogues", []), "  ")


# {
#   責務: [_apply_json_field: TextEdit内のJSON文字列を解析して対象辞書キーへ格納します]
#   処理: [
#     1: 空白のみの場合は既存キーがなければ何もしません
#     2: JSON構文と期待ルート型（Dictionary/Array）を検証し、正常ならtarget[key]を更新します
#   ]
#   引数: [
#     target: 反映先辞書（Dictionary）
#     key: 更新対象キー名（String）
#     edit: 入力元TextEdit（TextEdit）
#     expect_dict: Dictionaryを期待するならtrue、Arrayならfalse（bool）
#     errors: エラーメッセージ追記先配列（Array[String]）
#   ]
#   戻り値: [result: なし]
# }
func _apply_json_field(target: Dictionary, key: String, edit: TextEdit, expect_dict: bool, errors: Array[String]) -> void:
	if edit == null:
		return
	var text := edit.text.strip_edges()
	if text.is_empty():
		return
	var parser := JSON.new()
	if parser.parse(text) != OK:
		errors.append("'%s' のJSON構文エラー (行 %d): %s" % [key, parser.get_error_line(), parser.get_error_message()])
		return
	if expect_dict and not (parser.data is Dictionary):
		errors.append("'%s' はJSONオブジェクト（{}）である必要があります。" % key)
		return
	if not expect_dict and not (parser.data is Array):
		errors.append("'%s' はJSON配列（[]）である必要があります。" % key)
		return
	target[key] = parser.data


# {
#   責務: [_refresh_canvas_preview: _canvas_modelの最新ImageからImageTextureを更新します]
#   処理: [1: to_image()からImageTextureを生成してTextureRectへ設定します]
#   引数: []
#   戻り値: [result: なし]
# }
func _refresh_canvas_preview() -> void:
	if _canvas_preview == null:
		return
	_canvas_texture = ImageTexture.create_from_image(_canvas_model.to_image())
	_canvas_preview.texture = _canvas_texture


# {
#   責務: [_map_local_to_pixel: プレビュー上のローカル座標をキャンバス画素座標へ変換します]
#   処理: [1: 現在の縦横比を保った表示矩形を計算し、画素座標へスケーリングします]
#   引数: [local_pos: TextureRect上のローカル座標（Vector2）]
#   戻り値: [result: 画素座標。範囲外はVector2i(-1, -1)（Vector2i）]
# }
func _map_local_to_pixel(local_pos: Vector2) -> Vector2i:
	if _canvas_preview == null:
		return Vector2i(-1, -1)
	var rect_size := _canvas_preview.size
	var cw := float(_canvas_model.get_width())
	var ch := float(_canvas_model.get_height())
	if rect_size.x <= 0.0 or rect_size.y <= 0.0 or cw <= 0.0 or ch <= 0.0:
		return Vector2i(-1, -1)
	var scale_factor := minf(rect_size.x / cw, rect_size.y / ch)
	var draw_size := Vector2(cw * scale_factor, ch * scale_factor)
	var offset := (rect_size - draw_size) * 0.5
	var rel := local_pos - offset
	if rel.x < 0.0 or rel.y < 0.0 or rel.x >= draw_size.x or rel.y >= draw_size.y:
		return Vector2i(-1, -1)
	var px := clampi(int(floor(rel.x / scale_factor)), 0, _canvas_model.get_width() - 1)
	var py := clampi(int(floor(rel.y / scale_factor)), 0, _canvas_model.get_height() - 1)
	return Vector2i(px, py)


# {
#   責務: [_on_canvas_gui_input: プレビュー上のクリック・ドラッグ入力を描画ツール操作へ変換します]
#   処理: [
#     1: 押下時はツールに応じて点描画・塗りつぶし・スポイトを実行します
#     2: ドラッグ移動時は前回座標からdraw_line（Bresenham補間）で飛び飛びを防止します
#   ]
#   引数: [event: 入力イベント（InputEvent）]
#   戻り値: [result: なし]
# }
func _on_canvas_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			var pt := _map_local_to_pixel(mb.position)
			if pt.x < 0:
				return
			match _active_tool:
				TOOL_PEN:
					_canvas_model.push_undo_snapshot()
					_canvas_model.set_pixel(pt.x, pt.y, _draw_color, false)
					_is_drawing = true
					_last_draw_pos = pt
				TOOL_ERASER:
					_canvas_model.push_undo_snapshot()
					_canvas_model.set_pixel(pt.x, pt.y, Color(0, 0, 0, 0), false)
					_is_drawing = true
					_last_draw_pos = pt
				TOOL_FILL:
					_canvas_model.flood_fill(pt.x, pt.y, _draw_color, true)
				TOOL_EYEDROPPER:
					_draw_color = _canvas_model.pick_color(pt.x, pt.y)
					if _color_picker != null:
						_color_picker.color = _draw_color
			_refresh_canvas_preview()
		else:
			_is_drawing = false
			_last_draw_pos = Vector2i(-1, -1)
	elif event is InputEventMouseMotion and _is_drawing:
		var mm: InputEventMouseMotion = event
		var pt := _map_local_to_pixel(mm.position)
		if pt.x < 0:
			return
		var col := _draw_color if _active_tool == TOOL_PEN else Color(0, 0, 0, 0)
		if _last_draw_pos.x >= 0:
			_canvas_model.draw_line(_last_draw_pos.x, _last_draw_pos.y, pt.x, pt.y, col, false)
		else:
			_canvas_model.set_pixel(pt.x, pt.y, col, false)
		_last_draw_pos = pt
		_refresh_canvas_preview()


# {
#   責務: [_on_create_pressed: 新規種族作成ボタン押下時の処理を行います]
#   処理: [1: 入力欄のIDと表示名でcreate_new_speciesを呼び出します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_create_pressed() -> void:
	var new_id := _new_id_edit.text.strip_edges() if _new_id_edit != null else ""
	var new_name := _new_name_edit.text.strip_edges() if _new_name_edit != null else ""
	create_new_species(new_id, new_name)


# {
#   責務: [_on_resize_pressed: リサイズボタン押下時にSpinBox値でキャンバスを変更します]
#   処理: [1: resize_canvasへ幅・高さを渡します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_resize_pressed() -> void:
	var w := int(_canvas_width_spin.value) if _canvas_width_spin != null else 16
	var h := int(_canvas_height_spin.value) if _canvas_height_spin != null else 16
	resize_canvas(w, h)


# {
#   責務: [_on_tool_selected: ツール選択OptionButtonの変更を描画ツール状態へ反映します]
#   処理: [1: インデックスに応じて_active_toolを切り替えます]
#   引数: [index: 選択されたツールインデックス（int）]
#   戻り値: [result: なし]
# }
func _on_tool_selected(index: int) -> void:
	match index:
		0:
			_active_tool = TOOL_PEN
		1:
			_active_tool = TOOL_ERASER
		2:
			_active_tool = TOOL_FILL
		3:
			_active_tool = TOOL_EYEDROPPER


# {
#   責務: [_on_color_changed: ColorPickerButtonの色変更を描画色へ反映します]
#   処理: [1: _draw_colorを更新します]
#   引数: [color: 新しい選択色（Color）]
#   戻り値: [result: なし]
# }
func _on_color_changed(color: Color) -> void:
	_draw_color = color


# {
#   責務: [_on_undo_pressed: Undoボタン押下時にキャンバス履歴を戻して再描画します]
#   処理: [1: _canvas_model.undo()後にプレビューを更新します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_undo_pressed() -> void:
	if _canvas_model.undo():
		if _canvas_width_spin != null:
			_canvas_width_spin.value = _canvas_model.get_width()
		if _canvas_height_spin != null:
			_canvas_height_spin.value = _canvas_model.get_height()
		_refresh_canvas_preview()


# {
#   責務: [_on_redo_pressed: Redoボタン押下時にキャンバス履歴を進めて再描画します]
#   処理: [1: _canvas_model.redo()後にプレビューを更新します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_redo_pressed() -> void:
	if _canvas_model.redo():
		if _canvas_width_spin != null:
			_canvas_width_spin.value = _canvas_model.get_width()
		if _canvas_height_spin != null:
			_canvas_height_spin.value = _canvas_model.get_height()
		_refresh_canvas_preview()


# {
#   責務: [_on_clear_pressed: クリアボタン押下時にキャンバスを透明化して再描画します]
#   処理: [1: _canvas_model.clear()後にプレビューを更新します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_clear_pressed() -> void:
	_canvas_model.clear(Color(0, 0, 0, 0), true)
	_refresh_canvas_preview()


# {
#   責務: [_set_status: ステータス表示ラベルの文言と色を更新します]
#   処理: [1: ラベルのtextとfont_colorを設定します]
#   引数: [
#     message: 表示するメッセージ（String）
#     is_error: エラー色にするかどうか（bool）
#   ]
#   戻り値: [result: なし]
# }
func _set_status(message: String, is_error: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = message
	var color := Color(0.95, 0.4, 0.4) if is_error else Color(0.65, 0.95, 0.65)
	_status_label.add_theme_color_override("font_color", color)
