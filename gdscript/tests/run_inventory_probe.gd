# {
#   責務: [run_inventory_probe: テストが渡す専用の保存先で、所持品の読込・入手・消費・所持金を実Godotで順に実行します]
#   フィールド: []
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
const Contract = preload("res://engine/inventory_contract.gd")


# {
#   責務: [FailingInventory: 保存だけが必ず失敗する所持品です。書込み失敗時に道具も所持金も増えないことの検証に使います]
#   フィールド: []
# }
class FailingInventory:
	extends Inventory

	# {
	#   責務: [save_document: 必ず書込み失敗を返し、ファイルには何も書きません]
	#   処理: [1: 失敗の結果を返します]
	#   引数: [
	#     _document: 保存しようとした文書（Dictionary）
	#     _expected_digest: 読込時のdigest（String）
	#   ]
	#   戻り値: [result: okがfalseの結果（Dictionary）]
	# }
	func save_document(_document: Dictionary, _expected_digest: String) -> Dictionary:
		return {"ok": false, "error": "write_failed", "message": "書込みに失敗しました。"}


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
	var failing = FailingInventory.new(SaveStore.new(request["save_root"]), request["name"])
	# 操作の結果は順番どおりに集め、テスト側で操作ごとに照合できるようにします。
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match action["kind"]:
			"load":
				results.append(inventory.load_items())
			"gain":
				results.append(inventory.gain(action["item_id"], action.get("amount", 1)))
			"gain_once":
				results.append(inventory.gain_once(action["item_id"], action.get("amount", 1), action["claim_key"]))
			"consume":
				results.append(inventory.consume(action["item_id"], action.get("amount", 1)))
			"gain_rewards":
				results.append(inventory.gain_rewards(action["gains"], int(action.get("gold", 0))))
			"gain_rewards_failing":
				results.append(failing.gain_rewards(action["gains"], int(action.get("gold", 0))))
			"contract":
				results.append(_contract_checks())
			"stale_write":
				results.append(inventory.save_document({"schema_version": 1, "items": {}}, "wrong-digest"))
	print("KADOKA_INVENTORY_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)


# {
#   責務: [_contract_checks: 所持金の検査と計算の結果を、実Godotで1つの辞書にまとめます。ファイルは読み書きしません]
#   処理: [
#     1: 不正なgoldの値ごとに、validateの識別子を集めます
#     2: goldが無い文書の所持金、整数への正規化、上限での切り捨て、上限超えの保持、金額の不正を計算します
#   ]
#   引数: []
#   戻り値: [result: 検査結果の辞書（Dictionary）]
# }
func _contract_checks() -> Dictionary:
	var base := {"schema_version": 1, "items": {}}
	var errors := {}
	for value: Variant in [-1, 1.5, "5", null, true]:
		var document := base.duplicate(true)
		document["gold"] = value
		errors[str(value)] = Contract.validate(document).get("error", "")
	var plain: Dictionary = Contract.validate(base)["document"]
	var float_gold := base.duplicate(true)
	float_gold["gold"] = 7.0
	var normalized: Dictionary = Contract.validate(float_gold)["document"]
	var amount_errors: Array = []
	for amount: Variant in [0, 1.5, "3", null]:
		amount_errors.append(Contract.add_gold(base, amount).get("error", ""))
	var capped := {"schema_version": 1, "items": {}, "gold": 9999990}
	var over := {"schema_version": 1, "items": {}, "gold": 10000004}
	return {
		"errors": errors,
		"plain_has_gold": plain.has("gold"),
		"plain_gold": Contract.gold_of(plain),
		"gold_is_int": typeof(normalized["gold"]) == TYPE_INT,
		"added": Contract.add_gold(base, 30)["gold"],
		"input_unchanged": not base.has("gold"),
		"amount_errors": amount_errors,
		"capped": Contract.add_gold(capped, 100)["gold"],
		"over_kept": Contract.add_gold(over, 1)["gold"],
	}
