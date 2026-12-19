# {
#   責務: [run_map_item_event_probe: give_itemの追加・不正拒否を実Godotで検証します]
#   フィールド: []
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
const MapItemEvent = preload("res://application/map_item_event.gd")
const Catalog = preload("res://engine/fruit_catalog.gd")


# {
#   責務: [FailingInventory: 保存だけが必ず失敗する所持品です。保存失敗時に入手も取得済み記録も残らないことの検証に使います]
#   フィールド: []
# }
class FailingInventory:
	extends Inventory

	# {
	#   責務: [save_document: 保存を行わず、常に保存失敗を返します]
	#   処理: [1: 渡された文書を書かず、write_failedを返します]
	#   引数: [
	#     _document: 保存しようとした文書（Dictionary）
	#     _expected_digest: 読込時のdigest（String）
	#   ]
	#   戻り値: [result: okがfalseのwrite_failed（Dictionary）]
	# }
	func save_document(_document: Dictionary, _expected_digest: String) -> Dictionary:
		return {"ok": false, "error": "write_failed", "message": "保存できません（テスト用）"}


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
			"give_once":
				# 同じclaim_keyで繰り返し呼べるよう、毎回Inventoryを作り直さず同じ所持品を使います。
				results.append(MapItemEvent.apply(action["spec"], inventory, known, action["claim_key"]))
			"give_once_save_fails":
				var failing := FailingInventory.new(SaveStore.new(request["save_root"]), request["name"])
				results.append(MapItemEvent.apply(action["spec"], failing, known, action["claim_key"]))
			"give_raw":
				# JSONでは表せない値（文字列の数量など）も渡せるよう、そのままの値で呼びます。
				results.append(
					MapItemEvent.apply({"item_id": action["item_id"], "quantity": action["quantity"]}, inventory, known)
				)
			"load":
				results.append(inventory.load_items())
	print("KADOKA_MAP_ITEM_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)
