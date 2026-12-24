# {
#   責務: [equipment_service: 個体と所持品を読み、装備の選択肢と能力値の変化を作り、付け替えを保存します]
#   フィールド: [
#     repository: 装備と種族の定義を読むデータ取得先（RefCounted）
#     persistence: 個体を読み書きするfield_persistence（RefCounted）
#     inventory: 所持品を読み書きするInventory（RefCounted）
#   ]
# }
# 設計書: docs/GDScript装備変更設計.md
extends RefCounted

const Ledger = preload("res://engine/equipment_ledger.gd")
const Items = preload("res://engine/inventory_contract.gd")
const Reconstruction = preload("res://application/monster_reconstruction.gd")
const NO_SAVE_REASON := "まだ冒険を保存していないため、装備を変えられません。"
const STAT_LABELS := {"hp": "HP", "mp": "MP", "attack": "攻", "defense": "防", "speed": "速", "magic": "魔"}
var repository: RefCounted
var persistence: RefCounted
var inventory: RefCounted


# {
#   責務: [_init: 定義の取得先、個体の保存窓口、所持品を保持します]
#   処理: [1: 3つの依存を保持します]
#   引数: [
#     content: データ取得先（RefCounted）
#     target_persistence: field_persistence（RefCounted）
#     target_inventory: Inventory（RefCounted）
#   ]
#   戻り値: [result: なし（void）]
# }
func _init(content: RefCounted, target_persistence: RefCounted, target_inventory: RefCounted) -> void:
	repository = content
	persistence = target_persistence
	inventory = target_inventory


# {
#   責務: [options: 1体の装備の選択肢と、付け替えた後の能力値の変化を作ります。何も書きません]
#   処理: [
#     1: 個体・所持品・定義を読みます
#     2: 選択肢ごとに名前・説明を足します。選べる行は、計算できた時だけ能力値の変化を足します
#     3: 計算できない候補は「能力値を計算できません」を理由として選べなくします（「外す」は外した後を計算できれば選べます）
#   ]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: 成功時はok・monster_id・name・digest・choices（各行にchanges・changes_known）、失敗時はok・message（Dictionary）]
# }
func options(monster_id: String) -> Dictionary:
	var loaded := _load(monster_id)
	if not loaded["ok"]:
		return loaded
	var monster: Dictionary = loaded["monster"]
	var current := Ledger.equipped_id(monster)
	var rows: Array = Ledger.choices(loaded["all"], str(monster["species_id"]), current, loaded["items"], loaded["worn"])
	var progression = Reconstruction.new(repository)
	var before: Dictionary = _stats(progression, monster, current)
	for row: Dictionary in rows:
		var definition: Dictionary = loaded["all"].get(row["id"], {})
		row["name"] = "外す" if row["id"].is_empty() else str(definition.get("display_name", row["id"]))
		row["description"] = str(definition.get("description", ""))
		# 変化は、今と付け替え後の両方を計算できた時だけ出します。選べない行は計算しません。
		row["changes"] = []
		row["changes_known"] = false
		if row["reason"].is_empty():
			var after: Dictionary = _stats(progression, monster, row["id"])
			if not after["ok"]:
				row["reason"] = "能力値を計算できません"
			elif before["ok"]:
				row["changes"] = _changes(before["stats"], after["stats"])
				row["changes_known"] = true
	return {"ok": true, "monster_id": monster_id, "name": str(monster["name"]), "digest": loaded["digest"], "choices": rows}


# {
#   責務: [change: 1体の装備を付け替えて保存します。書くのはmonster.jsonと、必要な場合の所持数の補充だけです]
#   処理: [
#     1: 個体・所持品・定義を読み、選択肢を作った時から個体が変わっていないことを確かめます
#     2: 今と同じ装備なら、何も書かず成功とします
#     3: 種族の制限と空きを確かめます
#     4: 付け替えた後の能力値を計算できるかを確かめます。計算できなければ何も書かずに断ります（外すは外した後で確かめます）
#     5: 外す装備の所持数が装備中の数より少なければ、先に装備中の数まで補充します
#     6: monster.jsonのequipment_idだけを保存します
#   ]
#   引数: [
#     monster_id: 個体ID（String）
#     equipment_id: 付ける装備ID。外すは空文字（String）
#     expected_digest: optionsで読んだ個体のダイジェスト（String）
#   ]
#   戻り値: [result: 成功時はok・message、失敗時はok・message（Dictionary）]
# }
func change(monster_id: String, equipment_id: String, expected_digest: String) -> Dictionary:
	var loaded := _load(monster_id)
	if not loaded["ok"]:
		return loaded
	if loaded["digest"] != expected_digest:
		return _failure("個体が外部で変更されたため装備を変えません。一覧を開き直してください。")
	var monster: Dictionary = loaded["monster"]
	var current := Ledger.equipped_id(monster)
	var all: Dictionary = loaded["all"]
	if equipment_id == current:
		return {"ok": true, "message": "装備はそのままです。"}
	var reason := Ledger.blocked_reason(
		all,
		str(monster["species_id"]),
		current,
		equipment_id,
		int(loaded["items"].get(equipment_id, 0)),
		int(loaded["worn"].get(equipment_id, 0))
	)
	if not reason.is_empty():
		return _failure("装備できません: " + reason)
	# 能力値を計算できない付け替えは、補充も保存もせずに断ります。
	var planned: Dictionary = _stats(Reconstruction.new(repository), monster, equipment_id)
	if not planned["ok"]:
		if equipment_id.is_empty():
			return _failure("外せません: 能力値を計算できません")
		return _failure("装備できません: 能力値を計算できません")
	var topped := _top_up(loaded, current)
	if not topped["ok"]:
		return topped
	var target: Variant = null
	if not equipment_id.is_empty():
		target = equipment_id
	var saved: Dictionary = persistence.save_monster_equipment(monster_id, expected_digest, target)
	if not saved["ok"]:
		return _failure("装備を保存できませんでした: " + str(saved.get("message", "")))
	if equipment_id.is_empty():
		return {"ok": true, "message": "装備を外しました。"}
	return {"ok": true, "message": "%sを装備しました。" % str(all[equipment_id].get("display_name", equipment_id))}


# {
#   責務: [_load: 付け替えに必要な個体・所持品・定義・装備中の数を読みます。数を少なく見積もる恐れがあれば断ります]
#   処理: [
#     1: 所有一覧を読み、セーブが無い場合と読めない個体がある場合は断ります
#     2: 対象の個体をダイジェストつきで読みます
#     3: 装備の定義と所持品を読み、控えを含む全個体から装備中の数を数えます
#   ]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: 成功時はok・monster・digest・all・items・document・items_digest・worn、失敗時はok・message（Dictionary）]
# }
func _load(monster_id: String) -> Dictionary:
	var roster: Dictionary = persistence.read_owned_roster()
	if not roster["ok"]:
		if roster.get("error") == "not_found":
			return _failure(NO_SAVE_REASON)
		return _failure("仲間を読めません: " + str(roster.get("message", "")))
	# 読めない個体の装備は数えられないため、1体でもあれば付け替えません。
	if not roster["skipped"].is_empty():
		return _failure("読めない仲間がいるため装備を変えられません: " + str(roster["skipped"][0]))
	if not roster["records"].has(monster_id):
		return _failure("仲間が見つかりません: " + monster_id)
	var read: Dictionary = persistence.read_monster(monster_id)
	if not read["ok"]:
		return _failure("仲間を読めません: " + str(read.get("message", "")))
	var document: Dictionary = repository.load_equipment()
	if not document["ok"]:
		return _failure("装備の定義を読めません: " + str(document.get("message", "")))
	var items: Dictionary = inventory.load_items()
	if not items["ok"]:
		return _failure("所持品を読めません: " + str(items.get("message", "")))
	var monsters: Array = []
	for record: Dictionary in roster["records"].values():
		monsters.append(record["monster"])
	return {
		"ok": true,
		"monster": read["value"],
		"digest": read["digest"],
		"all": Ledger.definitions(document["value"]),
		"items": items["items"],
		"document": items["document"],
		"items_digest": items["digest"],
		"worn": Ledger.worn_counts(monsters),
	}


# {
#   責務: [_top_up: 外す装備の所持数が装備中の数より少ないセーブを、装備中の数まで補充します。何度呼んでもそれ以上は増えません]
#   処理: [
#     1: 不足が無ければ何も書きません
#     2: 不足分を所持品文書へ加え、読込時のdigestを条件に保存します
#   ]
#   引数: [
#     loaded: _loadの成功結果（Dictionary）
#     equipment_id: 補充を確かめる装備ID。空文字は未装備（String）
#   ]
#   戻り値: [result: 成功時はok、失敗時はok・message（Dictionary）]
# }
func _top_up(loaded: Dictionary, equipment_id: String) -> Dictionary:
	if equipment_id.is_empty():
		return {"ok": true}
	var missing := int(loaded["worn"].get(equipment_id, 0)) - int(loaded["items"].get(equipment_id, 0))
	if missing <= 0:
		return {"ok": true}
	var planned: Dictionary = Items.gain(loaded["document"], equipment_id, missing)
	if planned["ok"]:
		planned = inventory.save_document(planned["document"], loaded["items_digest"])
	if not planned["ok"]:
		return _failure("所持品を保存できませんでした: " + str(planned.get("message", "")))
	return {"ok": true}


# {
#   責務: [_stats: 装備を差し替えた個体の複製から、補正後の能力値を求めます]
#   処理: [
#     1: 複製のequipment_idを差し替えて再構築します。元の記録は変えません
#     2: 再構築か補正のどちらかが失敗したら、計算できなかったことを返します
#   ]
#   引数: [
#     progression: monster_reconstruction（RefCounted）
#     monster: 個体の記録（Dictionary）
#     equipment_id: 装備ID。空文字は未装備（String）
#   ]
#   戻り値: [result: 成功時はok=trueとstats（補正後の能力値）、失敗時はok=falseとstats（空）（Dictionary）]
# }
static func _stats(progression: RefCounted, monster: Dictionary, equipment_id: String) -> Dictionary:
	var copy: Dictionary = monster.duplicate(true)
	copy["equipment_id"] = null if equipment_id.is_empty() else equipment_id
	var built: Dictionary = progression.rebuild(copy)
	if not built["ok"] or not built["modifiers"]["ok"]:
		return {"ok": false, "stats": {}}
	return {"ok": true, "stats": built["modifiers"]["stats"]}


# {
#   責務: [_changes: 変わる能力値だけを「攻 12 → 16」の形にします]
#   処理: [1: HP・MP・攻・防・速・魔の順に比べます。どちらかが計算できなければ空にします]
#   引数: [
#     before: 今の能力値（Dictionary）
#     after: 付け替えた後の能力値（Dictionary）
#   ]
#   戻り値: [result: 変化の文の並び（Array）]
# }
static func _changes(before: Dictionary, after: Dictionary) -> Array:
	var rows: Array = []
	if before.is_empty() or after.is_empty():
		return rows
	for key: String in STAT_LABELS:
		if before[key] != after[key]:
			rows.append("%s %d → %d" % [STAT_LABELS[key], before[key], after[key]])
	return rows


# {
#   責務: [_failure: 画面へ出せる失敗結果を作ります]
#   処理: [1: ok=falseとmessageを返します]
#   引数: [message: 理由（String）]
#   戻り値: [result: ok=falseとmessageを持つ辞書（Dictionary）]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
