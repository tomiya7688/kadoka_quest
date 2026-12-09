# {
#   責務: [run_end_turn_status_probe: 専用要求JSONで終了時状態ダメージの純粋予測とSession適用を実Godotで観測します]
#   フィールド: []
# }
extends SceneTree

const Contract = preload("res://engine/status_end_turn_contract.gd")
const Session = preload("res://engine/battle_session.gd")


# {
#   責務: [_initialize: コマンドラインの専用JSONから各ケースを実行し、観測結果をBase64のJSONとして標準出力へ出します]
#   処理: [1: 専用要求JSONを読み、quote/sessionの各ケースを独立に実行します]
#   引数: []
#   戻り値: [result: なし（void）。要求形式の失敗時は非ゼロで終了します]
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
	for request: Dictionary in payload.get("cases", []):
		results.append(_quote(request) if request["op"] == "quote" else _session(request))
	print(
		"KADOKA_END_TURN_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"results": results}))
	)
	quit(0)


# {
#   責務: [_quote: 純粋予測の結果と入力保持を記録します]
#   処理: [1: 予測を呼び、入力が変化しないことと返却値の独立性を確認します]
#   引数: [request: 予測要求requestを持つケース（Dictionary）]
#   戻り値: [result: 予測結果、入力保持、返却値編集後の再予測一致（Dictionary）]
# }
func _quote(request: Dictionary) -> Dictionary:
	var before := JSON.stringify(request)
	var result: Dictionary = Contract.quote_end_turn(request["request"].duplicate(true))
	var original := result.duplicate(true)
	if result.get("entries") is Array:
		result["entries"].clear()
		result["total"] = -999
	return {
		"result": original,
		"input_preserved": before == JSON.stringify(request),
		"independent": original == Contract.quote_end_turn(request["request"].duplicate(true))
	}


# {
#   責務: [_session: 専用開始したSessionを一ラウンド終了まで進め、終了時ダメージの適用・拒否・再送を記録します]
#   処理: [
#     1: 全員の状態を明示して開始し、操作列のend_turn/round/damage/fleeを順に実行します
#     2: 各操作後のHPと状態を原本として記録します
#   ]
#   引数: [request: allies/enemies/statuses/order/legacyとstepsを持つケース（Dictionary）]
#   戻り値: [result: 各操作の結果と最終数値・状態（Dictionary）]
# }
func _session(request: Dictionary) -> Dictionary:
	var session := Session.new()
	var started: Dictionary
	if request.get("legacy", false):
		started = session.start(request["allies"], request["enemies"])
	else:
		started = session.start_with_statuses(
			request["allies"], request["enemies"], request["statuses"]
		)
	session.begin_round(request["order"])
	var steps: Array = []
	for step: Dictionary in request["steps"]:
		var value: Dictionary
		match step["kind"]:
			"round":
				# 全員の行動を取得・完了し、ラウンドを終端へ進めます。
				var guard := 0
				while session.snapshot()["phase"] == "round_active" and guard < 20:
					var ticket: Dictionary = session.next_actor().get("pending", {}).get(
						"ticket", {}
					)
					if ticket.is_empty():
						break
					session.claim(ticket)
					session.finish(ticket)
					guard += 1
				value = {"ok": true}
			"end_turn":
				value = session.apply_end_turn_status(step["target"])
			"damage":
				value = session.take_damage(step["target"], step["amount"])
			"flee":
				value = session.flee(step["target"])
			"begin":
				value = session.begin_round(step.get("order", request["order"]))
			_:
				value = {"ok": false, "reason": "unknown_probe_step"}
		steps.append({"result": value.duplicate(true), "numeric": session.snapshot()})
	return {"started": started, "steps": steps, "statuses": session.statuses()}
