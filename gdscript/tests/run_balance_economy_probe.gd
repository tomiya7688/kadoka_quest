# {
#   責務: [run_balance_economy_probe: 専用要求JSONの店・果物・ドロップ表・勝敗集計をbalance_economy.gdで計算し、結果をBase64のJSONとして出します]
#   フィールド: []
# }
extends SceneTree

const Economy = preload("res://engine/balance_economy.gd")
const DropTable = preload("res://engine/drop_table.gd")


# {
#   責務: [_initialize: 要求JSONの店の最安・売値の最高、果物の検査、回復の最安、収支の行を計算し、観測結果を標準出力へ出します]
#   処理: [
#     1: 店と果物を検査し、失敗時は理由をそのまま結果に入れます
#     2: 要求の回復候補ごとに最安の果物と費用を求めます
#     3: 勝敗の集計から、ドロップ表を経由して収支の行を求めます
#   ]
#   引数: []
#   戻り値: [result: なし（void）。要求が読めない時は非ゼロで終了します]
# }
func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1:
		quit(2)
		return
	var payload: Variant = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	if not payload is Dictionary:
		quit(2)
		return
	var prices: Dictionary = Economy.prices(payload.get("shops", {}))
	var fruits: Dictionary = Economy.fruits(payload.get("fruits", {}))
	var result := {"prices": prices, "fruits": fruits, "cheapest": [], "rows": []}
	var items: Dictionary = fruits.get("items", {})
	if fruits["ok"]:
		for item: Array in payload.get("cheapest", []):
			result["cheapest"].append(Economy.cheapest_recovery(str(item[0]), float(item[1]), items, item[2]))
	if prices["ok"] and fruits["ok"] and payload.has("outcomes"):
		var outcomes := {}
		for item: Array in payload["outcomes"]:
			Economy.add_outcome(outcomes, int(item[0]), str(item[1]), str(item[2]), float(item[3]))
		var drops := Economy.drop_summary(DropTable.parse(payload.get("drops", {})), prices["sell"])
		var levels: Array = []
		for level: Variant in payload.get("levels", []):
			levels.append(int(level))
		result["rows"] = Economy.economy_rows(levels, payload.get("species", []), outcomes, prices, drops, items)
	print("KADOKA_BALANCE_ECONOMY_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result, "", false)))
	quit(0)
