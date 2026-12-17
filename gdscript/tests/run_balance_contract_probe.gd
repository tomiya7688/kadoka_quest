# {
#   責務: [run_balance_contract_probe: 専用要求JSONの各ケースをbalance_analysis_contract.gdで計算し、結果をBase64のJSONとして出します]
#   フィールド: []
# }
extends SceneTree

const Contract = preload("res://engine/balance_analysis_contract.gd")


# {
#   責務: [_initialize: 要求JSONの丸め・信頼度・耐性・順位・提案のケースを計算し、観測結果を標準出力へ出します]
#   処理: [1: roundsなどの配列を順に計算し、Python版と比較できる形でまとめて出力します]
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
	var result := {"rounds": [], "confidence": [], "resistance": [], "candidate": [], "settings": []}
	for item: Array in payload.get("rounds", []):
		result["rounds"].append(Contract.py_round(float(item[0]), int(item[1])))
	for item: Array in payload.get("confidence", []):
		result["confidence"].append(Contract.confidence(int(item[0]), float(item[1])))
	for definition: Dictionary in payload.get("resistance", []):
		result["resistance"].append(Contract.resistance_score(definition))
	for item: Array in payload.get("candidate", []):
		result["candidate"].append(Contract.resistance_candidate(float(item[0]), int(item[1]), str(item[2])))
	for item: Array in payload.get("settings", []):
		# JSONの数値は実数で届くため、実行入口と同じ整数へ変換して検証します。
		var levels: Array = []
		for level: Variant in item[0]:
			levels.append(int(level))
		var checked := Contract.validate_settings(levels, int(item[1]), int(item[2]))
		result["settings"].append(checked["ok"])
	if payload.has("scores"):
		var scores: Dictionary = payload["scores"]
		var ids: Array = scores.keys()
		ids.sort()
		var rows := Contract.rankings(ids, scores)
		result["rankings"] = rows
		result["recommendations"] = Contract.recommendations(rows, payload["definitions"], payload["anchor_stats"])
	print("KADOKA_BALANCE_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result, "", false)))
	quit(0)
