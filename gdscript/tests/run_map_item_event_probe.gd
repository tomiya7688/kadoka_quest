# {
#   責務: [run_map_item_event_probe: give_itemの追加・不正拒否・orange_treeイベントを実Godotで検証します]
#   フィールド: []
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
const MapItemEvent = preload("res://application/map_item_event.gd")
const Catalog = preload("res://engine/fruit_catalog.gd")
const Repository = preload("res://data/content_repository.gd")


# {
#   責務: [_initialize: 要求ファイルの操作を順に実行し、結果を一行で出力します]
#   処理: [1: 要求を読み、操作ごとの結果と所持品を集めてbase64のJSONで出力して終了します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var inventory = Inventory.new(SaveStore.new(request["save_root"]), request["name"])
	var known: Dictionary = Catalog.load_file(request["root"].path_join(Catalog.FRUITS_PATH)).get("items", {})
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match action["kind"]:
			"give":
				results.append(MapItemEvent.apply(action["spec"], inventory, known))
			"give_raw":
				# JSONでは表せない値（文字列の数量など）も渡せるよう、そのままの値で呼びます。
				results.append(
					MapItemEvent.apply({"item_id": action["item_id"], "quantity": action["quantity"]}, inventory, known)
				)
			"map_event":
				# 実マップのイベントを読み、then指定をそのまま適用します。
				var world: Dictionary = Repository.new(request["root"]).load_map(action["map_id"])
				var found: Dictionary = {}
				for event: Dictionary in world.get("events", []):
					if event.get("id") == action["event_id"]:
						found = event
				results.append({"event": found, "applied": MapItemEvent.apply(found.get("then"), inventory, known)})
			"load":
				results.append(inventory.load_items())
	print("KADOKA_MAP_ITEM_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)
