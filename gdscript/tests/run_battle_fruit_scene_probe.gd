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
	await _check_menu_single()
	await _check_menu_bundle()
	await _check_medicine_menu()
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
			"orange_bundle": {"name": "まとめたみかん", "heal_rate": 0.2, "favorites": {}},
		}
	}
	# 薬は果物と同じカタログに合わせて読みます。HPだけの薬とMPだけの薬を1つずつ用意します。
	var medicines := {
		"schema_version": 1,
		"items":
		{
			"herb": {"name": "やくそう", "hp_rate": 0.35, "mp_rate": 0.0},
			"magic_drop": {"name": "まほうのしずく", "hp_rate": 0.0, "mp_rate": 0.3},
		}
	}
	var fruits: Dictionary = Catalog.validate(document)["items"]
	return Catalog.merge_medicines(fruits, Catalog.validate_medicines(medicines)["items"])["items"]


# {
#   責務: [_open: 味方a1・a2（a2は戦闘不能）と敵1体の戦闘画面を、指定プロファイルの所持品つきで開きます]
#   処理: [
#     1: a1が先に動くSessionを開始し、a1を半分傷つけてa2を戦闘不能にします
#     2: 戦闘画面へ所持品と果物カタログを渡して開始します
#   ]
#   引数: [
#     profile: 保存先のプロファイル名（String）
#     a2_down: a2を戦闘不能にするか。偽ならa2も半分傷つけて生存させます（bool）
#   ]
#   戻り値: [result: sceneとsessionとinventoryを持つ辞書（Dictionary）]
# }
func _open(profile: String, a2_down: bool = true) -> Dictionary:
	var session := SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "allies", "id": "a2"}, {"side": "enemies", "id": "e1"}]
	_check(session.start([_record("a1", 20), _record("a2", 20)], [_record("e1", 1)], order)["ok"], "Sessionを開始できる")
	var max_hp: int = session.snapshot()["teams"]["allies"][0]["stats"]["hp"]
	session._session.take_damage({"side": "allies", "id": "a1"}, int(max_hp * 0.5))
	session._session.take_damage({"side": "allies", "id": "a2"}, max_hp * 10 if a2_down else int(max_hp * 0.5))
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


# {
#   責務: [_press: 指定番号のコマンドボタンを押して反映を待ちます]
#   処理: [1: pressedを通知して二フレーム待ちます]
#   引数: [
#     scene: 戦闘画面（Control）
#     index: 項目の番号（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _press(scene: Control, index: int) -> void:
	(scene.view.command_buttons[index] as Button).pressed.emit()
	await process_frame
	await process_frame


# {
#   責務: [_labels: 画面に出ている項目名の並びを返します]
#   処理: [1: コマンドボタンの文字を集めます]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: 項目名の並び（Array）]
# }
func _labels(scene: Control) -> Array:
	return scene.view.command_buttons.map(func(button): return button.text)


# {
#   責務: [_check_menu_single: どうぐ→みかん→味方1体の選択で、選んだ1体だけが回復し、みかんが1個減ることを検査します]
#   処理: [
#     1: どうぐを開いて道具の一覧を確認し、みかんの対象の一覧ともどるを確認します
#     2: a2を選んでa2だけが回復し、みかんだけが1個減ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_menu_single() -> void:
	var opened: Dictionary = await _open("menu", false)
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var inventory: RefCounted = opened["inventory"]
	await _press(scene, 3)
	_check(_labels(scene) == ["みかん x3", "まとめたみかん x2", "もどる"], "どうぐで道具の一覧を出す: " + str(_labels(scene)))
	await _press(scene, 0)
	_check(_labels(scene) == ["a1", "a2", "もどる"], "みかんで対象の一覧を出す: " + str(_labels(scene)))
	_check(_count(inventory, "orange") == 3, "対象を選ぶ前は消費しない")
	# もどるで道具の一覧へ戻り、もう一度みかんを選び直せることを確認します。
	await _press(scene, 2)
	_check(_labels(scene) == ["みかん x3", "まとめたみかん x2", "もどる"], "もどるで道具の一覧へ戻る")
	await _press(scene, 0)
	var a1_before := _ally_hp(session, "a1")
	var a2_before := _ally_hp(session, "a2")
	await _press(scene, 1)
	_check(_ally_hp(session, "a2") > a2_before, "選んだa2が回復する")
	_check(_ally_hp(session, "a1") == a1_before, "選ばなかったa1は変わらない")
	_check(_count(inventory, "orange") == 2, "みかんが1個減る: " + str(_count(inventory, "orange")))
	_check(_count(inventory, "orange_bundle") == 2, "まとめたみかんは減らない")
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_medicine_menu: どうぐの一覧が所持している薬だけを出し、満タンへの薬は消費せず、HPの薬は選んだ味方を回復することを検査します]
#   処理: [
#     1: 所持している薬だけが「名前 x個数」で定義の順に並ぶことを確認します
#     2: MPが満タンの味方へまほうのしずくを使うと、拒否されて所持数が変わらないことを確認します
#     3: やくそうを選んだ味方へ使うと、その味方のHPだけが増え、やくそうが1個減ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_medicine_menu() -> void:
	var opened: Dictionary = await _open("medicine", false)
	var scene: Control = opened["scene"]
	var inventory: RefCounted = opened["inventory"]
	await _press(scene, 3)
	_check(_labels(scene) == ["やくそう x2", "まほうのしずく x1", "もどる"], "所持している薬だけを定義の順に出す: " + str(_labels(scene)))
	# まほうのしずくはMPを戻す薬です。MPが満タンのa1へは効果が無いので、所持数を変えずに拒否されます。
	await _press(scene, 1)
	await _press(scene, 0)
	_check(_count(inventory, "magic_drop") == 1, "MPが満タンの味方には、まほうのしずくを消費しない: " + str(_count(inventory, "magic_drop")))
	# 満タンの理由は、道具が回復する側だけを書きます。まほうのしずくはMPだけを戻します。
	_check(str(scene.log_lines[-1]) == "まほうのしずくは使えません。MPが満タンです。", "MPの薬はMPの満タンだけを書く: " + str(scene.log_lines))
	scene.queue_free()
	await process_frame
	# HPが満タンの味方へやくそうを使うと、HPの満タンだけを書いて所持数を変えずに拒否されます。
	opened = await _open("medicine", false)
	scene = opened["scene"]
	var full_session: RefCounted = opened["session"]
	inventory = opened["inventory"]
	full_session._session.heal({"side": "allies", "id": "a1"}, 99999)
	await _press(scene, 3)
	await _press(scene, 0)
	await _press(scene, 0)
	_check(str(scene.log_lines[-1]) == "やくそうは使えません。HPが満タンです。", "HPの薬はHPの満タンだけを書く: " + str(scene.log_lines))
	_check(_count(inventory, "herb") == 2, "HPが満タンの味方には、やくそうを消費しない: " + str(_count(inventory, "herb")))
	scene.queue_free()
	await process_frame
	opened = await _open("medicine", false)
	scene = opened["scene"]
	var session: RefCounted = opened["session"]
	inventory = opened["inventory"]
	var a1_before := _ally_hp(session, "a1")
	await _press(scene, 3)
	await _press(scene, 0)
	await _press(scene, 0)
	_check(_ally_hp(session, "a1") > a1_before, "やくそうを選んだa1のHPが増える")
	_check(_count(inventory, "herb") == 1, "やくそうが1個減る: " + str(_count(inventory, "herb")))
	_check(str(scene.log_lines[-1]).contains("HPが"), "HPの回復をログに残す: " + str(scene.log_lines))
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_menu_bundle: どうぐ→まとめたみかんで、生存する味方全員が回復し、まとめたみかんが1個減ることを検査します]
#   処理: [1: まとめたみかんを選び、対象を選ばずに全員の回復と、まとめたみかんだけの消費を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_menu_bundle() -> void:
	var opened: Dictionary = await _open("menu", false)
	var scene: Control = opened["scene"]
	var session: RefCounted = opened["session"]
	var inventory: RefCounted = opened["inventory"]
	var orange_before := _count(inventory, "orange")
	var a1_before := _ally_hp(session, "a1")
	var a2_before := _ally_hp(session, "a2")
	await _press(scene, 3)
	await _press(scene, 1)
	_check(_ally_hp(session, "a1") > a1_before, "a1が回復する")
	_check(_ally_hp(session, "a2") > a2_before, "a2も回復する")
	_check(_count(inventory, "orange_bundle") == 1, "まとめたみかんが1個減る: " + str(_count(inventory, "orange_bundle")))
	_check(_count(inventory, "orange") == orange_before, "みかんは減らない")
	scene.queue_free()
	await process_frame
