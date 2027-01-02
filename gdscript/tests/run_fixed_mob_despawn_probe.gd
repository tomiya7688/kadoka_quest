# {
#   責務: [run_fixed_mob_despawn_probe: テストが渡す専用の保存先で、固定モブの消滅と記録を実Godotで順に実行します]
#   フィールド: []
# }
extends SceneTree

const Repository = preload("res://data/content_repository.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Persistence = preload("res://application/field_persistence.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")
const Session = preload("res://application/field_session.gd")
const FixedMobDespawn = preload("res://application/fixed_mob_despawn.gd")


# {
#   責務: [FailingDespawnPersistence: 消滅の記録の書込みだけが失敗するfield_persistenceです]
#   フィールド: []
# }
class FailingDespawnPersistence:
	extends "res://application/field_persistence.gd"

	# {
	#   責務: [save_despawned: 何も書かずに、書込み失敗を返します]
	#   処理: [1: 失敗の結果を返します]
	#   引数: [_key: 消滅した固定モブのキー（String）]
	#   戻り値: [result: okがfalseの失敗結果（Dictionary）]
	# }
	func save_despawned(_key: String) -> Dictionary:
		return {"ok": false, "error": "write_failed", "message": "検査用の保存失敗"}


# {
#   責務: [_initialize: 要求ファイルの操作を順に実行し、結果を一行で出力します]
#   処理: [1: 要求を読み、操作ごとの結果を集めてbase64のJSONで出力して終了します]
#   引数: []
#   戻り値: [result: なし（void）。要求が読めない時は非ゼロで終了します]
# }
func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1:
		quit(2)
		return
	var request: Variant = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	if not request is Dictionary:
		quit(2)
		return
	# 要求ファイルは専用の保存先とセーブ名を指定するため、実際のセーブには触れません。
	var repository = Repository.new(str(request["content_root"]))
	var persistence = Persistence.new(
		repository, SaveStore.new(str(request["save_root"])), repository.load_blocks(), str(request["name"])
	)
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match str(action["kind"]):
			"contract":
				results.append(SaveContract.apply_despawned(action["base"], str(action["key"])))
			"scene":
				var writer: RefCounted = persistence
				# 消滅の書込みだけを失敗させる時は、手動保存が本物のままの代わりを使います。
				if bool(action.get("fail_despawn_save", false)):
					writer = FailingDespawnPersistence.new(
						repository, persistence.store, persistence.blocks, persistence.profile_name
					)
				results.append(_scene(action, repository, writer))
			"save":
				results.append(persistence.save_despawned(str(action["key"])))
			_:
				results.append({"ok": false, "message": "unknown_action"})
	print("KADOKA_FIXED_MOB_DESPAWN_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)


# {
#   責務: [_scene: 正規の地図へ試し用の固定モブを足して1体消し、残りの個体と入り直した後の一覧を返します]
#   処理: [
#     1: 指定の地図を読み、試し用の固定モブ（extra_mobがあればその後ろにも1体）を一覧の末尾へ足します
#     2: 地図へ入り、足した個体を消して、残った個体・記録・保存の結果を集めます
#     3: 同じ入り口でもう一度入り、消えたままの個体を確かめられる一覧を返します
#     4: 手動保存を求められた時は、保存して読み直した記録で新しい場面へ入り、その一覧も返します
#   ]
#   引数: [
#     action: 地図ID・試し用の固定モブ・入り口・保存するか・手動保存するかを持つ要求（Dictionary）
#     repository: 地図を読むデータ取得先（RefCounted）
#     persistence: セーブの窓口（RefCounted）
#   ]
#   戻り値: [result: 実行の前後の固定モブのIDと消滅の結果（Dictionary）]
# }
func _scene(action: Dictionary, repository: RefCounted, persistence: RefCounted) -> Dictionary:
	var world: Dictionary = repository.load_map(str(action["map_id"]))
	if world.is_empty():
		return {"ok": false, "message": "地図を読めません: " + str(action["map_id"])}
	var mobs: Array = world.get("fixed_mobs", []).duplicate(true) if world.get("fixed_mobs", []) is Array else []
	var index := mobs.size()
	mobs.append(action["mob"])
	# 同じ地図に、もう1体の試し用の固定モブを足す時は、消す個体の後ろへ並べます。
	if action.has("extra_mob"):
		mobs.append(action["extra_mob"])
	world["fixed_mobs"] = mobs
	var blocks: Dictionary = repository.load_blocks()
	var entry: Dictionary = action.get("entry", {})
	var session = Session.new()
	session.enter_map(world, blocks, entry)
	if index >= session.fixed_mobs.npcs.size():
		return {"ok": false, "message": "試し用の固定モブを配置できません"}
	var npc: Dictionary = session.fixed_mobs.npcs[index]
	var before := _ids(session)
	var applied: Dictionary = FixedMobDespawn.apply(
		session, persistence if bool(action.get("persist", false)) else null, str(npc["id"])
	)
	var after := _ids(session)
	var despawned: Array = session.despawned_fixed_mobs.duplicate()
	# 入り直して、消えたままの個体が復活しないことを確かめられるようにします。
	session.enter_map(world, blocks, entry)
	var result := {
		"before": before,
		"applied": applied,
		"after": after,
		"despawned": despawned,
		"reenter": _ids(session),
	}
	if bool(action.get("manual_save", false)):
		result["manual"] = persistence.save_position(session)
		# 読み直しは、読込と同じく保存された一覧だけを新しい場面へ渡します。
		var loaded: Dictionary = persistence.load_position()
		var restored = Session.new()
		if loaded["ok"]:
			restored.despawned_fixed_mobs = loaded["value"].get("despawned_fixed_mobs", []).duplicate()
		restored.enter_map(world, blocks, entry)
		result["loaded_ok"] = loaded["ok"]
		result["reloaded"] = _ids(restored)
	return result


# {
#   責務: [_ids: セッションに残っている固定モブの個体IDを並べます]
#   処理: [1: 固定モブの一覧の順に個体IDを集めます]
#   引数: [session: 探索中のセッション（RefCounted）]
#   戻り値: [result: 個体IDの並び（Array）]
# }
func _ids(session: RefCounted) -> Array:
	var ids: Array = []
	for npc: Dictionary in session.fixed_mobs.npcs:
		ids.append(str(npc.get("id", "")))
	return ids
