# {
#   責務: [item_name_repository: 果物・道具・装備の表示名を、道具IDごとに読み込むデータ層の部品です。画面は読込元のファイルを知らず、返された辞書だけを使います]
#   フィールド: [
#     TOOLS_PATH: 道具定義のパス（data/items/を含むルートからの相対パス、String）
#     EQUIPMENT_PATH: 装備定義のパス（ルートからの相対パス、String）
#   ]
# }
# 設計書: docs/GDScript店設計.md
extends RefCounted

const FruitCatalog = preload("res://engine/fruit_catalog.gd")
const TOOLS_PATH := "data/items/tools.json"
const EQUIPMENT_PATH := "data/equipment/equipment.json"


# {
#   責務: [load_names: 果物・道具・装備の表示名を道具IDごとに読みます]
#   処理: [
#     1: fruits.jsonを読み、果物の名前を入れます。読めなければ無視します
#     2: tools.jsonを読み、道具の名前を入れます。読めなければ無視します
#     3: equipment.jsonを読み、装備のdisplay_nameを入れます。読めなければ無視します
#   ]
#   引数: [root: data/items/を含むコンテンツのルート（String）]
#   戻り値: [result: 道具IDから表示名への辞書（Dictionary）。読めない定義があれば、そのIDは入らず、呼び出し側はIDをそのまま表示します]
# }
static func load_names(root: String) -> Dictionary:
	var names := {}
	# 果物は検査済みの定義だけを使います。検査に失敗したファイルは丸ごと無視します。
	var fruits: Dictionary = FruitCatalog.load_file(root.path_join(FruitCatalog.FRUITS_PATH))
	if fruits.get("ok", false):
		for id: String in fruits["items"]:
			names[id] = fruits["items"][id]["name"]
	# 道具は名前の文字列を持つ定義だけを入れます。壊れた行は1行ずつ無視します。
	var tools: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join(TOOLS_PATH)))
	if tools is Dictionary and tools.get("items") is Dictionary:
		for id: Variant in tools["items"]:
			var entry: Variant = tools["items"][id]
			if id is String and entry is Dictionary and entry.get("name") is String:
				names[id] = entry["name"]
	var equipment: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join(EQUIPMENT_PATH)))
	if equipment is Dictionary and equipment.get("equipment") is Array:
		for entry: Variant in equipment["equipment"]:
			if entry is Dictionary and entry.get("id") is String and entry.get("display_name") is String:
				names[entry["id"]] = entry["display_name"]
	return names
