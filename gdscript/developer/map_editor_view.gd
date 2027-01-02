# {
#   責務: [map_editor_view: マップ選択・タイルグリッド描画とクリック編集・パレット・イベント編集・野生出現Lvレンジ編集・検証・保存・Undo/Redoを備えた独立Godotマップエディタ画面です]
#   フィールド: [
#     TILE_SIZE_PX: キャンバス描画時の1タイル基準サイズ（ピクセル）
#     _content_root: 参照・保存先のコンテンツルートパス
#     _model: マップ編集の純粋ロジックモデル
#     _maps: data/maps配下で検出されたマップ一覧
#     _palette: 利用可能なタイルID一覧
#     _selected_tile_id: 現在パレットで選択中のタイルID
#     _selected_event_index: 現在選択中のイベント配列インデックス
#     _selected_spawn_index: 現在選択中の出現エントリ配列インデックス
#     _map_option: マップ選択ドロップダウン
#     _palette_list: タイルパレット一覧
#     _canvas: タイルグリッド描画・クリック編集キャンバス
#     _status_label: 検証・保存・操作結果表示ラベル
#     _undo_button: Undoボタン
#     _redo_button: Redoボタン
#     _event_list: イベント一覧リスト
#     _event_id_edit: イベントID入力欄
#     _event_type_edit: イベント種別入力欄
#     _event_x_spin: イベントX座標入力欄
#     _event_y_spin: イベントY座標入力欄
#     _event_text_edit: イベントテキスト入力欄
#     _event_extra_edit: 未知キーを含むイベント追加JSON編集欄
#     _spawn_list: 野生出現テーブル一覧
#     _spawn_species_edit: 種族ID入力欄
#     _spawn_weight_spin: 出現重み入力欄
#     _spawn_min_lv_spin: 最小出現レベル入力欄
#     _spawn_max_lv_spin: 最大出現レベル入力欄
#     _spawn_pop_rate_spin: 出現エントリpop_rate入力欄
#     _spawn_ai_weights_edit: 出現エントリai_weights JSON入力欄
#     _map_pop_rate_spin: マップ全体pop_rate入力欄
#     _map_ai_weights_edit: マップ全体ai_weights JSON入力欄
#   ]
# }
extends Control

const MapEditorModel = preload("res://developer/map_editor_model.gd")

const TILE_SIZE_PX: int = 24


# {
#   責務: [TileGridCanvas: マップのタイルグリッド・イベント位置マーカーを描画し、クリック座標をタイル編集コールバックへ渡します]
#   フィールド: [
#     _model: 描画対象のMapEditorModel
#     _tile_size: 1タイルの表示ピクセルサイズ
#     _on_tile_clicked: タイルクリック時に呼び出すCallable(x: int, y: int)
#   ]
# }
class TileGridCanvas:
	extends Control

	var _model: MapEditorModel = null
	var _tile_size: int = 24
	var _on_tile_clicked: Callable = Callable()

	# {
	#   責務: [configure: 描画対象モデル・タイルサイズ・クリック時のコールバックを設定し再描画します]
	#   処理: [
	#     1: メンバ変数を更新します
	#     2: マップ寸法に応じてcustom_minimum_sizeを更新し、queue_redrawを呼び出します
	#   ]
	#   引数: [
	#     model: 描画対象のMapEditorModel（MapEditorModel）
	#     tile_size: 1タイルあたりの描画ピクセルサイズ（int）
	#     on_tile_clicked: クリック座標通知先Callable（Callable）
	#   ]
	#   戻り値: [result: なし]
	# }
	func configure(model: MapEditorModel, tile_size: int, on_tile_clicked: Callable) -> void:
		_model = model
		_tile_size = max(8, tile_size)
		_on_tile_clicked = on_tile_clicked
		refresh_size()
		queue_redraw()

	# {
	#   責務: [refresh_size: 現在のマップ幅・高さに合わせてキャンバス最小サイズを更新します]
	#   処理: [1: width/height * _tile_sizeをcustom_minimum_sizeへ設定します]
	#   引数: []
	#   戻り値: [result: なし]
	# }
	func refresh_size() -> void:
		if _model == null or not _model.is_loaded():
			custom_minimum_size = Vector2(320, 240)
			return
		custom_minimum_size = Vector2(max(1, _model.get_width()) * _tile_size, max(1, _model.get_height()) * _tile_size)

	# {
	#   責務: [_draw: タイルグリッドとイベントマーカーを描画します]
	#   処理: [
	#     1: 全タイルの塗り色と枠線を描画します
	#     2: 各イベント位置に種別ごとの目印円を重ねます
	#   ]
	#   引数: []
	#   戻り値: [result: なし]
	# }
	func _draw() -> void:
		if _model == null or not _model.is_loaded():
			draw_rect(Rect2(Vector2.ZERO, size), Color(0.14, 0.14, 0.16), true)
			return
		var w := _model.get_width()
		var h := _model.get_height()
		for y in range(h):
			for x in range(w):
				var tile_id := _model.get_tile(x, y)
				var rect := Rect2(x * _tile_size, y * _tile_size, _tile_size, _tile_size)
				draw_rect(rect, _color_for_tile(tile_id), true)
				draw_rect(rect, Color(0.0, 0.0, 0.0, 0.16), false, 1.0)
		var events := _model.get_events()
		for ev in events:
			var ex := int(ev.get("x", -1))
			var ey := int(ev.get("y", -1))
			if ex < 0 or ey < 0 or ex >= w or ey >= h:
				continue
			var center := Vector2((ex + 0.5) * _tile_size, (ey + 0.5) * _tile_size)
			var ev_type := String(ev.get("type", ""))
			var marker_color := Color(0.98, 0.85, 0.25)
			if ev_type == "transition" or ev_type == "warp":
				marker_color = Color(0.35, 0.8, 1.0)
			elif ev_type == "place_use":
				marker_color = Color(0.95, 0.45, 0.95)
			elif ev_type == "fishing" or ev_type == "farming_plot":
				marker_color = Color(0.45, 0.95, 0.65)
			draw_circle(center, _tile_size * 0.28, marker_color)
			draw_arc(center, _tile_size * 0.28, 0.0, TAU, 12, Color(0.1, 0.1, 0.1), 1.5)

	# {
	#   責務: [_gui_input: 左クリック位置をタイル座標へ変換し、編集コールバックを呼び出します]
	#   処理: [1: 左クリック押下時に座標をタイル単位へ丸め、有効コールバックを呼びます]
	#   引数: [event: 入力イベント（InputEvent）]
	#   戻り値: [result: なし]
	# }
	func _gui_input(event: InputEvent) -> void:
		if not (event is InputEventMouseButton):
			return
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var tx := int(floor(mb.position.x / _tile_size))
			var ty := int(floor(mb.position.y / _tile_size))
			if _on_tile_clicked.is_valid():
				_on_tile_clicked.call(tx, ty)

	# {
	#   責務: [_color_for_tile: タイルIDに応じた視認性の高い表示色を返します]
	#   処理: [1: 既知タイルは固定色、未知タイルはハッシュ値ベースの安定色を返します]
	#   引数: [tile_id: タイルID文字列（String）]
	#   戻り値: [result: 描画色（Color）]
	# }
	static func _color_for_tile(tile_id: String) -> Color:
		match tile_id:
			"grass":
				return Color(0.36, 0.66, 0.32)
			"forest":
				return Color(0.16, 0.42, 0.2)
			"path":
				return Color(0.76, 0.64, 0.42)
			"wall":
				return Color(0.28, 0.28, 0.32)
			"water":
				return Color(0.24, 0.5, 0.82)
			"town":
				return Color(0.72, 0.72, 0.68)
			"fence":
				return Color(0.55, 0.36, 0.2)
			"sand":
				return Color(0.88, 0.8, 0.52)
			"floor":
				return Color(0.62, 0.54, 0.46)
			_:
				var h := float(abs(tile_id.hash()) % 360) / 360.0
				return Color.from_hsv(h, 0.4, 0.65)


var _content_root: String = ""
var _model: MapEditorModel = MapEditorModel.new()
var _maps: Array[Dictionary] = []
var _palette: Array[String] = []
var _selected_tile_id: String = "grass"
var _selected_event_index: int = -1
var _selected_spawn_index: int = -1

var _map_option: OptionButton
var _palette_list: ItemList
var _canvas: TileGridCanvas
var _status_label: Label
var _undo_button: Button
var _redo_button: Button

var _event_list: ItemList
var _event_id_edit: LineEdit
var _event_type_edit: LineEdit
var _event_x_spin: SpinBox
var _event_y_spin: SpinBox
var _event_text_edit: LineEdit
var _event_extra_edit: TextEdit

var _spawn_list: ItemList
var _spawn_species_edit: LineEdit
var _spawn_weight_spin: SpinBox
var _spawn_min_lv_spin: SpinBox
var _spawn_max_lv_spin: SpinBox
var _spawn_pop_rate_spin: SpinBox
var _spawn_ai_weights_edit: TextEdit
var _map_pop_rate_spin: SpinBox
var _map_ai_weights_edit: TextEdit


# {
#   責務: [_ready: コンテンツルートを解決してUIを構築し、マップ一覧を読み込みます]
#   処理: [
#     1: _content_rootが空ならMapEditorModel.resolve_content_rootで解決します
#     2: UIツリーを生成してシグナルを接続します
#     3: マップ一覧を読み込んで先頭マップを表示します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _ready() -> void:
	if _content_root.is_empty():
		_content_root = MapEditorModel.resolve_content_root()
	_build_ui()
	reload_maps()


# {
#   責務: [set_content_root: 対象コンテンツルートを差し替え、UI初期化済みなら一覧を再読込します]
#   処理: [
#     1: _content_rootを正規化して更新します
#     2: _map_option生成済みならreload_mapsを実行します
#   ]
#   引数: [root_path: 差し替えるコンテンツルートパス（String）]
#   戻り値: [result: なし]
# }
func set_content_root(root_path: String) -> void:
	_content_root = MapEditorModel.resolve_content_root(root_path)
	if _map_option != null:
		reload_maps()


# {
#   責務: [get_model: 編集モデルインスタンスへの参照を返します]
#   処理: [1: _modelを返します]
#   引数: []
#   戻り値: [result: MapEditorModelインスタンス（MapEditorModel）]
# }
func get_model() -> MapEditorModel:
	return _model


# {
#   責務: [reload_maps: コンテンツルート配下のマップ一覧を再取得して先頭マップを読み込みます]
#   処理: [
#     1: MapEditorModel.list_mapsでマップ一覧を収集します
#     2: _map_optionを再構築し、1件以上あれば先頭を選択して読み込みます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func reload_maps() -> void:
	_maps = MapEditorModel.list_maps(_content_root)
	if _map_option == null:
		return
	_map_option.clear()
	for entry in _maps:
		_map_option.add_item(String(entry.get("map_id", "")))
	if _maps.is_empty():
		_set_status("マップが見つかりません: %s" % _content_root)
		return
	_map_option.select(0)
	select_map_by_index(0)


# {
#   責務: [select_map_by_id: 指定map_idのマップを検索して読み込みます]
#   処理: [1: _mapsから一致IDを探してselect_map_by_indexへ委譲します]
#   引数: [map_id: 開くマップID（String）]
#   戻り値: [result: 一致マップを開けた場合true（bool）]
# }
func select_map_by_id(map_id: String) -> bool:
	for i in range(_maps.size()):
		if String(_maps[i].get("map_id", "")) == map_id:
			if _map_option != null:
				_map_option.select(i)
			return select_map_by_index(i)
	_set_status("指定マップが見つかりません: %s" % map_id)
	return false


# {
#   責務: [select_map_by_index: 一覧インデックス指定でマップを読み込み、全UIを更新します]
#   処理: [
#     1: _model.load_mapで読み込みます
#     2: 成功時にパレット・キャンバス・イベント一覧・出現一覧・Undo/Redo状態を同期します
#   ]
#   引数: [index: _maps配列のインデックス（int）]
#   戻り値: [result: 読込に成功したらtrue（bool）]
# }
func select_map_by_index(index: int) -> bool:
	if index < 0 or index >= _maps.size():
		return false
	var path := String(_maps[index].get("absolute_path", ""))
	var res := _model.load_map(path)
	if not bool(res.get("ok", false)):
		_set_status("読込失敗: %s" % ", ".join(PackedStringArray(res.get("errors", []))))
		return false
	_selected_event_index = -1
	_selected_spawn_index = -1
	_refresh_all_views()
	_set_status("読込完了: %s (%dx%d)" % [_model.get_map_id(), _model.get_width(), _model.get_height()])
	return true


# {
#   責務: [validate_current: 現在の編集内容を検証し、結果メッセージをステータスへ表示します]
#   処理: [1: _model.validate()を呼び、成否とエラー内容をステータスへ反映します]
#   引数: []
#   戻り値: [result: 検証結果辞書（Dictionary）]
# }
func validate_current() -> Dictionary:
	var res := _model.validate()
	if bool(res.get("ok", false)):
		_set_status("検証OK: %s" % _model.get_map_id())
	else:
		_set_status("検証エラー: %s" % "; ".join(PackedStringArray(res.get("errors", []))))
	return res


# {
#   責務: [save_current: 現在の編集内容を検証つきで整形保存し、結果を表示します]
#   処理: [1: _model.save_map()を呼び、成功時は保存パス、失敗時はエラー一覧を表示します]
#   引数: []
#   戻り値: [result: 保存結果辞書（Dictionary）]
# }
func save_current() -> Dictionary:
	var res := _model.save_map()
	if bool(res.get("ok", false)):
		_set_status("保存完了: %s" % String(res.get("written_path", "")))
	else:
		_set_status("保存拒否: %s" % "; ".join(PackedStringArray(res.get("errors", []))))
	return res


# {
#   責務: [_build_ui: マップエディタ全体のUIノードツリーをコードで構築します]
#   処理: [
#     1: 上部ツールバー（マップ選択・再読込・検証・保存・Undo/Redo）を構築します
#     2: 左にタイルパレット、中央にタイルグリッド、右にイベント/野生出現タブを配置します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 6)
	margin.add_child(root_box)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 6)
	root_box.add_child(toolbar)

	var map_label := Label.new()
	map_label.text = "マップ:"
	toolbar.add_child(map_label)

	_map_option = OptionButton.new()
	_map_option.custom_minimum_size = Vector2(200, 0)
	_map_option.item_selected.connect(select_map_by_index)
	toolbar.add_child(_map_option)

	var reload_btn := Button.new()
	reload_btn.text = "再読込"
	reload_btn.pressed.connect(reload_maps)
	toolbar.add_child(reload_btn)

	_undo_button = Button.new()
	_undo_button.text = "Undo"
	_undo_button.pressed.connect(_on_undo_pressed)
	toolbar.add_child(_undo_button)

	_redo_button = Button.new()
	_redo_button.text = "Redo"
	_redo_button.pressed.connect(_on_redo_pressed)
	toolbar.add_child(_redo_button)

	var validate_btn := Button.new()
	validate_btn.text = "検証"
	validate_btn.pressed.connect(validate_current)
	toolbar.add_child(validate_btn)

	var save_btn := Button.new()
	save_btn.text = "保存"
	save_btn.pressed.connect(save_current)
	toolbar.add_child(save_btn)

	_status_label = Label.new()
	_status_label.text = "準備完了"
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	toolbar.add_child(_status_label)

	var body := HSplitContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_box.add_child(body)

	var palette_box := VBoxContainer.new()
	palette_box.custom_minimum_size = Vector2(150, 0)
	body.add_child(palette_box)

	var palette_label := Label.new()
	palette_label.text = "タイルパレット"
	palette_box.add_child(palette_label)

	_palette_list = ItemList.new()
	_palette_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_palette_list.item_selected.connect(_on_palette_selected)
	palette_box.add_child(_palette_list)

	var right_split := HSplitContainer.new()
	right_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(right_split)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_split.add_child(scroll)

	_canvas = TileGridCanvas.new()
	_canvas.configure(_model, TILE_SIZE_PX, _on_canvas_tile_clicked)
	scroll.add_child(_canvas)

	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(320, 0)
	right_split.add_child(tabs)

	tabs.add_child(_build_event_tab())
	tabs.add_child(_build_spawn_tab())


# {
#   責務: [_build_event_tab: イベント一覧・編集パネル（place_use等の種別と未知キー保持JSON欄）を構築します]
#   処理: [1: 一覧・追加/更新/削除ボタン・基本入力欄・追加JSON欄を配置します]
#   引数: []
#   戻り値: [result: イベントタブ用のControl（Control）]
# }
func _build_event_tab() -> Control:
	var box := VBoxContainer.new()
	box.name = "イベント"
	box.add_theme_constant_override("separation", 4)

	_event_list = ItemList.new()
	_event_list.custom_minimum_size = Vector2(0, 140)
	_event_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_event_list.item_selected.connect(_on_event_selected)
	box.add_child(_event_list)

	var form := GridContainer.new()
	form.columns = 2
	box.add_child(form)

	form.add_child(_make_label("ID:"))
	_event_id_edit = LineEdit.new()
	_event_id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(_event_id_edit)

	form.add_child(_make_label("種別:"))
	_event_type_edit = LineEdit.new()
	_event_type_edit.placeholder_text = "sign / warp / place_use / fishing / farming_plot"
	_event_type_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(_event_type_edit)

	form.add_child(_make_label("X:"))
	_event_x_spin = _make_int_spin(0, 99999, 0)
	form.add_child(_event_x_spin)

	form.add_child(_make_label("Y:"))
	_event_y_spin = _make_int_spin(0, 99999, 0)
	form.add_child(_event_y_spin)

	form.add_child(_make_label("テキスト:"))
	_event_text_edit = LineEdit.new()
	_event_text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(_event_text_edit)

	box.add_child(_make_label("追加キーJSON（未知キー保持）:"))
	_event_extra_edit = TextEdit.new()
	_event_extra_edit.custom_minimum_size = Vector2(0, 90)
	_event_extra_edit.text = "{}"
	box.add_child(_event_extra_edit)

	var btns := HBoxContainer.new()
	box.add_child(btns)
	var add_btn := Button.new()
	add_btn.text = "追加"
	add_btn.pressed.connect(_on_event_add_pressed)
	btns.add_child(add_btn)
	var upd_btn := Button.new()
	upd_btn.text = "更新"
	upd_btn.pressed.connect(_on_event_update_pressed)
	btns.add_child(upd_btn)
	var del_btn := Button.new()
	del_btn.text = "削除"
	del_btn.pressed.connect(_on_event_remove_pressed)
	btns.add_child(del_btn)

	return box


# {
#   責務: [_build_spawn_tab: 野生出現テーブル・出現Lvレンジ・pop_rate・AI重み編集パネルを構築します]
#   処理: [1: 一覧・エントリ編集欄・マップ全体pop_rate/ai_weights欄・操作ボタンを配置します]
#   引数: []
#   戻り値: [result: 野生出現タブ用のControl（Control）]
# }
func _build_spawn_tab() -> Control:
	var box := VBoxContainer.new()
	box.name = "野生出現"
	box.add_theme_constant_override("separation", 4)

	_spawn_list = ItemList.new()
	_spawn_list.custom_minimum_size = Vector2(0, 120)
	_spawn_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_spawn_list.item_selected.connect(_on_spawn_selected)
	box.add_child(_spawn_list)

	var form := GridContainer.new()
	form.columns = 2
	box.add_child(form)

	form.add_child(_make_label("種族ID:"))
	_spawn_species_edit = LineEdit.new()
	_spawn_species_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(_spawn_species_edit)

	form.add_child(_make_label("重み:"))
	_spawn_weight_spin = _make_float_spin(0.0, 100000.0, 1.0, 10.0)
	form.add_child(_spawn_weight_spin)

	form.add_child(_make_label("最小Lv:"))
	_spawn_min_lv_spin = _make_int_spin(1, 9999, 1)
	form.add_child(_spawn_min_lv_spin)

	form.add_child(_make_label("最大Lv:"))
	_spawn_max_lv_spin = _make_int_spin(1, 9999, 5)
	form.add_child(_spawn_max_lv_spin)

	form.add_child(_make_label("pop_rate:"))
	_spawn_pop_rate_spin = _make_float_spin(0.0, 100000.0, 0.1, 1.0)
	form.add_child(_spawn_pop_rate_spin)

	box.add_child(_make_label("エントリAI重みJSON:"))
	_spawn_ai_weights_edit = TextEdit.new()
	_spawn_ai_weights_edit.custom_minimum_size = Vector2(0, 60)
	_spawn_ai_weights_edit.text = "{}"
	box.add_child(_spawn_ai_weights_edit)

	var btns := HBoxContainer.new()
	box.add_child(btns)
	var add_btn := Button.new()
	add_btn.text = "追加"
	add_btn.pressed.connect(_on_spawn_add_pressed)
	btns.add_child(add_btn)
	var upd_btn := Button.new()
	upd_btn.text = "更新"
	upd_btn.pressed.connect(_on_spawn_update_pressed)
	btns.add_child(upd_btn)
	var del_btn := Button.new()
	del_btn.text = "削除"
	del_btn.pressed.connect(_on_spawn_remove_pressed)
	btns.add_child(del_btn)

	var map_form := GridContainer.new()
	map_form.columns = 2
	box.add_child(map_form)
	map_form.add_child(_make_label("全体pop_rate:"))
	_map_pop_rate_spin = _make_float_spin(0.0, 100000.0, 0.1, 1.0)
	map_form.add_child(_map_pop_rate_spin)

	box.add_child(_make_label("全体AI重みJSON:"))
	_map_ai_weights_edit = TextEdit.new()
	_map_ai_weights_edit.custom_minimum_size = Vector2(0, 56)
	_map_ai_weights_edit.text = "{}"
	box.add_child(_map_ai_weights_edit)

	var apply_map_btn := Button.new()
	apply_map_btn.text = "全体pop_rate/AI重みを適用"
	apply_map_btn.pressed.connect(_on_apply_map_spawn_settings)
	box.add_child(apply_map_btn)

	return box


# {
#   責務: [_refresh_all_views: モデル状態からパレット・キャンバス・イベント一覧・出現一覧・Undo/Redoボタンを同期します]
#   処理: [1: 各リストとキャンバス最小サイズ・再描画・ボタン活性状態を更新します]
#   引数: []
#   戻り値: [result: なし]
# }
func _refresh_all_views() -> void:
	_refresh_palette()
	_refresh_events()
	_refresh_spawns()
	_refresh_history_buttons()
	if _canvas != null:
		_canvas.refresh_size()
		_canvas.queue_redraw()


# {
#   責務: [_refresh_palette: タイルパレット一覧を再構築し、選択中タイルを維持します]
#   処理: [1: list_available_tilesの結果でItemListを再構築し、色アイコン相当のテキストを設定します]
#   引数: []
#   戻り値: [result: なし]
# }
func _refresh_palette() -> void:
	_palette = _model.list_available_tiles(_content_root)
	if _palette_list == null:
		return
	_palette_list.clear()
	var selected_idx := 0
	for i in range(_palette.size()):
		var tile_id := _palette[i]
		_palette_list.add_item(tile_id)
		_palette_list.set_item_custom_fg_color(i, TileGridCanvas._color_for_tile(tile_id).lightened(0.25))
		if tile_id == _selected_tile_id:
			selected_idx = i
	if not _palette.is_empty():
		_palette_list.select(selected_idx)
		_selected_tile_id = _palette[selected_idx]


# {
#   責務: [_refresh_events: モデルのイベント配列をItemListへ反映します]
#   処理: [1: id・type・座標を表示文字列にして列挙します]
#   引数: []
#   戻り値: [result: なし]
# }
func _refresh_events() -> void:
	if _event_list == null:
		return
	_event_list.clear()
	var events := _model.get_events()
	for ev in events:
		var line := (
			"%s [%s] (%d,%d)"
			% [
				String(ev.get("id", "")),
				String(ev.get("type", "")),
				int(ev.get("x", 0)),
				int(ev.get("y", 0)),
			]
		)
		_event_list.add_item(line)


# {
#   責務: [_refresh_spawns: モデルの野生出現配列と全体pop_rate/ai_weightsをUIへ反映します]
#   処理: [1: spawns各要素を一覧表示し、マップ全体設定欄をモデル値で更新します]
#   引数: []
#   戻り値: [result: なし]
# }
func _refresh_spawns() -> void:
	if _spawn_list == null:
		return
	_spawn_list.clear()
	var spawns := _model.get_spawns()
	for sp in spawns:
		var line := (
			"%s Lv%d-%d w=%s"
			% [
				String(sp.get("species_id", "")),
				int(sp.get("min_level", 1)),
				int(sp.get("max_level", 1)),
				str(sp.get("weight", 0)),
			]
		)
		_spawn_list.add_item(line)
	var data := _model.get_map_data()
	if _map_pop_rate_spin != null:
		_map_pop_rate_spin.value = float(data.get("pop_rate", 1.0))
	if _map_ai_weights_edit != null:
		var weights: Variant = data.get("ai_weights", {})
		_map_ai_weights_edit.text = JSON.stringify(weights if weights is Dictionary else {}, "  ")


# {
#   責務: [_refresh_history_buttons: Undo/Redoボタンの活性状態をモデルへ同期します]
#   処理: [1: disabledプロパティをcan_undo/can_redoの否定へ設定します]
#   引数: []
#   戻り値: [result: なし]
# }
func _refresh_history_buttons() -> void:
	if _undo_button != null:
		_undo_button.disabled = not _model.can_undo()
	if _redo_button != null:
		_redo_button.disabled = not _model.can_redo()


# {
#   責務: [_on_palette_selected: パレット選択変更を現在ブラシタイルへ反映します]
#   処理: [1: _palette[index]を_selected_tile_idへ代入します]
#   引数: [index: 選択インデックス（int）]
#   戻り値: [result: なし]
# }
func _on_palette_selected(index: int) -> void:
	if index >= 0 and index < _palette.size():
		_selected_tile_id = _palette[index]


# {
#   責務: [_on_canvas_tile_clicked: キャンバス上のクリック座標へ選択中タイルを配置します]
#   処理: [1: _model.set_tileを呼び、成功時に再描画と履歴ボタン更新を行います]
#   引数: [
#     x: タイルX座標（int）
#     y: タイルY座標（int）
#   ]
#   戻り値: [result: なし]
# }
func _on_canvas_tile_clicked(x: int, y: int) -> void:
	var res := _model.set_tile(x, y, _selected_tile_id)
	if not bool(res.get("ok", false)):
		_set_status("タイル編集失敗: %s" % String(res.get("error", "")))
		return
	if bool(res.get("changed", false)):
		_canvas.queue_redraw()
		_refresh_history_buttons()
		_set_status("タイル更新: (%d, %d) -> %s" % [x, y, _selected_tile_id])


# {
#   責務: [_on_undo_pressed: 直前の編集操作を取り消して全ビューを更新します]
#   処理: [1: _model.undo()を実行し、成功時に_refresh_all_viewsを呼びます]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_undo_pressed() -> void:
	var res := _model.undo()
	if bool(res.get("ok", false)):
		_refresh_all_views()
		_set_status("Undoしました。")
	else:
		_set_status(String(res.get("error", "")))


# {
#   責務: [_on_redo_pressed: 取り消した編集操作をやり直して全ビューを更新します]
#   処理: [1: _model.redo()を実行し、成功時に_refresh_all_viewsを呼びます]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_redo_pressed() -> void:
	var res := _model.redo()
	if bool(res.get("ok", false)):
		_refresh_all_views()
		_set_status("Redoしました。")
	else:
		_set_status(String(res.get("error", "")))


# {
#   責務: [_on_event_selected: 選択したイベントの詳細を編集欄へ展開します]
#   処理: [1: 基本項目を入力欄へ反映し、それ以外の未知キーをJSON欄へ整形表示します]
#   引数: [index: 選択イベントインデックス（int）]
#   戻り値: [result: なし]
# }
func _on_event_selected(index: int) -> void:
	var events := _model.get_events()
	if index < 0 or index >= events.size():
		return
	_selected_event_index = index
	var ev := events[index]
	_event_id_edit.text = String(ev.get("id", ""))
	_event_type_edit.text = String(ev.get("type", ""))
	_event_x_spin.value = int(ev.get("x", 0))
	_event_y_spin.value = int(ev.get("y", 0))
	_event_text_edit.text = String(ev.get("text", ""))
	var extra: Dictionary = {}
	for key in ev.keys():
		if not (key in ["id", "type", "x", "y", "text"]):
			extra[key] = ev[key]
	_event_extra_edit.text = JSON.stringify(extra, "  ")


# {
#   責務: [_on_event_add_pressed: 入力欄の内容から新規イベントを追加します]
#   処理: [1: 追加キーJSONを解析して辞書を組み立て、_model.add_eventへ渡します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_event_add_pressed() -> void:
	var built := _build_event_dict_from_form()
	if not bool(built.get("ok", false)):
		_set_status(String(built.get("error", "")))
		return
	var res := _model.add_event(built.get("data", {}))
	if not bool(res.get("ok", false)):
		_set_status("イベント追加失敗: %s" % String(res.get("error", "")))
		return
	_refresh_all_views()
	_set_status("イベント追加完了: %s" % _event_id_edit.text.strip_edges())


# {
#   責務: [_on_event_update_pressed: 選択中イベントの未知キーを保持しつつ入力欄の内容で更新します]
#   処理: [1: _selected_event_indexに対して_model.update_eventを呼び出します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_event_update_pressed() -> void:
	if _selected_event_index < 0:
		_set_status("更新するイベントを選択してください。")
		return
	var built := _build_event_dict_from_form()
	if not bool(built.get("ok", false)):
		_set_status(String(built.get("error", "")))
		return
	var res := _model.update_event(_selected_event_index, built.get("data", {}))
	if not bool(res.get("ok", false)):
		_set_status("イベント更新失敗: %s" % String(res.get("error", "")))
		return
	_refresh_all_views()
	_set_status("イベント更新完了")


# {
#   責務: [_on_event_remove_pressed: 選択中イベントを削除します]
#   処理: [1: _model.remove_eventを呼び出し、一覧とキャンバスを更新します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_event_remove_pressed() -> void:
	if _selected_event_index < 0:
		_set_status("削除するイベントを選択してください。")
		return
	var res := _model.remove_event(_selected_event_index)
	if not bool(res.get("ok", false)):
		_set_status("イベント削除失敗: %s" % String(res.get("error", "")))
		return
	_selected_event_index = -1
	_refresh_all_views()
	_set_status("イベント削除完了")


# {
#   責務: [_on_spawn_selected: 選択した野生出現エントリの詳細を入力欄へ展開します]
#   処理: [1: 種族・重み・Lvレンジ・pop_rate・ai_weightsを各コントロールへ反映します]
#   引数: [index: 選択出現インデックス（int）]
#   戻り値: [result: なし]
# }
func _on_spawn_selected(index: int) -> void:
	var spawns := _model.get_spawns()
	if index < 0 or index >= spawns.size():
		return
	_selected_spawn_index = index
	var sp := spawns[index]
	_spawn_species_edit.text = String(sp.get("species_id", ""))
	_spawn_weight_spin.value = float(sp.get("weight", 10.0))
	_spawn_min_lv_spin.value = int(sp.get("min_level", 1))
	_spawn_max_lv_spin.value = int(sp.get("max_level", 5))
	_spawn_pop_rate_spin.value = float(sp.get("pop_rate", 1.0))
	var ai_w: Variant = sp.get("ai_weights", {})
	_spawn_ai_weights_edit.text = JSON.stringify(ai_w if ai_w is Dictionary else {}, "  ")


# {
#   責務: [_on_spawn_add_pressed: 入力欄の内容から新規野生出現エントリを追加します]
#   処理: [1: フォームから辞書を組み立てて_model.add_spawnを呼び出します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_spawn_add_pressed() -> void:
	var built := _build_spawn_dict_from_form()
	if not bool(built.get("ok", false)):
		_set_status(String(built.get("error", "")))
		return
	var res := _model.add_spawn(built.get("data", {}))
	if not bool(res.get("ok", false)):
		_set_status("出現追加失敗: %s" % String(res.get("error", "")))
		return
	_refresh_all_views()
	_set_status("出現追加完了: %s" % _spawn_species_edit.text.strip_edges())


# {
#   責務: [_on_spawn_update_pressed: 選択中の野生出現エントリを更新します]
#   処理: [1: フォーム辞書を_model.update_spawnへ渡して更新します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_spawn_update_pressed() -> void:
	if _selected_spawn_index < 0:
		_set_status("更新する出現エントリを選択してください。")
		return
	var built := _build_spawn_dict_from_form()
	if not bool(built.get("ok", false)):
		_set_status(String(built.get("error", "")))
		return
	var res := _model.update_spawn(_selected_spawn_index, built.get("data", {}))
	if not bool(res.get("ok", false)):
		_set_status("出現更新失敗: %s" % String(res.get("error", "")))
		return
	_refresh_all_views()
	_set_status("出現更新完了")


# {
#   責務: [_on_spawn_remove_pressed: 選択中の野生出現エントリを削除します]
#   処理: [1: _model.remove_spawnを呼び出して一覧を更新します]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_spawn_remove_pressed() -> void:
	if _selected_spawn_index < 0:
		_set_status("削除する出現エントリを選択してください。")
		return
	var res := _model.remove_spawn(_selected_spawn_index)
	if not bool(res.get("ok", false)):
		_set_status("出現削除失敗: %s" % String(res.get("error", "")))
		return
	_selected_spawn_index = -1
	_refresh_all_views()
	_set_status("出現削除完了")


# {
#   責務: [_on_apply_map_spawn_settings: マップ全体のpop_rateとai_weightsをモデルへ適用します]
#   処理: [
#     1: JSON欄を解析してDictionaryであることを確認します
#     2: set_map_pop_rateとset_map_ai_weightsを順に呼び出します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _on_apply_map_spawn_settings() -> void:
	var parsed := _parse_dict_json(_map_ai_weights_edit.text, "全体AI重みJSON")
	if not bool(parsed.get("ok", false)):
		_set_status(String(parsed.get("error", "")))
		return
	var pop_res := _model.set_map_pop_rate(_map_pop_rate_spin.value)
	if not bool(pop_res.get("ok", false)):
		_set_status(String(pop_res.get("error", "")))
		return
	var ai_res := _model.set_map_ai_weights(parsed.get("data", {}))
	if not bool(ai_res.get("ok", false)):
		_set_status(String(ai_res.get("error", "")))
		return
	_refresh_history_buttons()
	_set_status("全体pop_rate/AI重みを適用しました。")


# {
#   責務: [_build_event_dict_from_form: イベント編集フォームの値と追加キーJSONからイベント辞書を組み立てます]
#   処理: [1: 追加キーJSONを基底にし、ID/種別/X/Y/テキストを上書きして返します]
#   引数: []
#   戻り値: [result: ok・error・dataを持つ辞書（Dictionary）]
# }
func _build_event_dict_from_form() -> Dictionary:
	var extra_res := _parse_dict_json(_event_extra_edit.text, "追加キーJSON")
	if not bool(extra_res.get("ok", false)):
		return extra_res
	var data: Dictionary = (extra_res.get("data", {}) as Dictionary).duplicate(true)
	data["id"] = _event_id_edit.text.strip_edges()
	data["type"] = _event_type_edit.text.strip_edges()
	data["x"] = int(_event_x_spin.value)
	data["y"] = int(_event_y_spin.value)
	var text_val := _event_text_edit.text
	if not text_val.is_empty():
		data["text"] = text_val
	return {"ok": true, "error": "", "data": data}


# {
#   責務: [_build_spawn_dict_from_form: 野生出現フォームの値とAI重みJSONから出現エントリ辞書を組み立てます]
#   処理: [1: AI重みJSONを検証し、種族・重み・Lvレンジ・pop_rateを含む辞書を返します]
#   引数: []
#   戻り値: [result: ok・error・dataを持つ辞書（Dictionary）]
# }
func _build_spawn_dict_from_form() -> Dictionary:
	var ai_res := _parse_dict_json(_spawn_ai_weights_edit.text, "エントリAI重みJSON")
	if not bool(ai_res.get("ok", false)):
		return ai_res
	var data: Dictionary = {
		"species_id": _spawn_species_edit.text.strip_edges(),
		"weight": _spawn_weight_spin.value,
		"min_level": int(_spawn_min_lv_spin.value),
		"max_level": int(_spawn_max_lv_spin.value),
		"pop_rate": _spawn_pop_rate_spin.value,
	}
	var ai_dict: Dictionary = ai_res.get("data", {})
	if not ai_dict.is_empty():
		data["ai_weights"] = ai_dict
	return {"ok": true, "error": "", "data": data}


# {
#   責務: [_parse_dict_json: テキストをJSONオブジェクト辞書として安全に解析します]
#   処理: [1: 空欄なら空辞書を返し、それ以外はJSON構文とDictionary型を検証します]
#   引数: [
#     raw: 解析対象文字列（String）
#     label: エラー表示用ラベル（String）
#   ]
#   戻り値: [result: ok・error・dataを持つ辞書（Dictionary）]
# }
static func _parse_dict_json(raw: String, label: String) -> Dictionary:
	var trimmed := raw.strip_edges()
	if trimmed.is_empty():
		return {"ok": true, "error": "", "data": {}}
	var parser := JSON.new()
	var err := parser.parse(trimmed)
	if err != OK or not (parser.data is Dictionary):
		return {"ok": false, "error": "%sは有効なJSONオブジェクトである必要があります。" % label, "data": {}}
	return {"ok": true, "error": "", "data": parser.data}


# {
#   責務: [_set_status: ステータスラベルの表示文言を更新します]
#   処理: [1: _status_labelが存在すればtextを更新します]
#   引数: [message: 表示するステータス文字列（String）]
#   戻り値: [result: なし]
# }
func _set_status(message: String) -> void:
	if _status_label != null:
		_status_label.text = message


# {
#   責務: [_make_label: 指定テキストを持つLabelを生成します]
#   処理: [1: Labelインスタンスを作成してtextを設定して返します]
#   引数: [text: 表示文字列（String）]
#   戻り値: [result: 生成したLabel（Label）]
# }
static func _make_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	return lbl


# {
#   責務: [_make_int_spin: 整数入力用のSpinBoxを生成します]
#   処理: [1: step=1・最小値・最大値・初期値を設定したSpinBoxを返します]
#   引数: [
#     min_val: 最小値（int）
#     max_val: 最大値（int）
#     initial_val: 初期値（int）
#   ]
#   戻り値: [result: 生成したSpinBox（SpinBox）]
# }
static func _make_int_spin(min_val: int, max_val: int, initial_val: int) -> SpinBox:
	var spin := SpinBox.new()
	spin.step = 1.0
	spin.min_value = min_val
	spin.max_value = max_val
	spin.value = initial_val
	spin.allow_greater = true
	return spin


# {
#   責務: [_make_float_spin: 浮動小数入力用のSpinBoxを生成します]
#   処理: [1: 最小値・最大値・刻み幅・初期値を設定したSpinBoxを返します]
#   引数: [
#     min_val: 最小値（float）
#     max_val: 最大値（float）
#     step_val: 刻み幅（float）
#     initial_val: 初期値（float）
#   ]
#   戻り値: [result: 生成したSpinBox（SpinBox）]
# }
static func _make_float_spin(min_val: float, max_val: float, step_val: float, initial_val: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = min_val
	spin.max_value = max_val
	spin.step = step_val
	spin.value = initial_val
	spin.allow_greater = true
	return spin
