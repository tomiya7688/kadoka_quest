# {
#   責務: [monster_editor_model: data/species/<id>/species.jsonの一覧・読込・新規作成・検証・未知キー保持・アトミック保存を行うモデルです]
#   フィールド: []
# }
class_name MonsterEditorModel
extends RefCounted

const DataCatalogEditor = preload("res://developer/data_catalog_editor.gd")


# {
#   責務: [list_species: data/species配下の全種族定義ファイルを一覧で返します]
#   処理: [
#     1: DataCatalogEditor.list_files("species", content_root)からspecies.jsonのみを抽出します
#     2: 種族IDで昇順ソートして返します
#   ]
#   引数: [content_root: コンテンツルートの上書き指定（String）]
#   戻り値: [result: id・relative_path・absolute_pathを持つ辞書の配列（Array[Dictionary]）]
# }
static func list_species(content_root: String = "") -> Array[Dictionary]:
	var raw_files := DataCatalogEditor.list_files("species", content_root)
	var entries: Array[Dictionary] = []
	for item in raw_files:
		var rel := String(item.get("relative_path", "")).replace("\\", "/")
		if rel.get_file().to_lower() != "species.json":
			continue
		var species_id := rel.get_base_dir()
		(
			entries
			. append(
				{
					"id": species_id,
					"relative_path": rel,
					"absolute_path": String(item.get("absolute_path", "")),
					"display_name": species_id,
				}
			)
		)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("id", "")) < String(b.get("id", "")))
	return entries


# {
#   責務: [resolve_species_path: 種族IDからspecies.jsonの絶対パスを構築します]
#   処理: [1: resolve_content_root配下のdata/species/<id>/species.jsonを返します]
#   引数: [
#     species_id: 対象種族ID（String）
#     content_root: コンテンツルートの上書き指定（String）
#   ]
#   戻り値: [result: 正規化済みの絶対パス（String）]
# }
static func resolve_species_path(species_id: String, content_root: String = "") -> String:
	var root := DataCatalogEditor.resolve_content_root(content_root)
	return root.path_join("data/species").path_join(species_id).path_join("species.json").replace("\\", "/")


# {
#   責務: [load_species: 指定IDのspecies.jsonを読み込み、構文とルート型を検証して辞書で返します]
#   処理: [
#     1: DataCatalogEditor.load_file_textでUTF-8本文を取得します
#     2: JSON構文エラーや非Dictionaryルートを拒否して返します
#   ]
#   引数: [
#     species_id: 読み込む種族ID（String）
#     content_root: コンテンツルートの上書き指定（String）
#   ]
#   戻り値: [result: ok・error・path・dataを持つ辞書（Dictionary）]
# }
static func load_species(species_id: String, content_root: String = "") -> Dictionary:
	var id_err := validate_species_id(species_id)
	if not id_err.is_empty():
		return {"ok": false, "error": id_err, "path": "", "data": {}}
	var target := resolve_species_path(species_id, content_root)
	var loaded := DataCatalogEditor.load_file_text(target)
	if not bool(loaded.get("ok", false)):
		return {"ok": false, "error": String(loaded.get("error", "")), "path": target, "data": {}}
	var parser := JSON.new()
	var err := parser.parse(String(loaded.get("text", "")))
	if err != OK:
		return {
			"ok": false,
			"error": "JSON構文エラー (行 %d): %s" % [parser.get_error_line(), parser.get_error_message()],
			"path": target,
			"data": {},
		}
	if not (parser.data is Dictionary):
		return {
			"ok": false,
			"error": "species.jsonのルート要素はJSONオブジェクトである必要があります。",
			"path": target,
			"data": {},
		}
	var data: Dictionary = parser.data
	return {"ok": true, "error": "", "path": target, "data": data}


# {
#   責務: [create_species_template: 新規種族作成用の標準Dictionaryテンプレートを生成します]
#   処理: [1: 基本情報・耐性・習得スキル・会話・基本能力値を持つschema_version 1辞書を返します]
#   引数: [
#     species_id: 新規種族ID（String）
#     display_name: 表示名（String）
#   ]
#   戻り値: [result: 種族データ辞書（Dictionary）]
# }
static func create_species_template(species_id: String, display_name: String) -> Dictionary:
	return {
		"schema_version": 1,
		"id": species_id.strip_edges(),
		"display_name": display_name.strip_edges(),
		"description": "",
		"family": "",
		"appearance":
		{
			"type": "color",
			"value": "#888888",
			"symbol": species_id.strip_edges().left(1).to_upper(),
		},
		"base_stats":
		{
			"hp": 10,
			"mp": 5,
			"atk": 5,
			"def": 5,
			"spd": 5,
		},
		"resistances": {},
		"status_resistances": {},
		"learnset": [],
		"battle_dialogues": [],
		"ai_profile": "normal",
		"experience_curve": "normal",
		"recruit":
		{
			"scoutable": true,
			"boss": false,
		},
		"defeat_message": null,
	}


# {
#   責務: [validate_species_id: 種族IDがファイルパスとして安全で非空か検証します]
#   処理: [1: 空文字・空白含有・区切り文字・親参照を含むIDを拒否します]
#   引数: [species_id: 検証対象の種族ID（String）]
#   戻り値: [result: 正常時は空文字、異常時はエラー文（String）]
# }
static func validate_species_id(species_id: String) -> String:
	var trimmed := species_id.strip_edges()
	if trimmed.is_empty():
		return "種族IDは空にできません。"
	if trimmed.contains("/") or trimmed.contains("\\") or trimmed.contains(".."):
		return "種族IDにパス区切り文字や '..' は使用できません。"
	if trimmed.contains(" ") or trimmed.contains("\t"):
		return "種族IDに空白文字は使用できません。"
	return ""


# {
#   責務: [validate_species: 種族データ辞書の必須キーと編集対象フィールドの型を検証します]
#   処理: [
#     1: id・display_nameが非空文字列であることを検証します
#     2: base_stats・resistances・status_resistances・learnset・battle_dialoguesが存在する場合は型整合を確認します
#   ]
#   引数: [data: 検証対象の種族データ（Variant）]
#   戻り値: [result: ok・errorsを持つ辞書（Dictionary）]
# }
static func validate_species(data: Variant) -> Dictionary:
	var errors: Array[String] = []
	if not (data is Dictionary):
		return {"ok": false, "errors": ["種族データはDictionaryである必要があります。"]}
	var dict: Dictionary = data
	var id_val: Variant = dict.get("id", "")
	if not (id_val is String):
		errors.append("必須キー 'id' は文字列である必要があります。")
	else:
		var id_err := validate_species_id(String(id_val))
		if not id_err.is_empty():
			errors.append(id_err)
	var name_val: Variant = dict.get("display_name", "")
	if not (name_val is String) or String(name_val).strip_edges().is_empty():
		errors.append("必須キー 'display_name' は非空文字列である必要があります。")
	if dict.has("base_stats") and dict["base_stats"] != null:
		if not (dict["base_stats"] is Dictionary):
			errors.append("'base_stats' はオブジェクト（Dictionary）である必要があります。")
		else:
			var stats: Dictionary = dict["base_stats"]
			for stat_key in stats.keys():
				var stat_val: Variant = stats[stat_key]
				if not (stat_val is int or stat_val is float) or is_nan(float(stat_val)) or is_inf(float(stat_val)):
					errors.append("'base_stats.%s' は有限の数値である必要があります。" % str(stat_key))
	if dict.has("resistances") and dict["resistances"] != null:
		if not (dict["resistances"] is Dictionary):
			errors.append("'resistances' はオブジェクト（Dictionary）である必要があります。")
		else:
			var res_map: Dictionary = dict["resistances"]
			for k in res_map.keys():
				if not (res_map[k] is String) or String(res_map[k]).strip_edges().is_empty():
					errors.append("'resistances.%s' は非空文字列である必要があります。" % str(k))
	if dict.has("status_resistances") and dict["status_resistances"] != null:
		if not (dict["status_resistances"] is Dictionary):
			errors.append("'status_resistances' はオブジェクト（Dictionary）である必要があります。")
		else:
			var sres_map: Dictionary = dict["status_resistances"]
			for k in sres_map.keys():
				if not (sres_map[k] is String) or String(sres_map[k]).strip_edges().is_empty():
					errors.append("'status_resistances.%s' は非空文字列である必要があります。" % str(k))
	if dict.has("learnset") and dict["learnset"] != null and not (dict["learnset"] is Array):
		errors.append("'learnset' は配列（Array）である必要があります。")
	if dict.has("battle_dialogues") and dict["battle_dialogues"] != null and not (dict["battle_dialogues"] is Array):
		errors.append("'battle_dialogues' は配列（Array）である必要があります。")
	return {"ok": errors.is_empty(), "errors": errors}


# {
#   責務: [save_species: 種族データを検証したうえで既存破損JSONを上書き拒否しつつアトミック保存します]
#   処理: [
#     1: validate_speciesで入力辞書を検証します
#     2: 既存ファイルがある場合、破損JSONなら上書き拒否します
#     3: 既存の未知キーが渡された辞書に無い場合は安全に補完保持し、DataCatalogEditor.save_file_textで保存します
#   ]
#   引数: [
#     data: 保存する種族データ辞書（Dictionary）
#     content_root: コンテンツルートの上書き指定（String）
#     allow_overwrite: 既存ファイルの上書きを許可するか（bool）
#   ]
#   戻り値: [result: ok・errors・written_path・formatted_textを持つ辞書（Dictionary）]
# }
static func save_species(data: Dictionary, content_root: String = "", allow_overwrite: bool = true) -> Dictionary:
	var validation := validate_species(data)
	if not bool(validation.get("ok", false)):
		return {
			"ok": false,
			"errors": validation.get("errors", []),
			"written_path": "",
			"formatted_text": "",
		}
	var species_id := String(data["id"]).strip_edges()
	var target := resolve_species_path(species_id, content_root)
	var merged := data.duplicate(true)
	if FileAccess.file_exists(target):
		if not allow_overwrite:
			return {
				"ok": false,
				"errors": ["同名の種族が既に存在します: %s" % species_id],
				"written_path": "",
				"formatted_text": "",
			}
		var existing := load_species(species_id, content_root)
		if not bool(existing.get("ok", false)):
			return {
				"ok": false,
				"errors": ["既存のspecies.jsonが破損しているため上書きを拒否しました: %s" % String(existing.get("error", ""))],
				"written_path": "",
				"formatted_text": "",
			}
		var existing_data: Dictionary = existing.get("data", {})
		for existing_key in existing_data.keys():
			if not merged.has(existing_key):
				merged[existing_key] = existing_data[existing_key]
	var rel_path := "%s/species.json" % species_id
	var raw_text := JSON.stringify(merged)
	return DataCatalogEditor.save_file_text("species", target, raw_text, rel_path)


# {
#   責務: [create_and_save_species: 新規種族テンプレートを作成して上書き禁止で保存します]
#   処理: [
#     1: create_species_templateで初期辞書を構築します
#     2: allow_overwrite=falseでsave_speciesを実行します
#   ]
#   引数: [
#     species_id: 新規種族ID（String）
#     display_name: 表示名（String）
#     content_root: コンテンツルートの上書き指定（String）
#   ]
#   戻り値: [result: save_speciesの結果辞書（Dictionary）]
# }
static func create_and_save_species(species_id: String, display_name: String, content_root: String = "") -> Dictionary:
	var template := create_species_template(species_id, display_name)
	return save_species(template, content_root, false)
