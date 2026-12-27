# {
#   責務: [run_scout_probe: 戦闘の「スカウト」の成功率・番の消費・保存と再試行・フィールド接続・キー操作を実Godotで検証します]
#   フィールド: [
#     failures: 失敗した期待動作の説明の一覧
#     _save_root: 検査用の保存先
#     _profile_count: 場面ごとに別のセーブ名を作る通し番号
#   ]
# }
extends SceneTree

const Scout = preload("res://engine/scout_action.gd")
const SessionApplication = preload("res://application/battle_session_application.gd")
const ScoutProgress = preload("res://application/scout_progress.gd")
const PendingResources = preload("res://application/pending_resources.gd")
const Inventory = preload("res://application/inventory.gd")
const Records = preload("res://engine/monster_record_contract.gd")
const MonsterStore = preload("res://data/monster_store.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Repository = preload("res://data/content_repository.gd")
const Style = preload("res://ui/pixel_theme.gd")

const RECRUITS := {"slime": {"scoutable": true, "boss": false}}


# {
#   責務: [FlakyStore: 指定した回数だけセーブの書込みを失敗させる保存先です]
#   フィールド: [fail: 失敗させる残り回数（int）]
# }
class FlakyStore:
	extends "res://data/field_save_store.gd"
	var fail := 0

	# {
	#   責務: [save_profile: 失敗回数が残っていれば失敗し、無ければ本来の保存をします]
	#   処理: [1: 残り回数を減らして失敗を返すか、基底の保存を呼びます]
	#   引数: [
	#     name: セーブ名（String）
	#     value: 書く状態（Dictionary）
	#     expected_digest: 期待するダイジェスト（String）
	#     inventory: 所持品（Dictionary）
	#   ]
	#   戻り値: [result: 保存結果（Dictionary）]
	# }
	func save_profile(name: String, value: Dictionary, expected_digest: String, inventory: Dictionary) -> Dictionary:
		if fail > 0:
			fail -= 1
			return {"ok": false, "message": "検査用の保存失敗"}
		return super(name, value, expected_digest, inventory)


var failures: PackedStringArray = []
var _save_root := ""
var _profile_count := 0


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全場面を順に検査し、成功率の表と失敗一覧を出力します]
#   処理: [1: 行動単体、画面、保存の再試行、フィールド、キー操作を順に検査し、終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	Style.ensure_gamepad_actions()
	_save_root = OS.get_cmdline_user_args()[0]
	_check_rate()
	_check_action()
	await _check_progress()
	await _check_field_success()
	await _check_field_failure_turn()
	await _check_field_save_failure()
	await _check_keyboard()
	await _check_layouts()
	var table := _rate_table()
	var result := {"ok": failures.is_empty(), "failures": failures, "table": table}
	print("KADOKA_SCOUT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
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
#   責務: [_member: 成功率の検査に使う個体辞書を作ります]
#   処理: [1: 攻撃力・守備力・最大HP・現在HPを持つ辞書を返します]
#   引数: [
#     attack: 攻撃力（int）
#     defense: 守備力（int）
#     max_hp: 最大HP（int）
#     hp: 現在HP（float）
#   ]
#   戻り値: [result: 個体辞書（Dictionary）]
# }
func _member(attack: int, defense: int, max_hp: int, hp: float) -> Dictionary:
	return {"stats": {"attack": attack, "defense": defense, "hp": max_hp}, "hp": hp, "alive": hp > 0.0, "fled": false}


# {
#   責務: [_check_rate: 成功率の式・弱らせた時の上昇・上限と下限・味方の除外を検査します]
#   処理: [1: 手計算できる値を渡して比べます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_rate() -> void:
	var enemy := _member(5, 5, 90, 90.0)
	var ally := [_member(10, 1, 10, 10.0)]
	# 10 / (5 + 5 + 90) * 0.32 = 0.032
	_check(is_equal_approx(Scout.success_rate(ally, enemy), 0.032), "満タンの成功率: %f" % Scout.success_rate(ally, enemy))
	enemy["hp"] = 45.0
	_check(is_equal_approx(Scout.success_rate(ally, enemy), 0.048), "半分の成功率: %f" % Scout.success_rate(ally, enemy))
	enemy["hp"] = 0.0
	_check(is_equal_approx(Scout.success_rate(ally, enemy), 0.064), "HP0に近いほど2倍: %f" % Scout.success_rate(ally, enemy))
	_check(Scout.success_rate([_member(9999, 1, 10, 10.0)], enemy) == 0.75, "上限は75%")
	_check(Scout.success_rate([_member(0, 1, 10, 10.0)], enemy) == 0.02, "下限は2%")
	var down := _member(1000, 1, 10, 0.0)
	var fled := _member(1000, 1, 10, 10.0)
	fled["fled"] = true
	enemy["hp"] = 90.0
	_check(is_equal_approx(Scout.success_rate([ally[0], down, fled], enemy), 0.032), "倒れた・逃げた味方は数えない")


# {
#   責務: [_record: 検査用の個体レコードを作ります]
#   処理: [1: 指定の種族とレベルの個体を組み立てます]
#   引数: [
#     id: 個体id（String）
#     species_id: 種族id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: monsterとaiを持つ辞書（Dictionary）]
# }
func _record(id: String, species_id: String, level: int) -> Dictionary:
	var repository := Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	return Records.create_record(id, repository.load_species(species_id), "", level, "test")


# {
#   責務: [_session: 味方一体と敵一体の戦闘を、味方の番から始めます]
#   処理: [1: Sessionを開始し、最初の味方の行動予約を取ります]
#   引数: [enemy_species: 敵の種族id（String）]
#   戻り値: [result: sessionとticketを持つ辞書（Dictionary）]
# }
func _session(enemy_species: String) -> Dictionary:
	var session: RefCounted = SessionApplication.new(Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT")))
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	_check(
		session.start([_record("a1", "hero", 20)], [_record("e1", enemy_species, 1)], order)["ok"],
		"行動検査のSessionを開始できる: " + enemy_species
	)
	return {"session": session, "ticket": session.next_actor()["pending"]["ticket"]}


# {
#   責務: [_check_action: 誘えない相手の拒否、rollの境界、番の消費、二重使用を検査します]
#   処理: [
#     1: 誘えない種族・ボス・設定なしは番を使わないことを確認します
#     2: rollが成功率以上なら失敗で番が進み、成功率未満なら勝敗なしで停止することを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_action() -> void:
	for case: Array in [
		["ball_slime", {"ball_slime": {"scoutable": false, "boss": false}}],
		["slime", {"slime": {"scoutable": true, "boss": true}}],
		["slime", {}],
		["slime", {"slime": null}],
	]:
		var built := _session(case[0])
		var session: RefCounted = built["session"]
		var before: Dictionary = session.snapshot()
		var refused: Dictionary = session.resolve_scout({"ticket": built["ticket"], "roll": 0.0}, case[1])
		_check(not refused["ok"] and not session.can_scout(case[1]), "誘えない相手は拒否: " + str(case))
		_check(session.snapshot() == before, "誘えない相手は番を使わない: " + str(case))
	var failing := _session("slime")
	var other: RefCounted = failing["session"]
	var ticket: Dictionary = failing["ticket"]
	var before: Dictionary = other.snapshot()
	for bad: Variant in [-0.1, 1.01, "0.1", null]:
		_check(not other.resolve_scout({"ticket": ticket, "roll": bad}, RECRUITS)["ok"], "範囲外のroll: " + str(bad))
	_check(not other.resolve_scout({"ticket": ticket}, RECRUITS)["ok"], "rollなしは拒否する")
	_check(other.snapshot() == before, "拒否は何も変えない")
	var rate: float = other.inspect_scout({"ticket": ticket}, RECRUITS)["rate"]
	_check(rate > 0.02 and rate <= 0.75, "成功率は範囲内: %f" % rate)
	var failed: Dictionary = other.resolve_scout({"ticket": ticket, "roll": rate}, RECRUITS)
	_check(failed["ok"] and failed["executed"] and not failed["scouted"], "rollが成功率と同じなら失敗: " + str(failed))
	_check(int(other.snapshot()["cursor"]) == int(before["cursor"]) + 1, "失敗は番を一つ使う")
	_check(not other.resolve_scout({"ticket": ticket, "roll": 0.0}, RECRUITS)["ok"], "使った予約は再実行しない")
	var winning := _session("slime")
	var session: RefCounted = winning["session"]
	var chance: float = session.inspect_scout({"ticket": winning["ticket"]}, RECRUITS)["rate"]
	var done: Dictionary = session.resolve_scout({"ticket": winning["ticket"], "roll": chance - 0.000001}, RECRUITS)
	_check(done["ok"] and done["scouted"], "成功率未満は成功: " + str(done))
	_check(session.snapshot()["phase"] == "stopped" and session.snapshot()["pending"] == null, "成功は戦闘を止める")


# {
#   責務: [_field: 指定のセーブ名のフィールドをはじまりの森で開きます]
#   処理: [
#     1: 別々のセーブ名でフィールドを作り、はじまりの森へ移ります
#     2: 指定があれば一度保存して、初期の仲間2体を作ります
#   ]
#   引数: [save: 一度保存するか（bool）]
#   戻り値: [result: フィールド画面（Control）]
# }
func _field(save: bool = true) -> Control:
	_profile_count += 1
	var field: Control = load("res://scenes/field.tscn").instantiate()
	field.profile_name = "scout%d" % _profile_count
	root.add_child(field)
	await process_frame
	_check(field.open_map("greenwood"), "はじまりの森を開ける")
	if save:
		_check(field.save_current_position(), "保存できる: " + field.status.text)
	return field


# {
#   責務: [_state: フィールドのセーブ状態を読みます]
#   処理: [1: 保存サービスの読込結果の状態を返します]
#   引数: [field: フィールド画面（Control）]
#   戻り値: [result: セーブ状態（Dictionary）]
# }
func _state(field: Control) -> Dictionary:
	return field.persistence.load_position()["value"]


# {
#   責務: [_set_party: 編成を指定の並びで書きます]
#   処理: [1: current_partyを置き換えて保存します]
#   引数: [
#     field: フィールド画面（Control）
#     members: 個体idまたはnullの並び（Array）
#   ]
#   戻り値: [result: なし（void）]
# }
func _set_party(field: Control, members: Array) -> void:
	var loaded: Dictionary = field.persistence.load_position()
	var state: Dictionary = loaded["value"]
	state["current_party"] = members
	_check(field.persistence.store.save_profile(field.profile_name, state, loaded["digest"], {})["ok"], "編成を書ける")


# {
#   責務: [_individuals: このプロファイルの個体を種族idごとに数えます]
#   処理: [1: 個体フォルダを走査して、入手元がscoutの個体を返します]
#   引数: [field: フィールド画面（Control）]
#   戻り値: [result: 入手元scoutの個体のmonsterの配列（Array）]
# }
func _individuals(field: Control) -> Array:
	var profile: Dictionary = field.persistence.store.resolve_profile(field.profile_name)
	var scanned: Dictionary = MonsterStore.new(profile["path"]).scan_documents()
	_check(scanned["warnings"].is_empty(), "壊れた個体が無い: " + str(scanned["warnings"]))
	var found: Array = []
	for entry: Dictionary in scanned["entries"]:
		if entry["monster"]["source"] == "scout":
			found.append(entry["monster"])
	return found


# {
#   責務: [_progress: スライムLv3のスカウトの保存処理を作ります]
#   処理: [1: 指定の未保存の更新を持つScoutProgressを返します]
#   引数: [
#     field: フィールド画面（Control）
#     pending: 未保存の更新（RefCounted）
#   ]
#   戻り値: [result: ScoutProgress（RefCounted）]
# }
func _progress(field: Control, pending: RefCounted) -> RefCounted:
	return ScoutProgress.new(field.persistence, field.repository.load_species("slime"), 3, pending)


# {
#   責務: [_check_progress: 行き先、個体作成と編成保存の失敗と再試行、セーブ無しを検査します]
#   処理: [
#     1: 編成3体・4体・空き枠ありの行き先と、HPが同じ保存で書かれることを確認します
#     2: 作成の失敗、書けたのに失敗の返答、他人の同じID、常時失敗を確認します
#     3: 保存の失敗と再試行、セーブ無しの扱いを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_progress() -> void:
	# 3体は4体目へ入り、4体は牧場、nullの空き枠は埋めます。
	var field := await _field()
	var members: Array = _state(field)["current_party"].duplicate()
	var third := _progress(field, PendingResources.new())
	third.commit()
	_check(_state(field)["current_party"] == members + [third.id], "2体の次へ入る")
	var pending := PendingResources.new()
	pending.add({members[0]: {"hp": 1, "mp": 0}})
	var full := _progress(field, pending)
	full.commit()
	_check(_state(field)["current_party"].size() == 4 and full.message().contains("編成に入りました"), "3体なら編成へ: " + full.message())
	_check(int(_state(field)["party_resources"][members[0]]["hp"]) == 1 and pending.is_empty(), "HPを編成と同じ保存で書く")
	_check(not _state(field)["party_resources"].has(full.id), "仲間は全快")
	var fifth := _progress(field, PendingResources.new())
	fifth.commit()
	_check(not _state(field)["current_party"].has(fifth.id), "4体なら牧場")
	_check(fifth.message().contains("牧場で待っています") and not fifth.has_pending(), "牧場の文: " + fifth.message())
	_check(_individuals(field).size() == 3, "個体は3体")
	_set_party(field, [members[0], members[1], null, third.id])
	var gap := _progress(field, PendingResources.new())
	gap.commit()
	_check(_state(field)["current_party"] == [members[0], members[1], gap.id, third.id], "空き枠へ入る")
	field.queue_free()
	await process_frame
	# 作成の失敗は1回なら再試行で1体、常時なら0体で、編成もHPも壊さず残します。
	for limit: int in [1, 99]:
		field = await _field()
		var state_before: Dictionary = _state(field)
		var held := PendingResources.new()
		held.add({state_before["current_party"][0]: {"hp": 2, "mp": 0}})
		var progress := _progress(field, held)
		var real: Callable = progress.create_individual
		var left := {"n": limit}
		progress.create_individual = func(record: Dictionary) -> Dictionary:
			if left["n"] > 0:
				left["n"] -= 1
				return {"ok": false, "message": "検査用の作成失敗"}
			return real.call(record)
		progress.commit()
		_check(progress.has_pending() and _individuals(field).is_empty(), "作成の失敗で個体は増えない")
		_check(_state(field) == state_before and not held.is_empty(), "作成の失敗で編成は変えない")
		progress.commit()
		_check(_individuals(field).size() == (1 if limit == 1 else 0), "再試行後の個体数: %d" % limit)
		if limit == 1:
			_check(_state(field)["current_party"].has(progress.id), "再試行で編成へ入る")
		else:
			_check(progress.message().contains("仲間にできませんでした"), "失敗の文: " + progress.message())
		field.queue_free()
		await process_frame
	# 書けたのに失敗が返っても、中身が同じなら成功にして2体にしません。
	field = await _field()
	var lying := _progress(field, PendingResources.new())
	var create: Callable = lying.create_individual
	lying.create_individual = func(record: Dictionary) -> Dictionary:
		create.call(record)
		return {"ok": false, "message": "検査用の偽の失敗"}
	lying.commit()
	_check(not lying.has_pending() and _individuals(field).size() == 1, "偽の失敗でも1体: " + lying.message())
	# 同じIDの別の内容がある時は、自分のものにせず上書きもしません。
	var foreign := _progress(field, PendingResources.new())
	var profile: Dictionary = field.persistence.store.resolve_profile(field.profile_name)
	var other := Records.create_record(foreign.id, field.repository.load_species("ghost"), "別の子", 9, "test")
	_check(MonsterStore.new(profile["path"]).create_new(other)["ok"], "別の個体を置ける")
	foreign.commit()
	_check(foreign.has_pending() and foreign.message().contains("仲間にできませんでした"), "他の内容は成功にしない")
	_check(not _state(field)["current_party"].has(foreign.id), "他の内容は編成へ入れない")
	field.queue_free()
	await process_frame
	# 編成の保存の失敗は、個体が牧場に残り、再試行で1体のまま編成へ入ります。偽の失敗でも重複しません。
	for wrote: bool in [false, true]:
		field = await _field()
		var held := PendingResources.new()
		var first_id: String = _state(field)["current_party"][0]
		held.add({first_id: {"hp": 3, "mp": 0}})
		var progress := _progress(field, held)
		var real_save: Callable = progress.save_state
		var fails := {"n": 1}
		progress.save_state = func(state: Dictionary, digest: String) -> Dictionary:
			if fails["n"] > 0:
				fails["n"] -= 1
				if wrote:
					real_save.call(state, digest)
				return {"ok": false, "message": "検査用の保存失敗"}
			return real_save.call(state, digest)
		progress.commit()
		_check(progress.has_pending() and _individuals(field).size() == 1 and not held.is_empty(), "保存の失敗で個体は残る")
		_check(progress.message().contains("牧場で待っています"), "保存失敗の文: " + progress.message())
		progress.commit()
		_check(not progress.has_pending() and _individuals(field).size() == 1, "再試行で1体")
		_check(_state(field)["current_party"].count(progress.id) == 1, "編成に一度だけ: " + str(_state(field)["current_party"]))
		_check(int(_state(field)["party_resources"][first_id]["hp"]) == 3 and held.is_empty(), "再試行でHPも書く")
		field.queue_free()
		await process_frame
	# セーブが無くても個体は残り、最初の保存の後も牧場にいます。
	field = await _field(false)
	var unsaved := _progress(field, PendingResources.new())
	unsaved.commit()
	_check(not unsaved.has_pending() and unsaved.message().contains("セーブがまだない"), "セーブ無しの文: " + unsaved.message())
	_check(field.save_current_position(), "その後に保存できる: " + field.status.text)
	_check(field.owned_snapshot["records"].has(unsaved.id), "保存後も仲間がいる")
	_check(not _state(field)["current_party"].has(unsaved.id), "保存後は牧場")
	field.queue_free()
	await process_frame


# {
#   責務: [_battle: はじまりの森でスライムの戦闘を開き、固定の乱数へ差し替えます]
#   処理: [1: 戦闘を開始してシーンの乱数を固定し、表示を待ちます]
#   引数: [
#     field: フィールド画面（Control）
#     roll: 固定の乱数値（float）
#   ]
#   戻り値: [result: 戦闘画面（Control）]
# }
func _battle(field: Control, roll: float) -> Control:
	_check(field.start_wild_battle(0.0, 0.0), "戦闘を開始できる: " + field.status.text)
	var scene: Control = field.battle_scene
	scene._roll = func() -> float: return roll
	await process_frame
	await process_frame
	return scene


# {
#   責務: [_press_scout: 「スカウト」のボタンを押して反映を待ちます]
#   処理: [1: 名前でボタンを探し、押して二フレーム待ちます]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: なし（void）]
# }
func _press_scout(scene: Control) -> void:
	var names: Array = scene.view.command_buttons.map(func(button): return button.text)
	_check(names.find("スカウト") == names.size() - 2 and names.back() == "にげる", "にげるの前にスカウト: " + str(names))
	if not names.has("スカウト"):
		return
	(scene.view.command_buttons[names.find("スカウト")] as Button).pressed.emit()
	await process_frame
	await process_frame


# {
#   責務: [_check_field_success: 成功で同じ種族とレベルの個体が1体だけ増え、報酬は増えないことを検査します]
#   処理: [1: 経験値と所持品と所持金を控え、スカウトを成功させて比べます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_field_success() -> void:
	var field := await _field()
	var members: Array = _state(field)["current_party"].duplicate()
	var inventory: RefCounted = field._new_inventory()
	var items_before: Dictionary = inventory.load_items()
	var experience: Array = members.map(func(id): return field.persistence.read_monster(id)["value"]["experience"])
	var scene := await _battle(field, 0.0)
	var events: Array = []
	scene.battle_finished.connect(func(_winner: String) -> void: events.append("finished"))
	await _press_scout(scene)
	await process_frame
	_check(field.battle_scene == null and events.is_empty(), "勝敗を通さず戦闘を閉じる")
	_check(field.status.text.contains("編成に入りました"), "結果の文: " + field.status.text)
	var added := _individuals(field)
	_check(added.size() == 1, "個体は1体増える: %d" % added.size())
	if added.size() == 1:
		_check(added[0]["species_id"] == "slime" and int(added[0]["level"]) == 2, "種族とレベルは敵と同じ: " + str(added[0]))
		_check(_state(field)["current_party"] == members + [added[0]["id"]], "編成に入る")
		_check(not _state(field)["party_resources"].has(added[0]["id"]), "全快で仲間になる")
		_check(field.owned_snapshot["records"].has(added[0]["id"]), "一覧を読み直す")
	var items_after: Dictionary = inventory.load_items()
	_check(items_after["items"] == items_before["items"] and items_after["gold"] == items_before["gold"], "お金と落とし物は増えない")
	_check(members.map(func(id): return field.persistence.read_monster(id)["value"]["experience"]) == experience, "経験値は増えない")
	field.queue_free()
	await process_frame


# {
#   責務: [_check_field_failure_turn: 失敗で番が進み、敵が行動して次のラウンドになることを検査します]
#   処理: [1: rollを0.99にして誘い、ログ・ラウンド・個体数を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_field_failure_turn() -> void:
	var field := await _field()
	var scene := await _battle(field, 0.99)
	var session: RefCounted = scene._session
	var round_before := int(session.snapshot()["round"])
	var lines: int = scene.log_lines.size()
	# 2体が番を使い終えると、敵の番を挟んで次のラウンドへ進みます。
	await _press_scout(scene)
	await _press_scout(scene)
	_check(scene.log_lines.has("スライムは仲間にならなかった。"), "失敗のログ: " + str(scene.log_lines))
	_check(int(session.snapshot()["round"]) > round_before, "次のラウンドへ進む")
	_check(scene.log_lines.size() > lines + 2, "敵が行動する: " + str(scene.log_lines))
	_check(field.battle_scene == scene and _individuals(field).is_empty(), "戦闘は続き、個体は増えない")
	field.queue_free()
	await process_frame


# {
#   責務: [_check_field_save_failure: フィールドが閉じる前に1回だけ試し直し、書けなければHPを未保存に残すことを検査します]
#   処理: [1: 保存を1回・全部失敗させ、文と編成と未保存の更新を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_field_save_failure() -> void:
	for limit: int in [1, 99]:
		var field := await _field()
		var flaky := FlakyStore.new(_save_root)
		field.persistence.store = flaky
		var scene := await _battle(field, 0.0)
		flaky.fail = limit
		await _press_scout(scene)
		await process_frame
		var added := _individuals(field)
		_check(field.battle_scene == null and added.size() == 1, "個体は1体: %d" % limit)
		if limit == 1:
			_check(field.status.text.contains("編成に入りました"), "再試行で編成へ: " + field.status.text)
			_check(field._pending_resources.is_empty(), "未保存は残らない")
		else:
			_check(field.status.text.contains("牧場で待っています"), "理由を出す: " + field.status.text)
			_check(field.status.text.contains("HP・MPの保存失敗"), "HPの失敗も出す: " + field.status.text)
			_check(not field._pending_resources.is_empty(), "HPは未保存の更新に残る")
			_check(field.owned_snapshot["records"].has(added[0]["id"]), "牧場の一覧へ出る")
			flaky.fail = 0
			field._flush_resources_after_battle()
			_check(field._pending_resources.is_empty(), "後で書ける")
		field.queue_free()
		await process_frame


# {
#   責務: [_key: 一つのキーを押して離し、反映を待ちます]
#   処理: [1: 押下と解放を入力へ流します]
#   引数: [code: キー（Key）]
#   戻り値: [result: なし（void）]
# }
func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
	await process_frame
	await process_frame


# {
#   責務: [_teach_skills: 仲間をLv8にして、特技を覚えた状態で読み直します]
#   処理: [1: 個体のレベルを保存し、所有個体一覧を読み直します]
#   引数: [field: フィールド画面（Control）]
#   戻り値: [result: なし（void）]
# }
func _teach_skills(field: Control) -> void:
	for id: String in _state(field)["current_party"]:
		var read: Dictionary = field.persistence.read_monster(id)
		_check(field.persistence.save_monster_progress(id, read["digest"], 8, 0)["ok"], "レベルを上げる")
	field._refresh_owned_snapshot()


# {
#   責務: [_check_grid: 6項目が2列で、スクロールせずに全部見えることを検査します]
#   処理: [1: 列数と欄の幅、各ボタンが欄の内側にあること、左から右・上から下の並びを確認します]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: なし（void）]
# }
func _check_grid(scene: Control) -> void:
	var buttons: Array = scene.view.command_buttons
	var names: Array = buttons.map(func(button): return button.text)
	_check(names == ["こうげき", "ぼうぎょ", "とくぎ", "どうぐ", "スカウト", "にげる"], "6項目が並ぶ: " + str(names))
	_check(scene.view._command_column.columns == 2, "6項目は2列")
	var area: Rect2 = scene.view.command_scroll.get_global_rect()
	_check(is_equal_approx(area.size.x, 240.0), "欄の幅は240: " + str(area))
	_check(Rect2(0, 0, 960, 540).encloses(area), "欄は画面内: " + str(area))
	for index in buttons.size():
		var rect: Rect2 = buttons[index].get_global_rect()
		_check(area.encloses(rect), "全部が表示域に入る: %s %s %s" % [buttons[index].text, rect, area])
		if index % 2 == 1:
			var left: Rect2 = buttons[index - 1].get_global_rect()
			_check(left.position.y == rect.position.y and left.end.x <= rect.position.x, "左から右へ並ぶ: %d" % index)
		elif index > 0:
			_check(buttons[index - 2].get_global_rect().end.y <= rect.position.y, "上から下へ並ぶ: %d" % index)
	_check(scene.view.command_scroll.scroll_vertical == 0, "スクロールしていない")


# {
#   責務: [_check_arrows: 十字キーが列と行の中で循環し、全項目へ届いて外へ抜けないことを検査します]
#   処理: [1: 全項目から四方向のキーを送り、移った先の番号を確認してから先頭へ戻します]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: なし（void）]
# }
func _check_arrows(scene: Control) -> void:
	var buttons: Array = scene.view.command_buttons
	var moves := {KEY_UP: [4, 5, 0, 1, 2, 3], KEY_DOWN: [2, 3, 4, 5, 0, 1]}
	moves[KEY_LEFT] = [1, 0, 3, 2, 5, 4]
	moves[KEY_RIGHT] = moves[KEY_LEFT]
	for code: Key in moves:
		for index in buttons.size():
			(buttons[index] as Button).grab_focus()
			await _key(code)
			var expected: Button = buttons[moves[code][index]]
			_check(
				expected.has_focus(), "十字キー %s: %s -> %s" % [OS.get_keycode_string(code), buttons[index].text, expected.text]
			)
	(buttons[0] as Button).grab_focus()


# {
#   責務: [_check_layouts: 1列のままの画面と、奇数の2列の移動先を検査します]
#   処理: [1: 表示部品へ4項目・特技の一覧・5項目・決着後を渡して列数と移動先を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_layouts() -> void:
	var view: Control = load("res://ui/battle_view.gd").new()
	root.add_child(view)
	await process_frame
	var session := {"teams": {"allies": [], "enemies": []}}
	for names: Array in [["こうげき", "ぼうぎょ", "とくぎ", "にげる"], ["たいあたり（MP 3）", "a", "b", "c", "もどる"]]:
		view.show_state(session, {}, names, [])
		_check(view._command_column.columns == 1, "1列のまま: " + str(names))
	view.show_state(session, {}, ["こうげき", "ぼうぎょ", "とくぎ", "どうぐ", "にげる"], [])
	await process_frame
	var buttons: Array = view.command_buttons
	_check(view._command_column.columns == 2, "短い5項目は2列")
	var last: Button = buttons[4]
	_check(
		last.get_node(last.focus_neighbor_left) == last and last.get_node(last.focus_neighbor_right) == last, "隣の無い項目は左右で留まる"
	)
	var second: Button = buttons[1]
	_check(second.get_node(second.focus_neighbor_top) == buttons[3], "短い列の中で循環する")
	view.show_result(session, {}, [])
	await process_frame
	_check(view._command_column.columns == 1, "決着後は1列")
	view.queue_free()
	await process_frame


# {
#   責務: [_check_keyboard: 上キーと決定キーで誘い、読み直した後も仲間が残ることを検査します]
#   処理: [
#     1: 所持品と特技を持たせた戦闘を開いて配置と十字キーを確かめ、上キー1回で「スカウト」へ移してEnterで決定します
#     2: フィールドを作り直して読込み、編成と個体が残ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_keyboard() -> void:
	var field := await _field()
	_teach_skills(field)
	_check(Inventory.new(field.persistence.store, field.profile_name).gain("orange", 1)["ok"], "所持品を持たせる")
	var scene := await _battle(field, 0.0)
	_check_grid(scene)
	await _check_arrows(scene)
	# 6項目は2列なので、先頭から上キー1回で左下の「スカウト」へ移ります。
	await _key(KEY_UP)
	var focused: Control = root.gui_get_focus_owner()
	_check(focused is Button and focused.text == "スカウト", "上キーでスカウトへ移る")
	await _key(KEY_ENTER)
	_check(field.battle_scene == null, "Enterで誘って戦闘が終わる: " + str(scene.log_lines if is_instance_valid(scene) else []))
	var name: String = field.profile_name
	var added := _individuals(field)
	field.queue_free()
	await process_frame
	var reopened: Control = load("res://scenes/field.tscn").instantiate()
	reopened.profile_name = name
	root.add_child(reopened)
	await process_frame
	_check(added.size() == 1, "個体は1体")
	if added.size() == 1:
		var party: Array = reopened.owned_snapshot["party"].map(func(entry): return entry["id"])
		_check(party.has(added[0]["id"]) and reopened.owned_snapshot["records"].has(added[0]["id"]), "読み直しても仲間が残る")
	reopened.queue_free()
	await process_frame


# {
#   責務: [_rate_table: はじまりの森の誘える敵ごとの成功率を、実際の能力値から求めます]
#   処理: [
#     1: 出現レベルの下限と上限で、同じレベルの主人公とボールスライムを味方にします
#     2: 敵の残りHPが100%・50%・20%の成功率を求めます
#   ]
#   引数: []
#   戻り値: [result: 表の行の配列（Array）]
# }
func _rate_table() -> Array:
	var repository := Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var rows: Array = []
	for spawn: Dictionary in repository.load_map("greenwood")["spawns"]:
		var species_id: String = spawn["species_id"]
		if not repository.load_species(species_id)["recruit"]["scoutable"]:
			continue
		for level: int in [int(spawn["min_level"]), int(spawn["max_level"])]:
			var session: RefCounted = SessionApplication.new(repository)
			var allies := [_record("a1", "hero", level), _record("a2", "ball_slime", level)]
			var order := [{"side": "allies", "id": "a1"}, {"side": "allies", "id": "a2"}, {"side": "enemies", "id": "e1"}]
			_check(session.start(allies, [_record("e1", species_id, level)], order)["ok"], "表の戦闘を開始できる")
			var teams: Dictionary = session.snapshot()["teams"]
			var enemy: Dictionary = teams["enemies"][0]
			var rates: Array = []
			for ratio: float in [1.0, 0.5, 0.2]:
				enemy["hp"] = maxi(1, roundi(float(enemy["stats"]["hp"]) * ratio))
				rates.append(snappedf(Scout.success_rate(teams["allies"], enemy) * 100.0, 0.1))
			rows.append(
				{
					"species": species_id,
					"level": level,
					"attack": teams["allies"].map(func(member): return member["stats"]["attack"]),
					"enemy": [enemy["stats"]["attack"], enemy["stats"]["defense"], enemy["stats"]["hp"]],
					"rates": rates,
				}
			)
	return rows
