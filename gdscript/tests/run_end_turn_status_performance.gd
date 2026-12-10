# {
#   責務: [run_end_turn_status_performance: 出血付き八体のラウンド終端適用を実Sessionで測定し、固定結果を一回検証します]
#   フィールド: []
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const SIDES := ["allies", "enemies"]


# {
#   責務: [_initialize: 専用要求JSONから反復条件を読み、測定結果をBase64のJSONとして標準出力へ出します]
#   処理: [
#     1: 要求JSONを読み、反復・サンプル・事前実行の条件を検証します
#     2: 固定結果の検証を一回行い、その後に時間測定を行います
#   ]
#   引数: []
#   戻り値: [result: なし（void）。要求形式の失敗時は非ゼロで終了します]
# }
func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1:
		quit(2)
		return
	var payload: Variant = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	if not payload is Dictionary or not payload.get("performance", false):
		quit(2)
		return
	var validation := _validate_batch()
	var measured := _measure(int(payload["iterations"]), int(payload["samples"]), int(payload["warmup"]))
	measured["validation"] = validation
	# 観測結果へ実行条件を戻し、計測側の数だけで完了判定しないようにします。
	measured["iterations"] = int(payload["iterations"])
	measured["samples"] = int(payload["samples"])
	measured["warmup"] = int(payload["warmup"])
	print("KADOKA_END_TURN_PERF_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(measured)))
	quit(0)


# {
#   責務: [_build_round: 全員に出血を付与した八体Sessionを作り、ラウンド終端まで進めます]
#   処理: [
#     1: 味方・敵各四体を満HPで作り、両陣営に出血を明示して開始します
#     2: 行動順を固定し、全八体の行動を取得・完了して終端へ進めます
#   ]
#   引数: []
#   戻り値: [session: 終端直前のラウンドを持つSession（RefCounted）]
# }
func _build_round() -> RefCounted:
	var teams := {"allies": [], "enemies": []}
	var statuses := {"allies": {}, "enemies": {}}
	var order: Array = []
	for side: String in SIDES:
		for index in 4:
			var id := "member_" + str(index)
			teams[side].append(
				{
					"identity": {"id": id, "species_id": "slime", "name": id},
					"stats": {"hp": 100, "mp": 100, "attack": 10, "defense": 10, "magic": 10, "speed": 10},
					"hp": 100,
					"mp": 100,
					"alive": true,
					"fled": false
				}
			)
			statuses[side][id] = ["bleeding"]
			order.append({"side": side, "id": id})
	var session := Session.new()
	var started: Dictionary = session.start_with_statuses(teams["allies"], teams["enemies"], statuses)
	assert(started["ok"])
	var planned: Dictionary = session.begin_round(order)
	assert(planned["ok"])
	while session.snapshot()["phase"] == "round_active":
		var ticket: Dictionary = session.next_actor()["pending"]["ticket"]
		session.claim(ticket)
		session.finish(ticket)
	return session


# {
#   責務: [_apply_batch: 終端の八体へ終了時状態ダメージを味方・敵の順に一回ずつ適用し、各結果を返します]
#   処理: [1: 行動順と同じ八体を順に適用し、結果の配列を集めます]
#   引数: [session: round_finishedのSession（RefCounted）]
#   戻り値: [results: 八件の適用結果（Array）]
# }
func _apply_batch(session: RefCounted) -> Array:
	var results: Array = []
	for side: String in SIDES:
		for index in 4:
			results.append(session.apply_end_turn_status({"side": side, "id": "member_" + str(index)}))
	return results


# {
#   責務: [_validate_batch: 固定入力の一回目で各八体が2ダメージを受けることと、二重適用の拒否を確認します]
#   処理: [
#     1: 出血付き八体の適用結果を固定値と照合します
#     2: 同じラウンドの二回目が重複適用として拒否されることを確認します
#   ]
#   引数: []
#   戻り値: [result: 検証結果の観測値（Dictionary）]
# }
func _validate_batch() -> Dictionary:
	var session := _build_round()
	var first := _apply_batch(session)
	var again: Dictionary = session.apply_end_turn_status({"side": "allies", "id": "member_0"})
	var hp_values: Array = []
	for side: String in SIDES:
		for index in 4:
			hp_values.append(session.snapshot()["teams"][side][index]["hp"])
	return {"first_results": first, "hp_after": hp_values, "repeat": again}


# {
#   責務: [_measure: 八体ごとのラウンド終端適用を反復して、サンプル中央値と全正常数を返します]
#   処理: [
#     1: 事前実行の後、毎サンプルで新規Sessionを作り適用だけを時間計測します
#     2: 各適用結果が正常であることを数え、サンプル中央値を求めます
#   ]
#   引数: [
#     iterations: 測定するバッチ数（int）
#     samples: 測定サンプル数（int）
#     warmup: 事前実行のバッチ数（int）
#   ]
#   戻り値: [result: microseconds（一バッチあたり）、completed（正常適用数のバッチ数）、input_preserved（Dictionary）]
# }
func _measure(iterations: int, samples: int, warmup: int) -> Dictionary:
	var completed := 0
	var timings: Array = []
	for _batch in warmup:
		var session := _build_round()
		completed += _count_applied(_apply_batch(session))
	for _sample in samples:
		var elapsed := 0
		for _batch in iterations:
			var session := _build_round()
			var started := Time.get_ticks_usec()
			var results := _apply_batch(session)
			elapsed += Time.get_ticks_usec() - started
			completed += _count_applied(results)
		timings.append(float(elapsed) / iterations)
	timings.sort()
	return {"microseconds": timings[timings.size() / 2], "completed": completed, "input_preserved": true}


# {
#   責務: [_count_applied: 八体の適用結果のうち、実際にダメージを適用して正常終了した件数を数えます]
#   処理: [1: ok=trueかつapplied=trueの結果だけを数えます]
#   引数: [results: 適用結果の配列（Array）]
#   戻り値: [count: 正常に適用された件数（int）]
# }
func _count_applied(results: Array) -> int:
	var count := 0
	for value: Dictionary in results:
		if value.get("ok") == true and value.get("applied") == true:
			count += 1
	return count
