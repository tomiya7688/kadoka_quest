# {
#   責務: [run_hp_retry_probe: HP・MPの保存を本当に失敗させ、残りが次の戦闘・宿屋・道具・読込へ正しく扱われることを実Godotのフィールドで確認します]
#   フィールド: []
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const RESULT_PREFIX := "KADOKA_HP_RETRY_RESULT="
const Flaky = preload("res://tests/flaky_field_persistence.gd")
const ALWAYS := 1000


# {
#   責務: [_initialize: 指定の場面を実行し、結果をbase64のJSONで出力します]
#   処理: [
#     1: 保存サービスを検査用へ差し替えます
#     2: 場面に応じた失敗回数で戦闘を1回決着させ、その後の操作と結果を記録します
#     3: 結果を出力して終了コード0で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var scenario: String = OS.get_cmdline_user_args()[0]
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	var flaky := Flaky.new(
		field.persistence.repository, field.persistence.store, field.persistence.blocks, field.persistence.profile_name
	)
	field.persistence = flaky
	field.open_map("fresh_forest")
	# recoverは決着時と戻る時の2回だけ失敗させ、それ以外は失敗し続けます。
	flaky.fail_resources = 2 if scenario == "recover" else ALWAYS
	var result := {}
	await _first_battle(field, scenario, result)
	if scenario == "inn":
		_inn(field, flaky, result)
	elif scenario == "item":
		_item(field, flaky, result)
	else:
		if scenario == "load":
			result["loaded"] = field.load_saved_position()
		# 全滅の後は復活地点へ移るため、出現表のあるマップを開き直します。
		field.open_map("fresh_forest")
		result["opened_second"] = field.start_wild_battle(0.0, 0.0)
		result["second_start"] = _allies(field)
		result["saved_after_second"] = _saved_resources(field)
		result["pending_empty"] = _pending_empty(field)
	print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)


# {
#   責務: [_first_battle: 1回目の戦闘を、場面に応じた勝利・逃走・全滅で決着させてフィールドへ戻ります]
#   処理: [
#     1: 全滅以外は二体目を戦闘不能にし、一体目のHPを減らします
#     2: 場面に応じた決着の信号を通知し、戻った時の文言と保存内容を記録します
#   ]
#   引数: [
#     field: フィールド
#     scenario: 場面の名前（String）
#     result: 記録先（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _first_battle(field: Control, scenario: String, result: Dictionary) -> void:
	result["opened"] = field.start_wild_battle(0.0, 0.0)
	var battle = field.battle_scene
	var teams: Dictionary = battle._session._session._teams
	if scenario != "defeat":
		teams["allies"][0].take_damage(5)
		teams["allies"][1].take_damage(999999)
	if scenario in ["escape", "inn", "item", "load"]:
		battle.battle_escaped.emit()
	else:
		var winner := "enemies" if scenario == "defeat" else "allies"
		if winner == "allies":
			teams["enemies"][0].take_damage(999999)
		battle.battle_finished.emit(winner)
		battle.return_requested.emit(winner)
	await process_frame
	result["status"] = field.status.text
	result["saved_after_first"] = _saved_resources(field)


# {
#   責務: [_inn: 書けない間の宿屋の拒否と、書けるようになった後の回復を記録します]
#   処理: [1: 失敗し続ける状態で休み、次に失敗を止めて休み、文言と保存内容を記録します]
#   引数: [
#     field: フィールド
#     flaky: 検査用の保存サービス
#     result: 記録先（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _inn(field: Control, flaky: RefCounted, result: Dictionary) -> void:
	field._use_inn({"text": "休んだ。"})
	result["refused_status"] = field.status.text
	result["refused_saved"] = _saved_resources(field)
	flaky.fail_resources = 0
	field._use_inn({"text": "休んだ。"})
	result["rested_status"] = field.status.text
	result["rested_saved"] = _saved_resources(field)
	result["pending_empty"] = _pending_empty(field)


# {
#   責務: [_item: 書けない間の道具の拒否と、書けるようになった後の使用を記録します]
#   処理: [
#     1: 所持品画面を開き、失敗し続ける状態で仲間の一覧と使用を試します
#     2: 失敗を止めて同じ道具を使い、所持数と保存内容を記録します
#   ]
#   引数: [
#     field: フィールド
#     flaky: 検査用の保存サービス
#     result: 記録先（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _item(field: Control, flaky: RefCounted, result: Dictionary) -> void:
	field.open_inventory()
	var service: RefCounted = field.inventory_view.use_service
	result["refused_members"] = service.members()
	result["refused"] = service.use_on("apple", "m1")
	result["refused_items"] = field.inventory_view.inventory.load_items()["items"]
	flaky.fail_resources = 0
	result["used"] = service.use_on("apple", "m1")
	result["used_items"] = field.inventory_view.inventory.load_items()["items"]
	result["used_saved"] = _saved_resources(field)
	result["pending_empty"] = _pending_empty(field)


# {
#   責務: [_pending_empty: 未保存の更新が残っていないかを返します]
#   処理: [1: フィールドの未保存の更新の部品へ問い合わせます]
#   引数: [field: フィールド]
#   戻り値: [result: 残りが無ければtrue（bool）]
# }
func _pending_empty(field: Control) -> bool:
	var pending: Variant = field.get("_pending_resources")
	return pending != null and pending.is_empty()


# {
#   責務: [_saved_resources: ディスク上のセーブの味方の現在HP・MPを返します]
#   処理: [1: 保存済みの読込経路で現在のセーブを読み、party_resourcesを返します]
#   引数: [field: フィールド]
#   戻り値: [result: 個体idから{hp, mp}への辞書（Dictionary）]
# }
func _saved_resources(field: Control) -> Dictionary:
	var loaded: Dictionary = field.persistence.load_position()
	return loaded["value"].get("party_resources", {}) if loaded["ok"] else {}


# {
#   責務: [_allies: 開いている戦闘の味方の現在HP・MPと最大値を、個体idごとに返します]
#   処理: [1: 戦闘シーンがあれば、Sessionのsnapshotから味方の資源だけを取り出します]
#   引数: [field: フィールド]
#   戻り値: [result: 個体idからhp・mp・max_hp・max_mpへの辞書（Dictionary）]
# }
func _allies(field: Control) -> Dictionary:
	var allies := {}
	if field.battle_scene == null:
		return allies
	for member: Dictionary in field.battle_scene._session.snapshot()["teams"]["allies"]:
		allies[member["identity"]["id"]] = {
			"hp": member["hp"], "mp": member["mp"], "max_hp": member["stats"]["hp"], "max_mp": member["stats"]["mp"]
		}
	return allies
