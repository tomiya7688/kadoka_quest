# {
#   責務: [run_location_recovery_probe: 立てなくなった保存位置・復活地点を、本物のデータと一時セーブで読み、保存・教会・合言葉・復活まで通して確かめます]
#   フィールド: []
# }
extends SceneTree
## 立てなくなった保存位置・復活地点を、本物のデータと一時セーブで読み、保存・教会・合言葉・復活まで通して確かめます。

const RESULT_PREFIX := "KADOKA_LOCATION_RECOVERY_RESULT="
const PersistenceScript = preload("res://application/field_persistence.gd")
const SaveStoreScript = preload("res://data/field_save_store.gd")
const ContentRepositoryScript = preload("res://data/content_repository.gd")
const ChurchScript = preload("res://application/church_registration.gd")
const GhostScript = preload("res://application/ghost_acquisition.gd")
const DefeatScript = preload("res://application/defeat_return.gd")


# {
#   責務: [FakeSession: save_positionが読む、現在地・地図・向きだけを持つ代わりの場面です]
#   フィールド: [
#     world: 地図定義（Dictionary）
#     x: 現在X座標（int）
#     y: 現在Y座標（int）
#     direction: 向き（String）
#     visible_characters: 表示中キャラ（Array）
#   ]
# }
class FakeSession:
	extends RefCounted
	var world: Dictionary = {}
	var x := 0
	var y := 0
	var direction := "front"
	var visible_characters: Array = []


# {
#   責務: [_initialize: 指定された場面で保存位置・復活地点を読み、その後の保存・教会・合言葉・復活の結果を1行のJSONで出力します]
#   処理: [
#     1: 本物のデータと一時セーブで、保存位置を読みます。読んだ前後でセーブファイルが変わらないことを記録します
#     2: relocate場面では、保存・教会の登録・編成の保存・合言葉の取得・戦闘後の保存を移した後の位置で通し、読み直した結果を記録します
#     3: defeat場面では、復活地点を読み、復活の結果と読み直した結果を記録します
#     4: 結果をbase64のJSONで出力し、終了コード0で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var scenario := _scenario()
	var repository = ContentRepositoryScript.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var save_root: String = SaveStoreScript.configured_root()
	var store = SaveStoreScript.new(save_root)
	var blocks: Dictionary = repository.load_blocks()
	var persistence = PersistenceScript.new(repository, store, blocks, "default")
	var state_path := save_root.path_join("default").path_join("state.json")
	var before_text := FileAccess.get_file_as_string(state_path)
	var result := {"scenario": scenario}
	var loaded: Dictionary = persistence.load_position()
	result["load"] = _summary(loaded)
	# 読むだけでは、セーブファイルを書き換えないことを確かめます。
	result["file_unchanged_after_load"] = FileAccess.get_file_as_string(state_path) == before_text
	if scenario == "relocate" and loaded["ok"]:
		_continue_after_relocation(persistence, store, state_path, before_text, result)
	elif scenario == "defeat":
		var revive: Dictionary = DefeatScript.resolve(persistence, repository, blocks)
		result["defeat"] = {
			"ok": revive["ok"],
			"message": str(revive.get("message", "")),
			"name": str(revive.get("name", "")),
			"entry": revive.get("entry", {}),
			"relocated": revive.get("relocated", false),
			"notice": str(revive.get("notice", "")),
			"map_id": str(revive["world"].get("id", "")) if revive["ok"] else "",
		}
		# 復活地点の記録は、移した後も書き換わっていないことを確かめます。
		result["reload"] = _summary(persistence.load_position())
		result["file_unchanged_after_defeat"] = FileAccess.get_file_as_string(state_path) == before_text
	print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)


# {
#   責務: [_continue_after_relocation: 移した位置を読んだ直後の状態から、保存・教会の登録・編成の保存・合言葉の取得・戦闘後の保存をそれぞれ1つずつ通します]
#   処理: [
#     1: 各操作の前に、セーブファイルを元のバイト列へ戻し、読み直して移した位置を得ます（前の操作の保存結果を次の操作に持ち込みません）
#     2: 保存位置の保存、教会の登録、戦闘後のHP・MPの保存、合言葉の取得、編成の保存を順に行い、それぞれの結果と読み直した結果を記録します
#     3: 編成の保存は、読んだ値とdigestで保存し直す画面と同じ形で行います
#   ]
#   引数: [
#     persistence: 保存位置のサービス（RefCounted）
#     store: セーブの保存先（RefCounted）
#     state_path: セーブファイルのパス（String）
#     before_text: 元のセーブファイルの内容（String）
#     result: 記録先（Dictionary）
#   ]
#   戻り値: [result: なし（void）。resultへ記録します]
# }
func _continue_after_relocation(
	persistence: RefCounted, store: RefCounted, state_path: String, before_text: String, result: Dictionary
) -> void:
	# 元のバイト列へ戻し、移した位置を読み直します。操作ごとに同じ起点から始めるための準備です。
	var fresh := func() -> Dictionary:
		var file := FileAccess.open(state_path, FileAccess.WRITE)
		file.store_string(before_text)
		file.close()
		return persistence.load_position()
	var loaded: Dictionary = fresh.call()
	var player: Dictionary = loaded["value"]["player"]
	var session := FakeSession.new()
	session.world = loaded["world"]
	session.x = int(player["x"])
	session.y = int(player["y"])
	session.direction = str(player.get("direction", "front"))
	result["relocated_before_save"] = loaded.get("relocated", false)
	result["save_position"] = _brief(persistence.save_position(session))
	result["reload_after_save"] = _summary(persistence.load_position())
	# 教会の登録は、移した直後の読込結果から行います。読込と同じく小数の座標で登録します。
	loaded = fresh.call()
	var church = ChurchScript.new(persistence)
	result["church"] = _brief(church.register({"map_id": "starting_town", "x": 18.0, "y": 11.0, "name": "はじまりの街の教会"}))
	result["reload_after_church"] = _summary(persistence.load_position())
	# 戦闘後のHP・MPの保存は、移した直後の読込結果から行います。
	loaded = fresh.call()
	result["party_resources"] = _brief(persistence.save_party_resources({"m1": {"hp": 3, "mp": 1}}))
	result["reload_after_resources"] = _summary(persistence.load_position())
	# 合言葉の取得は、移した直後の読込結果から行います。
	loaded = fresh.call()
	var ghost = GhostScript.new(persistence)
	var begun: Dictionary = ghost.begin()
	result["ghost_begin"] = _brief(begun)
	result["ghost_acquire"] = _brief(ghost.acquire(begun)) if begun["ok"] else {}
	result["reload_after_ghost"] = _summary(persistence.load_position())
	# 編成の保存は、移した直後の読込結果の値とdigestで保存し直します。
	var edited: Dictionary = fresh.call()
	result["party_save_again"] = _brief(store.save_profile("default", edited["value"], edited["digest"], {}))
	result["reload_final"] = _summary(persistence.load_position())


# {
#   責務: [_scenario: 起動時の引数から、検査する場面の名前を取ります]
#   処理: [1: ユーザー引数の先頭を返し、無ければ空文字を返します]
#   引数: []
#   戻り値: [result: 場面の名前（String）]
# }
func _scenario() -> String:
	var args := OS.get_cmdline_user_args()
	return str(args[0]) if not args.is_empty() else ""


# {
#   責務: [_summary: 読込の結果を、検査に必要な項目だけの辞書にまとめます]
#   処理: [
#     1: 成否・理由・移したかどうか・知らせを記録します
#     2: 成功した時だけ、値とdigestを加えます
#   ]
#   引数: [loaded: 読込の結果（Dictionary）]
#   戻り値: [result: 検査用の要約（Dictionary）]
# }
func _summary(loaded: Dictionary) -> Dictionary:
	var summary := {
		"ok": loaded.get("ok", false),
		"error": str(loaded.get("error", "")),
		"message": str(loaded.get("message", "")),
		"has_relocated_key": loaded.has("relocated"),
		"relocated": loaded.get("relocated", false),
		"notice": str(loaded.get("notice", "")),
	}
	if loaded.get("ok", false):
		summary["value"] = loaded["value"]
		summary["digest"] = loaded["digest"]
	return summary


# {
#   責務: [_brief: 保存や登録の結果から、成否と理由だけを取り出します]
#   処理: [1: ok・error・messageを、無い項目は空にして返します]
#   引数: [outcome: 結果（Dictionary）]
#   戻り値: [result: 成否と理由（Dictionary）]
# }
func _brief(outcome: Dictionary) -> Dictionary:
	return {
		"ok": outcome.get("ok", false),
		"error": str(outcome.get("error", "")),
		"message": str(outcome.get("message", "")),
	}
