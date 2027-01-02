# {
#   責務: [map_editor_model: マップJSONの読込・整形アトミック保存・タイル編集・Undo/Redo・イベント編集・野生出現設定の純粋編集モデルです]
#   フィールド: [
#     KNOWN_EVENT_TYPES: エディタUIの候補として提示する代表的なイベント種別一覧
#     DEFAULT_TILE_PALETTE: blocksディレクトリが存在しない場合に補う標準タイルID一覧
#     _map_path: 現在開いているmap.jsonの絶対パス
#     _map_data: 編集中のマップ辞書（未知キーを保持）
#     _dirty: 未保存の変更があるかどうか
#     _undo_stack: Undo用のスナップショット履歴
#     _redo_stack: Redo用のスナップショット履歴
#     _loaded: 有効なマップを読み込み済みかどうか
#   ]
# }
class_name MapEditorModel
extends RefCounted

const DataCatalogEditor = preload("res://developer/data_catalog_editor.gd")

const KNOWN_EVENT_TYPES: Array[String] = [
	"message",
	"sign",
	"transition",
	"warp",
	"place_use",
	"fishing",
	"farming_plot",
	"church",
	"inn",
	"npc",
]

const DEFAULT_TILE_PALETTE: Array[String] = [
	"grass",
	"path",
	"wall",
	"forest",
	"water",
	"town",
	"fence",
	"sand",
	"floor",
]

var _map_path: String = ""
var _map_data: Dictionary = {}
var _dirty: bool = false
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _loaded: bool = false


# {
#   責務: [resolve_content_root: コンテンツルートをDataCatalogEditorと同一規則で解決します]
#   処理: [1: override_rootをDataCatalogEditor.resolve_content_rootへ委譲して返します]
#   引数: [override_root: テスト等で差し替える任意のコンテンツルート（String）]
#   戻り値: [result: 正規化したコンテンツルートパス（String）]
# }
static func resolve_content_root(override_root: String = "") -> String:
	return DataCatalogEditor.resolve_content_root(override_root)


# {
#   責務: [list_maps: 指定コンテンツルートのdata/maps配下にあるmap.json一覧を昇順で返します]
#   処理: [
#     1: DataCatalogEditor.list_filesでmapsカテゴリを走査します
#     2: map.jsonのみを抽出し、map_idを付与して昇順配列で返します
#   ]
#   引数: [content_root: コンテンツルートの上書き指定（String）]
#   戻り値: [result: map_id/relative_path/absolute_path/display_nameを持つ辞書の配列（Array[Dictionary]）]
# }
static func list_maps(content_root: String = "") -> Array[Dictionary]:
	var files := DataCatalogEditor.list_files("maps", content_root)
	var maps: Array[Dictionary] = []
	for entry in files:
		var rel := String(entry.get("relative_path", "")).replace("\\", "/")
		if rel.get_file().to_lower() != "map.json":
			continue
		var map_id := rel.get_base_dir()
		if map_id.is_empty():
			map_id = rel.get_basename()
		(
			maps
			. append(
				{
					"map_id": map_id,
					"relative_path": rel,
					"absolute_path": String(entry.get("absolute_path", "")),
					"display_name": map_id,
				}
			)
		)
	maps.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("map_id", "")) < String(b.get("map_id", ""))
	)
	return maps


# {
#   責務: [list_available_tiles: data/blocks配下のブロックIDと現在マップ内のタイルIDを統合したパレット候補を返します]
#   処理: [
#     1: data/blocks/*.jsonからブロックIDを収集します
#     2: 読込済みマップのtiles配列に現れるタイルIDと既定候補を重複なく追加します
#     3: 昇順に整列して返します
#   ]
#   引数: [content_root: コンテンツルートの上書き指定（String）]
#   戻り値: [result: 重複のないタイルID配列（Array[String]）]
# }
func list_available_tiles(content_root: String = "") -> Array[String]:
	var seen: Dictionary = {}
	for tile_id in DEFAULT_TILE_PALETTE:
		seen[tile_id] = true
	var block_files := DataCatalogEditor.list_files("blocks", content_root)
	for entry in block_files:
		var rel := String(entry.get("relative_path", "")).replace("\\", "/")
		var stem := rel.get_file().get_basename()
		if not stem.is_empty():
			seen[stem] = true
	var tiles_variant: Variant = _map_data.get("tiles", [])
	if tiles_variant is Array:
		for row in tiles_variant:
			if row is Array:
				for cell in row:
					var tile_str := String(cell).strip_edges()
					if not tile_str.is_empty():
						seen[tile_str] = true
	var result: Array[String] = []
	for key in seen.keys():
		result.append(String(key))
	result.sort()
	return result


# {
#   責務: [load_map: 指定パスのmap.jsonを読み込み、構文検証を通過した場合のみ編集状態を初期化します]
#   処理: [
#     1: DataCatalogEditor.load_file_textでUTF-8テキストを読み込みます
#     2: JSON構文とルートDictionaryを検証し、失敗時は既存状態を維持してエラーを返します
#     3: 成功時は_map_dataを置き換え、Undo/Redo履歴とdirtyフラグを初期化します
#   ]
#   引数: [map_path: 読み込むmap.jsonの絶対パス（String）]
#   戻り値: [result: ok・errors・dataを持つ辞書（Dictionary）]
# }
func load_map(map_path: String) -> Dictionary:
	var loaded := DataCatalogEditor.load_file_text(map_path)
	if not bool(loaded.get("ok", false)):
		return {"ok": false, "errors": [String(loaded.get("error", "読込に失敗しました。"))], "data": null}
	var parser := JSON.new()
	var parse_err := parser.parse(String(loaded.get("text", "")))
	if parse_err != OK:
		return {
			"ok": false,
			"errors": ["JSON構文エラー (行 %d): %s" % [parser.get_error_line(), parser.get_error_message()]],
			"data": null,
		}
	if not (parser.data is Dictionary):
		return {
			"ok": false,
			"errors": ["map.jsonのルート要素はJSONオブジェクト（Dictionary）である必要があります。"],
			"data": null,
		}
	var data: Dictionary = (parser.data as Dictionary).duplicate(true)
	var validation := validate_map_data(data)
	if not bool(validation.get("ok", false)):
		return {"ok": false, "errors": validation.get("errors", []), "data": null}
	_map_path = map_path.replace("\\", "/")
	_map_data = data
	_dirty = false
	_loaded = true
	_undo_stack.clear()
	_redo_stack.clear()
	return {"ok": true, "errors": [], "data": _map_data.duplicate(true)}


# {
#   責務: [load_map_by_id: map_idとコンテンツルートからmap.jsonのパスを組み立てて読み込みます]
#   処理: [
#     1: resolve_content_rootでルートを解決し、data/maps/<map_id>/map.jsonをload_mapへ渡します
#   ]
#   引数: [
#     map_id: 読み込むマップID（String）
#     content_root: コンテンツルートの上書き指定（String）
#   ]
#   戻り値: [result: load_mapの結果辞書（Dictionary）]
# }
func load_map_by_id(map_id: String, content_root: String = "") -> Dictionary:
	var clean_id := map_id.strip_edges()
	if clean_id.is_empty():
		return {"ok": false, "errors": ["map_idが空です。"], "data": null}
	var root := resolve_content_root(content_root)
	var path := root.path_join("data").path_join("maps").path_join(clean_id).path_join("map.json")
	return load_map(path)


# {
#   責務: [save_map: 編集中のマップデータを検証し、一時ファイル経由でアトミックに整形保存します]
#   処理: [
#     1: validate()で現在のデータを検証し、失敗時は既存ファイルを書き換えずに拒否します
#     2: 整形JSONを一時ファイルへ書き出し、rename_absoluteで置換します
#     3: 成功時は_dirtyをfalseにし、書き込んだパスと本文を返します
#   ]
#   引数: [target_path: 省略時は読込元パスへ保存する任意の保存先絶対パス（String）]
#   戻り値: [result: ok・errors・written_path・formatted_textを持つ辞書（Dictionary）]
# }
func save_map(target_path: String = "") -> Dictionary:
	if not _loaded:
		return {
			"ok": false,
			"errors": ["マップが読み込まれていません。"],
			"written_path": "",
			"formatted_text": "",
		}
	var save_path := target_path.strip_edges().replace("\\", "/")
	if save_path.is_empty():
		save_path = _map_path
	if save_path.is_empty():
		return {
			"ok": false,
			"errors": ["保存先パスが指定されていません。"],
			"written_path": "",
			"formatted_text": "",
		}
	var validation := validate()
	if not bool(validation.get("ok", false)):
		return {
			"ok": false,
			"errors": validation.get("errors", []),
			"written_path": "",
			"formatted_text": "",
		}
	var raw_text := JSON.stringify(_map_data)
	var rel := save_path.get_base_dir().get_file().path_join(save_path.get_file())
	var result := DataCatalogEditor.save_file_text("maps", save_path, raw_text, rel)
	if bool(result.get("ok", false)):
		_map_path = save_path
		_dirty = false
	return result


# {
#   責務: [save_raw_json_guarded: 外部から与えられた生JSON文字列をマップ検証つきで安全に保存します]
#   処理: [
#     1: 構文解析とvalidate_map_dataを実行し、破損データ時は元ファイルに触らず拒否します
#     2: 検証通過時のみDataCatalogEditor.save_file_textで一時ファイル経由保存します
#   ]
#   引数: [
#     target_path: 保存先map.jsonの絶対パス（String）
#     raw_text: 保存対象のJSONテキスト（String）
#   ]
#   戻り値: [result: ok・errors・written_path・formatted_textを持つ辞書（Dictionary）]
# }
static func save_raw_json_guarded(target_path: String, raw_text: String) -> Dictionary:
	var parser := JSON.new()
	var err := parser.parse(raw_text)
	if err != OK:
		return {
			"ok": false,
			"errors": ["JSON構文エラー (行 %d): %s" % [parser.get_error_line(), parser.get_error_message()]],
			"written_path": "",
			"formatted_text": "",
		}
	if not (parser.data is Dictionary):
		return {
			"ok": false,
			"errors": ["ルート要素はJSONオブジェクト（Dictionary）である必要があります。"],
			"written_path": "",
			"formatted_text": "",
		}
	var validation := validate_map_data(parser.data)
	if not bool(validation.get("ok", false)):
		return {
			"ok": false,
			"errors": validation.get("errors", []),
			"written_path": "",
			"formatted_text": "",
		}
	var normalized := target_path.replace("\\", "/")
	var rel := normalized.get_base_dir().get_file().path_join(normalized.get_file())
	return DataCatalogEditor.save_file_text("maps", normalized, raw_text, rel)


# {
#   責務: [is_loaded: 有効なマップが読み込み済みかどうかを返します]
#   処理: [1: _loadedを返します]
#   引数: []
#   戻り値: [result: 読込済みならtrue（bool）]
# }
func is_loaded() -> bool:
	return _loaded


# {
#   責務: [is_dirty: 未保存の編集があるかどうかを返します]
#   処理: [1: _dirtyを返します]
#   引数: []
#   戻り値: [result: 未保存変更があればtrue（bool）]
# }
func is_dirty() -> bool:
	return _dirty


# {
#   責務: [get_map_path: 現在開いているmap.jsonの絶対パスを返します]
#   処理: [1: _map_pathを返します]
#   引数: []
#   戻り値: [result: map.jsonパス（String）]
# }
func get_map_path() -> String:
	return _map_path


# {
#   責務: [get_map_id: 現在編集中のマップIDを返します]
#   処理: [1: _map_dataのidキーを文字列化して返します]
#   引数: []
#   戻り値: [result: マップID（String）]
# }
func get_map_id() -> String:
	return String(_map_data.get("id", ""))


# {
#   責務: [get_display_name: 現在編集中のマップ表示名を返します]
#   処理: [1: _map_dataのdisplay_nameキーを文字列化して返します]
#   引数: []
#   戻り値: [result: マップ表示名（String）]
# }
func get_display_name() -> String:
	return String(_map_data.get("display_name", ""))


# {
#   責務: [get_width: マップ幅（タイル列数）を返します]
#   処理: [1: _map_dataのwidthを整数化して返します]
#   引数: []
#   戻り値: [result: マップ幅（int）]
# }
func get_width() -> int:
	return int(_map_data.get("width", 0))


# {
#   責務: [get_height: マップ高さ（タイル行数）を返します]
#   処理: [1: _map_dataのheightを整数化して返します]
#   引数: []
#   戻り値: [result: マップ高さ（int）]
# }
func get_height() -> int:
	return int(_map_data.get("height", 0))


# {
#   責務: [get_map_data: 編集中のマップ辞書の深い複製を返します]
#   処理: [1: _map_data.duplicate(true)を返します]
#   引数: []
#   戻り値: [result: マップデータの複製（Dictionary）]
# }
func get_map_data() -> Dictionary:
	return _map_data.duplicate(true)


# {
#   責務: [get_tile: 指定座標のタイルIDを安全に取得します]
#   処理: [
#     1: 座標が範囲外または未読込の場合は空文字列を返します
#     2: tiles[y][x]を文字列化して返します
#   ]
#   引数: [
#     x: タイルX座標（int）
#     y: タイルY座標（int）
#   ]
#   戻り値: [result: タイルID。範囲外なら空文字列（String）]
# }
func get_tile(x: int, y: int) -> String:
	if not _loaded or not _is_in_bounds(x, y):
		return ""
	var tiles: Array = _map_data.get("tiles", [])
	var row: Array = tiles[y]
	return String(row[x])


# {
#   責務: [set_tile: 指定座標のタイルIDを変更し、Undo履歴へ記録します]
#   処理: [
#     1: 読込状態・座標範囲・tile_id非空を確認し、不正なら安全に拒否します
#     2: 変更前と同一値なら履歴を増やさずに成功を返します
#     3: スナップショットをUndoスタックへ保存し、タイルを更新してRedoスタックを消去します
#   ]
#   引数: [
#     x: タイルX座標（int）
#     y: タイルY座標（int）
#     tile_id: 設定するタイルID（String）
#   ]
#   戻り値: [result: ok・error・changedを持つ辞書（Dictionary）]
# }
func set_tile(x: int, y: int, tile_id: String) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。", "changed": false}
	if not _is_in_bounds(x, y):
		return {"ok": false, "error": "座標がマップ範囲外です: (%d, %d)" % [x, y], "changed": false}
	var clean_tile := tile_id.strip_edges()
	if clean_tile.is_empty():
		return {"ok": false, "error": "タイルIDが空です。", "changed": false}
	var tiles: Array = _map_data.get("tiles", [])
	var row: Array = tiles[y]
	if String(row[x]) == clean_tile:
		return {"ok": true, "error": "", "changed": false}
	_push_undo()
	row[x] = clean_tile
	tiles[y] = row
	_map_data["tiles"] = tiles
	_dirty = true
	return {"ok": true, "error": "", "changed": true}


# {
#   責務: [can_undo: Undo可能な履歴が存在するかを返します]
#   処理: [1: _undo_stackが非空かを返します]
#   引数: []
#   戻り値: [result: Undo可能ならtrue（bool）]
# }
func can_undo() -> bool:
	return not _undo_stack.is_empty()


# {
#   責務: [can_redo: Redo可能な履歴が存在するかを返します]
#   処理: [1: _redo_stackが非空かを返します]
#   引数: []
#   戻り値: [result: Redo可能ならtrue（bool）]
# }
func can_redo() -> bool:
	return not _redo_stack.is_empty()


# {
#   責務: [undo: 直前の編集操作を取り消し、現在状態をRedoスタックへ積みます]
#   処理: [
#     1: Undoスタックが空ならfalseを返します
#     2: 現在スナップショットをRedoスタックへ移し、Undo先頭を復元します
#   ]
#   引数: []
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func undo() -> Dictionary:
	if _undo_stack.is_empty():
		return {"ok": false, "error": "取り消せる操作がありません。"}
	_redo_stack.append(_map_data.duplicate(true))
	_map_data = _undo_stack.pop_back()
	_dirty = true
	return {"ok": true, "error": ""}


# {
#   責務: [redo: 取り消した編集操作をやり直し、現在状態をUndoスタックへ積みます]
#   処理: [
#     1: Redoスタックが空ならfalseを返します
#     2: 現在スナップショットをUndoスタックへ移し、Redo先頭を復元します
#   ]
#   引数: []
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func redo() -> Dictionary:
	if _redo_stack.is_empty():
		return {"ok": false, "error": "やり直せる操作がありません。"}
	_undo_stack.append(_map_data.duplicate(true))
	_map_data = _redo_stack.pop_back()
	_dirty = true
	return {"ok": true, "error": ""}


# {
#   責務: [get_events: イベント一覧の深い複製を返します]
#   処理: [1: events配列内の各辞書を複製して返します]
#   引数: []
#   戻り値: [result: イベント辞書配列（Array[Dictionary]）]
# }
func get_events() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var events_variant: Variant = _map_data.get("events", [])
	if events_variant is Array:
		for item in events_variant:
			if item is Dictionary:
				result.append((item as Dictionary).duplicate(true))
	return result


# {
#   責務: [add_event: 新しいイベントを検証してマップへ追加します]
#   処理: [
#     1: 必須項目（id・type・x・y）を検証します
#     2: Undo履歴を保存してからevents配列末尾へ追記します
#   ]
#   引数: [event_data: 追加するイベント辞書（Dictionary）]
#   戻り値: [result: ok・error・indexを持つ辞書（Dictionary）]
# }
func add_event(event_data: Dictionary) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。", "index": -1}
	var candidate := event_data.duplicate(true)
	var errors: Array[String] = []
	_validate_event_dict(candidate, -1, errors)
	if not errors.is_empty():
		return {"ok": false, "error": errors[0], "index": -1}
	var events: Array = _ensure_array_field("events")
	_push_undo()
	events.append(candidate)
	_map_data["events"] = events
	_dirty = true
	return {"ok": true, "error": "", "index": events.size() - 1}


# {
#   責務: [update_event: 既存イベントの未知キーを保持したまま指定フィールドを更新します]
#   処理: [
#     1: 対象インデックスと既存要素を確認します
#     2: 既存辞書へpatchのキーを上書きマージして検証します
#     3: 検証通過時にUndo履歴を保存して更新します
#   ]
#   引数: [
#     index: 更新対象のイベント配列インデックス（int）
#     patch: 更新するキーと値の辞書（Dictionary）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func update_event(index: int, patch: Dictionary) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。"}
	var events: Array = _ensure_array_field("events")
	if index < 0 or index >= events.size():
		return {"ok": false, "error": "イベントインデックスが範囲外です: %d" % index}
	var existing_variant: Variant = events[index]
	var merged: Dictionary = (existing_variant as Dictionary).duplicate(true) if existing_variant is Dictionary else {}
	# 既存イベントの未知キーを保持したまま、渡されたキーだけを更新する
	for key in patch.keys():
		var val: Variant = patch[key]
		if val is Dictionary or val is Array:
			merged[key] = val.duplicate(true)
		else:
			merged[key] = val
	var errors: Array[String] = []
	_validate_event_dict(merged, index, errors)
	if not errors.is_empty():
		return {"ok": false, "error": errors[0]}
	_push_undo()
	events[index] = merged
	_map_data["events"] = events
	_dirty = true
	return {"ok": true, "error": ""}


# {
#   責務: [remove_event: 指定インデックスのイベントを削除します]
#   処理: [
#     1: インデックス範囲を確認します
#     2: Undo履歴を保存してevents配列から削除します
#   ]
#   引数: [index: 削除対象のイベント配列インデックス（int）]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func remove_event(index: int) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。"}
	var events: Array = _ensure_array_field("events")
	if index < 0 or index >= events.size():
		return {"ok": false, "error": "イベントインデックスが範囲外です: %d" % index}
	_push_undo()
	events.remove_at(index)
	_map_data["events"] = events
	_dirty = true
	return {"ok": true, "error": ""}


# {
#   責務: [get_spawns: 野生出現テーブルの深い複製を返します]
#   処理: [1: spawns配列内の各辞書を複製して返します]
#   引数: []
#   戻り値: [result: 出現辞書配列（Array[Dictionary]）]
# }
func get_spawns() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var spawns_variant: Variant = _map_data.get("spawns", [])
	if spawns_variant is Array:
		for item in spawns_variant:
			if item is Dictionary:
				result.append((item as Dictionary).duplicate(true))
	return result


# {
#   責務: [add_spawn: 新しい野生出現エントリを検証して追加します]
#   処理: [
#     1: species_id・min_level・max_level・weight・pop_rate・ai_weightsを検証します
#     2: Undo履歴を保存してspawns配列へ追加します
#   ]
#   引数: [spawn_data: 追加する出現エントリ辞書（Dictionary）]
#   戻り値: [result: ok・error・indexを持つ辞書（Dictionary）]
# }
func add_spawn(spawn_data: Dictionary) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。", "index": -1}
	var candidate := spawn_data.duplicate(true)
	var errors: Array[String] = []
	_validate_spawn_dict(candidate, -1, errors)
	if not errors.is_empty():
		return {"ok": false, "error": errors[0], "index": -1}
	var spawns: Array = _ensure_array_field("spawns")
	_push_undo()
	spawns.append(candidate)
	_map_data["spawns"] = spawns
	_dirty = true
	return {"ok": true, "error": "", "index": spawns.size() - 1}


# {
#   責務: [update_spawn: 既存の野生出現エントリの未知キーを保持したまま更新します]
#   処理: [
#     1: インデックス範囲を確認し、既存辞書へpatchをマージします
#     2: レベルレンジや重みを検証し、成功時のみUndo履歴を保存して反映します
#   ]
#   引数: [
#     index: 更新対象の出現エントリインデックス（int）
#     patch: 更新するキーと値の辞書（Dictionary）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func update_spawn(index: int, patch: Dictionary) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。"}
	var spawns: Array = _ensure_array_field("spawns")
	if index < 0 or index >= spawns.size():
		return {"ok": false, "error": "出現エントリインデックスが範囲外です: %d" % index}
	var existing_variant: Variant = spawns[index]
	var merged: Dictionary = (existing_variant as Dictionary).duplicate(true) if existing_variant is Dictionary else {}
	# 未知キーを保持したまま指定キーだけを上書きする
	for key in patch.keys():
		var val: Variant = patch[key]
		if val is Dictionary or val is Array:
			merged[key] = val.duplicate(true)
		else:
			merged[key] = val
	var errors: Array[String] = []
	_validate_spawn_dict(merged, index, errors)
	if not errors.is_empty():
		return {"ok": false, "error": errors[0]}
	_push_undo()
	spawns[index] = merged
	_map_data["spawns"] = spawns
	_dirty = true
	return {"ok": true, "error": ""}


# {
#   責務: [remove_spawn: 指定インデックスの野生出現エントリを削除します]
#   処理: [
#     1: インデックス範囲を確認します
#     2: Undo履歴を保存してspawns配列から削除します
#   ]
#   引数: [index: 削除対象の出現エントリインデックス（int）]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func remove_spawn(index: int) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。"}
	var spawns: Array = _ensure_array_field("spawns")
	if index < 0 or index >= spawns.size():
		return {"ok": false, "error": "出現エントリインデックスが範囲外です: %d" % index}
	_push_undo()
	spawns.remove_at(index)
	_map_data["spawns"] = spawns
	_dirty = true
	return {"ok": true, "error": ""}


# {
#   責務: [set_spawn_level_range: 指定出現エントリのmin_level/max_levelを検証して更新します]
#   処理: [
#     1: update_spawnへmin_level/max_levelパッチを委譲します
#   ]
#   引数: [
#     index: 出現エントリインデックス（int）
#     min_level: 最小出現レベル（int）
#     max_level: 最大出現レベル（int）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func set_spawn_level_range(index: int, min_level: int, max_level: int) -> Dictionary:
	return update_spawn(index, {"min_level": min_level, "max_level": max_level})


# {
#   責務: [set_spawn_pop_rate: 指定出現エントリのpop_rateを検証して更新します]
#   処理: [1: update_spawnへpop_rateパッチを委譲します]
#   引数: [
#     index: 出現エントリインデックス（int）
#     pop_rate: 出現率（float）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func set_spawn_pop_rate(index: int, pop_rate: float) -> Dictionary:
	return update_spawn(index, {"pop_rate": pop_rate})


# {
#   責務: [set_spawn_ai_weights: 指定出現エントリのAI重み辞書を検証して更新します]
#   処理: [1: update_spawnへai_weightsパッチを委譲します]
#   引数: [
#     index: 出現エントリインデックス（int）
#     ai_weights: AI行動キーと重みの辞書（Dictionary）
#   ]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func set_spawn_ai_weights(index: int, ai_weights: Dictionary) -> Dictionary:
	return update_spawn(index, {"ai_weights": ai_weights})


# {
#   責務: [set_map_pop_rate: マップ全体のpop_rateを検証して更新します]
#   処理: [
#     1: 非負かつ有限の数値であることを確認します
#     2: Undo履歴を保存して_map_data.pop_rateを更新します
#   ]
#   引数: [pop_rate: マップ全体の出現率（float）]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func set_map_pop_rate(pop_rate: float) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。"}
	if is_nan(pop_rate) or is_inf(pop_rate) or pop_rate < 0.0:
		return {"ok": false, "error": "pop_rateは0以上の有限数値である必要があります。"}
	_push_undo()
	_map_data["pop_rate"] = pop_rate
	_dirty = true
	return {"ok": true, "error": ""}


# {
#   責務: [set_map_ai_weights: マップ全体のai_weights辞書を検証して更新します]
#   処理: [
#     1: 各重みが0以上の有限数値であることを検証します
#     2: Undo履歴を保存して_map_data.ai_weightsを更新します
#   ]
#   引数: [ai_weights: AI重み辞書（Dictionary）]
#   戻り値: [result: ok・errorを持つ辞書（Dictionary）]
# }
func set_map_ai_weights(ai_weights: Dictionary) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "マップが読み込まれていません。"}
	var errors: Array[String] = []
	_validate_ai_weights(ai_weights, "map.ai_weights", errors)
	if not errors.is_empty():
		return {"ok": false, "error": errors[0]}
	_push_undo()
	_map_data["ai_weights"] = ai_weights.duplicate(true)
	_dirty = true
	return {"ok": true, "error": ""}


# {
#   責務: [validate: 現在編集中のマップデータを検証して結果を返します]
#   処理: [
#     1: 未読込ならエラーを返します
#     2: validate_map_data(_map_data)を返します
#   ]
#   引数: []
#   戻り値: [result: ok・errorsを持つ辞書（Dictionary）]
# }
func validate() -> Dictionary:
	if not _loaded:
		return {"ok": false, "errors": ["マップが読み込まれていません。"]}
	return validate_map_data(_map_data)


# {
#   責務: [validate_map_data: マップ辞書全体の必須キー・タイル整合・イベント・野生出現設定を検証します]
#   処理: [
#     1: id・display_name・width・height・tilesの整合性を確認します
#     2: events配列の各要素、spawns配列の各要素、任意のpop_rate/ai_weightsを検証します
#   ]
#   引数: [data: 検証対象のマップ辞書（Dictionary）]
#   戻り値: [result: ok・errorsを持つ辞書（Dictionary）]
# }
static func validate_map_data(data: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	if not (data.get("id") is String) or String(data.get("id", "")).strip_edges().is_empty():
		errors.append("必須キー id が空か文字列ではありません。")
	if not (data.get("display_name") is String) or String(data.get("display_name", "")).strip_edges().is_empty():
		errors.append("必須キー display_name が空か文字列ではありません。")
	var width_val: Variant = data.get("width")
	var height_val: Variant = data.get("height")
	var width := 0
	var height := 0
	if not _is_number(width_val) or int(width_val) <= 0:
		errors.append("width は1以上の数値である必要があります。")
	else:
		width = int(width_val)
	if not _is_number(height_val) or int(height_val) <= 0:
		errors.append("height は1以上の数値である必要があります。")
	else:
		height = int(height_val)
	var tiles_val: Variant = data.get("tiles")
	if not (tiles_val is Array):
		errors.append("tiles は配列である必要があります。")
	else:
		var tiles: Array = tiles_val
		if height > 0 and tiles.size() != height:
			errors.append("tiles の行数 (%d) が height (%d) と一致しません。" % [tiles.size(), height])
		for row_idx in range(tiles.size()):
			var row_val: Variant = tiles[row_idx]
			if not (row_val is Array):
				errors.append("tiles[%d] は配列である必要があります。" % row_idx)
				continue
			var row: Array = row_val
			if width > 0 and row.size() != width:
				errors.append("tiles[%d] の列数 (%d) が width (%d) と一致しません。" % [row_idx, row.size(), width])
	if data.has("pop_rate"):
		_validate_non_negative_number(data.get("pop_rate"), "pop_rate", errors)
	if data.has("ai_weights"):
		_validate_ai_weights(data.get("ai_weights"), "ai_weights", errors)
	if data.has("events"):
		var events_val: Variant = data.get("events")
		if not (events_val is Array):
			errors.append("events は配列である必要があります。")
		else:
			var events: Array = events_val
			for i in range(events.size()):
				var ev: Variant = events[i]
				if not (ev is Dictionary):
					errors.append("events[%d] はオブジェクトである必要があります。" % i)
				else:
					_validate_event_dict(ev, i, errors)
	if data.has("spawns"):
		var spawns_val: Variant = data.get("spawns")
		if not (spawns_val is Array):
			errors.append("spawns は配列である必要があります。")
		else:
			var spawns: Array = spawns_val
			for i in range(spawns.size()):
				var sp: Variant = spawns[i]
				if not (sp is Dictionary):
					errors.append("spawns[%d] はオブジェクトである必要があります。" % i)
				else:
					_validate_spawn_dict(sp, i, errors)
	return {"ok": errors.is_empty(), "errors": errors}


# {
#   責務: [_is_in_bounds: 指定座標が現在のtiles配列の範囲内か判定します]
#   処理: [1: tiles配列サイズと行サイズに対してx/y境界を判定します]
#   引数: [
#     x: タイルX座標（int）
#     y: タイルY座標（int）
#   ]
#   戻り値: [result: 範囲内ならtrue（bool）]
# }
func _is_in_bounds(x: int, y: int) -> bool:
	var tiles_variant: Variant = _map_data.get("tiles", [])
	if not (tiles_variant is Array):
		return false
	var tiles: Array = tiles_variant
	if y < 0 or y >= tiles.size():
		return false
	var row_variant: Variant = tiles[y]
	if not (row_variant is Array):
		return false
	var row: Array = row_variant
	return x >= 0 and x < row.size()


# {
#   責務: [_push_undo: 現在のマップデータのスナップショットをUndoスタックへ積み、Redoスタックを消去します]
#   処理: [
#     1: _map_dataの深い複製を_undo_stackへ追記します
#     2: _redo_stackをクリアします
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _push_undo() -> void:
	_undo_stack.append(_map_data.duplicate(true))
	_redo_stack.clear()


# {
#   責務: [_ensure_array_field: 指定キーの配列を取得し、未定義なら空配列で初期化します]
#   処理: [1: 既存配列があれば返し、なければ空配列を代入して返します]
#   引数: [key: 配列フィールド名（String）]
#   戻り値: [result: 対象配列（Array）]
# }
func _ensure_array_field(key: String) -> Array:
	var current: Variant = _map_data.get(key)
	if current is Array:
		return current
	var created: Array = []
	_map_data[key] = created
	return created


# {
#   責務: [_validate_event_dict: 単一イベント辞書の必須キーと座標型を検証します]
#   処理: [
#     1: idとtypeが非空文字列であることを確認します
#     2: xとyが数値であることを確認します
#   ]
#   引数: [
#     ev: 検証対象のイベント辞書（Dictionary）
#     index: エラー表示用インデックス。新規追加時は-1（int）
#     errors: エラーメッセージ追記先配列（Array[String]）
#   ]
#   戻り値: [result: なし]
# }
static func _validate_event_dict(ev: Dictionary, index: int, errors: Array[String]) -> void:
	var prefix := "event" if index < 0 else "events[%d]" % index
	if not (ev.get("id") is String) or String(ev.get("id", "")).strip_edges().is_empty():
		errors.append("%s.id は空でない文字列である必要があります。" % prefix)
	if not (ev.get("type") is String) or String(ev.get("type", "")).strip_edges().is_empty():
		errors.append("%s.type は空でない文字列である必要があります。" % prefix)
	if not _is_number(ev.get("x")):
		errors.append("%s.x は数値である必要があります。" % prefix)
	if not _is_number(ev.get("y")):
		errors.append("%s.y は数値である必要があります。" % prefix)


# {
#   責務: [_validate_spawn_dict: 単一野生出現エントリの種族・出現Lvレンジ・重み・AI重みを検証します]
#   処理: [
#     1: species_idが非空文字列であることを確認します
#     2: weightが0以上の数値であることを確認します
#     3: min_level/max_levelが1以上かつmin_level<=max_levelであることを確認します
#     4: 任意のpop_rate/ai_weightsを検証します
#   ]
#   引数: [
#     sp: 検証対象の出現辞書（Dictionary）
#     index: エラー表示用インデックス。新規追加時は-1（int）
#     errors: エラーメッセージ追記先配列（Array[String]）
#   ]
#   戻り値: [result: なし]
# }
static func _validate_spawn_dict(sp: Dictionary, index: int, errors: Array[String]) -> void:
	var prefix := "spawn" if index < 0 else "spawns[%d]" % index
	if not (sp.get("species_id") is String) or String(sp.get("species_id", "")).strip_edges().is_empty():
		errors.append("%s.species_id は空でない文字列である必要があります。" % prefix)
	if sp.has("weight"):
		_validate_non_negative_number(sp.get("weight"), "%s.weight" % prefix, errors)
	if sp.has("min_level") or sp.has("max_level"):
		var min_val: Variant = sp.get("min_level")
		var max_val: Variant = sp.get("max_level")
		if not _is_number(min_val) or not _is_number(max_val):
			errors.append("%s の min_level/max_level は数値である必要があります。" % prefix)
		else:
			var min_lv := int(min_val)
			var max_lv := int(max_val)
			if min_lv < 1 or max_lv < 1:
				errors.append("%s の min_level/max_level は1以上である必要があります。" % prefix)
			elif min_lv > max_lv:
				errors.append("%s の min_level (%d) が max_level (%d) を超えています。" % [prefix, min_lv, max_lv])
	if sp.has("pop_rate"):
		_validate_non_negative_number(sp.get("pop_rate"), "%s.pop_rate" % prefix, errors)
	if sp.has("ai_weight"):
		_validate_non_negative_number(sp.get("ai_weight"), "%s.ai_weight" % prefix, errors)
	if sp.has("ai_weights"):
		_validate_ai_weights(sp.get("ai_weights"), "%s.ai_weights" % prefix, errors)


# {
#   責務: [_validate_ai_weights: ai_weights辞書内の全重みが0以上の有限数値であることを検証します]
#   処理: [
#     1: 値がDictionaryであることを確認します
#     2: 各値の非負有限数チェックを行います
#   ]
#   引数: [
#     value: 検証対象の値（Variant）
#     label: エラー表示名（String）
#     errors: エラーメッセージ追記先配列（Array[String]）
#   ]
#   戻り値: [result: なし]
# }
static func _validate_ai_weights(value: Variant, label: String, errors: Array[String]) -> void:
	if not (value is Dictionary):
		errors.append("%s はオブジェクト（Dictionary）である必要があります。" % label)
		return
	var dict: Dictionary = value
	for key in dict.keys():
		_validate_non_negative_number(dict[key], "%s.%s" % [label, String(key)], errors)


# {
#   責務: [_validate_non_negative_number: 値が0以上の有限数値であることを検証します]
#   処理: [1: 型・NaN・Inf・負値を判定し、不正ならエラーを追記します]
#   引数: [
#     value: 検証対象の値（Variant）
#     label: エラー表示名（String）
#     errors: エラーメッセージ追記先配列（Array[String]）
#   ]
#   戻り値: [result: なし]
# }
static func _validate_non_negative_number(value: Variant, label: String, errors: Array[String]) -> void:
	if not _is_number(value):
		errors.append("%s は数値である必要があります。" % label)
		return
	var num := float(value)
	if is_nan(num) or is_inf(num) or num < 0.0:
		errors.append("%s は0以上の有限数値である必要があります。" % label)


# {
#   責務: [_is_number: Variant値がintまたはfloatかどうかを判定します]
#   処理: [1: TYPE_INTまたはTYPE_FLOATならtrueを返します]
#   引数: [value: 判定対象の値（Variant）]
#   戻り値: [result: 数値ならtrue（bool）]
# }
static func _is_number(value: Variant) -> bool:
	var kind := typeof(value)
	return kind == TYPE_INT or kind == TYPE_FLOAT
