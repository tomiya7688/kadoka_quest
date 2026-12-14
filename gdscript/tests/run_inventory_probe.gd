# {
#   責務: [run_inventory_probe: テストが渡す専用の保存先で、所持品の読込・入手・消費を実Godotで順に実行します]
#   フィールド: []
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")


# {
#   責務: [_initialize: 要求ファイルの操作を順に実行し、結果を一行で出力します]
#   処理: [1: 要求を読み、操作ごとの結果を集めてbase64のJSONで出力して終了します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	# 要求ファイルは専用の保存先とセーブ名を指定するため、実際のセーブには触れません。
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var inventory = Inventory.new(SaveStore.new(request["save_root"]), request["name"])
	# 操作の結果は順番どおりに集め、テスト側で操作ごとに照合できるようにします。
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match action["kind"]:
			"load":
				results.append(inventory.load_items())
			"gain":
				results.append(inventory.gain(action["item_id"], action.get("amount", 1)))
			"consume":
				results.append(inventory.consume(action["item_id"], action.get("amount", 1)))
			"stale_write":
				results.append(inventory.save_document({"schema_version": 1, "items": {}}, "wrong-digest"))
	print("KADOKA_INVENTORY_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)
