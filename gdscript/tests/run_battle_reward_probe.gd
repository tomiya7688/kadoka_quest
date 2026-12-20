# {
#   責務: [run_battle_reward_probe: 戦闘の勝利時のドロップと固定の報酬が、勝利時だけ1回入ることを実Godotで検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧
#     _save_root: Python版で作ったプロファイルの保存先
#     _tables: data/items/drops.jsonから読んだドロップ表（Dictionary）
#   ]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Inventory = preload("res://application/inventory.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Repository = preload("res://data/content_repository.gd")
const Rewards = preload("res://engine/battle_rewards.gd")
const DropTable = preload("res://engine/drop_table.gd")
var failures: PackedStringArray = []
var _save_root := ""
var _tables: Dictionary = {}


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全場面を検査し、失敗一覧をBase64のJSONで出力します]
#   処理: [1: 抽選の再現・勝利・敗北・固定の報酬を検査し、終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	_save_root = OS.get_cmdline_user_args()[0]
	_tables = (
		DropTable
		. load_file(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")).root.path_join(DropTable.DROPS_PATH))["tables"]
	)
	_check_plan()
	await _check_victory_drop("hit", 0.0, 1)
	await _check_victory_drop("miss", 0.99, 0)
	await _check_missing_table()
	await _check_defeat()
	await _check_fixed_reward()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_BATTLE_REWARD_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_record: 指定の種族と強さの戦闘個体の記録を作ります]
#   処理: [1: 個体id・種族id・レベルを持つ記録を組み立てます]
#   引数: [
#     id: 個体id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: 記録の辞書（Dictionary）]
# }
func _record(id: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": "slime",
			"name": id,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_count: 所持品の指定した道具の個数を返します]
#   処理: [1: 所持品を読み込み、指定した道具の数を返します]
#   引数: [
#     inventory: 所持品（RefCounted）
#     item_id: 道具のID（String）
#   ]
#   戻り値: [result: 個数（int）。読めなければ-1]
# }
func _count(inventory: RefCounted, item_id: String) -> int:
	var loaded: Dictionary = inventory.load_items()
	return int(loaded["items"].get(item_id, 0)) if loaded["ok"] else -1


# {
#   責務: [_check_plan: 種を固定した抽選が同じ結果を再現し、表のない種族と確率0の行が入らないことを検査します]
#   処理: [1: 同じ種を2回使って結果が同じことを確認します 2: 確率0と表なしでは空になることを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_plan() -> void:
	var table := {"slime": [{"item_id": "apple", "chance": 0.5}]}
	var first: Array = []
	var second: Array = []
	for _i in 20:
		first.append(Rewards.plan(["slime"], table, [], Rewards.seeded_roll(7)).size())
		second.append(Rewards.plan(["slime"], table, [], Rewards.seeded_roll(7)).size())
	_check(first == second, "同じ種なら同じ結果になる")
	var drops := 0
	var roll := Rewards.seeded_roll(123)
	for _i in 200:
		drops += Rewards.plan(["slime"], table, [], roll).size()
	_check(drops > 60 and drops < 140, "確率0.5で200回のうち約半分が入る: " + str(drops))
	_check(
		Rewards.plan(["slime"], {"slime": [{"item_id": "apple", "chance": 0.0}]}, [], Rewards.seeded_roll(1)).is_empty(),
		"確率0は入らない"
	)
	_check(Rewards.plan(["ghost"], table, [], Rewards.seeded_roll(1)).is_empty(), "表のない種族は入らない")


# {
#   責務: [_open: 味方1体（強い）と敵1体の戦闘画面を、報酬の設定つきで開きます]
#   処理: [
#     1: 味方のレベルと敵のレベルを指定してSessionを開始します
#     2: 抽選の乱数を固定した報酬設定を渡し、戦闘画面を開始します
#   ]
#   引数: [
#     profile: 保存先のプロファイル名（String）
#     ally_level: 味方のレベル（int）
#     enemy_level: 敵のレベル（int）
#     drop_value: ドロップ抽選が返す固定の乱数値（float）
#     fixed: 固定の報酬（Array）
#   ]
#   戻り値: [result: sceneとinventoryを持つ辞書（Dictionary）]
# }
func _open(profile: String, ally_level: int, enemy_level: int, drop_value: float, fixed: Array) -> Dictionary:
	var session := SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	_check(session.start([_record("a1", ally_level)], [_record("e1", enemy_level)], order)["ok"], "Sessionを開始できる")
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	var inventory = Inventory.new(SaveStore.new(_save_root), profile)
	scene.set_rewards(_tables, fixed, func() -> float: return drop_value)
	var started: Dictionary = scene.start(
		session,
		func(_state: Dictionary, _ticket: Dictionary) -> String: return "attack",
		func() -> float: return 0.5,
		inventory
	)
	_check(started["ok"], "戦闘画面を開始できる")
	return {"scene": scene, "session": session, "inventory": inventory}


# {
#   責務: [_fight: 味方のこうげきを決着まで押し続けます]
#   処理: [1: 入力待ちの間こうげきを押し、決着か上限回数で止めます]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: なし（void）]
# }
func _fight(scene: Control) -> void:
	for _i in 60:
		await process_frame
		if not scene.get("_winner").is_empty():
			return
		if scene.get("_waiting"):
			scene.call("_apply_command", 0)
	await process_frame


# {
#   責務: [_check_victory_drop: 勝利するとドロップ表どおりに入り、抽選が外れれば入らないことを検査します]
#   処理: [1: 味方が圧勝する戦闘を行います 2: 乱数値が確率未満ならりんご1個、以上なら0個を確認します]
#   引数: [
#     profile: 保存先のプロファイル名（String）
#     drop_value: ドロップ抽選の乱数値（float）
#     expected: 期待するりんごの個数（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_victory_drop(profile: String, drop_value: float, expected: int) -> void:
	var opened: Dictionary = await _open(profile, 50, 1, drop_value, [])
	var scene: Control = opened["scene"]
	await _fight(scene)
	_check(scene.get("_winner") == "allies", profile + ": 味方が勝つ")
	_check(
		_count(opened["inventory"], "apple") == expected, profile + ": りんごの個数: " + str(_count(opened["inventory"], "apple"))
	)
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_missing_table: ドロップ表が読めず空の表のときも、勝利の戦闘が続きドロップが入らないことを検査します]
#   処理: [
#     1: 無いファイルの読込結果（空の表）に差し替えて、勝利の戦闘を行います
#     2: 勝った後に、りんごが入らないことを確認し、元の表へ戻します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_missing_table() -> void:
	var loaded := _tables
	_tables = DropTable.load_file("res://no_such_drops.json")["tables"]
	await _check_victory_drop("missing", 0.0, 0)
	_tables = loaded


# {
#   責務: [_check_defeat: 敗北ではドロップも固定の報酬も入らないことを検査します]
#   処理: [1: 味方が負ける戦闘を、必ず当たる乱数と固定の報酬つきで行います 2: 何も入らないことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_defeat() -> void:
	var opened: Dictionary = await _open("defeat", 1, 50, 0.0, [{"item_id": "pear", "amount": 1}])
	var scene: Control = opened["scene"]
	await _fight(scene)
	_check(scene.get("_winner") == "enemies", "味方が負ける")
	_check(_count(opened["inventory"], "apple") == 0, "敗北ではドロップしない")
	_check(_count(opened["inventory"], "pear") == 0, "敗北では固定の報酬も入らない")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_fixed_reward: 固定の報酬が勝利時に1回だけ入ることを検査します]
#   処理: [1: 勝利後に決着の通知を重ねて呼んでも個数が増えないことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_fixed_reward() -> void:
	var opened: Dictionary = await _open("fixed", 50, 1, 0.99, [{"item_id": "pear", "amount": 2}])
	var scene: Control = opened["scene"]
	await _fight(scene)
	_check(_count(opened["inventory"], "pear") == 2, "固定の報酬が入る: " + str(_count(opened["inventory"], "pear")))
	scene.call("_grant_rewards")
	scene.call("_on_return_selected")
	_check(_count(opened["inventory"], "pear") == 2, "再度の呼出しでも1回だけ")
	scene.queue_free()
	await process_frame
