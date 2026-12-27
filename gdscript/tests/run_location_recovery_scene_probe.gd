# {
#   責務: [run_location_recovery_scene_probe: 立てなくなった保存位置の復帰を、本物のfield.tscn・小さな地図・仲間や持ち物のあるセーブで確かめます]
#   フィールド: []
# }
extends SceneTree
## 立てなくなった保存位置の復帰を、本物のfield.tscn・小さな地図・仲間や持ち物のあるセーブで確かめます。

const RESULT_PREFIX := "KADOKA_LOCATION_RECOVERY_RESULT="
const FIELD_SCENE := "res://scenes/field.tscn"
const RecoveryScript = preload("res://engine/location_recovery.gd")
const PersistenceScript = preload("res://application/field_persistence.gd")
const SaveStoreScript = preload("res://data/field_save_store.gd")
const ContentRepositoryScript = preload("res://data/content_repository.gd")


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
#   責務: [_initialize: 指定された場面を実行し、結果を1行のJSONで出力します]
#   処理: [
#     1: 引数の場面名に応じて、小さな地図・本物の画面・中身の検査のどれかを行います
#     2: 結果をbase64のJSONで出力し、場面が無い時は終了コード1、それ以外は0で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var scenario := _scenario()
	var result := {"scenario": scenario}
	match scenario:
		"tie":
			result.merge(_tie())
		"scene_load":
			result.merge(await _scene_load())
		"scene_defeat":
			result.merge(await _scene_defeat())
		"contents":
			result.merge(_contents())
		_:
			result["error"] = "unknown_scenario"
	print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(1 if result.has("error") else 0)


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
#   責務: [_tie: 距離と高さが同じで左右だけ違う候補がある5×5の小さな地図で、代わりのマスを求めます]
#   処理: [
#     1: 保存位置(2,1)の左右（1,1）と（3,1）が同じ距離になるように、上下と縦の列を壁にした地図を作ります
#     2: 右側の候補へは、下の行を通ってだけ届くようにします
#     3: LocationRecoveryで保存位置(2,1)の代わりを求めます
#   ]
#   引数: []
#   戻り値: [result: {tie: 代わりの結果（Dictionary）}]
# }
func _tie() -> Dictionary:
	var world := {
		"id": "tie_probe",
		"width": 5,
		"height": 5,
		"start": {"x": 0, "y": 0},
		"events": [],
		"tiles":
		[
			["floor", "floor", "wall", "floor", "floor"],
			["floor", "floor", "wall", "floor", "floor"],
			["floor", "floor", "wall", "floor", "floor"],
			["floor", "floor", "floor", "floor", "floor"],
			["floor", "floor", "floor", "floor", "floor"],
		],
	}
	var blocks := {"floor": {"player_walkable": true}, "wall": {"player_walkable": false}}
	return {"tie": RecoveryScript.find(world, blocks, 2, 1)}


# {
#   責務: [_scene_load: 本物のfield.tscnで、移した位置に立ち、1歩歩き、保存して読み直す流れを記録します]
#   処理: [
#     1: 画面を起動し、起動直後の文言と位置を記録します
#     2: 4方向のうち最初に歩けた方向へ1歩進めます
#     3: 保存し、読み直して文言と位置を記録します
#   ]
#   引数: []
#   戻り値: [result: 起動・歩行・保存・読直しの記録（Dictionary）]
# }
func _scene_load() -> Dictionary:
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	var out := {"start": _position(field), "start_status": field.status.text}
	var walked := {"kind": "none"}
	for step: Vector2i in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		var moved: Dictionary = field.session.move_player(step.x, step.y)
		if moved["kind"] == "moved":
			walked = {"kind": "moved", "x": moved["x"], "y": moved["y"]}
			break
	out["walk"] = walked
	out["after_walk"] = _position(field)
	out["saved"] = field.save_current_position()
	out["status_after_save"] = field.status.text
	# 保存した位置を読み直し、移した知らせが出ないことを確かめます。
	out["reload"] = field.load_saved_position()
	out["status_after_reload"] = field.status.text
	out["after_reload"] = _position(field)
	return out


# {
#   責務: [_scene_defeat: 本物のfield.tscnで、復活地点が壁の中になった状態で敗北の処理を通します]
#   処理: [
#     1: 画面を起動し、敗北の前の位置と文言を記録します
#     2: 敗北の処理（戦闘からの戻り）を本物のハンドラーで通します
#     3: 復活の後の位置・文言と、セーブの復活地点が書き換わっていないことを記録します
#   ]
#   引数: []
#   戻り値: [result: 敗北の前後の記録（Dictionary）]
# }
func _scene_defeat() -> Dictionary:
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	var state_path := _state_path()
	var before_text := FileAccess.get_file_as_string(state_path)
	var out := {"before": _position(field), "before_status": field.status.text}
	field._on_wild_battle_return_requested("enemies")
	await process_frame
	out["after"] = _position(field)
	out["status"] = field.status.text
	out["state_unchanged"] = FileAccess.get_file_as_string(state_path) == before_text
	out["revive_point"] = field.persistence.load_position()["value"]["revive_point"]
	return out


# {
#   責務: [_contents: 仲間・持ち物・お金・頼みごとのあるセーブで、移した読込と次の保存の前後に位置以外の中身が変わらないことを記録します]
#   処理: [
#     1: 本物のデータと一時セーブで保存位置を読み、位置以外の値と、仲間・持ち物のファイルを記録します
#     2: 読んだ位置で保存し、読み直して同じ項目を記録します
#   ]
#   引数: []
#   戻り値: [result: 読込と保存の前後の記録（Dictionary）]
# }
func _contents() -> Dictionary:
	var repository = ContentRepositoryScript.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	var save_root: String = SaveStoreScript.configured_root()
	var store = SaveStoreScript.new(save_root)
	var blocks: Dictionary = repository.load_blocks()
	var persistence = PersistenceScript.new(repository, store, blocks, "default")
	var profile := save_root.path_join("default")
	var before_files := _snapshot(profile)
	var loaded: Dictionary = persistence.load_position()
	var out := {"load_ok": loaded["ok"], "relocated": loaded.get("relocated", false), "value_loaded": {}}
	if not loaded["ok"]:
		out["message"] = str(loaded.get("message", ""))
		return out
	out["value_loaded"] = _without_player(loaded["value"])
	out["player_loaded"] = loaded["value"]["player"]
	var player: Dictionary = loaded["value"]["player"]
	var session := FakeSession.new()
	session.world = loaded["world"]
	session.x = int(player["x"])
	session.y = int(player["y"])
	session.direction = str(player.get("direction", "front"))
	out["save_ok"] = persistence.save_position(session)["ok"]
	var reloaded: Dictionary = persistence.load_position()
	out["reload_ok"] = reloaded["ok"]
	out["relocated_after_save"] = reloaded.get("relocated", false)
	out["value_after_save"] = _without_player(reloaded["value"])
	out["player_after_save"] = reloaded["value"]["player"]
	# 仲間・持ち物のファイルは、保存の前後で1バイトも変わらないことを記録します。
	var after_files := _snapshot(profile)
	out["keep_files_unchanged"] = _keep_only(before_files) == _keep_only(after_files)
	return out


# {
#   責務: [_position: フィールドの今のマップ・座標・向きを記録用の辞書にします]
#   処理: [1: セッションのマップidと座標・向きを取り出します]
#   引数: [field: 表示中のフィールド（Control）]
#   戻り値: [result: 位置の記録（Dictionary）]
# }
func _position(field: Control) -> Dictionary:
	var session = field.session
	return {
		"map_id": str(session.world.get("id", "")),
		"x": session.x,
		"y": session.y,
		"direction": session.direction,
	}


# {
#   責務: [_without_player: 保存の値から位置の項目を除いた複製を返します]
#   処理: [1: playerの項目だけを除いた新しい辞書を作ります]
#   引数: [value: 保存の値（Dictionary）]
#   戻り値: [result: playerを除いた値（Dictionary）]
# }
func _without_player(value: Dictionary) -> Dictionary:
	var out := {}
	for key: String in value.keys():
		if key != "player":
			out[key] = value[key]
	return out


# {
#   責務: [_keep_only: 仲間・持ち物・図鑑の保存ファイルだけを取り出します。state.jsonは比べません]
#   処理: [1: monsters・items・partiesで始まるパスの項目だけを残します]
#   引数: [files: パスと内容の辞書（Dictionary）]
#   戻り値: [result: 比べる項目だけの辞書（Dictionary）]
# }
func _keep_only(files: Dictionary) -> Dictionary:
	var out := {}
	for path: String in files.keys():
		if path.begins_with("monsters/") or path.begins_with("items/") or path.begins_with("parties/"):
			out[path] = files[path]
	return out


# {
#   責務: [_snapshot: 保存フォルダーの下の全ファイルの内容を、相対パスをキーにして集めます]
#   処理: [1: フォルダーを再帰的にたどり、各ファイルの内容を辞書へ入れます]
#   引数: [folder: 保存フォルダーの絶対パス（String）]
#   戻り値: [result: 相対パスと内容の辞書（Dictionary）]
# }
func _snapshot(folder: String) -> Dictionary:
	return _snapshot_under(folder, "")


# {
#   責務: [_snapshot_under: 指定の下位フォルダーの全ファイルを、基準からの相対パスで集めます]
#   処理: [
#     1: 直下のファイルの内容を、相対パスの名前で辞書へ入れます
#     2: 直下のフォルダーについて同じことを再帰的に行い、結果を合わせます
#   ]
#   引数: [
#     folder: 基準のフォルダー（String）
#     relative: 基準からの相対フォルダー（String）
#   ]
#   戻り値: [result: 相対パスと内容の辞書（Dictionary）]
# }
func _snapshot_under(folder: String, relative: String) -> Dictionary:
	var out := {}
	var here := folder if relative.is_empty() else folder.path_join(relative)
	var dir := DirAccess.open(here)
	if dir == null:
		return out
	for file_name: String in dir.get_files():
		var key := file_name if relative.is_empty() else relative.path_join(file_name)
		out[key] = FileAccess.get_file_as_string(here.path_join(file_name))
	for sub: String in dir.get_directories():
		var sub_relative := sub if relative.is_empty() else relative.path_join(sub)
		out.merge(_snapshot_under(folder, sub_relative))
	return out


# {
#   責務: [_state_path: 既定の名前の保存のstate.jsonのパスを返します]
#   処理: [1: 保存先の既定の名前のフォルダーの中のstate.jsonを組み立てます]
#   引数: []
#   戻り値: [result: state.jsonのパス（String）]
# }
func _state_path() -> String:
	return OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("default").path_join("state.json")
