# {
#   責務: [run_event_request_probe: 頼みごとの検査・計算・保存・目印を実Godotで順に確かめ、結果を1行のbase64で出力します]
#   フィールド: []
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
const RequestContract = preload("res://engine/request_contract.gd")
const FieldMarker = preload("res://engine/field_marker.gd")
const ItemNameRepository = preload("res://data/item_name_repository.gd")


# {
#   責務: [FailingInventory: 保存だけが必ず失敗する所持品です。書込み失敗時に道具も報酬も記録も残らないことの検証に使います]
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
#   責務: [_initialize: 要求ファイルの検査・操作を順に実行し、結果を1行で出力して終了します]
#   処理: [
#     1: 要求を読み、道具の名前一覧（実データ）を作ります
#     2: parse_casesの各定義をparseし、結果を名前ごとに集めます
#     3: actionsを順に実行し、結果を並べます
#     4: 全体をJSONにしてbase64で1行出力します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	# 道具の既知IDは、ゲームと同じ果物とカゴ等の道具定義から作ります。
	var known: Dictionary = ItemNameRepository.load_names(request["repo_root"])
	var results := {"parse": {}, "actions": []}
	for case: Dictionary in request.get("parse_cases", []):
		results["parse"][case["name"]] = RequestContract.parse(case["event"], known)
	var inventory = Inventory.new(SaveStore.new(request["save_root"]), request["name"])
	var failing = FailingInventory.new(SaveStore.new(request["save_root"]), request["name"])
	for action: Dictionary in request.get("actions", []):
		results["actions"].append(_run(action, known, inventory, failing))
	print("KADOKA_EVENT_REQUEST_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)


# {
#   責務: [_run: 1件の操作を種類ごとに実行し、結果を返します]
#   処理: [
#     1: 頼みごとの定義を検査し、失敗なら理由をそのまま返します
#     2: kindごとに、足りているかの判定・完了・純粋な計算・目印の判定のいずれかを実行します
#     3: 純粋な計算では、入力の文書が変わっていないかも一緒に返します
#   ]
#   引数: [
#     action: 操作の内容（Dictionary）
#     known: 既知の道具IDをキーに持つ辞書（Dictionary）
#     inventory: 保存先に書く所持品（Inventory）
#     failing: 保存だけ失敗する所持品（FailingInventory）
#   ]
#   戻り値: [result: 操作ごとの結果（Dictionary）]
# }
func _run(action: Dictionary, known: Dictionary, inventory, failing) -> Dictionary:
	match action["kind"]:
		"progress":
			var loaded: Dictionary = inventory.load_items()
			if not loaded["ok"]:
				return loaded
			var parsed: Dictionary = RequestContract.parse(action["event"], known)
			if not parsed["ok"]:
				return parsed
			return {
				"ok": true,
				"rows": RequestContract.progress(loaded["document"], parsed["needs"]),
				"satisfied": RequestContract.satisfied(loaded["document"], parsed["needs"])
			}
		"complete":
			var parsed_c: Dictionary = RequestContract.parse(action["event"], known)
			if not parsed_c["ok"]:
				return parsed_c
			return inventory.complete_request(parsed_c, action["claim_key"])
		"complete_failing":
			var parsed_f: Dictionary = RequestContract.parse(action["event"], known)
			if not parsed_f["ok"]:
				return parsed_f
			return failing.complete_request(parsed_f, action["claim_key"])
		"pure_complete":
			# 純粋な計算が入力の文書を変えないことを、呼出し前後のJSONで比べます。
			var document: Dictionary = action["document"]
			var before := JSON.stringify(document)
			var parsed_p: Dictionary = RequestContract.parse(action["event"], known)
			if not parsed_p["ok"]:
				return parsed_p
			var result: Dictionary = RequestContract.complete(document, parsed_p, action["claim_key"])
			return {"result": result, "unchanged": JSON.stringify(document) == before}
		"marker":
			var loaded_m: Dictionary = inventory.load_items()
			if not loaded_m["ok"]:
				return loaded_m
			var claimed: Dictionary = loaded_m["document"].get("claimed_events", {})
			var names := {}
			for name: String in action["names"]:
				names[name] = true
			var world := {"id": action["map_id"], "width": 48, "height": 32, "events": action["events"]}
			return {"markers": FieldMarker.markers(world, names, claimed)}
	return {"ok": false, "error": "unknown_kind", "message": "未知の操作です。"}
