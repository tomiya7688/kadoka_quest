# {
#   責務: [run_speed_skill_probe: 専用要求JSONで速度強化スキル行動の実行・拒否・再試行・独立性を実Godotで観測します]
#   フィールド: []
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const SpeedAction = preload("res://engine/speed_skill_action.gd")
const Application = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
const Benchmark = preload("res://tests/speed_skill_action_benchmark.gd")


# {
#   責務: [_initialize: コマンドラインの専用JSONから各ケースを実行し、観測結果をBase64のJSONとして標準出力へ出します]
#   処理: [
#     1: 専用要求JSONをコマンドライン引数のパスから読みます
#     2: 各ケースを新規Sessionで実行し、performance指定では八体の実行計測へ委譲します
#   ]
#   引数: []
#   戻り値: [result: なし（void）。要求形式の失敗時は非ゼロで終了します]
# }
func _initialize() -> void:
	# 外部から指定した専用JSONだけを読み取り、ファイルへは書き込まない。
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1:
		quit(2)
		return
	var payload: Variant = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	if not payload is Dictionary:
		quit(2)
		return
	if payload.get("performance", false):
		print(
			(
				"KADOKA_SPEED_SKILL_RESULT="
				+ Marshalls.utf8_to_base64(JSON.stringify(Benchmark.new().measure(payload)))
			)
		)
		quit(0)
		return
	var results: Array = []
	for request: Dictionary in payload.get("cases", []):
		results.append(_case(request))
	print(
		(
			"KADOKA_SPEED_SKILL_RESULT="
			+ Marshalls.utf8_to_base64(JSON.stringify({"results": results}))
		)
	)
	quit(0)


# {
#   責務: [_case: 新規Sessionと行動処理を作り、明示操作列の結果・最終数値/速度と入力保持を記録します]
#   処理: [
#     1: 満資源で開始し、行動処理へ習得・定義を設定します
#     2: 操作ごとの結果を原本として保存し、返却値を編集しても所有状態が変わらないか確認します
#   ]
#   引数: [request: allies/enemies/skills/learned/multipliers/orderとstepsを持つ専用ケース（Dictionary）]
#   戻り値: [result: 開始・設定・各操作・最終状態と原本保持の観測（Dictionary）]
# }
func _case(request: Dictionary) -> Dictionary:
	var before := JSON.stringify(request)
	var input := request.duplicate(true)
	var joined: bool = input.get("joined", false)
	var session: RefCounted = (
		Application.new(Repository.new(input["project_root"])) if joined else Session.new()
	)
	var statuses := {"allies": {}, "enemies": {}}
	var started: Dictionary
	var configured := {"ok": true}
	var action: RefCounted = SpeedAction.new(session) if not joined else null
	if joined:
		# 保存個体レコードから状態付き開始し、Applicationが速度強化行動まで構築するかを観測します。
		for side in ["allies", "enemies"]:
			for record: Dictionary in input["records"][side]:
				statuses[side][record["monster"]["id"]] = []
		started = session.start_with_statuses(
			input["records"]["allies"],
			input["records"]["enemies"],
			input["order"],
			statuses,
			input.get("multipliers")
		)
		if input.get("legacy", false):
			session = Application.new(Repository.new(input["project_root"]))
			started = session.start(
				input["records"]["allies"], input["records"]["enemies"], input["order"]
			)
	else:
		for side in ["allies", "enemies"]:
			for member: Dictionary in input[side]:
				statuses[side][member["identity"]["id"]] = []
		started = session.start_with_statuses(
			input["allies"], input["enemies"], statuses, input.get("multipliers")
		)
		var teams := {}
		for side in ["allies", "enemies"]:
			teams[side] = []
			for member: Dictionary in input[side]:
				teams[side].append(
					{
						"snapshot": member,
						"skill_ids":
						input["learned"].get(side, {}).get(member["identity"]["id"], []),
						"equipment": {}
					}
				)
		configured = action.start(teams, input["skills"])
		if started["ok"] and configured["ok"]:
			session.begin_round(input["order"])
	var steps: Array = []
	var independent := true
	for step: Dictionary in input.get("steps", []):
		var value := _step(session, action, step, joined)
		var original := value.duplicate(true)
		var numeric: Dictionary = session.snapshot()
		var speeds: Dictionary = session.speeds()
		# 返却値を編集しても、Sessionの数値/速度が変わらないことを確認します。
		_mutate(value)
		independent = independent and numeric == session.snapshot() and speeds == session.speeds()
		steps.append({"result": original, "numeric": numeric, "speeds": speeds})
	return {
		"started": started,
		"configured": configured,
		"steps": steps,
		"independent": independent,
		"input_preserved": before == JSON.stringify(request)
	}


# {
#   責務: [_step: 一つの明示操作を実Sessionまたは行動処理へ渡します]
#   処理: [1: 現在提示中の予約を操作ごとに複製し、操作種別で委譲先を選びます]
#   引数: [
#     session: ケース専用のbattle_session（RefCounted）
#     action: 速度強化行動処理（RefCounted）
#     step: kind・skill_id・duration_roll等の専用操作（Dictionary）
#     joined: Application経由で実行するか（bool）
#   ]
#   戻り値: [result: 委譲先の結果辞書（Dictionary）]
# }
func _step(session: RefCounted, action: RefCounted, step: Dictionary, joined: bool) -> Dictionary:
	var pending: Variant = session.snapshot()["pending"]
	var ticket: Variant = pending["ticket"].duplicate(true) if pending is Dictionary else null
	match step["kind"]:
		"next":
			return session.next_actor()
		"skill":
			var skill_request := {"ticket": ticket, "skill_id": step["skill_id"]}
			if step.has("duration_roll"):
				skill_request["duration_roll"] = step["duration_roll"]
			if step.get("json_ticket", false):
				# JSON由来のfloat票でも内部票と同じ行動として扱われるか確認します。
				for field in ["round", "slot"]:
					skill_request["ticket"][field] = float(skill_request["ticket"][field])
			return (
				session.resolve_speed_skill(skill_request)
				if joined
				else action.resolve(skill_request)
			)
		"raw":
			return (
				session.resolve_speed_skill(step["request"])
				if joined
				else action.resolve(step["request"])
			)
		"pay_mp":
			return session.pay_mp(step["target"], step["cost"])
		"restore_mp":
			return session.restore_mp(step["target"], step["amount"])
		"take_damage":
			return session.take_damage(step["target"], step["amount"])
		"finish":
			return session.finish(ticket)
		_:
			return {"ok": false, "reason": "unknown_probe_step"}


# {
#   責務: [_mutate: 返却辞書のネストした値を書き換え、所有状態との共有参照を検出します]
#   処理: [1: 辞書・配列を再帰して数値と文字列を別の値へ置換します]
#   引数: [value: 編集する返却値（Variant）]
#   戻り値: [result: なし（void）]
# }
func _mutate(value: Variant) -> void:
	if value is Dictionary:
		for field in value.keys():
			if value[field] is Dictionary or value[field] is Array:
				_mutate(value[field])
			elif value[field] is int or value[field] is float:
				value[field] = -999
			elif value[field] is String:
				value[field] = "mutated"
	elif value is Array:
		for index in value.size():
			if value[index] is Dictionary or value[index] is Array:
				_mutate(value[index])
			else:
				value[index] = -999
