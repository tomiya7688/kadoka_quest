# {
#   責務: [run_battle_fruit_scene_probe: 戦闘画面の果物の使用（味方1体の回復・所持品の消費・拒否）を、画面を操作せずに実Godotで検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧
#     _save_root: Python版で作ったプロファイルの保存先
#   ]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Inventory = preload("res://application/inventory.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Repository = preload("res://data/content_repository.gd")
const Catalog = preload("res://engine/fruit_catalog.gd")
var failures: PackedStringArray = []
var _save_root := ""


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全場面を順に検査し、失敗一覧をBase64のJSONで出力します]
#   処理: [1: 成功と拒否の場面を検査し、終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	_save_root = OS.get_cmdline_user_args()[0]
	await _check_fruit()
	await _check_orange_single()
	await _check_not_owned()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_BATTLE_FRUIT_SCENE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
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
#   責務: [_record: 指定のidとレベルのスライムの保存個体レコードを作ります]
#   処理: [1: monsterとaiを組み立てます]
#   引数: [
#     id: 個体id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: monsterとaiを持つ辞書（Dictionary）]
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
#   責務: [_catalog: 検査用の果物カタログを検証して返します]
#   処理: [1: 好みのないりんごを検証します]
#   引数: []
#   戻り値: [result: 検証済みitems辞書（Dictionary）]
# }
func _catalog() -> Dictionary:
	var document := {
		"schema_version": 1,
		"items":
		{
			"apple": {"name": "りんご", "heal_rate": 0.2, "favorites": {}},
			"orange": {"name": "みかん", "heal_rate": 0.2, "favorites": {}},
		}
	}
	return Catalog.validate(document)["items"]


# {
#   責務: [_open: 味方a1・a2（a2は戦闘不能）と敵1体の戦闘画面を、指定プロファイルの所持品つきで開きます]
#   処理: [
#     1: a1が先に動くSessionを開始し、a1を半分傷つけてa2を戦闘不能にします
#     2: 戦闘画面へ所持品と果物カタログを渡して開始します
#   ]
#   引数: [profile: 保存先のプロファイル名（String）]
#   戻り値: [result: sceneとsessionとinventoryを持つ辞書（Dictionary）]
# }
func _open(profile: String) -> Dictionary:
	var session := SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "allies", "id": "a2"}, {"side": "enemies", "id": "e1"}]
	_check(session.start([_record("a1", 20), _record("a2", 20)], [_record("e1", 1)], order)["ok"], "Sessionを開始できる")
	var max_hp: int = session.snapshot()["teams"]["allies"][0]["stats"]["hp"]
	session._session.take_damage({"side": "allies", "id": "a1"}, int(max_hp * 0.5))
	session._session.take_damage({"side": "allies", "id": "a2"}, max_hp * 10)
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	var inventory = Inventory.new(SaveStore.new(_save_root), profile)
	scene.set_fruit_catalog(_catalog())
	var started: Dictionary = scene.start(
		session,
		func(_state: Dictionary, _ticket: Dictionary) -> String: return "defend",
		func() -> float: return 0.5,
		inventory
	)
	_check(started["ok"], "所持品つきで戦闘画面を開始できる")
	await process_frame
	await process_frame
	return {"scene": scene, "session": session, "inventory": inventory}


# {
#   責務: [_count: 所持品の指定した果物の個数を返します]
#   処理: [1: 所持品を読み込み、指定した果物の数を返します]
#   引数: [
#     inventory: 所持品（RefCounted）
#     item_id: 果物のID（String）。省略時はりんご
#   ]
#   戻り値: [result: 個数（int）。読めなければ-1]
# }
func _count(inventory: RefCounted, item_id: String = "apple") -> int:
	var loaded: Dictionary = inventory.load_items()
	return int(loaded["items"].get(item_id, 0)) if loaded["ok"] else -1


# {
#   責務: [_ally_hp: 指定した味方の現在HPを返します]
#   処理: [1: snapshotの味方から探します]
#   引数: [
#     session: 戦闘Session application（RefCounted）
#     id: 味方のid（String）
#   ]
#   戻り値: [result: 現在HP（int）。見つからなければ-1]
# }
func _ally_hp(session: RefCounted, id: String) -> int:
	for member: Dictionary in session.snapshot()["teams"]["allies"]:
		if member["identity"]["id"] == id:
			return int(member["hp"])
	return -1


# {
#   責務: [_check_fruit: 拒否では何も消費されず、生存する味方への使用が成功して1個減ることを検査します]
#   処理: [
#     1: 戦闘不能の味方と存在しない対象と未知の果物を指定し、所持品と戦闘が変わらないことを確認します
#     2: 生存する味方a1へ使い、回復と1個の消費と手番の進行を確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_fruit() -> void:
	var opened: Dictionary = await _open("fruit")
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var inventory: RefCounted = opened["inventory"]
	_check(_count(inventory) == 2, "りんごを2個持っている: " + str(_count(inventory)))
	var before: Dictionary = session.snapshot()
	var cases := {
		["apple", "a2"]: "target_dead",
		["apple", "zzz"]: "invalid_target",
		["pear", "a1"]: "unknown_fruit",
	}
	for args: Array in cases:
		var refused: Dictionary = scene.use_fruit(args[0], args[1])
		_check(not refused["ok"] and refused.get("reason") == cases[args], "拒否される: " + str(args) + str(refused))
		_check(_count(inventory) == 2, "拒否では消費しない: " + str(args))
		_check(_count(inventory, "orange") == 3, "拒否ではみかんも消費しない: " + str(args))
		_check(session.snapshot() == before, "拒否では戦闘を変えない: " + str(args))
	var hp_before := _ally_hp(session, "a1")
	var used: Dictionary = scene.use_fruit("apple", "a1")
	_check(used["ok"] and used["executed"], "生存する味方へ使える: " + str(used))
	_check(_ally_hp(session, "a1") > hp_before, "a1のHPが回復する")
	_check(_count(inventory) == 1, "りんごが1個減る: " + str(_count(inventory)))
	_check(session.snapshot()["pending"] != before["pending"], "手番が進む")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_orange_single: みかんを味方1体へ使うと、その1体だけが回復して1個減ることを検査します]
#   処理: [
#     1: 戦闘不能の味方a2を除き、生存するa1へみかんを使います
#     2: a1の回復、みかん1個の消費、a2のHPが変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_orange_single() -> void:
	var opened: Dictionary = await _open("fruit")
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var inventory: RefCounted = opened["inventory"]
	var hp_before := _ally_hp(session, "a1")
	var other_before := _ally_hp(session, "a2")
	var apple_before := _count(inventory)
	var used: Dictionary = scene.use_fruit("orange", "a1")
	_check(used["ok"] and used["executed"], "みかんを味方1体へ使える: " + str(used))
	_check(_ally_hp(session, "a1") > hp_before, "指定したa1だけHPが回復する")
	_check(_ally_hp(session, "a2") == other_before, "他の味方のHPは変わらない")
	_check(_count(inventory, "orange") == 2, "みかんが1個減る: " + str(_count(inventory, "orange")))
	_check(_count(inventory) == apple_before, "りんごは減らない")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_not_owned: 所持していない果物では戦闘も所持品も変わらないことを検査します]
#   処理: [1: りんごが0個のプロファイルで使い、拒否・ログ・入力待ちを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_not_owned() -> void:
	var opened: Dictionary = await _open("empty")
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var before: Dictionary = session.snapshot()
	var refused: Dictionary = scene.use_fruit("apple", "a1")
	_check(not refused["ok"] and refused.get("reason") == "insufficient", "所持していなければ拒否する: " + str(refused))
	_check(_count(opened["inventory"]) == 0, "所持数は0のまま")
	_check(session.snapshot() == before, "戦闘を変えない")
	_check(scene.log_lines.has("りんごを持っていない。"), "理由のログを出す: " + str(scene.log_lines))
	scene.queue_free()
	await process_frame
