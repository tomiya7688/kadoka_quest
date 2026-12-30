# {
#   責務: [developer_hub: 正規data/JSONをカテゴリ別に一覧・編集・検証・保存する独立したGodot開発者ツール画面です]
#   フィールド: [
#     _content_root: 対象とするコンテンツルートパス
#     _current_category: 現在選択中のカテゴリ名
#     _entries: 現在カテゴリのJSONファイル一覧
#     _selected_entry: 現在編集中のJSONファイル情報
#     _category_option: カテゴリ選択UI
#     _file_list: ファイル一覧UI
#     _path_label: 選択ファイルパス表示ラベル
#     _editor: JSON編集用TextEdit
#     _status_label: 検証・保存結果表示ラベル
#     _reload_button: 再読込ボタン
#     _validate_button: 検証ボタン
#     _save_button: 保存ボタン
#   ]
# }
extends Control

const DataCatalogEditor = preload("res://developer/data_catalog_editor.gd")

var _content_root: String = ""
var _current_category: String = "species"
var _entries: Array[Dictionary] = []
var _selected_entry: Dictionary = {}

var _category_option: OptionButton
var _file_list: ItemList
var _path_label: Label
var _editor: TextEdit
var _status_label: Label
var _reload_button: Button
var _validate_button: Button
var _save_button: Button


# {
#   責務: [_ready: コンテンツルートを解決し、UIを構築して初期カテゴリを読み込みます]
#   処理: [
#     1: _content_rootが空ならDataCatalogEditor.resolve_content_rootで解決します
#     2: UIノードツリーを構築してシグナルを接続します
#     3: 初期カテゴリ一覧を読み込みます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	if _content_root.is_empty():
		_content_root = DataCatalogEditor.resolve_content_root()
	_build_ui()
	_populate_categories()
	select_category(_current_category)


# {
#   責務: [set_content_root: 参照・保存先のコンテンツルートを差し替え、UI構築済みであれば一覧を再読込します]
#   処理: [
#     1: _content_rootを正規化して更新します
#     2: _file_list生成済みであれば現在のカテゴリを再読込します
#   ]
#   引数: [root_path: 差し替えるコンテンツルートパス（String）]
#   戻り値: [result: なし]
# }
func set_content_root(root_path: String) -> void:
	_content_root = DataCatalogEditor.resolve_content_root(root_path)
	if _file_list != null:
		reload_current_category()


# {
#   責務: [select_category: 指定カテゴリへ切り替え、ファイル一覧を再構築して先頭項目を開きます]
#   処理: [
#     1: _current_categoryを更新し、OptionButtonの選択位置を同期します
#     2: reload_current_categoryを呼び出します
#   ]
#   引数: [category: 選択するカテゴリ名（String）]
#   戻り値: [result: なし]
# }
func select_category(category: String) -> void:
	var categories := DataCatalogEditor.list_categories()
	if not categories.has(category):
		_set_status("未知のカテゴリです: %s" % category, true)
		return
	_current_category = category
	if _category_option != null:
		var idx := categories.find(category)
		if idx >= 0 and _category_option.selected != idx:
			_category_option.select(idx)
	reload_current_category()


# {
#   責務: [reload_current_category: 現在カテゴリのJSONファイル一覧を再取得し、ファイルリストとエディタを更新します]
#   処理: [
#     1: DataCatalogEditor.list_filesで最新一覧を取得します
#     2: ItemListへ全項目を追加し、1件以上あれば先頭ファイルを選択します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func reload_current_category() -> void:
	_entries = DataCatalogEditor.list_files(_current_category, _content_root)
	_selected_entry = {}
	if _file_list != null:
		_file_list.clear()
		for entry in _entries:
			_file_list.add_item(String(entry.get("display_name", "")))
	if _entries.is_empty():
		if _path_label != null:
			_path_label.text = "（ファイルなし）"
		if _editor != null:
			_editor.text = ""
		_set_status("カテゴリ '%s' にJSONファイルが見つかりません。" % _current_category, false)
		return
	select_file_by_index(0)


# {
#   責務: [select_file_by_index: 一覧の指定インデックスにあるJSONファイルを読み込んでエディタへ表示します]
#   処理: [
#     1: 範囲外インデックスを安全に拒否します
#     2: DataCatalogEditor.load_file_textでUTF-8本文を取得してTextEditへ反映します
#   ]
#   引数: [index: ファイル一覧のインデックス（int）]
#   戻り値: [result: なし]
# }
func select_file_by_index(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	_selected_entry = _entries[index]
	if _file_list != null and not _file_list.is_selected(index):
		_file_list.select(index)
	var abs_path := String(_selected_entry.get("absolute_path", ""))
	var rel_path := String(_selected_entry.get("relative_path", ""))
	if _path_label != null:
		_path_label.text = "%s/%s" % [_current_category, rel_path]
	var loaded := DataCatalogEditor.load_file_text(abs_path)
	if not bool(loaded.get("ok", false)):
		if _editor != null:
			_editor.text = ""
		_set_status(String(loaded.get("error", "読込に失敗しました。")), true)
		return
	if _editor != null:
		_editor.text = String(loaded.get("text", ""))
	_set_status("読込完了: %s (%d 件)" % [rel_path, _entries.size()], false)


# {
#   責務: [validate_current_text: 現在エディタ上のJSONテキストを構文および必須キー検証しステータス表示を更新します]
#   処理: [
#     1: 選択ファイル未指定時はエラー辞書を返します
#     2: DataCatalogEditor.validate_json_textの結果をステータスラベルへ表示して返します
#   ]
#   引数: []
#   戻り値: [result: 検証結果辞書（Dictionary）]
# }
func validate_current_text() -> Dictionary:
	if _selected_entry.is_empty():
		_set_status("検証対象のファイルが選択されていません。", true)
		return {"ok": false, "errors": ["検証対象のファイルが選択されていません。"], "data": null}
	var rel_path := String(_selected_entry.get("relative_path", ""))
	var text := _editor.text if _editor != null else ""
	var result := DataCatalogEditor.validate_json_text(_current_category, rel_path, text)
	if bool(result.get("ok", false)):
		_set_status("検証OK: %s" % rel_path, false)
	else:
		var errs: Array = result.get("errors", [])
		_set_status("検証NG: %s" % "; ".join(PackedStringArray(errs)), true)
	return result


# {
#   責務: [save_current_text: 現在エディタ上のJSONを検証・整形して元ファイルへ安全に保存します]
#   処理: [
#     1: 選択ファイル未指定時はエラー辞書を返します
#     2: DataCatalogEditor.save_file_textを呼び、成功時は整形済み本文をエディタへ反映します
#   ]
#   引数: []
#   戻り値: [result: 保存結果辞書（Dictionary）]
# }
func save_current_text() -> Dictionary:
	if _selected_entry.is_empty():
		_set_status("保存対象のファイルが選択されていません。", true)
		return {"ok": false, "errors": ["保存対象のファイルが選択されていません。"], "written_path": ""}
	var abs_path := String(_selected_entry.get("absolute_path", ""))
	var rel_path := String(_selected_entry.get("relative_path", ""))
	var text := _editor.text if _editor != null else ""
	var result := DataCatalogEditor.save_file_text(_current_category, abs_path, text, rel_path)
	if bool(result.get("ok", false)):
		if _editor != null:
			_editor.text = String(result.get("formatted_text", text))
		_set_status("保存完了: %s" % rel_path, false)
	else:
		var errs: Array = result.get("errors", [])
		_set_status("保存拒否: %s" % "; ".join(PackedStringArray(errs)), true)
	return result


# {
#   責務: [_build_ui: Developer Hubのレイアウトと操作UIノードを構築します]
#   処理: [
#     1: 外側余白と縦レイアウトを配置します
#     2: 上部ツールバー・中央分割ビュー（一覧/TextEdit）・下部ステータスバーを構築してシグナルを接続します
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
	title.text = "Kadoka Developer Hub"
	toolbar.add_child(title)

	_category_option = OptionButton.new()
	_category_option.name = "CategoryOption"
	_category_option.custom_minimum_size = Vector2(140, 0)
	_category_option.item_selected.connect(_on_category_item_selected)
	toolbar.add_child(_category_option)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)

	_reload_button = Button.new()
	_reload_button.name = "ReloadButton"
	_reload_button.text = "再読込"
	_reload_button.pressed.connect(reload_current_category)
	toolbar.add_child(_reload_button)

	_validate_button = Button.new()
	_validate_button.name = "ValidateButton"
	_validate_button.text = "検証"
	_validate_button.pressed.connect(validate_current_text)
	toolbar.add_child(_validate_button)

	_save_button = Button.new()
	_save_button.name = "SaveButton"
	_save_button.text = "保存"
	_save_button.pressed.connect(save_current_text)
	toolbar.add_child(_save_button)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 240
	root_box.add_child(split)

	_file_list = ItemList.new()
	_file_list.name = "FileList"
	_file_list.custom_minimum_size = Vector2(200, 0)
	_file_list.item_selected.connect(select_file_by_index)
	split.add_child(_file_list)

	var editor_box := VBoxContainer.new()
	editor_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(editor_box)

	_path_label = Label.new()
	_path_label.name = "PathLabel"
	_path_label.text = "（未選択）"
	editor_box.add_child(_path_label)

	_editor = TextEdit.new()
	_editor.name = "JsonEditor"
	_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor_box.add_child(_editor)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.text = "準備完了"
	root_box.add_child(_status_label)


# {
#   責務: [_populate_categories: カテゴリ選択OptionButtonへ利用可能なカテゴリ名を登録します]
#   処理: [1: OptionButtonを初期化してDataCatalogEditor.list_categoriesの項目を順番に追加します]
#   引数: []
#   戻り値: [result: なし]
# }
func _populate_categories() -> void:
	_category_option.clear()
	for category in DataCatalogEditor.list_categories():
		_category_option.add_item(category)


# {
#   責務: [_on_category_item_selected: OptionButtonの選択変更をselect_categoryへ委譲します]
#   処理: [1: 選択インデックスからカテゴリ名を取得してselect_categoryを呼びます]
#   引数: [index: 選択されたカテゴリのインデックス（int）]
#   戻り値: [result: なし]
# }
func _on_category_item_selected(index: int) -> void:
	var categories := DataCatalogEditor.list_categories()
	if index >= 0 and index < categories.size():
		select_category(categories[index])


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
