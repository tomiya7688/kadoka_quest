# {
#   責務: [run_command_obedience_probe: 専用要求JSONの各ケースを CommandObedienceContract で解決し、結果をBase64のJSONとして出します]
#   フィールド: []
# }
extends SceneTree

const Contract = preload("res://engine/command_obedience_contract.gd")


# {
#   責務: [_initialize: 要求JSONの全ケースを解決し、観測結果を標準出力へ出します]
#   処理: [1: cases配列を順に解決し、結果配列をBase64 JSONで標準出力へ書き出します]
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
	var results: Array = []
	for item: Dictionary in payload.get("cases", []):
		results.append(Contract.resolve(item))
	print("KADOKA_COMMAND_OBEDIENCE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"results": results})))
	quit(0)
