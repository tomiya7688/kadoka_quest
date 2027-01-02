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
const LocationRecovery = preload("res://engine/location_recovery.gd")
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
#   責務: [load_position: 保存された座標を読み込みます。立てなくなった座標は、同じ地図の近くの立てるマスへ移して読みます]
#   処理: [
#     1: セーブを読み、文書と地図を検査します
#     2: 座標が立てれば、今までどおりその座標の結果を返します
#     3: 座標が立てない（blocked_position）時だけ、近くの立てるマスを探し、value.playerのxとyだけを移した結果を返します。digestは元のままです
#     4: 移す先が無い時や、記録の形が壊れている時は、今までどおり拒否します
#   ]
#   引数: []
#   戻り値: [result: 成功ならok・value・digest・world（移した時はさらにrelocated・notice）、失敗なら理由（Dictionary）]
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
		# 座標の形が壊れている場合や、地図が読めない場合は移さずに拒否します。
		if valid.get("error", "") != "blocked_position":
			return valid
		return _relocate(loaded, world, valid)
	loaded["world"] = world
	return loaded


# {
#   責務: [_relocate: 立てない保存座標を、同じ地図の近くの立てるマスへ移した読込結果を作ります。ディスクは書き換えません]
#   処理: [
#     1: 地図の中で代わりのマスを決めます。決まらなければ元の拒否（blocked_position）を返します
#     2: 読込結果の複製のvalue.playerのxとyだけを代わりのマスに変えます。ほかの記録とdigestは変えません
#     3: 移した後の座標を同じ検査に通し、通らなければ元の拒否を返します
#     4: relocatedとnotice（利用者への1行の知らせ）を結果の上に足します
#   ]
#   引数: [
#     loaded: セーブの読込結果（value・digestを持つDictionary）
#     world: 地図定義（Dictionary）
#     refusal: 元の拒否（blocked_positionを持つDictionary）
#   ]
#   戻り値: [result: 移した読込結果（Dictionary）。移せない時は元の拒否をそのまま返します]
# }
func _relocate(loaded: Dictionary, world: Dictionary, refusal: Dictionary) -> Dictionary:
	var player: Dictionary = loaded["value"]["player"]
	var found: Dictionary = LocationRecovery.find(world, blocks, int(player["x"]), int(player["y"]))
	if not found["ok"]:
		return refusal
	# JSONの数値は読込後に小数になるため、移した座標も同じ型にそろえます。型が違うと、書いた値と読み直した値が一致しないと判定されます。
	var moved := loaded.duplicate(true)
	moved["value"]["player"]["x"] = float(found["x"])
	moved["value"]["player"]["y"] = float(found["y"])
	var recheck: Dictionary = Contract.validate_location(moved["value"], world, blocks)
	if not recheck["ok"]:
		return refusal
	moved["world"] = world
	moved["relocated"] = true
	moved["notice"] = LocationRecovery.NOTICE
	return moved


# {
#   責務: [save_position: 座標を保存する。栽培区画がある場合は1回の保存でまとめて反映する]
#   処理: [
#     1: 座標を反映し、栽培区画がある場合のみ同一状態へ含める
#     2: セッションが持つ消滅した固定モブのキーを重複なく足し、1回で保存する（一覧が空なら記録の形は変えない）
#   ]
#   引数: [
#     session: セッション（RefCounted）
#     farming_plots: 栽培区画状態（省略時は既存値を保持または未付与、Dictionary）
#   ]
#   戻り値: [result: 座標を保存するための結果（Dictionary）]
# }
func save_position(session: RefCounted, farming_plots: Variant = null) -> Dictionary:
	var previous := load_position()
	if not previous["ok"] and previous["error"] != "not_found":
		return previous
	var base: Dictionary = previous.get("value", Contract.DEFAULT_STATE)
	var snapshot := Contract.capture(base, session.world["id"], session.x, session.y, session.direction)
	if farming_plots is Dictionary and (not farming_plots.is_empty() or snapshot.has(Contract.FARMING_KEY)):
		snapshot = Contract.apply_farming_plots(snapshot, farming_plots)
	# 消滅の書込みに失敗した分やセーブ前に消えた分を、手動保存で一緒に書きます。一覧を持たない代わりのsessionは空扱いです。
	var despawned: Variant = session.get("despawned_fixed_mobs")
	if despawned is Array:
		for key: Variant in despawned:
			snapshot = Contract.apply_despawned(snapshot, str(key))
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
#   責務: [save_farming_plots: 花壇・畑の栽培区画状態を、既存のセーブ保存経路（digest照合・原子的書込み）で保存します]
#   処理: [
#     1: 現在のセーブを読み込み、セーブが無い場合は保存せずnot_foundで拒否します
#     2: farming_plotsだけを反映し、他の項目を保持した状態を、読込時のdigestつきで保存します
#   ]
#   引数: [plots: 保存する区画IDごとの栽培状態辞書（Dictionary）]
#   戻り値: [result: 保存結果または理由付き拒否（Dictionary）]
# }
func save_farming_plots(plots: Dictionary) -> Dictionary:
	var loaded := load_position()
	if not loaded["ok"]:
		return loaded
	var state := Contract.apply_farming_plots(loaded["value"], plots)
	return store.save_profile(profile_name, state, loaded["digest"], {})


# {
#   責務: [save_despawned: 消滅した固定モブのキーを、既存のセーブ保存経路（digest照合・原子的書込み）で保存します]
#   処理: [
#     1: 現在のセーブを読み込み、セーブが無い場合は保存せずnot_foundで拒否します
#     2: 消滅したキーだけを一覧へ足し、他の項目を保持した状態を、読込時のdigestつきで保存します
#     3: すでに同じキーがあれば、セーブを書き換えずに成功を返します
#   ]
#   引数: [key: 消滅した固定モブのキー（地図ID:モブID）（String）]
#   戻り値: [result: 保存結果または理由付き拒否（Dictionary）]
# }
func save_despawned(key: String) -> Dictionary:
	var loaded := load_position()
	if not loaded["ok"]:
		return loaded
	if key.is_empty():
		return {"ok": true}
	var existing: Variant = loaded["value"].get(Contract.DESPAWNED_KEY, [])
	if existing is Array and existing.has(key):
		return {"ok": true}
	var state := Contract.apply_despawned(loaded["value"], key)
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
#   責務: [save_monster_name: このプロファイルの個体の名前だけを保存します]
#   処理: [1: プロファイルの場所を解決し、monster_storeの名前の書込みへ委譲します]
#   引数: [
#     id: 個体ID（String）
#     digest: 書く名前を決めた時に読んだダイジェスト（String）
#     name: 書いた後の名前（String）
#   ]
#   戻り値: [result: 成功時はok、失敗時はok・error・message（Dictionary）]
# }
func save_monster_name(id: String, digest: String, name: String) -> Dictionary:
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	return MonsterStore.new(profile["path"]).save_name(id, digest, name)


# {
#   責務: [read_monster_ai: このプロファイルの個体のai.jsonを、ダイジェストつきで読み取ります]
#   処理: [1: プロファイルの場所を解決し、monster_storeのAI読取へ委譲します]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: 成功時はok・value・digest、失敗時はok・error・message（Dictionary）]
# }
func read_monster_ai(id: String) -> Dictionary:
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	return MonsterStore.new(profile["path"]).read_ai(id)


# {
#   責務: [save_monster_ai: このプロファイルの個体のAIの文書を保存します]
#   処理: [1: プロファイルの場所を解決し、monster_storeのAI書込みへ委譲します]
#   引数: [
#     id: 個体ID（String）
#     digest: 書く値を決めた時に読んだダイジェスト（String）
#     ai: 書いた後のAIの文書（Dictionary）
#   ]
#   戻り値: [result: 成功時はok、失敗時はok・error・message（Dictionary）]
# }
func save_monster_ai(id: String, digest: String, ai: Dictionary) -> Dictionary:
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	return MonsterStore.new(profile["path"]).save_ai(id, digest, ai)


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
