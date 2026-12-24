# {
#   責務: [field_persistence: Validate before applying a load or writing a save. Does not render or move a session.]
#   フィールド: [
#     repository: データ取得先（RefCounted）
#     store: 保存先（RefCounted）
#     blocks: ブロック定義（Dictionary）
#     profile_name: プロファイル・名前（String）
#     roster: 所有個体台帳（RefCounted）
#   ]
# }
extends RefCounted
## Validate before applying a load or writing a save. Does not render or move a session.

const Contract = preload("res://engine/field_save_contract.gd")
const Roster = preload("res://application/owned_roster.gd")
const MonsterStore = preload("res://data/monster_store.gd")
var repository: RefCounted
var store: RefCounted
var blocks: Dictionary
var profile_name: String
var roster: RefCounted


# {
#   責務: [_init: フィールド・persistenceが利用する初期状態と依存を設定する]
#   処理: [1: フィールド・persistenceが利用する初期状態と依存を設定する]
#   引数: [
#     content: content（RefCounted）
#     saves: saves（RefCounted）
#     definitions: definitions（Dictionary）
#     name: 名前（String）
#   ]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _init(content: RefCounted, saves: RefCounted, definitions: Dictionary, name: String) -> void:
	repository = content
	store = saves
	blocks = definitions
	profile_name = name
	roster = Roster.new(content, saves, name)


# {
#   責務: [load_position: 座標を読み込む]
#   処理: [1: 座標を読み込む]
#   引数: []
#   戻り値: [result: 座標を読み込むための結果（Dictionary）]
# }
func load_position() -> Dictionary:
	var loaded: Dictionary = store.load_profile(profile_name)
	if not loaded["ok"]:
		return loaded
	var state: Dictionary = loaded["value"]
	var valid: Dictionary = Contract.validate_document(state)
	if not valid["ok"]:
		return valid
	var world: Dictionary = repository.load_map(state["map_id"])
	if world.is_empty():
		return {"ok": false, "error": "invalid_map", "message": repository.last_error}
	valid = Contract.validate_location(state, world, blocks)
	if not valid["ok"]:
		return valid
	loaded["world"] = world
	return loaded


# {
#   責務: [save_position: 座標を保存する]
#   処理: [1: 座標を保存する]
#   引数: [session: セッション（RefCounted）]
#   戻り値: [result: 座標を保存するための結果（Dictionary）]
# }
func save_position(session: RefCounted) -> Dictionary:
	var previous := load_position()
	if not previous["ok"] and previous["error"] != "not_found":
		return previous
	var base: Dictionary = previous.get("value", Contract.DEFAULT_STATE)
	var snapshot := Contract.capture(base, session.world["id"], session.x, session.y, session.direction)
	var valid := Contract.validate_location(snapshot, session.world, blocks, session.visible_characters)
	if not valid["ok"]:
		return valid
	if not previous["ok"]:
		var starters: Dictionary = roster.prepare_starters()
		if not starters["ok"]:
			return starters
		snapshot["current_party"] = starters["members"]
	return store.save_profile(profile_name, snapshot, previous.get("digest", ""), {})


# {
#   責務: [save_party_resources: 戦闘後の味方の現在HP・MPを、既存のセーブ保存経路（digest照合・原子的書込み）で保存する]
#   処理: [
#     1: 現在のセーブを読み込み、セーブが無い場合は保存せずnot_foundで拒否します
#     2: 現在HP・MPの更新だけを反映し、他の項目を保持した状態を、読込時のdigestつきで保存します
#   ]
#   引数: [updates: 個体idから{hp, mp}またはnull（保存値の削除）への辞書（Dictionary）]
#   戻り値: [result: 保存結果または理由付き拒否（Dictionary）]
# }
func save_party_resources(updates: Dictionary) -> Dictionary:
	var loaded := load_position()
	if not loaded["ok"]:
		return loaded
	var state := Contract.apply_resources(loaded["value"], updates)
	return store.save_profile(profile_name, state, loaded["digest"], {})


# {
#   責務: [read_monster: このプロファイルの個体のmonster.jsonを、ダイジェストつきで読み取ります]
#   処理: [1: プロファイルの場所を解決し、monster_storeの読取へ委譲します]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: 成功時はok・value・digest、失敗時はok・error・message（Dictionary）]
# }
func read_monster(id: String) -> Dictionary:
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	return MonsterStore.new(profile["path"]).read_monster(id)


# {
#   責務: [save_monster_progress: このプロファイルの個体のレベルと経験値を保存します]
#   処理: [1: プロファイルの場所を解決し、monster_storeの書込みへ委譲します]
#   引数: [
#     id: 個体ID（String）
#     digest: 書く値を計算した時に読んだダイジェスト（String）
#     level: 書いた後のレベル（int）
#     experience: 書いた後の経験値（int）
#   ]
#   戻り値: [result: 成功時はok、失敗時は理由（Dictionary）]
# }
func save_monster_progress(id: String, digest: String, level: int, experience: int) -> Dictionary:
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	return MonsterStore.new(profile["path"]).save_progress(id, digest, level, experience)


# {
#   責務: [save_monster_equipment: このプロファイルの個体の装備IDを保存します]
#   処理: [1: プロファイルの場所を解決し、monster_storeの書込みへ委譲します]
#   引数: [
#     id: 個体ID（String）
#     digest: 書く値を決めた時に読んだダイジェスト（String）
#     equipment_id: 装備ID。外す時はnull（Variant）
#   ]
#   戻り値: [result: 成功時はok、失敗時は理由（Dictionary）]
# }
func save_monster_equipment(id: String, digest: String, equipment_id: Variant) -> Dictionary:
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	return MonsterStore.new(profile["path"]).save_equipment(id, digest, equipment_id)


# {
#   責務: [read_owned_roster: owned・所有個体台帳を読み取る]
#   処理: [1: owned・所有個体台帳を読み取る]
#   引数: []
#   戻り値: [result: owned・所有個体台帳を読み取るための結果（Dictionary）]
# }
func read_owned_roster() -> Dictionary:
	var loaded := load_position()
	if not loaded["ok"]:
		return loaded
	return roster.read_snapshot(loaded["value"])
