# {
#   責務: [run_fixed_mob_battle_probe: 実フィールド画面で、戦闘になる固定モブとの戦闘の開始から、勝利・逃走・全滅の各結末後の消滅までを確認します]
#   フィールド: []
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const MODE_ENV := "KADOKA_FIXED_MOB_BATTLE_MODE"
const MAX_PRESSES := 200
const MAX_FRAMES := 3000
const ESCAPE_LABEL := "にげる"
const DEFEND_INDEX := 1


# {
#   責務: [_initialize: 固定モブに話しかけて戦闘を始め、指定の結末（victory/escape/defeat）で戻るまでの観測結果を出力します]
#   処理: [
#     1: 環境変数の結末（未指定はvictory）を読み、不明なら失敗で終えます
#     2: フィールド画面を作り、結末に合う味方のパーティと住処の入口 (9,7) 右向きで入ります
#     3: 正面の固定モブに調べる操作を行い、戦闘の要求・文言・戦闘画面の敵を控えます
#     4: 結末に応じて、勝利は攻撃、全滅は防御を押し続け、逃走は乱数を0にして「にげる」を押します
#     5: 戻る操作（逃走では自動で閉じる）の後に、残った固定モブ・消滅の記録・結末の種類を控えます
#   ]
#   引数: []
#   戻り値: [result: なし（void）。結果は1行のbase64 JSONで出力します]
# }
func _initialize() -> void:
	var mode := OS.get_environment(MODE_ENV)
	if mode.is_empty():
		mode = "victory"
	if not mode in ["victory", "escape", "defeat"]:
		var failure := {"error": "unknown_mode: " + mode}
		print("KADOKA_FIXED_MOB_BATTLE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(failure)))
		quit(1)
		return
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.set_process(false)
	# 勝利と逃走の確認では、レベルの高い味方を1体だけ用意します。全滅の確認では、すぐ倒れる低レベルの味方を用意します。
	var ally_level := 1 if mode == "defeat" else 50
	var ally := {
		"monster":
		{
			"id": "a1",
			"species_id": "slime",
			"name": "a1",
			"schema_version": 1,
			"level": ally_level,
			"experience": 0,
			"plus_choices": [],
			"equipment_id": null
		},
		"ai": {"schema_version": 1}
	}
	field.owned_snapshot = {"records": {}, "party": [{"id": "a1", "record": ally}], "warnings": [], "party_resources": {}}
	var scene := {}
	scene["mode"] = mode
	scene["opened"] = field.open_map("ghost_home", {"x": 9, "y": 7, "direction": "right"})
	scene["mobs_before"] = _ids(field)
	var talk: Dictionary = field.session.interact()
	scene["talk_kind"] = str(talk.get("kind", ""))
	scene["talk_species"] = str(talk.get("species_id", ""))
	scene["talk_level"] = int(talk.get("level", 0))
	field._handle_interaction(talk)
	await process_frame
	scene["status_after_talk"] = field.status.text
	scene["battle_open"] = field.battle_scene != null
	scene["mobs_during_battle"] = _ids(field)
	scene["winner"] = ""
	scene["escaped"] = false
	scene["end_kind"] = ""
	if field.battle_scene != null:
		var battle = field.battle_scene
		var snapshot: Dictionary = battle._session.snapshot()
		scene["enemy_species"] = str(snapshot["teams"]["enemies"][0]["identity"]["species_id"])
		battle.battle_escaped.connect(func() -> void: scene["escaped"] = true)
		if mode == "escape":
			await _escape(battle)
		else:
			await _fight(battle, mode == "defeat")
		# 開始の時点で敵が先に味方を倒すと、決着の信号は接続より前に出るため、戦闘の勝者を直接読みます。
		scene["winner"] = str(battle._winner)
		if not scene["escaped"]:
			scene["finished"] = (battle.view.command_buttons.is_empty() and battle.view.return_button != null)
			scene["mobs_before_return"] = _ids(field)
			_send_key(field, KEY_ENTER, false)
		await process_frame
		await process_frame
		scene["closed"] = field.battle_scene == null
		scene["mobs_after_return"] = _ids(field)
		scene["despawned"] = field.session.despawned_fixed_mobs.duplicate()
		scene["map_after_return"] = str(field.session.world.get("id", ""))
		scene["status_after_return"] = field.status.text
		if scene["escaped"]:
			scene["end_kind"] = "escape"
		elif scene["winner"] == "enemies":
			scene["end_kind"] = "defeat"
		elif scene["winner"] == "allies":
			scene["end_kind"] = "victory"
	print("KADOKA_FIXED_MOB_BATTLE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(scene)))
	quit(0)


# {
#   責務: [_fight: 味方のコマンドが出ている間、こうげき（勝利の確認）かぼうぎょ（全滅の確認）を押し続けて、決着まで進めます]
#   処理: [
#     1: コマンドが出ている間、結末に合うボタンを押して次の画面の描き直しを待ちます
#     2: 押した回数の上限を超えたら打ち切ります
#   ]
#   引数: [
#     battle: 戦闘シーン（Control）
#     defend: ぼうぎょを押し続けるか（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _fight(battle, defend: bool) -> void:
	var presses := 0
	while not battle.view.command_buttons.is_empty() and presses < MAX_PRESSES:
		var index := DEFEND_INDEX if defend else 0
		index = mini(index, battle.view.command_buttons.size() - 1)
		(battle.view.command_buttons[index] as Button).pressed.emit()
		await process_frame
		await process_frame
		presses += 1


# {
#   責務: [_escape: 味方の行動を待ち、逃走の乱数を0.0に固定してから「にげる」を押します]
#   処理: [
#     1: 味方のコマンドが出るまで、上限の範囲で待ちます
#     2: 戦闘の乱数を常に0.0にして、逃走の成否を確定させます
#     3: 「にげる」のボタンを押します。見つからなければ何もしません
#   ]
#   引数: [battle: 戦闘シーン（Control）]
#   戻り値: [result: なし（void）]
# }
func _escape(battle) -> void:
	var frames := 0
	while battle.view.command_buttons.is_empty() and frames < MAX_FRAMES:
		await process_frame
		frames += 1
	battle._roll = func() -> float: return 0.0
	for button: Control in battle.view.command_buttons:
		if (button as Button).text == ESCAPE_LABEL:
			(button as Button).pressed.emit()
			return


# {
#   責務: [_ids: セッションに残っている固定モブの個体IDを並べます]
#   処理: [1: 固定モブの一覧の順に個体IDを集めます]
#   引数: [field: フィールド画面（Control）]
#   戻り値: [result: 個体IDの並び（Array）]
# }
func _ids(field: Control) -> Array:
	var ids: Array = []
	for npc: Dictionary in field.session.fixed_mobs.npcs:
		ids.append(str(npc.get("id", "")))
	return ids


# {
#   責務: [_send_key: 検査用のキーを押下と離しの順で、フィールドのビューポートへ実際に送ります]
#   処理: [
#     1: 押下と離しのInputEventKeyを作ります
#     2: それぞれをpush_inputでビューポートへ送ります
#   ]
#   引数: [
#     field: 入力を受けるフィールド（Control）
#     keycode: 送るキー（Key）
#     shift: Shiftを押した状態で送るか（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _send_key(field: Control, keycode: Key, shift: bool) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = keycode
		event.keycode = keycode
		event.pressed = pressed
		event.shift_pressed = shift
		field.get_viewport().push_input(event)
