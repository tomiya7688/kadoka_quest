# {
#   責務: [run_hidden_enemy_probe: 隠れ敵の出現候補・出現抽選・フィールドAI抽選の契約を、要求JSONのとおりに実行します]
#   フィールド: []
# }
extends SceneTree

const Contract = preload("res://engine/hidden_enemy_contract.gd")
const Place = preload("res://engine/hidden_enemy_place.gd")


# {
#   責務: [_initialize: 要求ファイルの操作を順に実行し、結果を一行で出力します]
#   処理: [1: 要求を読み、操作ごとの結果を集めてbase64のJSONで出力して終了します]
#   引数: []
#   戻り値: [result: なし（void）。要求が読めない時は非ゼロで終了します]
# }
func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1:
		quit(2)
		return
	var request: Variant = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	if not request is Dictionary:
		quit(2)
		return
	var results: Array = []
	for action: Dictionary in request.get("actions", []):
		match str(action["kind"]):
			"options":
				var species: Array = []
				for entry: Dictionary in Contract.spawn_options(action["world"], action.get("flags", {})):
					species.append(str(entry.get("species_id", "")))
				results.append(species)
			"tiles":
				results.append(Contract.spawn_tiles(action["world"], action["blocks"], action["player"]))
			"population":
				results.append(Contract.population_limit(action["world"]))
			"draw":
				results.append(Contract.draw_spawn(action["options"], action["rate"], action.get("rolls", {})))
			"ai":
				results.append(Contract.choose_field_ai(action["sources"], float(action.get("roll", 0.0))))
			"ai_weights":
				results.append(Contract.field_ai_weights(action["source"]))
			"place":
				results.append(
					Place.place(
						action["world"],
						action.get("flags", {}),
						action["tiles"],
						int(action.get("now", 0)),
						int(action.get("interval", 950)),
						action.get("slot_rolls", []),
						action.get("ai_rolls", []),
						action.get("species_ai_weights", {})
					)
				)
			_:
				results.append("unknown_action")
	print("KADOKA_HIDDEN_ENEMY_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)
