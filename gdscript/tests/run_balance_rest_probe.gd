# {
#   責務: [run_balance_rest_probe: 行動の分析が、まひ・ねむりの番を戦闘画面と同じ順と確率で休ませることを実Godotで検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧（PackedStringArray）
#   ]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Analysis = preload("res://application/balance_analysis.gd")
const Repository = preload("res://data/content_repository.gd")

var failures: PackedStringArray = []


# {
#   責務: [FixedRoll: 決まった順の乱数を返し、呼ばれた回数を数えます]
#   フィールド: [
#     values: 順に返す乱数（Array）
#     calls: 呼ばれた回数（int）
#   ]
# }
class FixedRoll:
	extends RefCounted
	var values: Array = []
	var calls := 0

	# {
	#   責務: [_init: 返す乱数の並びを受け取ります]
	#   処理: [1: 並びを保持します]
	#   引数: [sequence: 順に返す乱数の並び（Array）]
	#   戻り値: [result: なし（void）]
	# }
	func _init(sequence: Array) -> void:
		values = sequence

	# {
	#   責務: [next: 次の乱数を返し、尽きたら最後の値を返します]
	#   処理: [1: 呼んだ回数を数え、並びの次の値を返します]
	#   引数: []
	#   戻り値: [result: 0以上1未満の乱数（float）]
	# }
	func next() -> float:
		var index := mini(calls, values.size() - 1)
		calls += 1
		return float(values[index])


# {
#   責務: [_initialize: 起動時に検査を延期して実行します]
#   処理: [1: 初期化の後に_runを呼び出します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 休みの規則を場面ごとに検査し、失敗一覧をBase64のJSONで出力します]
#   処理: [
#     1: まひの番は乱数が25%未満の時だけ休み、ねむりの番は必ず休むことを確かめます
#     2: 状態のない番は乱数を引かず、休まずに行動できることを確かめます
#     3: 行動できた番の予約は、そのまま解決できることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	_check_paralysis_rests()
	_check_paralysis_can_act()
	_check_sleep_rests_without_paralysis_roll()
	_check_healthy_actor_draws_nothing()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件が偽なら失敗一覧に説明を足します]
#   処理: [1: 条件が偽の時だけ説明を追加します]
#   引数: [
#     condition: 確かめる条件（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_repository: 検査用の内容フォルダを読むRepositoryを作ります]
#   処理: [1: 環境変数の内容フォルダを使います]
#   引数: []
#   戻り値: [result: Repository（RefCounted）]
# }
func _repository() -> RefCounted:
	return Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))


# {
#   責務: [_ally_turn: 味方a1が先頭の状態で、状態付きの戦闘を開始し、味方の番の予約を取ります]
#   処理: [
#     1: 味方a1と敵e1を、指定した状態で開始します
#     2: 味方a1の番が来るまで敵の番を防御で進め、味方の予約を返します
#   ]
#   引数: [status_id: 味方a1に付ける状態のid。空なら状態なし（String）]
#   戻り値: [result: 味方の予約と戦闘Session（Array）]
# }
func _ally_turn(status_id: String) -> Array:
	var session = SessionApplication.new(_repository())
	var ally_statuses: Array = []
	if status_id != "":
		ally_statuses = [{"id": status_id, "display_name": status_id, "removable": true}]
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var statuses := {"allies": {"a1": ally_statuses}, "enemies": {"e1": []}}
	var started: Dictionary = session.start_with_statuses(
		[_record("a1", "みかた", "slime", 5)], [_record("e1", "てき", "slime", 5)], order, statuses
	)
	_check(started["ok"], "状態付きのSessionを開始できる: " + str(started.get("reason", "")))
	# 状態で足が遅くなると敵が先に動くため、敵の番は防御で進めて、味方の番を待ちます。
	for _step in 4:
		var step: Dictionary = session.next_actor()
		if not step["ok"] or step.get("pending") == null:
			break
		var ticket: Dictionary = step["pending"]["ticket"]
		if ticket["actor"]["side"] == "allies":
			return [ticket, session]
		session.resolve_basic_defend({"ticket": ticket, "skill_id": "defend"})
	_check(false, "味方の番の予約を取れる")
	return [{}, session]


# {
#   責務: [_record: 検査用の保存個体レコードを作ります]
#   処理: [1: monsterとaiを組み立てます]
#   引数: [
#     id: 個体のid（String）
#     monster_name: 表示名（String）
#     species: 種族id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: 保存個体レコード（Dictionary）]
# }
func _record(id: String, monster_name: String, species: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": species,
			"name": monster_name,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null,
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_check_paralysis_rests: まひの番で乱数が25%未満なら、休み、休んだ回数を味方の側に数えることを確かめます]
#   処理: [
#     1: まひの味方の番を開始し、乱数0.1で休みの規則を呼びます
#     2: 結果がrested、乱数が1回だけ、休みの回数が1件であることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_paralysis_rests() -> void:
	var turn := _ally_turn("paralysis")
	var analysis = Analysis.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var roll := FixedRoll.new([0.1])
	var result: String = analysis._rest_production(turn[1], Callable(roll, "next"), turn[0])
	_check(result == "rested", "まひで乱数0.1なら休む: " + result)
	_check(roll.calls == 1, "まひの判定は乱数を1回だけ使う: " + str(roll.calls))
	_check(int(analysis.last_rests().get("allies", 0)) == 1, "休んだ回数を味方の側に1件数える")


# {
#   責務: [_check_paralysis_can_act: まひの番で乱数が25%以上なら、休まずに行動でき、その予約は解決できることを確かめます]
#   処理: [
#     1: まひの味方の番を開始し、乱数0.9で休みの規則を呼びます
#     2: 結果が空文字（行動できる）で、休みの回数が0のままであることを確かめます
#     3: 同じ予約を防御で解決できることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_paralysis_can_act() -> void:
	var turn := _ally_turn("paralysis")
	var analysis = Analysis.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var roll := FixedRoll.new([0.9])
	var result: String = analysis._rest_production(turn[1], Callable(roll, "next"), turn[0])
	_check(result == "", "まひで乱数0.9なら行動できる: " + result)
	_check(analysis.last_rests().is_empty(), "行動できた番は休みの回数に数えない")
	var resolved: Dictionary = turn[1].resolve_basic_defend({"ticket": turn[0], "skill_id": "defend"})
	_check(resolved["ok"], "行動できた番の予約は解決できる: " + str(resolved.get("reason", "")))


# {
#   責務: [_check_sleep_rests_without_paralysis_roll: ねむりの番は必ず休み、まひの判定を使わず目覚めの乱数だけを使うことを確かめます]
#   処理: [
#     1: ねむりの味方の番を開始し、乱数0.5で休みの規則を呼びます
#     2: 結果がrested、乱数が1回（目覚めの判定だけ）であることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_sleep_rests_without_paralysis_roll() -> void:
	var turn := _ally_turn("sleep")
	var analysis = Analysis.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var roll := FixedRoll.new([0.5])
	var result: String = analysis._rest_production(turn[1], Callable(roll, "next"), turn[0])
	_check(result == "rested", "ねむりは必ず休む: " + result)
	_check(roll.calls == 1, "ねむりはまひの判定を使わず、目覚めの乱数を1回だけ使う: " + str(roll.calls))


# {
#   責務: [_check_healthy_actor_draws_nothing: 状態のない味方の番では乱数を引かず、休まないことを確かめます]
#   処理: [
#     1: 状態のない味方の番を開始し、規則を呼びます
#     2: 結果が空文字、乱数の呼出しが0回、休みの回数が0であることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_healthy_actor_draws_nothing() -> void:
	var turn := _ally_turn("")
	var analysis = Analysis.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var roll := FixedRoll.new([0.0])
	var result: String = analysis._rest_production(turn[1], Callable(roll, "next"), turn[0])
	_check(result == "", "状態のない番は行動できる: " + result)
	_check(roll.calls == 0, "状態のない番は乱数を引かない: " + str(roll.calls))
	_check(analysis.last_rests().is_empty(), "状態のない番は休みの回数に数えない")
