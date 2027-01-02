# {
#   責務: [block_editor_view: ブロック・地形定義JSONを一覧・編集・プレビュー・検証・保存する独立Godot開発者UIシーンです]
#   フィールド: [
#     _content_root: 対象コンテンツルートパス
#     _entries: data/blocks配下のブロック概要一覧
#     _selected_path: 編集元として読み込んだJSON絶対パス（未保存の新規下書きは空）
#     _current_data: 現在編集中の元ブロック辞書（未知キー保持用）
#     _block_list: 左側ブロック一覧UI
#     _id_edit: ID編集欄
#     _name_edit: 表示名編集欄
#     _player_walkable_check: プレイヤー通行可否チェック
#     _enemy_spawnable_check: 敵出現可否チェック
#     _enemy_walkable_check: 敵通行可否チェック
#     _appearance_type_option: 見た目種別（color/path）選択UI
#     _appearance_value_edit: 色コードまたは画像パス編集欄
#     _color_picker: 色選択ボタン
#     _preview_color: 色プレビュー矩形
#     _preview_texture: 画像プレビュー矩形
#     _preview_note: プレビュー補足ラベル
#     _status_label: 検証・保存結果表示ラベル
#   ]
# }
extends Control

const BlockEditorModel = preload("res://developer/block_editor_model.gd")

var _content_root: String = ""
var _entries: Array[Dictionary] = []
var _selected_path: String = ""
var _current_data: Dictionary = {}

var _block_list: ItemList
var _id_edit: LineEdit
var _name_edit: LineEdit
var _player_walkable_check: CheckBox
var _enemy_spawnable_check: CheckBox
var _enemy_walkable_check: CheckBox
var _appearance_type_option: OptionButton
var _appearance_value_edit: LineEdit
var _color_picker: ColorPickerButton
var _preview_color: ColorRect
var _preview_texture: TextureRect
var _preview_note: Label
var _status_label: Label


# {
#   責務: [_ready: コンテンツルートを解決し、UIを構築してブロック一覧を読み込みます]
#   処理: [
#     1: _content_rootが空ならBlockEditorModel.resolve_content_rootで解決します
#     2: UIノードツリーを構築して初期一覧を読み込みます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	if _content_root.is_empty():
		_content_root = BlockEditorModel.resolve_content_root()
	_build_ui()
	reload_blocks()


# {
#   責務: [set_content_root: 参照・保存先のコンテンツルートを差し替え、UI構築済みなら一覧を再読込します]
#   処理: [
#     1: _content_rootを正規化して更新します
#     2: _block_listが生成済みであればreload_blocksを呼びます
#   ]
#   引数: [root_path: 差し替えるコンテンツルートパス（String）]
#   戻り値: [result: なし]
# }
func set_content_root(root_path: String) -> void:
	_content_root = BlockEditorModel.resolve_content_root(root_path)
	if _block_list != null:
		reload_blocks()


# {
#   責務: [reload_blocks: data/blocks配下の一覧を再取得し、選択状態を保ってUIを更新します]
#   処理: [
#     1: BlockEditorModel.list_blocksで全JSONを取得します
#     2: ItemListを再構築し、可能な限り既存の選択IDまたは先頭を選択します
#   ]
#   引数: [preferred_id: 再読込後に優先して選択するブロックID（String）]
#   戻り値: [result: なし]
# }
func reload_blocks(preferred_id: String = "") -> void:
	_entries = BlockEditorModel.list_blocks(_content_root)
	if _block_list != null:
		_block_list.clear()
		for entry in _entries:
			var label := "%s (%s)" % [String(entry.get("display_name", "")), String(entry.get("id", ""))]
			if not bool(entry.get("valid", false)):
				label = "[要修正] %s" % label
			_block_list.add_item(label)
	if _entries.is_empty():
		_selected_path = ""
		_current_data = {}
		_set_status("data/blocks にブロック定義JSONが見つかりません。", false)
		return
	var target_index := 0
	if not preferred_id.is_empty():
		for i in range(_entries.size()):
			if String(_entries[i].get("id", "")) == preferred_id:
				target_index = i
				break
	select_block_by_index(target_index)


# {
#   責務: [select_block_by_index: 一覧の指定インデックスにあるブロックを読み込みフォームとプレビューへ反映します]
#   処理: [
#     1: 範囲外インデックスを無視します
#     2: BlockEditorModel.load_blockで読み込み、失敗時はフォームを既定値へ戻してエラーを表示します
#     3: 成功時はフォーム・プレビューを更新し、内容に誤りがあればエラー表示を残します
#   ]
#   引数: [index: 一覧のインデックス（int）]
#   戻り値: [result: なし]
# }
func select_block_by_index(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	var entry: Dictionary = _entries[index]
	_selected_path = String(entry.get("absolute_path", ""))
	if _block_list != null and not _block_list.is_selected(index):
		_block_list.select(index)
	var loaded := BlockEditorModel.load_block(_selected_path)
	if not bool(loaded.get("ok", false)):
		# 前に選んだブロックの内容が残らないよう、フォームを既定値へ戻します
		_current_data = {}
		_apply_data_to_form(_current_data)
		_set_status(String(loaded.get("error", "読込に失敗しました。")), true)
		return
	_current_data = (loaded.get("data", {}) as Dictionary).duplicate(true)
	_apply_data_to_form(_current_data)
	# フォームは不正な値を表示できないため、ファイル内容の誤りをここで知らせます
	var validation := BlockEditorModel.validate_block(_current_data)
	if not bool(validation.get("ok", false)):
		var errs: Array = validation.get("errors", [])
		_set_status("要修正: %s: %s" % [String(entry.get("file_name", "")), "; ".join(PackedStringArray(errs))], true)
		return
	_set_status("読込完了: %s (%d 件)" % [String(entry.get("file_name", "")), _entries.size()], false)


# {
#   責務: [select_block_by_id: ブロックIDを検索して該当項目を選択します]
#   処理: [1: _entries内からid一致項目を探してselect_block_by_indexを呼びます]
#   引数: [block_id: 選択するブロックID（String）]
#   戻り値: [result: 該当項目を見つけて選択できたらtrue（bool）]
# }
func select_block_by_id(block_id: String) -> bool:
	for i in range(_entries.size()):
		if String(_entries[i].get("id", "")) == block_id:
			select_block_by_index(i)
			return true
	return false


# {
#   責務: [get_selected_id: 現在フォームに入力されているブロックIDを返します]
#   処理: [1: _id_editまたは_current_dataからID文字列を返します]
#   引数: []
#   戻り値: [result: 現在のブロックID（String）]
# }
func get_selected_id() -> String:
	if _id_edit != null:
		return _id_edit.text.strip_edges()
	return String(_current_data.get("id", ""))


# {
#   責務: [create_new_block: 新規ブロック定義を作成し、未保存下書きとしてフォームへ反映します]
#   処理: [
#     1: block_id省略時は重複しないnew_block連番IDを生成します
#     2: 既定辞書をフォームとプレビューへ反映し、読込元がない下書きとして選択パスを空にします
#   ]
#   引数: [
#     block_id: 新規ブロックID（省略時は自動採番）（String）
#     display_name: 新規ブロック表示名（String）
#   ]
#   戻り値: [result: 作成した新規ブロック定義辞書（Dictionary）]
# }
func create_new_block(block_id: String = "", display_name: String = "") -> Dictionary:
	var candidate_id := block_id.strip_edges()
	if candidate_id.is_empty():
		var idx := 1
		while true:
			var trial := "new_block_%d" % idx
			var dest := BlockEditorModel.resolve_blocks_dir(_content_root).path_join("%s.json" % trial)
			if not FileAccess.file_exists(dest):
				candidate_id = trial
				break
			idx += 1
	var label := display_name.strip_edges()
	if label.is_empty():
		label = "新しいブロック"
	_current_data = BlockEditorModel.create_default_block(candidate_id, label)
	# 保存先は保存時のIDから決めるため、下書きには読込元を持たせません
	_selected_path = ""
	_apply_data_to_form(_current_data)
	_set_status("新規ブロックを作成しました（未保存）: %s" % candidate_id, false)
	return _current_data.duplicate(true)


# {
#   責務: [collect_current_data: フォーム入力値を未知キー保持のまま辞書へ集約します]
#   処理: [1: _current_dataをベースにBlockEditorModel.merge_block_fieldsで全入力項目を反映します]
#   引数: []
#   戻り値: [result: 編集済みブロック定義辞書（Dictionary）]
# }
func collect_current_data() -> Dictionary:
	var app_type := "color"
	if _appearance_type_option != null and _appearance_type_option.selected >= 0:
		var idx := _appearance_type_option.selected
		if idx < BlockEditorModel.APPEARANCE_TYPES.size():
			app_type = BlockEditorModel.APPEARANCE_TYPES[idx]
	var updates := {
		"id": _id_edit.text.strip_edges() if _id_edit != null else String(_current_data.get("id", "")),
		"display_name": _name_edit.text.strip_edges() if _name_edit != null else String(_current_data.get("display_name", "")),
		"player_walkable":
		(
			_player_walkable_check.button_pressed
			if _player_walkable_check != null
			else bool(_current_data.get("player_walkable", true))
		),
		"enemy_spawnable":
		(
			_enemy_spawnable_check.button_pressed
			if _enemy_spawnable_check != null
			else bool(_current_data.get("enemy_spawnable", false))
		),
		"enemy_walkable":
		(
			_enemy_walkable_check.button_pressed
			if _enemy_walkable_check != null
			else bool(_current_data.get("enemy_walkable", true))
		),
		"appearance":
		{
			"type": app_type,
			"value": _appearance_value_edit.text.strip_edges() if _appearance_value_edit != null else "",
		},
	}
	return BlockEditorModel.merge_block_fields(_current_data, updates)


# {
#   責務: [validate_current_block: 現在のフォーム内容を検証しステータスラベルへ結果を表示します]
#   処理: [1: collect_current_dataの結果をBlockEditorModel.validate_blockへ渡します]
#   引数: []
#   戻り値: [result: ok・errorsを持つ検証結果辞書（Dictionary）]
# }
func validate_current_block() -> Dictionary:
	var data := collect_current_data()
	var result := BlockEditorModel.validate_block(data)
	if bool(result.get("ok", false)):
		_set_status("検証OK: %s" % String(data.get("id", "")), false)
	else:
		var errs: Array = result.get("errors", [])
		_set_status("検証NG: %s" % "; ".join(PackedStringArray(errs)), true)
	return result


# {
#   責務: [save_current_block: 現在のフォーム内容を現在のIDのファイルへ保存し一覧を再読込します]
#   処理: [
#     1: collect_current_dataをBlockEditorModel.save_edited_blockで保存します
#     2: 成功時は一覧を再読込し、保存したファイルを選択します
#     3: IDを変えて別ファイルになった場合は、旧ファイルを残したことを表示します
#     4: 失敗時は拒否理由を表示し、フォーム内容を保ちます
#   ]
#   引数: []
#   戻り値: [result: 保存結果辞書（Dictionary）]
# }
func save_current_block() -> Dictionary:
	var source := _selected_path
	var result := BlockEditorModel.save_edited_block(collect_current_data(), _content_root, source)
	if not bool(result.get("ok", false)):
		var errs: Array = result.get("errors", [])
		_set_status("保存拒否: %s" % "; ".join(PackedStringArray(errs)), true)
		return result
	# 定義内IDが重複するファイルがあっても、保存したファイルを編集対象にします
	var written := String(result.get("written_path", ""))
	reload_blocks()
	_select_block_by_path(written)
	var message := "保存完了: %s" % written.get_file()
	# 元ファイルはマップなどから参照され得るため削除せず、利用者へ知らせます
	if not source.is_empty() and source != written:
		message += "（旧ファイル %s は残しています。不要なら削除してください。）" % source.get_file()
	_set_status(message, false)
	return result


# {
#   責務: [_select_block_by_path: ファイルの絶対パスが一致する一覧項目を選択します]
#   処理: [1: _entries内からabsolute_path一致項目を探してselect_block_by_indexを呼びます]
#   引数: [file_path: 選択するJSONの絶対パス（String）]
#   戻り値: [result: なし]
# }
func _select_block_by_path(file_path: String) -> void:
	for i in range(_entries.size()):
		if String(_entries[i].get("absolute_path", "")) == file_path:
			select_block_by_index(i)
			return


# {
#   責務: [_apply_data_to_form: ブロック定義辞書の内容を型を確かめて各編集コントロールとプレビューへ反映します]
#   処理: [
#     1: 文字列・真偽値として正しい値だけを入力欄へ設定し、型が違う値は空欄か既定値にします
#     2: _update_previewを呼びます
#   ]
#   引数: [data: 表示するブロック定義辞書（Dictionary）]
#   戻り値: [result: なし]
# }
func _apply_data_to_form(data: Dictionary) -> void:
	# 壊れたJSONの値を直接変換すると実行時エラーになるため、型を確かめて取り出します
	if _id_edit != null:
		_id_edit.text = _text_or(data, "id", "")
	if _name_edit != null:
		_name_edit.text = _text_or(data, "display_name", "")
	if _player_walkable_check != null:
		_player_walkable_check.button_pressed = _flag_or(data, "player_walkable", true)
	if _enemy_spawnable_check != null:
		_enemy_spawnable_check.button_pressed = _flag_or(data, "enemy_spawnable", false)
	if _enemy_walkable_check != null:
		_enemy_walkable_check.button_pressed = _flag_or(data, "enemy_walkable", true)
	var app: Dictionary = data.get("appearance", {}) if data.get("appearance") is Dictionary else {}
	var app_type := _text_or(app, "type", "color")
	var app_val := _text_or(app, "value", BlockEditorModel.DEFAULT_COLOR)
	if _appearance_type_option != null:
		var type_idx := BlockEditorModel.APPEARANCE_TYPES.find(app_type)
		_appearance_type_option.select(type_idx if type_idx >= 0 else 0)
	# 種別が壊れていても選択欄の表示と一致させ、前のブロックの色が残らないようにします
	var shown_type := app_type if BlockEditorModel.APPEARANCE_TYPES.has(app_type) else "color"
	if _appearance_value_edit != null:
		_appearance_value_edit.text = app_val
	if _color_picker != null:
		_color_picker.visible = (shown_type == "color")
		if shown_type == "color":
			_color_picker.color = BlockEditorModel.parse_color(app_val)
	_update_preview()


# {
#   責務: [_text_or: 辞書の値を表示用の文字列として型を確かめて返します]
#   処理: [
#     1: キーがなければfallbackを返します
#     2: 値が文字列ならその値を、型が違えば保存させないため空文字を返します
#   ]
#   引数: [
#     data: 参照する辞書（Dictionary）
#     key: 参照するキー（String）
#     fallback: キーがない時の値（String）
#   ]
#   戻り値: [result: 表示する文字列（String）]
# }
func _text_or(data: Dictionary, key: String, fallback: String) -> String:
	if not data.has(key):
		return fallback
	var value: Variant = data[key]
	return value if value is String else ""


# {
#   責務: [_flag_or: 辞書の値が真偽値ならその値を、それ以外なら代替値を返します]
#   処理: [1: キーの値の型を確認して返します]
#   引数: [
#     data: 参照する辞書（Dictionary）
#     key: 参照するキー（String）
#     fallback: キーがないか真偽値でない時の値（bool）
#   ]
#   戻り値: [result: チェック欄へ設定する値（bool）]
# }
func _flag_or(data: Dictionary, key: String, fallback: bool) -> bool:
	var value: Variant = data.get(key, fallback)
	return value if value is bool else fallback


# {
#   責務: [_update_preview: 現在のappearance設定に応じて色矩形または画像プレビューを更新します]
#   処理: [
#     1: type=colorならColorRectにHexカラーを表示します
#     2: type=pathならassets/配下の画像を読み込んでTextureRectへ表示します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _update_preview() -> void:
	if _preview_color == null or _preview_texture == null or _preview_note == null:
		return
	var app_type := "color"
	if _appearance_type_option != null and _appearance_type_option.selected >= 0:
		var idx := _appearance_type_option.selected
		if idx < BlockEditorModel.APPEARANCE_TYPES.size():
			app_type = BlockEditorModel.APPEARANCE_TYPES[idx]
	var app_val := _appearance_value_edit.text.strip_edges() if _appearance_value_edit != null else ""
	if _color_picker != null:
		_color_picker.visible = (app_type == "color")
	if app_type == "color":
		_preview_color.visible = true
		_preview_texture.visible = false
		if BlockEditorModel.is_valid_hex_color(app_val):
			_preview_color.color = BlockEditorModel.parse_color(app_val)
			_preview_note.text = "色プレビュー: %s" % app_val
		else:
			_preview_color.color = Color(0.5, 0.2, 0.2, 1.0)
			_preview_note.text = "不正な色形式: %s" % app_val
	else:
		_preview_color.visible = false
		_preview_texture.visible = true
		if not BlockEditorModel.is_valid_asset_relative_path(app_val):
			_preview_texture.texture = null
			_preview_note.text = "不正な画像パス: %s" % app_val
			return
		var img_path := BlockEditorModel.resolve_assets_dir(_content_root).path_join(app_val)
		if not FileAccess.file_exists(img_path):
			_preview_texture.texture = null
			_preview_note.text = "画像ファイル未配置: assets/%s" % app_val
			return
		var img := Image.load_from_file(img_path)
		if img == null or img.is_empty():
			_preview_texture.texture = null
			_preview_note.text = "画像の読込に失敗: assets/%s" % app_val
			return
		_preview_texture.texture = ImageTexture.create_from_image(img)
		_preview_note.text = "画像プレビュー: assets/%s (%dx%d)" % [app_val, img.get_width(), img.get_height()]


# {
#   責務: [_build_ui: ブロックエディタのレイアウトと操作UIノードツリーを構築します]
#   処理: [
#     1: 上部ツールバー（再読込・新規作成・検証・保存）を配置します
#     2: 左側にブロック一覧、右側に編集フォームとプレビュー領域を配置します
#     3: 下部ステータスバーを配置して各シグナルを接続します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 8)
	margin.add_child(root_box)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	root_box.add_child(toolbar)

	var title := Label.new()
	title.text = "Kadoka ブロック・地形エディタ"
	toolbar.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)

	var reload_btn := Button.new()
	reload_btn.name = "ReloadButton"
	reload_btn.text = "再読込"
	reload_btn.pressed.connect(func() -> void: reload_blocks(get_selected_id()))
	toolbar.add_child(reload_btn)

	var new_btn := Button.new()
	new_btn.name = "NewButton"
	new_btn.text = "新規作成"
	new_btn.pressed.connect(func() -> void: create_new_block())
	toolbar.add_child(new_btn)

	var validate_btn := Button.new()
	validate_btn.name = "ValidateButton"
	validate_btn.text = "検証"
	validate_btn.pressed.connect(validate_current_block)
	toolbar.add_child(validate_btn)

	var save_btn := Button.new()
	save_btn.name = "SaveButton"
	save_btn.text = "保存"
	save_btn.pressed.connect(save_current_block)
	toolbar.add_child(save_btn)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 240
	root_box.add_child(split)

	_block_list = ItemList.new()
	_block_list.name = "BlockList"
	_block_list.custom_minimum_size = Vector2(220, 0)
	_block_list.item_selected.connect(select_block_by_index)
	split.add_child(_block_list)

	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_box.add_theme_constant_override("separation", 10)
	split.add_child(right_box)

	var form := GridContainer.new()
	form.columns = 2
	form.add_theme_constant_override("h_separation", 12)
	form.add_theme_constant_override("v_separation", 8)
	right_box.add_child(form)

	form.add_child(_make_label("ID"))
	_id_edit = LineEdit.new()
	_id_edit.name = "IdEdit"
	_id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(_id_edit)

	form.add_child(_make_label("表示名"))
	_name_edit = LineEdit.new()
	_name_edit.name = "DisplayNameEdit"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(_name_edit)

	form.add_child(_make_label("通行・出現設定"))
	var flags_box := VBoxContainer.new()
	_player_walkable_check = CheckBox.new()
	_player_walkable_check.name = "PlayerWalkableCheck"
	_player_walkable_check.text = "プレイヤー通行可 (player_walkable)"
	flags_box.add_child(_player_walkable_check)
	_enemy_spawnable_check = CheckBox.new()
	_enemy_spawnable_check.name = "EnemySpawnableCheck"
	_enemy_spawnable_check.text = "敵出現可 (enemy_spawnable)"
	flags_box.add_child(_enemy_spawnable_check)
	_enemy_walkable_check = CheckBox.new()
	_enemy_walkable_check.name = "EnemyWalkableCheck"
	_enemy_walkable_check.text = "敵通行可 (enemy_walkable)"
	flags_box.add_child(_enemy_walkable_check)
	form.add_child(flags_box)

	form.add_child(_make_label("見た目種別"))
	_appearance_type_option = OptionButton.new()
	_appearance_type_option.name = "AppearanceTypeOption"
	for app_type in BlockEditorModel.APPEARANCE_TYPES:
		_appearance_type_option.add_item(app_type)
	_appearance_type_option.item_selected.connect(func(_idx: int) -> void: _update_preview())
	form.add_child(_appearance_type_option)

	form.add_child(_make_label("色 / 画像パス"))
	var val_box := HBoxContainer.new()
	val_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val_box.add_theme_constant_override("separation", 8)
	_appearance_value_edit = LineEdit.new()
	_appearance_value_edit.name = "AppearanceValueEdit"
	_appearance_value_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_appearance_value_edit.text_changed.connect(func(_txt: String) -> void: _update_preview())
	val_box.add_child(_appearance_value_edit)
	_color_picker = ColorPickerButton.new()
	_color_picker.name = "ColorPickerButton"
	_color_picker.custom_minimum_size = Vector2(48, 0)
	_color_picker.color_changed.connect(_on_color_picked)
	val_box.add_child(_color_picker)
	form.add_child(val_box)

	var preview_box := HBoxContainer.new()
	preview_box.add_theme_constant_override("separation", 12)
	right_box.add_child(preview_box)

	var preview_frame := PanelContainer.new()
	preview_frame.custom_minimum_size = Vector2(96, 96)
	preview_box.add_child(preview_frame)

	_preview_color = ColorRect.new()
	_preview_color.name = "PreviewColor"
	_preview_color.custom_minimum_size = Vector2(80, 80)
	preview_frame.add_child(_preview_color)

	_preview_texture = TextureRect.new()
	_preview_texture.name = "PreviewTexture"
	_preview_texture.custom_minimum_size = Vector2(80, 80)
	_preview_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_texture.visible = false
	preview_frame.add_child(_preview_texture)

	_preview_note = Label.new()
	_preview_note.name = "PreviewNote"
	_preview_note.text = "プレビュー"
	_preview_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_box.add_child(_preview_note)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.text = "準備完了"
	root_box.add_child(_status_label)


# {
#   責務: [_make_label: フォーム用の左揃え見出しラベルを生成します]
#   処理: [1: 指定テキストのLabelを生成して最小幅を設定します]
#   引数: [text: ラベルに表示する見出し文言（String）]
#   戻り値: [result: 生成したLabelノード（Label）]
# }
func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(130, 0)
	return label


# {
#   責務: [_on_color_picked: ColorPickerButtonの変更をHex文字列へ変換して入力欄とプレビューに反映します]
#   処理: [1: RGBA色を#RRGGBB文字列へ整形してLineEditへ代入しプレビューを更新します]
#   引数: [color: 選択された色（Color）]
#   戻り値: [result: なし]
# }
func _on_color_picked(color: Color) -> void:
	if _appearance_value_edit != null:
		_appearance_value_edit.text = "#%s" % color.to_html(false).to_upper()
	_update_preview()


# {
#   責務: [_set_status: ステータスラベルの文言と色（通常・エラー）を更新します]
#   処理: [1: ラベルのtextとfont_colorを設定します]
#   引数: [
#     message: 表示するメッセージ（String）
#     is_error: エラー表示にするかどうか（bool）
#   ]
#   戻り値: [result: なし]
# }
func _set_status(message: String, is_error: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = message
	var color := Color(0.95, 0.4, 0.4) if is_error else Color(0.65, 0.95, 0.65)
	_status_label.add_theme_color_override("font_color", color)
