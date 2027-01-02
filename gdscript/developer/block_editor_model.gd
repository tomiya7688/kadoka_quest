# {
#   責務: [block_editor_model: data/blocks配下のブロック定義JSONを一覧・読込・新規作成・編集・検証・アトミック保存する純粋モデルです]
#   フィールド: [
#     SCHEMA_VERSION: 新規ブロック作成時の既定スキーマバージョン
#     DEFAULT_COLOR: 新規ブロック作成時の既定色（Hex形式）
#     APPEARANCE_TYPES: appearance.typeで許可する種別一覧
#   ]
# }
class_name BlockEditorModel
extends RefCounted

const SCHEMA_VERSION: int = 1
const DEFAULT_COLOR: String = "#4A8A45"
const APPEARANCE_TYPES: Array[String] = ["color", "path"]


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
#   責務: [resolve_blocks_dir: コンテンツルート配下のdata/blocksディレクトリパスを返します]
#   処理: [1: resolve_content_rootの結果にdata/blocksを結合します]
#   引数: [content_root: コンテンツルートの上書き指定（String）]
#   戻り値: [result: ブロック定義ディレクトリの絶対パス（String）]
# }
static func resolve_blocks_dir(content_root: String = "") -> String:
	return resolve_content_root(content_root).path_join("data/blocks")


# {
#   責務: [resolve_assets_dir: コンテンツルート配下のassetsディレクトリパスを返します]
#   処理: [1: resolve_content_rootの結果にassetsを結合します]
#   引数: [content_root: コンテンツルートの上書き指定（String）]
#   戻り値: [result: アセットディレクトリの絶対パス（String）]
# }
static func resolve_assets_dir(content_root: String = "") -> String:
	return resolve_content_root(content_root).path_join("assets")


# {
#   責務: [is_valid_block_id: ブロックIDが安全なファイル名・識別子として妥当か判定します]
#   処理: [
#     1: 前後空白を除いた文字列が空でないことを確認します
#     2: 英数字・アンダースコア・ハイフンのみで構成されているか正規表現で検査します
#   ]
#   引数: [block_id: 検査するブロックID（String）]
#   戻り値: [result: 妥当ならtrue（bool）]
# }
static func is_valid_block_id(block_id: String) -> bool:
	var trimmed := block_id.strip_edges()
	if trimmed.is_empty():
		return false
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9_-]+$")
	return regex.search(trimmed) != null


# {
#   責務: [is_valid_hex_color: 文字列が入力として受け付けるHexカラー形式（#RGB / #RRGGBB）か判定します]
#   処理: [1: 正規表現でHexカラー文字列の書式を検査し、Python版が正しく読めないアルファ付きは拒否します]
#   引数: [color_text: 検査するカラー文字列（String）]
#   戻り値: [result: 妥当なHexカラーならtrue（bool）]
# }
static func is_valid_hex_color(color_text: String) -> bool:
	var trimmed := color_text.strip_edges()
	# Python版はアルファを無視し、Godot版は解釈するため、8桁は表示が食い違います
	var regex := RegEx.new()
	regex.compile("^#([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6})$")
	return regex.search(trimmed) != null


# {
#   責務: [normalize_hex_color: 妥当なHexカラー文字列を保存形式の#RRGGBBへそろえます]
#   処理: [
#     1: 前後の空白を除きます
#     2: #RGB形式なら各桁を2回並べて#RRGGBBへ展開し、大文字にします
#   ]
#   引数: [color_text: is_valid_hex_colorを通過するカラー文字列（String）]
#   戻り値: [result: #RRGGBB形式の大文字カラー文字列（String）]
# }
static func normalize_hex_color(color_text: String) -> String:
	var digits := color_text.strip_edges().trim_prefix("#")
	# Python版の色読込は6桁だけを正しく読むため、短い書き方は展開して保存します
	if digits.length() == 3:
		digits = digits[0] + digits[0] + digits[1] + digits[1] + digits[2] + digits[2]
	return "#" + digits.to_upper()


# {
#   責務: [is_valid_asset_relative_path: 画像パスがassets/配下の安全な相対パスか判定します]
#   処理: [
#     1: 空文字・先頭スラッシュ・ドライブレターを拒否します
#     2: パス要素に..が含まれていないことを確認します
#   ]
#   引数: [rel_path: 検査するassets/相対パス（String）]
#   戻り値: [result: 安全な相対パスならtrue（bool）]
# }
static func is_valid_asset_relative_path(rel_path: String) -> bool:
	var normalized := rel_path.strip_edges().replace("\\", "/")
	if normalized.is_empty():
		return false
	if normalized.begins_with("/"):
		return false
	if normalized.contains(":"):
		return false
	for segment in normalized.split("/", false):
		if segment == "..":
			return false
	return true


# {
#   責務: [parse_color: Hexカラー文字列をColorへ変換し、不正時は代替色を返します]
#   処理: [1: is_valid_hex_colorで妥当性確認後にColor.from_stringで変換します]
#   引数: [
#     color_text: 変換するHexカラー文字列（String）
#     fallback: 変換失敗時の代替色（Color）
#   ]
#   戻り値: [result: 変換結果の色（Color）]
# }
static func parse_color(color_text: String, fallback: Color = Color(0.29, 0.54, 0.27, 1.0)) -> Color:
	if not is_valid_hex_color(color_text):
		return fallback
	return Color.from_string(color_text.strip_edges(), fallback)


# {
#   責務: [create_default_block: 既存data/blocksスキーマに準拠した新規ブロック定義辞書を生成します]
#   処理: [1: schema_version・id・display_name・通行可否フラグ・appearanceを既定値で初期化します]
#   引数: [
#     block_id: 新規ブロックのID（String）
#     display_name: 表示名。省略時はblock_idを使用します（String）
#   ]
#   戻り値: [result: 新規ブロック定義辞書（Dictionary）]
# }
static func create_default_block(block_id: String, display_name: String = "") -> Dictionary:
	var trimmed_id := block_id.strip_edges()
	var trimmed_name := display_name.strip_edges()
	if trimmed_name.is_empty():
		trimmed_name = trimmed_id
	return {
		"schema_version": SCHEMA_VERSION,
		"id": trimmed_id,
		"display_name": trimmed_name,
		"player_walkable": true,
		"enemy_spawnable": false,
		"enemy_walkable": true,
		"appearance":
		{
			"type": "color",
			"value": DEFAULT_COLOR,
		},
	}


# {
#   責務: [list_blocks: data/blocks配下の全JSONファイルを件数上限なく一覧化しメタ情報を返します]
#   処理: [
#     1: blocksディレクトリ内の.jsonファイルをすべて列挙します
#     2: 各ファイルの読込・検証状態を集約してid/file_name昇順で返します
#   ]
#   引数: [content_root: コンテンツルートの上書き指定（String）]
#   戻り値: [result: ブロック概要辞書の配列（Array[Dictionary]）]
# }
static func list_blocks(content_root: String = "") -> Array[Dictionary]:
	var blocks_dir := resolve_blocks_dir(content_root)
	var entries: Array[Dictionary] = []
	var dir := DirAccess.open(blocks_dir)
	if dir == null:
		return entries
	dir.list_dir_begin()
	var item := dir.get_next()
	while not item.is_empty():
		if not item.begins_with(".") and not dir.current_is_dir() and item.to_lower().ends_with(".json"):
			var abs_path := blocks_dir.path_join(item).replace("\\", "/")
			var loaded := load_block(abs_path)
			var block_id := item.get_basename()
			var display_name := block_id
			var valid := false
			var err_msg := ""
			if bool(loaded.get("ok", false)):
				var data: Dictionary = loaded.get("data", {})
				if data.has("id") and data["id"] is String and not String(data["id"]).strip_edges().is_empty():
					block_id = String(data["id"]).strip_edges()
				if (
					data.has("display_name")
					and data["display_name"] is String
					and not String(data["display_name"]).strip_edges().is_empty()
				):
					display_name = String(data["display_name"]).strip_edges()
				var validation := validate_block(data)
				valid = bool(validation.get("ok", false))
				if not valid:
					var errs: Array = validation.get("errors", [])
					err_msg = "; ".join(PackedStringArray(errs))
			else:
				err_msg = String(loaded.get("error", "読込エラー"))
			(
				entries
				. append(
					{
						"id": block_id,
						"display_name": display_name,
						"file_name": item,
						"relative_path": "data/blocks/%s" % item,
						"absolute_path": abs_path,
						"valid": valid,
						"error": err_msg,
					}
				)
			)
		item = dir.get_next()
	dir.list_dir_end()
	entries.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("file_name", "")) < String(b.get("file_name", ""))
	)
	return entries


# {
#   責務: [load_block: 指定パスのブロック定義JSONをUTF-8で読み込み厳密に解析します]
#   処理: [
#     1: ファイル存在と読取オープン成否を確認します
#     2: JSON.parseで構文検証し、ルート要素がDictionaryであることを確認します
#   ]
#   引数: [file_path: 読み込むJSONファイルの絶対パス（String）]
#   戻り値: [result: ok・data・error・pathを持つ辞書（Dictionary）]
# }
static func load_block(file_path: String) -> Dictionary:
	var normalized := file_path.replace("\\", "/")
	if normalized.is_empty() or not FileAccess.file_exists(normalized):
		return {"ok": false, "data": {}, "error": "ファイルが見つかりません: %s" % normalized, "path": normalized}
	var file := FileAccess.open(normalized, FileAccess.READ)
	if file == null:
		var open_err := FileAccess.get_open_error()
		return {"ok": false, "data": {}, "error": "ファイルを開けません (%d): %s" % [open_err, normalized], "path": normalized}
	var raw_text := file.get_as_text()
	file.close()
	var parser := JSON.new()
	var parse_err := parser.parse(raw_text)
	if parse_err != OK:
		return {
			"ok": false,
			"data": {},
			"error": "JSON構文エラー (行 %d): %s" % [parser.get_error_line(), parser.get_error_message()],
			"path": normalized,
		}
	var parsed: Variant = parser.data
	if not (parsed is Dictionary):
		return {
			"ok": false,
			"data": {},
			"error": "ルート要素はJSONオブジェクト（Dictionary）である必要があります。",
			"path": normalized,
		}
	return {"ok": true, "data": parsed, "error": "", "path": normalized}


# {
#   責務: [load_block_by_id: ブロックIDからdata/blocks/<id>.jsonを読み込みます]
#   処理: [
#     1: ID妥当性を検査します
#     2: 対象パスを構築してload_blockへ委譲します
#   ]
#   引数: [
#     block_id: 読み込むブロックID（String）
#     content_root: コンテンツルートの上書き指定（String）
#   ]
#   戻り値: [result: load_blockと同形式の結果辞書（Dictionary）]
# }
static func load_block_by_id(block_id: String, content_root: String = "") -> Dictionary:
	if not is_valid_block_id(block_id):
		return {"ok": false, "data": {}, "error": "不正なブロックIDです: %s" % block_id, "path": ""}
	var path := resolve_blocks_dir(content_root).path_join("%s.json" % block_id.strip_edges())
	return load_block(path)


# {
#   責務: [merge_block_fields: 既存ブロック辞書の未知キーを保持したまま編集項目をマージします]
#   処理: [
#     1: base_dataを深複製して未知キーをそのまま残します
#     2: updates内の各キーを上書きし、appearanceが辞書なら内部キーも保持しつつ更新します
#   ]
#   引数: [
#     base_data: 元のブロック定義辞書（Dictionary）
#     updates: 更新する項目を持つ辞書（Dictionary）
#   ]
#   戻り値: [result: 未知キーを保持した更新済みブロック定義辞書（Dictionary）]
# }
static func merge_block_fields(base_data: Dictionary, updates: Dictionary) -> Dictionary:
	var merged: Dictionary = base_data.duplicate(true)
	if not merged.has("schema_version"):
		merged["schema_version"] = SCHEMA_VERSION
	for key in updates.keys():
		if key == "appearance" and updates[key] is Dictionary:
			var next_app: Dictionary = {}
			if merged.has("appearance") and merged["appearance"] is Dictionary:
				next_app = (merged["appearance"] as Dictionary).duplicate(true)
			var upd_app: Dictionary = updates[key]
			for app_key in upd_app.keys():
				next_app[app_key] = upd_app[app_key]
			merged["appearance"] = next_app
		else:
			merged[key] = updates[key]
	return merged


# {
#   責務: [validate_block: ブロック定義辞書をdata/blocksスキーマに照らして検証します（未知キーは許容・保持）]
#   処理: [
#     1: id・display_name・通行可否ブールフラグを検証します
#     2: schema_version存在時の整数下限を検証します
#     3: appearanceのtype（color/path）とvalue形式を検証します
#   ]
#   引数: [data: 検証対象のブロック定義辞書（Dictionary）]
#   戻り値: [result: ok・errorsを持つ辞書（Dictionary）]
# }
static func validate_block(data: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	if data.has("schema_version"):
		var sv: Variant = data["schema_version"]
		if not (sv is int or sv is float) or float(sv) < 1.0 or int(sv) != float(sv):
			errors.append("'schema_version' は1以上の整数である必要があります。")
	if not data.has("id") or not (data["id"] is String):
		errors.append("必須キー 'id' は文字列である必要があります。")
	elif not is_valid_block_id(String(data["id"])):
		errors.append("'id' は英数字・アンダースコア・ハイフンのみ使用できます。")
	if (
		not data.has("display_name")
		or not (data["display_name"] is String)
		or String(data["display_name"]).strip_edges().is_empty()
	):
		errors.append("必須キー 'display_name' は非空文字列である必要があります。")
	for flag_key in ["player_walkable", "enemy_spawnable", "enemy_walkable"]:
		if not data.has(flag_key) or not (data[flag_key] is bool):
			errors.append("必須キー '%s' は真偽値（bool）である必要があります。" % flag_key)
	if not data.has("appearance") or not (data["appearance"] is Dictionary):
		errors.append("必須キー 'appearance' はオブジェクト（Dictionary）である必要があります。")
	else:
		var app: Dictionary = data["appearance"]
		var app_type: Variant = app.get("type", "")
		var app_value: Variant = app.get("value", "")
		if not (app_type is String) or not APPEARANCE_TYPES.has(String(app_type)):
			errors.append("'appearance.type' は 'color' または 'path' である必要があります。")
		elif not (app_value is String) or String(app_value).strip_edges().is_empty():
			errors.append("'appearance.value' は非空文字列である必要があります。")
		elif String(app_type) == "color":
			if not is_valid_hex_color(String(app_value)):
				errors.append("'appearance.value' はHexカラー形式（例: #4A8A45）である必要があります。")
		elif String(app_type) == "path":
			if not is_valid_asset_relative_path(String(app_value)):
				errors.append("'appearance.value' はassets/配下の安全な相対パスである必要があります。")
	return {"ok": errors.is_empty(), "errors": errors}


# {
#   責務: [format_block_json: ブロック定義辞書を2スペースインデント・末尾改行のUTF-8 JSON文字列に整形します]
#   処理: [1: JSON.stringifyでキー順を維持しつつ整形します]
#   引数: [data: 整形対象のブロック定義辞書（Dictionary）]
#   戻り値: [result: 整形済みJSON文字列（String）]
# }
static func format_block_json(data: Dictionary) -> String:
	return JSON.stringify(data, "  ", false, true) + "\n"


# {
#   責務: [save_block: ブロック定義を検証し、破損既存ファイルを保護しつつ一時ファイル経由でアトミック保存します]
#   処理: [
#     1: validate_blockで内容を検証し、不正ならディスクに触らず拒否します
#     2: 既存ファイルが存在し破損JSONである場合はallow_overwrite_corruptがfalseなら上書きを拒否します
#     3: 複製した辞書の色指定を#RRGGBBへそろえます
#     4: 同一ディレクトリの一時ファイルへ書き込み後、rename_absoluteで原子的に置換します
#   ]
#   引数: [
#     data: 保存するブロック定義辞書（Dictionary）
#     content_root: コンテンツルートの上書き指定（String）
#     target_path: 明示的な保存先パス。省略時は<root>/data/blocks/<id>.json（String）
#     allow_overwrite_corrupt: 破損JSONファイルの上書きを許可するか（bool）
#   ]
#   戻り値: [result: ok・errors・written_path・formatted_textと、成功時は保存内容dataを持つ辞書（Dictionary）]
# }
static func save_block(
	data: Dictionary, content_root: String = "", target_path: String = "", allow_overwrite_corrupt: bool = false
) -> Dictionary:
	var validation := validate_block(data)
	if not bool(validation.get("ok", false)):
		return {
			"ok": false,
			"errors": validation.get("errors", []),
			"written_path": "",
			"formatted_text": "",
		}
	var dest := target_path.replace("\\", "/")
	if dest.is_empty():
		var block_id := String(data["id"]).strip_edges()
		dest = resolve_blocks_dir(content_root).path_join("%s.json" % block_id).replace("\\", "/")
	if not allow_overwrite_corrupt and FileAccess.file_exists(dest):
		var existing := load_block(dest)
		if not bool(existing.get("ok", false)):
			return {
				"ok": false,
				"errors": ["既存の破損JSONファイルは安全のため上書き拒否されました: %s" % String(existing.get("error", ""))],
				"written_path": "",
				"formatted_text": "",
			}
	# 呼出元の辞書は変えず、保存する複製だけを保存形式へそろえます
	var stored: Dictionary = data.duplicate(true)
	var appearance: Dictionary = stored["appearance"]
	if String(appearance["type"]) == "color":
		appearance["value"] = normalize_hex_color(String(appearance["value"]))
	var formatted := format_block_json(stored)
	var parent_dir := dest.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
	if mk_err != OK:
		return {
			"ok": false,
			"errors": ["保存先ディレクトリを作成できません (%d): %s" % [mk_err, parent_dir]],
			"written_path": "",
			"formatted_text": "",
		}
	var tmp_path := "%s.kadoka_tmp" % dest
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
	var rename_err := DirAccess.rename_absolute(tmp_path, dest)
	if rename_err != OK:
		DirAccess.remove_absolute(tmp_path)
		return {
			"ok": false,
			"errors": ["ファイルを置換できません (%d): %s" % [rename_err, dest]],
			"written_path": "",
			"formatted_text": "",
		}
	return {
		"ok": true,
		"errors": [],
		"written_path": dest,
		"formatted_text": formatted,
		"data": stored,
	}


# {
#   責務: [save_edited_block: エディタの編集内容を現在のIDに対応するファイルへ、他のブロックを壊さず保存します]
#   処理: [
#     1: validate_blockで内容を検証し、不正ならディスクに触らず拒否します
#     2: 読込元のファイル名がIDと一致すれば読込元、違えば<id>.jsonを保存先にします
#     3: 保存先が読込元と異なる場合は、IDの衝突を確認して衝突時は何も書かずに拒否します
#     4: save_blockへ委譲し、IDを変えた元ファイルは削除せず残します
#   ]
#   引数: [
#     data: 保存するブロック定義辞書（Dictionary）
#     content_root: コンテンツルートの上書き指定（String）
#     source_path: 編集元として読み込んだファイルの絶対パス。新規下書きは空文字（String）
#   ]
#   戻り値: [result: save_blockと同形式の結果辞書（Dictionary）]
# }
static func save_edited_block(data: Dictionary, content_root: String = "", source_path: String = "") -> Dictionary:
	# 不正なIDをパスの組み立てに使わないよう、最初に検証します
	var validation := validate_block(data)
	if not bool(validation.get("ok", false)):
		return {"ok": false, "errors": validation.get("errors", []), "written_path": "", "formatted_text": ""}
	# 保存先は常に現在のIDから決め、data/blocks/<id>.jsonの対応を保ちます
	var block_id := String(data["id"]).strip_edges()
	var source := source_path.replace("\\", "/")
	var dest := resolve_blocks_dir(content_root).path_join("%s.json" % block_id).replace("\\", "/")
	if not source.is_empty() and source.get_file().get_basename() == block_id:
		dest = source
	if dest != source:
		var conflict := find_id_conflict(block_id, content_root, source)
		if not conflict.is_empty():
			return {"ok": false, "errors": [conflict], "written_path": "", "formatted_text": ""}
	return save_block(data, content_root, dest, false)


# {
#   責務: [find_id_conflict: 新しい保存先を作るIDが既存のブロックと衝突する理由を返します]
#   処理: [
#     1: 読込元と大文字小文字だけが違う保存先は、同じファイルになり得るため拒否します
#     2: 読込元以外の全ブロックについて、ファイル名と定義内IDを大文字小文字を無視して比較します
#   ]
#   引数: [
#     block_id: 保存しようとしているブロックID（String）
#     content_root: コンテンツルートの上書き指定（String）
#     source_path: 読込元ファイルの絶対パス。新規下書きは空文字（String）
#   ]
#   戻り値: [result: 衝突の理由。衝突がなければ空文字（String）]
# }
static func find_id_conflict(block_id: String, content_root: String, source_path: String) -> String:
	var wanted := block_id.to_lower()
	# Windowsでは大文字小文字だけの違いが同じファイルを指すため、改名として扱えません
	if not source_path.is_empty() and source_path.get_file().get_basename().to_lower() == wanted:
		return "IDの大文字小文字だけは変更できません（Windowsでは同じファイルになります）: %s" % block_id
	# 手作業で置かれた、ファイル名と定義内IDが異なるブロックも衝突対象にします
	for entry in list_blocks(content_root):
		if String(entry.get("absolute_path", "")).to_lower() == source_path.to_lower():
			continue
		var file_id := String(entry.get("file_name", "")).get_basename()
		if file_id.to_lower() == wanted or String(entry.get("id", "")).to_lower() == wanted:
			return "ID '%s' は既存のブロック %s で使われています。別のIDを指定してください。" % [block_id, String(entry.get("file_name", ""))]
	return ""


# {
#   責務: [create_and_save_block: 新規ブロック定義を生成して未存在ファイルへアトミック保存します]
#   処理: [
#     1: block_idの妥当性と既存ファイルの非存在を確認します
#     2: create_default_blockで既定定義を作成しsave_blockで保存します
#   ]
#   引数: [
#     block_id: 新規ブロックID（String）
#     display_name: 新規ブロック表示名（String）
#     content_root: コンテンツルートの上書き指定（String）
#   ]
#   戻り値: [result: ok・errors・written_path・data・formatted_textを持つ辞書（Dictionary）]
# }
static func create_and_save_block(block_id: String, display_name: String, content_root: String = "") -> Dictionary:
	var trimmed_id := block_id.strip_edges()
	if not is_valid_block_id(trimmed_id):
		return {
			"ok": false,
			"errors": ["'id' は英数字・アンダースコア・ハイフンのみ使用できます。"],
			"written_path": "",
			"data": {},
			"formatted_text": "",
		}
	var dest := resolve_blocks_dir(content_root).path_join("%s.json" % trimmed_id).replace("\\", "/")
	if FileAccess.file_exists(dest):
		return {
			"ok": false,
			"errors": ["同名のブロック定義が既に存在します: %s.json" % trimmed_id],
			"written_path": "",
			"data": {},
			"formatted_text": "",
		}
	var data := create_default_block(trimmed_id, display_name)
	var saved := save_block(data, content_root, dest, false)
	saved["data"] = data
	return saved
