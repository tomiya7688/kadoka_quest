# {
#   責務: [data_catalog_editor: 正規data/配下のJSONをカテゴリ別に一覧・読込・構文および必須キー検証・整形保存する純粋ロジックです]
#   フィールド: [CATEGORIES: 対象とする正規data/カテゴリの固定一覧]
# }
class_name DataCatalogEditor
extends RefCounted

const CATEGORIES: Array[String] = ["species", "skills", "maps", "blocks", "equipment"]


# {
#   責務: [resolve_content_root: 明示指定・環境変数・プロジェクト親ディレクトリの順でコンテンツルートを解決します]
#   処理: [
#     1: override_rootが非空なら正規化して返します
#     2: KADOKA_CONTENT_ROOT環境変数が非空なら正規化して返します
#     3: 上記がない場合はres://..をグローバル化して返します
#   ]
#   引数: [override_root: テスト等で差し替える任意のコンテンツルート（String）]
#   戻り値: [result: 正規化したコンテンツルートパス（String）]
# }
static func resolve_content_root(override_root: String = "") -> String:
	var candidate := override_root.strip_edges()
	if candidate.is_empty():
		candidate = OS.get_environment("KADOKA_CONTENT_ROOT").strip_edges()
	if candidate.is_empty():
		candidate = ProjectSettings.globalize_path("res://..")
	var normalized := candidate.replace("\\", "/").simplify_path()
	if normalized.ends_with("/") and normalized.length() > 1:
		normalized = normalized.trim_suffix("/")
	return normalized


# {
#   責務: [list_categories: Developer Hubで扱うdata/カテゴリ一覧の複製を返します]
#   処理: [1: CATEGORIESの複製を返します]
#   引数: []
#   戻り値: [result: カテゴリ名配列（Array[String]）]
# }
static func list_categories() -> Array[String]:
	return CATEGORIES.duplicate()


# {
#   責務: [list_files: 指定カテゴリ配下の全JSONファイルを再帰的に走査して昇順で返します]
#   処理: [
#     1: 未知カテゴリは空配列を返します
#     2: <root>/data/<category>配下を再帰走査して拡張子jsonのファイルを収集します
#     3: 相対パス昇順に整列して返します
#   ]
#   引数: [
#     category: 対象カテゴリ名（String）
#     content_root: コンテンツルートの上書き指定（String）
#   ]
#   戻り値: [result: relative_path/absolute_path/display_nameを持つ辞書の配列（Array[Dictionary]）]
# }
static func list_files(category: String, content_root: String = "") -> Array[Dictionary]:
	if not CATEGORIES.has(category):
		return []
	var root := resolve_content_root(content_root)
	var base_dir := root.path_join("data").path_join(category)
	var entries: Array[Dictionary] = []
	_collect_json_files(base_dir, base_dir, entries)
	entries.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return String(a.get("relative_path", "")) < String(b.get("relative_path", ""))
	)
	return entries


# {
#   責務: [_collect_json_files: 指定ディレクトリを再帰的に走査してJSONファイル情報を追記します]
#   処理: [
#     1: DirAccess.openでディレクトリを開き、存在しなければ戻ります
#     2: ドットで始まる項目を飛ばしながらサブディレクトリへ再帰し、.jsonファイルを追記します
#   ]
#   引数: [
#     root_dir: 相対パス計算の基準となるカテゴリディレクトリ（String）
#     current_dir: 現在走査中のディレクトリ（String）
#     entries: 結果を追記する配列（Array[Dictionary]）
#   ]
#   戻り値: [result: なし]
# }
static func _collect_json_files(root_dir: String, current_dir: String, entries: Array[Dictionary]) -> void:
	var dir := DirAccess.open(current_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	var item := dir.get_next()
	while not item.is_empty():
		if not item.begins_with("."):
			var full_path := current_dir.path_join(item).replace("\\", "/")
			if dir.current_is_dir():
				_collect_json_files(root_dir, full_path, entries)
			elif item.to_lower().ends_with(".json"):
				var rel := full_path.trim_prefix(root_dir.replace("\\", "/") + "/")
				(
					entries
					. append(
						{
							"relative_path": rel,
							"absolute_path": full_path,
							"display_name": rel,
						}
					)
				)
		item = dir.get_next()
	dir.list_dir_end()


# {
#   責務: [load_file_text: 指定パスのJSONファイルをUTF-8テキストとして安全に読み込みます]
#   処理: [
#     1: ファイル存在と読取オープン成否を確認します
#     2: 内容を文字列として読み出してok/text/errorを返します
#   ]
#   引数: [file_path: 読み込むファイルの絶対パス（String）]
#   戻り値: [result: ok・text・errorを持つ辞書（Dictionary）]
# }
static func load_file_text(file_path: String) -> Dictionary:
	var normalized := file_path.replace("\\", "/")
	if normalized.is_empty() or not FileAccess.file_exists(normalized):
		return {"ok": false, "text": "", "error": "ファイルが見つかりません: %s" % normalized}
	var file := FileAccess.open(normalized, FileAccess.READ)
	if file == null:
		var err := FileAccess.get_open_error()
		return {"ok": false, "text": "", "error": "ファイルを開けません (%d): %s" % [err, normalized]}
	var text := file.get_as_text()
	file.close()
	return {"ok": true, "text": text, "error": ""}


# {
#   責務: [validate_json_text: JSONテキストの構文およびカテゴリ別の必須キーを検証します]
#   処理: [
#     1: JSON.parseで構文を検証し、失敗時は行番号付きのエラーを返します
#     2: ルート要素がDictionaryであることを確認します
#     3: カテゴリとファイル名に応じた必須キーを検証します
#   ]
#   引数: [
#     category: 対象カテゴリ名（String）
#     relative_path: カテゴリ内の相対ファイルパス（String）
#     raw_text: 検証対象のJSONテキスト（String）
#   ]
#   戻り値: [result: ok・errors・dataを持つ辞書（Dictionary）]
# }
static func validate_json_text(category: String, relative_path: String, raw_text: String) -> Dictionary:
	var parser := JSON.new()
	var err := parser.parse(raw_text)
	if err != OK:
		return {
			"ok": false,
			"errors": ["JSON構文エラー (行 %d): %s" % [parser.get_error_line(), parser.get_error_message()]],
			"data": null,
		}
	var parsed: Variant = parser.data
	if not (parsed is Dictionary):
		return {
			"ok": false,
			"errors": ["ルート要素はJSONオブジェクト（Dictionary）である必要があります。"],
			"data": null,
		}
	var data: Dictionary = parsed
	var errors: Array[String] = []
	var base_name := relative_path.replace("\\", "/").get_file().to_lower()
	match category:
		"species":
			if base_name == "species.json":
				_require_non_empty_string(data, "id", errors)
				_require_non_empty_string(data, "display_name", errors)
		"skills":
			_require_array(data, "skills", errors)
		"maps":
			if base_name == "map.json":
				_require_non_empty_string(data, "id", errors)
				_require_non_empty_string(data, "display_name", errors)
				_require_number(data, "width", errors)
				_require_number(data, "height", errors)
				_require_array(data, "tiles", errors)
		"blocks":
			_require_non_empty_string(data, "id", errors)
			_require_non_empty_string(data, "display_name", errors)
		"equipment":
			_require_array(data, "equipment", errors)
		_:
			errors.append("未知のカテゴリです: %s" % category)
	return {"ok": errors.is_empty(), "errors": errors, "data": data}


# {
#   責務: [format_json_text: 検証済みデータをUTF-8整形JSON文字列へ変換します]
#   処理: [1: 2スペースインデント・キー順維持・完全精度で整形し末尾改行を付けます]
#   引数: [data: 整形対象のJSONデータ（Variant）]
#   戻り値: [result: 整形済みJSON文字列（String）]
# }
static func format_json_text(data: Variant) -> String:
	return JSON.stringify(data, "  ", false, true) + "\n"


# {
#   責務: [save_file_text: JSONテキストを検証したうえで一時ファイル経由で安全に整形保存します]
#   処理: [
#     1: validate_json_textで構文と必須キーを検証し、失敗時は既存ファイルに触らず拒否します
#     2: 整形済み文字列を同一ディレクトリの一時ファイルへ書き込みます
#     3: rename_absoluteで対象ファイルを置換し、失敗時は一時ファイルを削除してエラーを返します
#   ]
#   引数: [
#     category: 対象カテゴリ名（String）
#     file_path: 保存先ファイルの絶対パス（String）
#     raw_text: 保存対象のJSONテキスト（String）
#     relative_path: 必須キー判定に使う相対パス。省略時はfile_pathのファイル名を使用します（String）
#   ]
#   戻り値: [result: ok・errors・written_path・formatted_textを持つ辞書（Dictionary）]
# }
static func save_file_text(category: String, file_path: String, raw_text: String, relative_path: String = "") -> Dictionary:
	var normalized := file_path.replace("\\", "/")
	var rel := relative_path if not relative_path.is_empty() else normalized.get_file()
	var validation := validate_json_text(category, rel, raw_text)
	if not bool(validation.get("ok", false)):
		return {
			"ok": false,
			"errors": validation.get("errors", []),
			"written_path": "",
			"formatted_text": "",
		}
	var formatted := format_json_text(validation.get("data"))
	var parent_dir := normalized.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
	if mk_err != OK:
		return {
			"ok": false,
			"errors": ["保存先ディレクトリを作成できません (%d): %s" % [mk_err, parent_dir]],
			"written_path": "",
			"formatted_text": "",
		}
	var tmp_path := "%s.kadoka_tmp" % normalized
	var tmp_file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if tmp_file == null:
		var open_err := FileAccess.get_open_error()
		return {
			"ok": false,
			"errors": ["一時ファイルを作成できません (%d): %s" % [open_err, tmp_path]],
			"written_path": "",
			"formatted_text": "",
		}
	tmp_file.store_string(formatted)
	tmp_file.flush()
	var write_err := tmp_file.get_error()
	tmp_file.close()
	if write_err != OK:
		DirAccess.remove_absolute(tmp_path)
		return {
			"ok": false,
			"errors": ["一時ファイルへの書き込みに失敗しました (%d): %s" % [write_err, tmp_path]],
			"written_path": "",
			"formatted_text": "",
		}
	var rename_err := DirAccess.rename_absolute(tmp_path, normalized)
	if rename_err != OK:
		DirAccess.remove_absolute(tmp_path)
		return {
			"ok": false,
			"errors": ["ファイルを置換できません (%d): %s" % [rename_err, normalized]],
			"written_path": "",
			"formatted_text": "",
		}
	return {
		"ok": true,
		"errors": [],
		"written_path": normalized,
		"formatted_text": formatted,
	}


# {
#   責務: [_require_non_empty_string: 指定キーが非空文字列として存在するか確認します]
#   処理: [1: 未存在・型違い・空文字の場合はerrorsに説明文を追加します]
#   引数: [
#     data: 検証対象の辞書（Dictionary）
#     key: 必須キー名（String）
#     errors: エラーメッセージ追記先配列（Array[String]）
#   ]
#   戻り値: [result: なし]
# }
static func _require_non_empty_string(data: Dictionary, key: String, errors: Array[String]) -> void:
	if not data.has(key) or not (data[key] is String) or String(data[key]).strip_edges().is_empty():
		errors.append("必須キー '%s' は非空文字列である必要があります。" % key)


# {
#   責務: [_require_array: 指定キーが配列として存在するか確認します]
#   処理: [1: 未存在・型違いの場合はerrorsに説明文を追加します]
#   引数: [
#     data: 検証対象の辞書（Dictionary）
#     key: 必須キー名（String）
#     errors: エラーメッセージ追記先配列（Array[String]）
#   ]
#   戻り値: [result: なし]
# }
static func _require_array(data: Dictionary, key: String, errors: Array[String]) -> void:
	if not data.has(key) or not (data[key] is Array):
		errors.append("必須キー '%s' は配列である必要があります。" % key)


# {
#   責務: [_require_number: 指定キーが数値として存在するか確認します]
#   処理: [1: 未存在・int/float以外の場合はerrorsに説明文を追加します]
#   引数: [
#     data: 検証対象の辞書（Dictionary）
#     key: 必須キー名（String）
#     errors: エラーメッセージ追記先配列（Array[String]）
#   ]
#   戻り値: [result: なし]
# }
static func _require_number(data: Dictionary, key: String, errors: Array[String]) -> void:
	if not data.has(key) or not (data[key] is int or data[key] is float):
		errors.append("必須キー '%s' は数値である必要があります。" % key)
