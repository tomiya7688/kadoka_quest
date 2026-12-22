# {
#   責務: [save_inspector: 開発者向けに、1つのセーブのフォルダを読むだけで集め、整合性検査の結果をまとめます。ファイルの作成・変更・改名・削除は行いません]
#   フィールド: [
#     store: セーブ保存先の解決（FieldSaveStore。resolve_profileのみ使用）
#     repository: マップ・種族データの読込元（ContentRepository）
#     _maps: 存在するマップIDから、そのイベントID集合への辞書（読込済みのマップだけ入る）
#     _loaded: 読込を試したマップIDの集合
#   ]
# }
extends RefCounted
## セーブ整合性検査の入口。読むだけで、load_profile・restore_profile・save_profileは呼びません。

const Store = preload("res://data/field_save_store.gd")
const Documents = preload("res://data/json_documents.gd")
const InventoryStore = preload("res://data/inventory_store.gd")
const Repository = preload("res://data/content_repository.gd")
const Contract = preload("res://engine/save_check_contract.gd")
const Monster = preload("res://engine/monster_record_contract.gd")

const MONSTERS_DIR := "monsters"

var store: RefCounted
var repository: RefCounted
var _maps: Dictionary = {}
var _loaded: Dictionary = {}


# {
#   責務: [_init: 保存先と内容の基準ディレクトリを受け取り、読込の依存を用意します]
#   処理: [
#     1: 保存先の解決にFieldSaveStoreを使います（読込・書込はしません）
#     2: マップ・種族の読込元にContentRepositoryを使います
#   ]
#   引数: [
#     save_root: セーブの保存先（String）
#     content_root: data/を含む基準ディレクトリ（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _init(save_root: String, content_root: String) -> void:
	store = Store.new(save_root)
	repository = Repository.new(content_root)


# {
#   責務: [inspect: 指定したセーブ1件を読むだけで検査し、問題の一覧と件数をまとめます]
#   処理: [
#     1: セーブ名を解決します。解決後の名前が指定と違う（40文字超の切り詰め）時は invalid_name で拒否し、フォルダが無ければ not_found で返します
#     2: state.jsonを読み、読めた時だけ形・現在地・手持ちを検査します。読めなければ欠落か破損を記録します
#     3: monsters/の個体フォルダを名前順に読み、個体ごとに検査します（リンクは読みません）
#     4: items/items.jsonを読み、形が正しい時だけ取得済みイベントを検査します
#     5: 問題を並べ替え・集計して返します
#   ]
#   引数: [name: セーブ名（String）]
#   戻り値: [result: 成功時は ok=true と result（summarizeの結果）、拒否時は ok=false と error・message（Dictionary）]
# }
func inspect(name: String) -> Dictionary:
	var profile: Dictionary = store.resolve_profile(name)
	if not profile["ok"]:
		return profile
	# 保存先は40文字を超える名前を切り詰めるため、指定と別のセーブを検査しないよう拒否します（新規開始と同じ規則）
	if profile["name"] != name:
		return {"ok": false, "error": "invalid_name", "message": "セーブ名は40文字以内にしてください。"}
	var path: String = profile["path"]
	if not DirAccess.dir_exists_absolute(path):
		return {"ok": false, "error": "not_found", "message": "セーブがありません: " + name}
	_maps = {}
	_loaded = {}
	var issues: Array = []
	var folder_ids := _folder_ids(path, issues)
	var state_read: Dictionary = Documents.read_object(path.path_join("state.json"))
	if state_read["ok"]:
		var state: Dictionary = state_read["value"]
		var map_id: Variant = state.get("map_id")
		var map_exists := false
		if map_id is String:
			map_exists = _load_map_events(map_id)
		issues.append_array(Contract.state_issues(state, map_exists, folder_ids))
	else:
		issues.append_array(Contract.read_problem("state.json", state_read, Contract.SEVERITY_ERROR))
	issues.append_array(_monster_issues(path, folder_ids))
	issues.append_array(_item_issues(path))
	return {"ok": true, "result": Contract.summarize(issues)}


# {
#   責務: [_folder_ids: monsters/直下の個体フォルダ名を集めます。"."で始まる作成途中のフォルダは対象外です]
#   処理: [
#     1: monstersが無ければ空の集合を返します
#     2: monstersがフォルダでなければ corrupt を issues へ追加して空の集合を返します
#     3: 直下のフォルダ名（"."で始まるものを除く）を集合にします
#   ]
#   引数: [
#     path: セーブのフォルダの絶対パス（String）
#     issues: 問題を追加する配列（Array）
#   ]
#   戻り値: [result: フォルダ名の集合。値は常にtrue（Dictionary）]
# }
func _folder_ids(path: String, issues: Array) -> Dictionary:
	var ids: Dictionary = {}
	var root := path.path_join(MONSTERS_DIR)
	if not DirAccess.dir_exists_absolute(root):
		if FileAccess.file_exists(root):
			issues.append(Contract.issue(Contract.KIND_CORRUPT, Contract.SEVERITY_ERROR, MONSTERS_DIR, "monstersがフォルダではありません"))
		return ids
	for folder_name: String in DirAccess.get_directories_at(root):
		if folder_name.begins_with("."):
			continue  # 作成途中の個体は公開前なので対象外
		ids[folder_name] = true
	return ids


# {
#   責務: [_monster_issues: 個体フォルダを1体ずつ読み、欠落・破損・ID不一致・種族の参照切れを検査します]
#   処理: [
#     1: monstersが存在するのに開けない時は、corrupt を1件出して空で返します（無い時・同名ファイルの時は何も足しません）
#     2: フォルダ名の昇順に並べ、不正なIDとリンクは読まずに corrupt を出します
#     3: monster.json と ai.json を読み、monster.json が読めた時だけ種族データの有無を確かめます
#     4: Contract.monster_issues で問題にします
#   ]
#   引数: [
#     path: セーブのフォルダの絶対パス（String）
#     folder_ids: 個体フォルダ名の集合（Dictionary）
#   ]
#   戻り値: [result: 問題の配列（Array）]
# }
func _monster_issues(path: String, folder_ids: Dictionary) -> Array:
	var issues: Array = []
	var root := path.path_join(MONSTERS_DIR)
	var directory := DirAccess.open(root)
	if directory == null:
		# 同名ファイルの時はdir_exists_absoluteがfalseになり、_folder_idsの報告と二重にしません
		if DirAccess.dir_exists_absolute(root):
			issues.append(Contract.issue(Contract.KIND_CORRUPT, Contract.SEVERITY_ERROR, MONSTERS_DIR, "monstersフォルダを開けません"))
		return issues
	var ids: Array = folder_ids.keys()
	ids.sort()
	for id: String in ids:
		var label := MONSTERS_DIR + "/" + id
		if not Monster.safe_id(id):
			issues.append(Contract.issue(Contract.KIND_CORRUPT, Contract.SEVERITY_ERROR, label, "個体フォルダ名が不正です"))
			continue
		if directory.is_link(id):
			issues.append(Contract.issue(Contract.KIND_CORRUPT, Contract.SEVERITY_ERROR, label, "リンクされた個体フォルダは読みません"))
			continue
		var folder := root.path_join(id)
		var monster_read: Dictionary = _read_member(folder, "monster.json")
		var ai_read: Dictionary = _read_member(folder, "ai.json")
		var species_found := true
		if monster_read["ok"]:
			var species_id: Variant = monster_read["value"].get("species_id")
			if species_id is String:
				# 種族データのidが個体のspecies_idと違えば、別の種族を読んだことになるので参照切れにします（OwnedRosterと同じ基準）
				var species: Dictionary = repository.load_species(species_id)
				species_found = not species.is_empty() and species.get("id") == species_id
		issues.append_array(Contract.monster_issues(id, monster_read, ai_read, species_found))
	return issues


# {
#   責務: [_read_member: 個体フォルダ内のmonster.json・ai.jsonを、リンクなら読まずに失敗として読込みます]
#   処理: [
#     1: 個体フォルダを開き、対象のファイルがリンクなら読まずに linked_file の失敗を返します
#     2: リンクでなければ Documents.read_object で読みます
#   ]
#   引数: [
#     folder: 個体フォルダの絶対パス（String）
#     file_name: monster.json または ai.json（String）
#   ]
#   戻り値: [result: Documents.read_object と同じ形の読込結果（Dictionary）]
# }
func _read_member(folder: String, file_name: String) -> Dictionary:
	var inside := DirAccess.open(folder)
	if inside != null and inside.is_link(file_name):
		return {"ok": false, "error": "linked_file", "message": "リンクされたファイルは読みません"}
	return Documents.read_object(folder.path_join(file_name))


# {
#   責務: [_item_issues: items/items.jsonを読み、欠落・破損と、形が正しい時の取得済みイベントの参照を検査します]
#   処理: [
#     1: InventoryStoreのread_itemsで読みます（欠落は missing の warning、それ以外の失敗は corrupt の error）
#     2: 読めた時は claimed_events のマップを読込み、Contract.items_issues で検査します
#   ]
#   引数: [path: セーブのフォルダの絶対パス（String）]
#   戻り値: [result: 問題の配列（Array）]
# }
func _item_issues(path: String) -> Array:
	var inventory := InventoryStore.new(store)
	var read: Dictionary = inventory.read_items(path)
	var issues: Array = Contract.read_problem("items/items.json", read, Contract.SEVERITY_WARNING)
	if not read["ok"]:
		return issues
	var document: Dictionary = read["value"]
	var claimed: Variant = document.get("claimed_events", {})
	if claimed is Dictionary:
		for key: Variant in claimed.keys():
			var text := str(key)
			var split := text.find("/")
			if split >= 0:
				_load_map_events(text.left(split))
	issues.append_array(Contract.items_issues(document, _maps))
	return issues


# {
#   責務: [_load_map_events: マップを1回だけ読み、存在するマップのイベントID集合を_mapsへ入れます]
#   処理: [
#     1: 同じIDを2回読まないように、読込済みのIDを記録します
#     2: マップが読めた時だけ、イベントIDの集合を_mapsへ登録します
#   ]
#   引数: [map_id: マップID（String）]
#   戻り値: [result: マップが存在するか（bool）]
# }
func _load_map_events(map_id: String) -> bool:
	if not _loaded.has(map_id):
		_loaded[map_id] = true
		var world: Dictionary = repository.load_map(map_id)
		if not world.is_empty():
			var events: Dictionary = {}
			for event: Variant in world.get("events", []):
				if event is Dictionary:
					events[str(event.get("id", ""))] = true
			_maps[map_id] = events
	return _maps.has(map_id)
