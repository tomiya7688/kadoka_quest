# {
#   責務: [run_battle_skill_probe: 戦闘画面の「とくぎ」の一覧・実行・拒否・画面内への収まりを、実Sessionと実画面で検証します]
#   フィールド: [
#     USABLE_ALL: 配布データの全特技のうち戦闘で使えるもの（定義順）
#     EXCLUDED: 配布データの全特技のうち並べないもの（attackとdefendを含む）
#     failures: 失敗した期待動作の説明の一覧
#     _save_root: Python側で作ったプロファイルの保存先
#     _roll: 戦闘画面へ渡す固定の乱数値
#   ]
# }
extends SceneTree

const SessionApplication = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
const Inventory = preload("res://application/inventory.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")
const USABLE_ALL := [
	"body_bash",
	"roll",
	"small_heal",
	"weaken",
	"piora",
	"poke",
	"metal_burst",
	"possess",
	"mana_drain",
	"bad_mouth",
	"focus",
	"healy",
	"become_wall",
	"cheer",
	"baishiru",
	"spirit_recover",
	"heavy_strike",
	"fireball",
	"fire_breath",
	"ice_shard",
	"thunder_bolt",
	"paralysis_needle",
	"sleep_powder",
	"poison_powder",
	"poison_beam",
	"scratch",
	"release_toxin",
	"hide_in_shell",
	"root_bind",
	"sand_attack",
]
const EXCLUDED := [
	"attack",
	"defend",
	"fluid_defense",
	"avoid_light",
	"vanish",
	"pick_up_maru",
	"pick_up_kadoka",
	"dice_strike",
	"dice_magic",
	"counter",
	"protect",
]
var failures: PackedStringArray = []
var _save_root := ""
var _roll := 0.5
# 味方の装備ID。空なら装備を持たせません（_sessionが読みます）。
var _gear := ""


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
#   処理: [1: 選別、一覧、種類ごとの効果、拒否と戻る、勝利、キーボード、画面内の順に検査し、終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	_save_root = OS.get_cmdline_user_args()[0]
	_check_menu_rules()
	await _check_list()
	await _check_effects()
	await _check_status_session()
	await _check_equipment_menu()
	await _check_insufficient_mp()
	await _check_back_and_target()
	await _check_victory()
	await _check_keyboard()
	await _check_layout()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待する条件（bool）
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
#   責務: [_record: 指定の種族とレベルの保存個体レコードを作ります]
#   処理: [1: monsterとaiを組み立てます]
#   引数: [
#     id: 個体id（String）
#     species: 種族id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: monsterとaiを持つ辞書（Dictionary）]
# }
func _record(id: String, species: String, level: int) -> Dictionary:
	return {
		"monster":
		{
			"id": id,
			"species_id": species,
			"name": id,
			"schema_version": 1,
			"level": level,
			"plus_choices": [],
			"equipment_id": null,
		},
		"ai": {"schema_version": 1},
	}


# {
#   責務: [_session: 味方と敵で開始し、保存値があれば味方のHP/MPへ反映したSessionを作ります]
#   処理: [1: 味方を先頭にした並びで遊び用の入口から開始します 2: statusesがあれば状態付きで開始します 3: 指定の資源値を反映します]
#   引数: [
#     allies: 種族とレベルの組の並び。個体idはa1から順に付けます（Array）
#     enemy: 種族とレベルの組（Array）
#     resources: 個体idごとのhpとmp。省略時は全快（Dictionary）
#     statuses: 状態付き開始の初期状態。省略時は通常の開始（Variant）
#   ]
#   戻り値: [result: 開始済みのSession（RefCounted）]
# }
func _session(allies: Array, enemy: Array, resources: Dictionary = {}, statuses: Variant = null) -> RefCounted:
	var application = SessionApplication.new(_repository())
	var records: Array = []
	var order: Array = []
	for index in allies.size():
		var id := "a%d" % (index + 1)
		records.append(_record(id, allies[index][0], allies[index][1]))
		if _gear != "":
			records[-1]["monster"]["equipment_id"] = _gear
		order.append({"side": "allies", "id": id})
	order.append({"side": "enemies", "id": "e1"})
	var foes := [_record("e1", enemy[0], enemy[1])]
	var started: Dictionary = (
		application.start_for_play(records, foes, order)
		if statuses == null
		else application.start_with_statuses(records, foes, order, statuses)
	)
	_check(started["ok"], "Sessionを開始できる: %s %s" % [str(allies), str(started.get("reason", ""))])
	if not resources.is_empty():
		_check(application.apply_initial_resources(resources)["ok"], "開始時の資源を反映できる")
	return application


# {
#   責務: [_open: Sessionを戦闘画面へつなぎ、味方a1の入力待ちまで進めます]
#   処理: [1: 敵は常にぼうぎょし、乱数は現在の_rollを返します]
#   引数: [
#     session: 開始済みSession（RefCounted）
#     inventory: 所持品。省略時はなし（RefCounted）
#   ]
#   戻り値: [result: 戦闘シーン（Control）]
# }
func _open(session: RefCounted, inventory: RefCounted = null) -> Control:
	_roll = 0.5
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	if inventory != null:
		scene.set_rewards({}, [{"item_id": "apple", "amount": 1}], func() -> float: return 0.5)
	var started: Dictionary = scene.start(
		session,
		func(_state: Dictionary, _ticket: Dictionary) -> String: return "defend",
		func() -> float: return _roll,
		inventory
	)
	_check(started["ok"], "戦闘画面を開始できる")
	await process_frame
	await process_frame
	var pending: Variant = session.snapshot()["pending"]
	_check(pending != null and pending["ticket"]["actor"]["id"] == "a1", "a1の入力待ちで始まる")
	return scene


# {
#   責務: [_labels: 画面に並ぶボタンの文字列を返します]
#   処理: [1: コマンドボタンのtextを順に集めます]
#   引数: [scene: 戦闘シーン（Control）]
#   戻り値: [result: 文字列の並び（Array）]
# }
func _labels(scene: Control) -> Array:
	return scene.view.command_buttons.map(func(button): return button.text)


# {
#   責務: [_choose: 指定の文字で始まるボタンを押し、反映を待ちます]
#   処理: [1: 一致する最初のボタンのpressedを発行し、2フレーム待ちます]
#   引数: [
#     scene: 戦闘シーン（Control）
#     prefix: ボタンの文字の先頭（String）
#   ]
#   戻り値: [result: ボタンがあって押せたか（bool）]
# }
func _choose(scene: Control, prefix: String) -> bool:
	for button: Button in scene.view.command_buttons:
		if button.text.begins_with(prefix):
			button.pressed.emit()
			await process_frame
			await process_frame
			return true
	_check(false, "「%s」のボタンがある: %s" % [prefix, str(_labels(scene))])
	return false


# {
#   責務: [_ally: snapshotから味方の一体を返します]
#   処理: [1: idが一致する味方を返します]
#   引数: [
#     session: Session（RefCounted）
#     id: 個体id（String）
#   ]
#   戻り値: [result: 個体のsnapshot（Dictionary）]
# }
func _ally(session: RefCounted, id: String = "a1") -> Dictionary:
	for member: Dictionary in session.snapshot()["teams"]["allies"]:
		if member["identity"]["id"] == id:
			return member
	return {}


# {
#   責務: [_close: 戦闘シーンを取り除きます]
#   処理: [1: 解放を予約して1フレーム待ちます]
#   引数: [scene: 戦闘シーン（Control）]
#   戻り値: [result: なし（void）]
# }
func _close(scene: Control) -> void:
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_menu_rules: 配布データの全特技の選別結果と、順序・除外の規則を確認します]
#   処理: [
#     1: 配布データのattack以降の全idを渡し、使える特技だけが渡した順に返ることを確認します
#     2: 渡した順が変わると結果の順も変わること、知らないidと重複を除くことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_menu_rules() -> void:
	var document: Dictionary = _repository().load_skills()["value"]
	var ids: Array = []
	for definition: Dictionary in document["skills"]:
		if not str(definition["id"]).begins_with("probe_"):
			ids.append(definition["id"])
	_check(ids.size() == USABLE_ALL.size() + EXCLUDED.size(), "配布の特技は28件: " + str(ids.size()))
	var usable: Array = SkillMenu.usable(document, ids).map(func(entry): return entry["id"])
	_check(usable == USABLE_ALL, "使える特技だけを渡した順に並べる: " + str(usable))
	var reversed_ids: Array = ["ice_shard", "nothing", "body_bash", "body_bash"]
	var picked: Array = SkillMenu.usable(document, reversed_ids).map(func(entry): return entry["id"])
	_check(picked == ["ice_shard", "body_bash"], "覚えた順を保ち、未定義と重複を除く: " + str(picked))
	var field_only := {
		"schema_version": 1, "skills": [{"id": "x", "display_name": "x", "kind": "physical", "mp_cost": 1, "field_only": true}]
	}
	_check(SkillMenu.usable(field_only, ["x"]).is_empty(), "探索用は並べない")


# {
#   責務: [_check_list: 覚えた特技だけがMPつきで覚えた順に並び、使える特技が無い味方には「とくぎ」が出ないことを確認します]
#   処理: [1: レベル6と30のスライムでコマンドと一覧を確認し、状態を使う特技が無い戦闘は状態を持たないことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_list() -> void:
	var scene := await _open(_session([["slime", 6]], ["slime", 1]))
	_check(_labels(scene) == ["こうげき", "ぼうぎょ", "にげる"], "使える特技が無ければ出さない: " + str(_labels(scene)))
	await _close(scene)
	var session := _session([["slime", 40]], ["slime", 20])
	_check(session.statuses().is_empty(), "状態や速度を使う特技が無い戦闘は従来の開始のまま")
	scene = await _open(session)
	_check(_labels(scene) == ["こうげき", "ぼうぎょ", "とくぎ", "にげる"], "とくぎを出す: " + str(_labels(scene)))
	await _choose(scene, "とくぎ")
	_check(
		_labels(scene) == ["たいあたり（MP 3）", "強打（MP 5）", "小回復（MP 6）", "小氷弾（MP 5）", "バイシル（MP 5）", "もどる"],
		"覚えた特技をMPつきで覚えた順に並べる: " + str(_labels(scene))
	)
	await _close(scene)


# {
#   責務: [_compare: 画面から使った特技の結果が、同じ条件で計算の部品を直接呼んだ結果と一致することを確認します]
#   処理: [
#     1: 同じ条件のSessionを二つ作り、片方は画面で、片方は直接の要求で実行します
#     2: 両陣営のHP/MPと速度の一致、MPの減り、記録の文を確認します
#   ]
#   引数: [
#     spec: 味方・敵・資源・特技id・表示名・入口の名前・要求の追加値・記録の語を持つ辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _compare(spec: Dictionary) -> void:
	var resources: Dictionary = spec.get("resources", {})
	var session := _session([spec["ally"]], spec["enemy"], resources)
	var scene := await _open(session)
	var twin := _session([spec["ally"]], spec["enemy"], resources)
	var ticket: Dictionary = twin.next_actor()["pending"]["ticket"]
	var request: Dictionary = {"ticket": ticket, "skill_id": spec["skill"]}
	request.merge(spec["extra"])
	var before := _ally(session)
	await _choose(scene, "とくぎ")
	await _choose(scene, spec["name"])
	if spec.has("target_name"):
		await _choose(scene, spec["target_name"])
	var direct: Dictionary = twin.call(spec["call"], request)
	_check(direct["ok"] and direct["executed"], "%s: 直接の要求が実行できる %s" % [spec["skill"], str(direct.get("reason", ""))])
	_check(session.snapshot()["teams"] == twin.snapshot()["teams"], "%s: HPとMPが計算の部品と一致する" % spec["skill"])
	var spent: int = direct.get("spent_mp", -1)
	_check(spent > 0, "%s: MPを使う" % spec["skill"])
	# 吸MPは消費の後に回復するため、吸って回復した分を差し引いて確認します。
	var recovered: int = direct.get("recovered_mp", 0)
	_check(before["mp"] - _ally(session)["mp"] == spent - recovered, "%s: MPの増減が消費と回復に一致する" % spec["skill"])
	var text := "\n".join(scene.log_lines)
	for word: String in spec["log"]:
		_check(text.contains(word), "%s: 記録に「%s」: %s" % [spec["skill"], word, text])
	_check(
		session.snapshot()["pending"] == null or session.snapshot()["pending"]["ticket"] != ticket,
		"%s: 次の手番へ進む" % spec["skill"]
	)
	await _close(scene)


# {
#   責務: [_check_effects: 種類ごとの特技の効果とMPの減りを確認します]
#   処理: [1: 物理・魔法・自傷・吸MP・回復・治療付き回復・速度強化を一つずつ比較します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_effects() -> void:
	var foe := {"side": "enemies", "id": "e1"}
	var me := {"side": "allies", "id": "a1"}
	var physical := {"target": foe, "critical_roll": 0.5, "variance": 1.0}
	var magic := {"target": foe, "variance": 1.0}
	await _compare(
		{
			"ally": ["slime", 40],
			"enemy": ["slime", 20],
			"skill": "heavy_strike",
			"name": "強打",
			"call": "resolve_physical_skill",
			"extra": physical,
			"log": ["a1の強打。e1に", "のダメージ。"]
		}
	)
	await _compare(
		{
			"ally": ["slime", 40],
			"enemy": ["slime", 20],
			"skill": "ice_shard",
			"name": "小氷弾",
			"call": "resolve_magic_skill",
			"extra": magic,
			"log": ["a1の小氷弾。"]
		}
	)
	await _compare(
		{
			"ally": ["metal_slime", 60],
			"enemy": ["slime", 20],
			"skill": "metal_burst",
			"name": "メタルバースト",
			"call": "resolve_self_damage_magic_skill",
			"extra": magic,
			"log": ["のダメージ。反動で"]
		}
	)
	await _compare(
		{
			"ally": ["ghost", 40],
			"enemy": ["ghost", 10],
			"skill": "possess",
			"name": "とりつく",
			"resources": {"a1": {"hp": 30, "mp": 20}},
			"call": "resolve_drain_mp_skill",
			"extra": magic,
			"log": ["MPを", "吸った。"]
		}
	)
	await _compare(
		{
			"ally": ["slime", 40],
			"enemy": ["slime", 20],
			"skill": "small_heal",
			"name": "小回復",
			"resources": {"a1": {"hp": 10, "mp": 30}},
			"target_name": "a1",
			"call": "resolve_heal_skill",
			"extra": {"target": me},
			"log": ["a1のHPが", "回復した。"]
		}
	)
	await _compare(
		{
			"ally": ["slime", 40],
			"enemy": ["slime", 20],
			"skill": "small_heal",
			"name": "小回復",
			"target_name": "a1",
			"call": "resolve_heal_skill",
			"extra": {"target": me},
			"log": ["満タンで、回復しなかった。"]
		}
	)
	await _compare(
		{
			"ally": ["hero", 70],
			"enemy": ["slime", 20],
			"skill": "spirit_recover",
			"name": "きあいでなおす",
			"resources": {"a1": {"hp": 10, "mp": 30}},
			"target_name": "a1",
			"call": "resolve_cure_heal_skill",
			"extra": {"target": me, "roll": 0.5},
			"log": ["回復した。状態は治らなかった。"]
		}
	)
	await _compare(
		{
			"ally": ["metal_slime", 40],
			"enemy": ["slime", 20],
			"skill": "piora",
			"name": "ピオラ",
			"call": "resolve_speed_skill",
			"extra": {"duration_roll": 5},
			"log": ["a1の素早さが上がった。"]
		}
	)


# {
#   責務: [_check_status_session: 状態を使う特技の構築、治療の成功、素早さの重ねがけ、付与付き物理を確認します]
#   処理: [
#     1: 遊び用の開始は速度を持ち行動順と資源は状態付きの開始と同じこと、従来の開始は未接続で状態系を出さないことを確認します
#     2: ピオラを重ねて使うと上がらない文になることを確認します
#     3: 毒の味方をきあいでなおすで治し、状態を付ける合成特技で敵へ状態を付けます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_status_session() -> void:
	var plain := _session([["metal_slime", 40]], ["slime", 20])
	var none := {"allies": {"a1": []}, "enemies": {"e1": []}}
	var stateful := _session([["metal_slime", 40]], ["slime", 20], {}, none)
	_check(not plain.statuses().is_empty() and not plain.speeds().is_empty(), "ピオラを覚えた味方の戦闘は速度を持つ")
	_check(plain.snapshot() == stateful.snapshot(), "状態が空なら行動順と資源は状態付きの開始と同じ")
	var legacy = SessionApplication.new(_repository())
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var records := [_record("a1", "metal_slime", 40)]
	_check(legacy.start(records, [_record("e1", "slime", 20)], order)["ok"], "従来の開始ができる")
	_check(legacy.statuses().is_empty(), "従来の開始は状態を接続しない")
	var names: Array = legacy.battle_skills({"side": "allies", "id": "a1"}).map(func(entry): return entry["id"])
	_check(names == ["poke", "thunder_bolt", "heavy_strike", "metal_burst"], "従来の開始は状態系を出さない: " + str(names))
	var scene := await _open(plain)
	for turn in 2:
		await _choose(scene, "とくぎ")
		await _choose(scene, "ピオラ")
	_check("\n".join(scene.log_lines).contains("a1の素早さはこれ以上上がらなかった。"), "重ねがけは上がらないと示す")
	await _close(scene)
	var poisoned := {"allies": {"a1": ["poison"]}, "enemies": {"e1": []}}
	var session := _session([["hero", 70]], ["slime", 20], {}, poisoned)
	scene = await _open(session)
	_roll = 0.0
	await _choose(scene, "とくぎ")
	await _choose(scene, "きあいでなおす")
	await _choose(scene, "a1")
	_check(session.statuses()["teams"]["allies"]["a1"].is_empty(), "状態を治す")
	_check("\n".join(scene.log_lines).contains("poisonが治った。"), "治した状態を示す: " + str(scene.log_lines))
	await _close(scene)
	session = _session([["dice_slime", 60]], ["slime", 30])
	scene = await _open(session)
	_roll = 0.0
	await _choose(scene, "とくぎ")
	await _choose(scene, "どくづき")
	_check(not session.statuses()["teams"]["enemies"]["e1"].is_empty(), "付与付き物理で敵へ状態を付ける")
	_check("\n".join(scene.log_lines).contains("e1はどくになった。"), "付与を示す: " + str(scene.log_lines))
	await _close(scene)


# {
#   責務: [_check_equipment_menu: 未対応の補正を持つ装備の特技だけを一覧から外し、対応済みの補正では一覧と実行を変えないことを確認します]
#   処理: [
#     1: 装備なしの一覧を基準にし、未対応の補正では物理・魔法・回復・状態・速度の特技だけが消えることを確認します
#     2: 対応済みの威力倍率だけでは一覧が基準と同じで、同じ装備の全効果が実行できることを確認します
#     3: 一覧の呼出しがSessionのsnapshotと状態・速度を変えないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_equipment_menu() -> void:
	var none := {"allies": {"a1": []}, "enemies": {"e1": []}}
	_gear = ""
	var plain := _session([["dice_slime", 60]], ["slime", 20], {}, none)
	var baseline := _skill_ids(plain)
	for id: String in [
		"body_bash", "fireball", "small_heal", "probe_venom", "spirit_recover", "piora", "metal_burst", "possess"
	]:
		_check(baseline.has(id), "装備なしの一覧に%sがある: %s" % [id, str(baseline)])
	_check(_unchanged(plain), "一覧の呼出しはSessionを変えない")
	var unknown_ids := [
		"body_bash", "fireball", "small_heal", "probe_venom", "spirit_recover", "piora", "metal_burst", "possess"
	]
	_gear = "probe_unknown"
	var blocked := _session([["dice_slime", 60]], ["slime", 20], {}, none)
	var expected: Array = baseline.filter(func(id: String) -> bool: return not unknown_ids.has(id))
	_check(_skill_ids(blocked) == expected, "未対応の補正の特技だけを外す: " + str(_skill_ids(blocked)))
	_check(_unchanged(blocked), "未対応の補正の一覧でもSessionを変えない")
	_gear = "probe_power"
	var powered := _session([["dice_slime", 60]], ["slime", 20], {}, none)
	_check(_skill_ids(powered) == baseline, "対応済みの威力倍率だけでは一覧を変えない: " + str(_skill_ids(powered)))
	# 同じ装備で各経路を実行し、装備が理由の拒否にならないことを確認します。
	await _check_effects()
	_gear = ""


# {
#   責務: [_skill_ids: 味方a1の戦闘で使える特技のidを一覧の順に返します]
#   処理: [1: battle_skillsの各項目からidだけを取り出します]
#   引数: [session: 開始済みSession（RefCounted）]
#   戻り値: [result: 特技idの並び（Array）]
# }
func _skill_ids(session: RefCounted) -> Array:
	return session.battle_skills({"side": "allies", "id": "a1"}).map(func(entry: Dictionary) -> String: return entry["id"])


# {
#   責務: [_unchanged: 一覧を呼んだ前後でSessionの資源・状態・速度・行動予約が変わらないことを確認します]
#   処理: [1: 呼出し前後のsnapshot・statuses・speedsを比べます]
#   引数: [session: 確認するSession（RefCounted）]
#   戻り値: [result: 変わっていなければ真（bool）]
# }
func _unchanged(session: RefCounted) -> bool:
	var snapshot: Dictionary = session.snapshot()
	var statuses: Dictionary = session.statuses()
	var speeds: Variant = session.speeds()
	session.battle_skills({"side": "allies", "id": "a1"})
	return session.snapshot() == snapshot and session.statuses() == statuses and session.speeds() == speeds


# {
#   責務: [_check_insufficient_mp: MPが足りない特技は、MPも手番も乱数も使わず選び直せることを確認します]
#   処理: [
#     1: MPが0の味方で攻撃と速度強化を選び、Sessionが変わらず元のコマンドへ戻ることを確認します
#     2: 同じ手番でピオラを二回選び、二回とも同じ理由になることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_insufficient_mp() -> void:
	var session := _session([["metal_slime", 40]], ["slime", 20], {"a1": {"hp": 10, "mp": 0}})
	var scene := await _open(session)
	var before: Dictionary = session.snapshot()
	for name: String in ["ピオラ", "ピオラ", "つつく"]:
		await _choose(scene, "とくぎ")
		_check(_labels(scene).has("ピオラ（MP 5）"), "MPが足りなくても並べる")
		await _choose(scene, name)
		_check(session.snapshot() == before, "MPも手番も減らない")
		_check(scene.log_lines.back() == "MPが足りません。", "不足を伝える: " + str(scene.log_lines))
		_check(_labels(scene).has("こうげき"), "元のコマンドへ戻る")
	await _close(scene)


# {
#   責務: [_check_back_and_target: 「もどる」の戻り先と、回復の対象の選択を確認します]
#   処理: [1: 対象→特技→コマンドの順に戻り、味方2体目を回復の対象に選びます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_back_and_target() -> void:
	var resources := {"a1": {"hp": 10, "mp": 30}, "a2": {"hp": 10, "mp": 30}}
	var session := _session([["slime", 40], ["slime", 30]], ["slime", 20], resources)
	var scene := await _open(session)
	var before: Dictionary = session.snapshot()
	await _choose(scene, "とくぎ")
	await _choose(scene, "小回復")
	_check(_labels(scene) == ["a1", "a2", "もどる"], "生きている味方を対象に出す: " + str(_labels(scene)))
	await _choose(scene, "もどる")
	_check(_labels(scene).has("小回復（MP 6）"), "対象から特技の一覧へ戻る")
	await _choose(scene, "もどる")
	_check(_labels(scene) == ["こうげき", "ぼうぎょ", "とくぎ", "にげる"], "一覧からコマンドへ戻る")
	_check(session.snapshot() == before, "戻る操作はSessionを変えない")
	await _choose(scene, "とくぎ")
	await _choose(scene, "小回復")
	await _choose(scene, "a2")
	_check(_ally(session, "a2")["hp"] > 10 and _ally(session, "a1")["hp"] == 10, "選んだ味方だけを回復する")
	_check(_ally(session, "a1")["mp"] == 24, "使った味方のMPが減る")
	await _close(scene)


# {
#   責務: [_check_victory: 特技で相手を倒すと勝利と報酬まで進むことを確認します]
#   処理: [1: 固定の報酬を設定し、強打で決着させて所持品と記録を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_victory() -> void:
	var inventory = Inventory.new(SaveStore.new(_save_root), "skill")
	var session := _session([["slime", 60]], ["slime", 1])
	var scene := await _open(session, inventory)
	await _choose(scene, "とくぎ")
	await _choose(scene, "強打")
	_check(scene.view.return_button != null and scene.view.command_buttons.is_empty(), "勝利の画面になる")
	_check(scene.log_lines.has("勝利しました。"), "勝利を記録する")
	var loaded: Dictionary = inventory.load_items()
	_check(int(loaded.get("items", {}).get("apple", 0)) == 1, "報酬を入れる: " + str(loaded))
	await _close(scene)


# {
#   責務: [_action: 入力アクションの押下と離しを送り、反映を待ちます]
#   処理: [1: InputEventActionを送り、3フレーム待ちます]
#   引数: [name: アクション名（String）]
#   戻り値: [result: なし（void）]
# }
func _action(name: String) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = name
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
	await process_frame
	await process_frame


# {
#   責務: [_check_keyboard: キーボードだけで、選択から結果まで操作できることを確認します]
#   処理: [1: 下キーでとくぎへ移り、決定で一覧を開いて先頭の特技を決定します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_keyboard() -> void:
	var session := _session([["slime", 40]], ["slime", 20])
	var scene := await _open(session)
	var before: Dictionary = session.snapshot()
	await _action("ui_down")
	await _action("ui_down")
	await _action("ui_accept")
	_check(_labels(scene).front() == "たいあたり（MP 3）", "キーで特技の一覧を開く: " + str(_labels(scene)))
	await _action("ui_accept")
	_check(session.snapshot()["teams"]["enemies"][0]["hp"] < before["teams"]["enemies"][0]["hp"], "キーで特技を使う")
	_check(_ally(session)["mp"] == before["teams"]["allies"][0]["mp"] - 3, "MPを使う")
	await _close(scene)


# {
#   責務: [_check_layout: 特技が多い味方4体の戦闘で、ボタンが画面内に収まり、キーの選択が見える位置へ追従することを確認します]
#   処理: [
#     1: 全特技を覚えた味方を含む4体で、コマンドが画面内に収まることを確認します
#     2: 特技の一覧を下キーで一周し、選択中のボタンが毎回スクロール枠と画面の内側にあることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_layout() -> void:
	var allies := [["dice_slime", 60], ["slime", 30], ["slime", 30], ["slime", 30]]
	var scene := await _open(_session(allies, ["slime", 20]))
	var screen: Rect2 = root.get_viewport().get_visible_rect()
	_check(screen.size == Vector2(960, 540), "最小の窓は960×540: " + str(screen.size))
	for button: Control in scene.view.command_buttons:
		_check(screen.encloses(button.get_global_rect()), "コマンドが画面内: " + str(button.get_global_rect()))
	await _choose(scene, "とくぎ")
	await process_frame
	var buttons: Array = scene.view.command_buttons
	_check(buttons.size() == USABLE_ALL.size() + 2, "全特技ともどるを並べる: " + str(_labels(scene)))
	var area: Rect2 = scene.view.command_scroll.get_global_rect()
	_check(screen.encloses(area), "一覧の枠が画面内: " + str(area))
	_check(screen.encloses(scene.view.log_label.get_global_rect()), "記録の欄が画面内")
	for row: Control in scene.view.ally_rows:
		_check(screen.encloses(row.get_global_rect()), "味方の欄が画面内: " + str(row.get_global_rect()))
	for step in buttons.size() + 1:
		var focused: Control = root.get_viewport().gui_get_focus_owner()
		_check(focused == buttons[step % buttons.size()], "下キーで順に選ぶ: %d" % step)
		if focused != null:
			_check(
				area.grow(0.5).encloses(focused.get_global_rect()),
				"選択中の項目が見える: %d %s %s" % [step, str(focused.get_global_rect()), str(area)]
			)
		await _action("ui_down")
	await _close(scene)
