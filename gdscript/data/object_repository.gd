# {
#   責務: [object_repository: data/objects/objects.json を読み、置物の定義を検査します。読めない・不正なら理由を残し、例外にしません]
#   フィールド: [
#     root: data/を含むプロジェクトの基準ディレクトリ（String）
#     errors: 直近の読込で使えなかった理由の一覧。問題が無ければ空（PackedStringArray）
#   ]
# }
# 設計書: docs/GDScript置物設計.md
extends RefCounted

const JsonDocuments = preload("res://data/json_documents.gd")
const OBJECTS_PATH := "data/objects/objects.json"
const SCHEMA_VERSION := 1
const MAX_CELLS := 8
var root: String
var errors: PackedStringArray = []


# {
#   責務: [_init: 基準ディレクトリを保持します]
#   処理: [1: 指定のディレクトリを簡約化して保持します。ファイルは読みません]
#   引数: [content_root: data/を含むプロジェクトのディレクトリ（String）]
#   戻り値: [result: なし（void）]
# }
func _init(content_root: String) -> void:
	root = content_root.simplify_path()


# {
#   責務: [load_definitions: objects.jsonを読み、使える定義だけを置物IDをキーにした辞書で返します]
#   処理: [
#     1: 前回の理由を消します
#     2: JSONを読みます。失敗したら理由を残して空を返します
#     3: build で検査し、使えない定義の理由を errors へ残します
#   ]
#   引数: []
#   戻り値: [result: 置物IDをキーに、name・width・height・image_pathを持つ辞書（Dictionary）]
# }
func load_definitions() -> Dictionary:
	errors = PackedStringArray()
	# 読めない時は共通の読込の文（セーブ向け）でなく、置物の定義と分かる理由を残します。
	var read: Dictionary = JsonDocuments.read_object(root.path_join(OBJECTS_PATH))
	if not read["ok"]:
		errors.append("置物の定義を読めません: " + OBJECTS_PATH)
		return {}
	var built := build(read["value"])
	errors = built["errors"]
	return built["definitions"]


# {
#   責務: [build: 読込済みの定義の文書を検査します。不正な定義はその1件だけを捨てます]
#   処理: [
#     1: schema_versionが1で、objectsがDictionaryであることを確認します。違えば全体を捨てます
#     2: 各定義の name・width・height（1〜8の整数）・image_path を確認します
#     3: 通った定義は width・height を整数にして返します
#   ]
#   引数: [document: 読込済みの文書（Variant）]
#   戻り値: [result: definitions（Dictionary）とerrors（PackedStringArray）を持つ辞書（Dictionary）]
# }
static func build(document: Variant) -> Dictionary:
	# 文書の形が違う時は中身を信用できないため、全体を捨てます。
	var definitions := {}
	var problems := PackedStringArray()
	var invalid := {"definitions": definitions, "errors": problems}
	if not document is Dictionary:
		problems.append("置物の定義が不正です: " + OBJECTS_PATH)
		return invalid
	var version: Variant = document.get("schema_version")
	var objects: Variant = document.get("objects")
	if not (version is int or version is float) or float(version) != SCHEMA_VERSION or not objects is Dictionary:
		problems.append("置物の定義が不正です: " + OBJECTS_PATH)
		return invalid
	# 定義は互いに独立なので、不正な1件だけを捨てて残りの置物は表示します。
	for key: Variant in objects:
		var entry: Variant = objects[key]
		if (
			not key is String
			or key.is_empty()
			or not entry is Dictionary
			or not entry.get("name") is String
			or not _is_size(entry.get("width"))
			or not _is_size(entry.get("height"))
			or not _is_safe_path(entry.get("image_path"))
		):
			problems.append("置物の定義が不正です: " + str(key))
			continue
		# JSONの数値は小数で読まれるため、大きさは整数にそろえて渡します。
		definitions[key] = {
			"name": entry["name"],
			"width": int(entry["width"]),
			"height": int(entry["height"]),
			"image_path": entry["image_path"],
		}
	return {"definitions": definitions, "errors": problems}


# {
#   責務: [_is_size: 置物の幅・高さとして使える1〜8の整数かを調べます]
#   処理: [1: 数値で、小数部が無く、範囲内であることを確認します]
#   引数: [value: 値（Variant）]
#   戻り値: [result: 使えるならtrue（bool）]
# }
static func _is_size(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return number == floorf(number) and number >= 1.0 and number <= MAX_CELLS


# {
#   責務: [_is_safe_path: assets/からの相対パスとして安全かを調べます]
#   処理: [1: 空でない文字列で、絶対パスでなく、「..」の区切りを含まないことを確認します]
#   引数: [value: 値（Variant）]
#   戻り値: [result: 安全ならtrue（bool）]
# }
static func _is_safe_path(value: Variant) -> bool:
	if not value is String or value.is_empty():
		return false
	var path: String = value.replace("\\", "/")
	return not path.is_absolute_path() and not path.begins_with("/") and not ".." in path.split("/")
